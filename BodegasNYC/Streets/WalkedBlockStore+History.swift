import Foundation
import SwiftData

// A pass over history read in pages (#251 PR B2, eng E3, A7). Every pass that
// is not incremental or a backfill (a region rebuilds, or late fixes arrived)
// reads its fixes a page at a time as values and matches them window by
// window (`HistoryStream`), writing nothing; then it writes the rows, ride
// evidence and flips (`WalkedBlockStore+HistoryWrites.swift`): in one save,
// unless it rebuilds a region whole and has more than a page or a chunk to
// write, in which case it deletes those regions' states only then.
//
// A region a late fix reaches rebuilds only the days the fix can change
// (`daysChanged(byLate:)`), and the days whose legs the activity now judges
// differently from when they were matched (`widenForEvidence`); a region
// whose stamp changed, or that has no state, rebuilds whole.
nonisolated extension WalkedBlockStore {
    /// What a history pass reads, decided when it is planned.
    struct HistoryScope {
        /// The newest matched fix: legs of an incremental step end after it.
        var predecessor: WalkedPointSnapshot?
        /// Regions without a store this pass: their fixes are never flipped.
        var withheld: [Region]
        /// The late fixes, in history order (they are read and flipped).
        var late: [WalkedPointSnapshot] = []
        /// Oldest to newest fix when planning began; `nil` for an empty
        /// history. Fixes recorded after it are left for the next pass.
        var span: TimeSpan?
        /// How many fixes up to `span.end` were unmatched when planning
        /// began (#251 PR B2, QA rounds 2 and 3). Nothing flips a fix while
        /// a pass runs, so the count changes only when a fix is saved into
        /// the planned span meanwhile (a deferred delivery, an import). The
        /// pass counts again once it has read and matched everything, before
        /// it writes anything; if the count moved it is planned again
        /// (`HistoryChanged`), so no fix the plan did not know shapes a leg
        /// or is flipped.
        var unmatchedCount = 0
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
        let span = scope.span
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
            history: scope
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
        guard let scope = plan.history, let first = stores.first else { return false }
        let held = try holdBackStart(scope, stores: stores, activity: activity, in: context)
        WalkedPassProfile.mark("hold-back")
        var steps = plan.steps
        try widenForEvidence(&steps, stores: stores, scope: scope, activity: activity, in: context)
        var page = 0
        let pass = PassInputs(plan: plan, scope: scope, held: held, stores: stores, activity: activity)
        do {
            do {
                return try readMatchAndWrite(pass, steps: steps, page: &page, seam: seam, shouldCommit: shouldCommit)
            } catch let tooLarge as ScopeTooLarge {
                // Nothing is written yet: match those regions again, whole, and save in chunks.
                context.rollback()
                for id in tooLarge.regionIDs { steps[id] = RegionStep(kind: .rebuild) }
                return try readMatchAndWrite(pass, steps: steps, page: &page, seam: seam, shouldCommit: shouldCommit)
            }
        } catch is HistoryCancelled {
            context.rollback()
            return false
        } catch {
            context.rollback()
            throw error
        }
    }

    /// What every attempt of a history pass reads with.
    private struct PassInputs {
        let plan: Plan
        let scope: HistoryScope
        let held: WalkedPointSnapshot?
        let stores: [WalkedBlockStore]
        let activity: VehicleActivity
    }

    /// One read, match and write of a history pass with `steps`; `page`
    /// counts the pages read over every attempt (`.historyRead`).
    private static func readMatchAndWrite(
        _ pass: PassInputs,
        steps: [Int: RegionStep],
        page: inout Int,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void,
        shouldCommit: () -> Bool
    ) throws -> Bool {
        let (plan, scope, held, stores, activity) = (pass.plan, pass.scope, pass.held, pass.stores, pass.activity)
        guard let first = stores.first else { return false }
        let stepped = stores.compactMap { store in steps[store.region.id].map { (store, $0) } }
        let spans = try streamSpans(scope: scope, stepped: stepped, activity: activity, in: plan.context)
        let stream = HistoryStream(
            stepped: stepped, activity: activity, held: held, scope: scope,
            cutoff: first.now().addingTimeInterval(-WalkedEstimate.askableWindow(for: .rebuild))
        )
        // Read and match first; nothing is written before every leg is matched.
        for span in spans {
            stream.startSpan()
            try readPages(span, pageSize: first.historyPageSize, context: { makeContext(first.container) }) {
                rows, snapshots, _ in
                page += 1
                try seam(.historyRead(page))
                stream.read(rows, snapshots)
                WalkedPassProfile.mark("read")
                stream.matchReady(final: false)
                WalkedPassProfile.mark("match")
            }
            stream.matchReady(final: true)
            WalkedPassProfile.mark("match")
        }
        // Everything read and matched, nothing written: was a fix saved into the planned span meanwhile?
        try seam(.historyRecount)
        if let span = scope.span,
           try unmatchedCount(through: span.end, in: makeContext(first.container)) != scope.unmatchedCount {
            throw HistoryChanged()
        }
        return try write(stream, plan: plan, spans: spans, seam: seam, shouldCommit: shouldCommit)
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
