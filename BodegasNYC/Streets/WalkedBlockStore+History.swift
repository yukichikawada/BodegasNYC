import Foundation
import SwiftData

// A pass over history read in pages (#251 PR B2, eng E3, A7). Every pass that
// is not incremental or a backfill (a region rebuilds, or late fixes arrived)
// reads its fixes a page at a time as values, matches them window by window
// (`HistoryStream`), and writes ride evidence and flips on each page's rows:
//
// - When everything it reads fits in one page, it stages all of it in the
//   plan's context and saves once, as every pass did before.
// - Otherwise it first deletes the match state of every region it rebuilds
//   (in full or by days) and saves, then saves each page's evidence and
//   flips as it goes, then the rows (a full rebuild's in chunks, A7), and
//   writes the states last. An interruption anywhere leaves those regions
//   with no state, so the next pass rebuilds them from all history to the
//   same rows. Fixes inside a region the pass matches incrementally are
//   flipped only in the last save, with that region's rows.
//
// A region a late fix reaches rebuilds only the days the fix can change
// (`daysChanged(byLate:)`); a region whose stamp changed, or that has no
// state, rebuilds whole.
nonisolated extension WalkedBlockStore {
    /// What a history pass reads, decided when it is planned.
    struct HistoryScope {
        /// The newest matched fix: legs of an incremental step end after it.
        var predecessor: WalkedPointSnapshot?
        /// Regions without a store this pass: their fixes are never flipped.
        var withheld: [Region]
        /// The late fixes, in history order (they are read and flipped).
        var late: [WalkedPointSnapshot] = []
        /// Oldest to newest fix at plan time; `nil` for an empty history.
        /// Fixes recorded after it are left for the next pass.
        var span: TimeSpan?
    }

    /// The history pass over `stores` (see the file header): `rebuilding`
    /// regions rebuild whole, regions `scope.late` fixes reach rebuild the
    /// days they can change (whole past `maxScopedDays`), and every other
    /// region matches the fixes after `scope.predecessor`, if there are any.
    static func historyPlan(
        _ stores: [WalkedBlockStore],
        rebuilding: Set<Int>,
        scope: HistoryScope,
        in context: ModelContext
    ) throws -> Plan {
        let span = try historySpan(in: context)
        let late = scope.late, predecessor = scope.predecessor
        let changed = try daysChanged(
            byLate: late, regions: stores.map(\.region).filter { !rebuilding.contains($0.id) }, in: context
        )
        WalkedPassProfile.mark("plan: changed days")
        let tail = try tailFixes(after: predecessor, span: span, in: context)
        var steps: [Int: RegionStep] = [:]
        for store in stores {
            let id = store.region.id
            if rebuilding.contains(id) {
                steps[id] = RegionStep(kind: .rebuild)
            } else if let entry = changed[id] {
                let tailDays = (tail ?? []).filter { store.region.bounds.contains($0.coordinate) }
                    .map { WalkedDayKey(date: $0.recordedAt, in: store.region.timeZone) }
                let days = entry.map { $0.union(tailDays) }
                steps[id] = days.map { $0.count <= maxScopedDays } == true
                    ? RegionStep(kind: .rebuild, days: days) : RegionStep(kind: .rebuild)
            } else if tail.map({ !$0.isEmpty }) ?? (span != nil) {
                steps[id] = RegionStep(kind: .incremental)
            }
        }
        return Plan(
            kind: .rebuild, context: context, snapshots: [], unmatched: [], evidenceRows: [], steps: steps,
            history: HistoryScope(predecessor: predecessor, withheld: scope.withheld, late: late, span: span)
        )
    }

    /// The fixes after `predecessor` (the new tail) as values, or `nil`
    /// when there is no predecessor (every fix is new; not read here).
    private static func tailFixes(
        after predecessor: WalkedPointSnapshot?,
        span: TimeSpan?,
        in context: ModelContext
    ) throws -> [WalkedPointSnapshot]? {
        guard let predecessor else { return nil }
        guard let span else { return [] }
        return try snapshots(in: TimeSpan(start: predecessor.recordedAt, end: span.end), context: context)
            .filter { WalkedPointSnapshot.sortsBefore(predecessor, $0) }
    }

    /// Applies a history plan (`apply` hands every plan with a `history`
    /// here): see the file header. `seam` also runs at `.historyPage(n)`.
    static func applyHistory(
        _ plan: Plan,
        stores: [WalkedBlockStore],
        activity: VehicleActivity,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void,
        shouldCommit: () -> Bool
    ) throws -> Bool {
        let context = plan.context
        let stepped = stores.compactMap { store in plan.steps[store.region.id].map { (store, $0) } }
        guard let scope = plan.history, let first = stores.first else { return false }
        let now = first.now()
        let held = try holdBackStart(scope, stores: stores, activity: activity, in: context)
        WalkedPassProfile.mark("hold-back")
        let spans = try streamSpans(plan, scope: scope, stepped: stepped, activity: activity, in: context)
        let pageSize = first.historyPageSize
        let total = try spans.reduce(0) { $0 + (try count($1, in: context)) }
        let big = total > pageSize
        let stream = HistoryStream(
            stepped: stepped, activity: activity, held: held, scope: scope, big: big,
            cutoff: now.addingTimeInterval(-WalkedEstimate.askableWindow(for: .rebuild))
        )
        do {
            if big { try deleteRebuiltStates(stepped, in: context, seam: seam) }
            var page = 0
            for span in spans {
                stream.startSpan()
                let pageContext = { big ? makeContext(first.container) : context }
                try readPages(span, pageSize: pageSize, context: pageContext) { rows, snapshots, pageContext in
                    stream.read(rows, snapshots)
                    WalkedPassProfile.mark("page: read, evidence and flips")
                    stream.matchReady(final: false)
                    WalkedPassProfile.mark("page: match")
                    guard big else { return }
                    page += 1
                    try seam(.historyPage(page))
                    guard shouldCommit() else { throw HistoryCancelled() }
                    try pageContext.save()
                    WalkedPassProfile.mark("page: save")
                }
                stream.matchReady(final: true)
                WalkedPassProfile.mark("page: match")
            }
            return try finish(stream, plan: plan, stores: stores, seam: seam, shouldCommit: shouldCommit)
        } catch is HistoryCancelled {
            context.rollback()
            return false
        } catch {
            context.rollback()
            throw error
        }
    }

    /// The rows, the states and the deferred flips of a history pass, and
    /// its last save.
    private static func finish(
        _ stream: HistoryStream,
        plan: Plan,
        stores: [WalkedBlockStore],
        seam: (BlockMatchingActor.CommitPoint) throws -> Void,
        shouldCommit: () -> Bool
    ) throws -> Bool {
        let context = plan.context
        let results = stream.finish()
        var staged: [(WalkedBlockStore, Staged)] = []
        var chunked: [Int: ChunkedRebuild] = [:]
        let chunking = results.filter {
            $0.step.kind == .rebuild && $0.step.days == nil && $0.store.rowCount($0.result) > $0.store.rebuildChunkSize
        }
        if !stream.big, !chunking.isEmpty {
            // The chunks save before the last save: no state of a region this pass rebuilds may outlive them.
            try deleteRebuiltStates(results.map { ($0.store, $0.step) }, in: context, seam: seam)
        }
        for (store, result) in chunking.map({ ($0.store, $0.result) }) {
            chunked[store.region.id] = try store.writeChunkedRebuild(
                result, in: context, chunkSize: store.rebuildChunkSize, seam: seam
            )
            WalkedPassProfile.mark("rows: chunked")
        }
        for (store, step, result) in results.map({ ($0.store, $0.step, $0.result) }) {
            let estimate: WalkedDayKey? = switch (step.kind, step.days) {
            case (.rebuild, nil): stream.estimate(for: store.region.id)
            case (.rebuild, .some): try store.scopedEstimate(found: stream.found, cutoff: stream.cutoff, in: context)
            default: nil
            }
            staged.append((store, try store.stage(
                step, result: result, estimated: estimate, chunked: chunked[store.region.id], in: context
            )))
        }
        WalkedPassProfile.mark("rows: staged")
        for start in stride(from: 0, to: stream.deferred.count, by: 1_000) {
            let ids = Array(stream.deferred[start ..< min(start + 1_000, stream.deferred.count)])
            for row in try context.fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate { ids.contains($0.id) })) {
                row.isMatched = true
            }
        }
        try seam(.beforeCheck)
        guard shouldCommit() else {
            context.rollback()
            return false
        }
        try seam(.beforeSave)
        try context.save()
        WalkedPassProfile.mark("save")
        for (store, step) in staged {
            store.didSave(step)
        }
        return true
    }

    /// Deletes the match state of every region `stepped` rebuilds (whole
    /// or by days) and saves (A7), with whatever else `context` stages: no
    /// such region keeps a state while rows or flips are saved before the
    /// pass's last save.
    private static func deleteRebuiltStates(
        _ stepped: [(WalkedBlockStore, RegionStep)],
        in context: ModelContext,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void
    ) throws {
        for (store, step) in stepped where step.kind == .rebuild {
            if let state = try store.fetchState(context) { context.delete(state) }
        }
        try seam(.historyPage(0))
        try context.save()
    }

    /// The first fix the pass holds back (eng A4), every fix from it on
    /// being held, or `nil`: `holdBack` over the newest fixes only (those
    /// within `recoveryWindowSeconds` of the newest, and the one before
    /// them), which is all it can hold or read.
    private static func holdBackStart(
        _ scope: HistoryScope,
        stores: [WalkedBlockStore],
        activity: VehicleActivity,
        in context: ModelContext
    ) throws -> WalkedPointSnapshot? {
        guard let span = scope.span, stores.contains(where: { $0.driving != nil }) else { return nil }
        let windowStart = span.end.addingTimeInterval(-BlockMatcher.recoveryWindowSeconds)
        let before = try time(ofFix: 1, before: windowStart, in: context) ?? windowStart
        let suffix = try snapshots(in: TimeSpan(start: before, end: span.end), context: context)
        // The new tail starts after the predecessor; a hold starts nowhere before it.
        let from = scope.predecessor.map { predecessor in
            suffix.firstIndex { WalkedPointSnapshot.sortsBefore(predecessor, $0) } ?? suffix.count
        } ?? 0
        let probe = Plan(
            kind: .rebuild, context: context, snapshots: suffix, unmatched: [], evidenceRows: [],
            holdableFrom: max(1, from)
        )
        return holdBack(probe, stores: stores, activity: activity).map { suffix[$0] }
    }

    /// The spans a history pass reads, with their read context, merged: all
    /// history when a region rebuilds whole; otherwise each day-scoped
    /// region's days, the late fixes, the new tail, and the span the
    /// activity covers (ride evidence is saved on every fix there, as a
    /// whole rebuild would).
    private static func streamSpans(
        _ plan: Plan,
        scope: HistoryScope,
        stepped: [(WalkedBlockStore, RegionStep)],
        activity: VehicleActivity,
        in context: ModelContext
    ) throws -> [TimeSpan] {
        guard let span = scope.span else { return [] }
        if stepped.contains(where: { $0.1.kind == .rebuild && $0.1.days == nil }) { return [span] }
        var cores: [TimeSpan] = []
        for (store, step) in stepped {
            for day in step.days ?? [] {
                let interval = day.interval(in: store.region.timeZone)
                cores.append(TimeSpan(start: interval.start, end: interval.end))
            }
        }
        cores += scope.late.map { TimeSpan(start: $0.recordedAt, end: $0.recordedAt) }
        if let predecessor = scope.predecessor {
            cores.append(TimeSpan(start: predecessor.recordedAt, end: span.end))
        }
        if let coverage = activity.coverage {
            let start = max(coverage.start, span.start), end = min(coverage.end, span.end)
            if start <= end { cores.append(TimeSpan(start: start, end: end)) }
        }
        let clipped = cores.compactMap { core -> TimeSpan? in
            let start = max(core.start, span.start), end = min(core.end, span.end)
            return start <= end ? TimeSpan(start: start, end: end) : nil
        }
        return merged(try merged(clipped).map { try withContext($0, in: context) }).map {
            TimeSpan(start: max($0.start, span.start), end: min($0.end, span.end))
        }
    }
}
