import Foundation
import SwiftData

// One match pass over every region's store (#249 PR 2, eng A2, A11): the
// fixes are read once, in history order, and every region takes the legs
// whose two fixes are both in its bounds, in the pass's one `save()`.
//
// `isMatched` means a pass has routed the fix: every region whose bounds
// hold it has matched the legs ending at it, or no region's do. A pass flips
// every unmatched fix it read except those inside the bounds of a region it
// did not match (`withheld`): those stay unmatched, so the next pass sees
// them and loads their region. The newest matched fix (the next pass's
// predecessor) is therefore the newest routed fix whatever its region, and a
// leg across a batch boundary is routed by both its fixes as it would be in
// one pass.
nonisolated extension WalkedBlockStore {
    /// One region's share of a pass.
    struct RegionStep: Equatable {
        var kind: WalkedPassKind
        /// Legs end from this index of the plan's `snapshots` on; the fixes
        /// before it are only read (#192 eng E3).
        var firstLegEnd = 1
        /// A backfill of day rows that already existed (saved version 1 or
        /// more) keeps the saved estimate as it is (#192 eng E4).
        var keepsSavedEstimate = false
        var savedEstimate: WalkedDayKey?
        /// A rebuild of these walk days only (#251 PR B2, eng E3): the
        /// days a late fix can change (`daysChanged(byLate:)`), and the
        /// days of the new tail; `nil` rebuilds every day.
        var days: Set<WalkedDayKey>?
    }

    /// One pass's input, gathered before the activity query.
    struct Plan {
        /// What the pass reads: `.rebuild` all history (a region rebuilds,
        /// or a late fix arrived), `.incremental` the unmatched tail and its
        /// look-back, `.backfill` every matched fix. Each region's own work
        /// is its `steps` entry.
        let kind: WalkedPassKind
        let context: ModelContext
        /// History order; for an incremental pass the context before the
        /// first new fix (#192 eng E3), its newest matched fix closing the
        /// first new leg.
        let snapshots: [WalkedPointSnapshot]
        /// The fixes this pass flips to matched: every unmatched fix it
        /// read, in any region or none, except those `withheld`.
        let unmatched: [WalkedPoint]
        /// The fixes this pass may save ride evidence on (#170): every fix it
        /// matches the leg into, never an incremental pass's predecessor.
        let evidenceRows: [WalkedPoint]
        /// Where the legs whose evidence is read start (#192): the first new
        /// fix of an incremental pass, 1 otherwise.
        var firstNewIndex = 1
        /// Each region's step, by region id. A region with none is not
        /// written by this pass.
        var steps: [Int: RegionStep] = [:]
        /// The first index of the new tail, the fixes after the newest
        /// matched one: where a hold-back may start (#251 eng A4). `nil` for
        /// a backfill, which flips nothing.
        var holdableFrom: Int?
        /// Legs end before this index; the fixes from it on are held back
        /// (A4), set by `apply` once the pass's ride evidence is known.
        var legEndLimit: Int?
        /// A pass over history read in pages (#251 PR B2): every plan of
        /// kind `.rebuild` that `plan(for:)` makes. Its `snapshots`,
        /// `unmatched` and `evidenceRows` are empty; `applyHistory` reads
        /// what it needs.
        var history: HistoryScope?
    }

    /// This store's next pass, alone (tests, and every single-region use).
    func plan(allowsBackfill: Bool = true) throws -> Plan? {
        try Self.plan(for: [self], allowsBackfill: allowsBackfill)
    }

    /// This store's pass, alone; see `apply(_:stores:...)`.
    @discardableResult
    func apply(
        _ plan: Plan,
        activity: VehicleActivity,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void = { _ in },
        shouldCommit: () -> Bool
    ) throws -> Bool {
        try Self.apply(plan, stores: [self], activity: activity, seam: seam, shouldCommit: shouldCommit)
    }

    /// The unmatched fixes a pass reads, sorted out.
    private struct NewFixes {
        /// The unmatched fixes in history order, without the withheld ones
        /// already behind the predecessor (an earlier pass routed around
        /// them; they are its look-back, not its new fixes).
        var ordered: [WalkedPointSnapshot]
        /// Of those, the ones sorting before the predecessor.
        var late: [WalkedPointSnapshot]
        /// The rows the pass flips: every unmatched one not withheld.
        var flipped: [WalkedPoint]
        var all: [WalkedPoint]
        var predecessor: WalkedPointSnapshot?
    }

    /// What the next pass over `stores` (one per region, one container)
    /// must do, or `nil` when every one is current. A region whose stamp
    /// differs from its file's (or that has none) rebuilds. A region whose
    /// day rows are behind `dayIndexVersion` backfills first, alone with any
    /// other such region, unless `allowsBackfill` is false (a backfill just
    /// failed, eng A6). An unmatched fix that sorts before the newest
    /// matched one (a late or deferred delivery) rebuilds the days it can
    /// change in the regions it can change (`daysChanged(byLate:)`, #251 PR
    /// B2). Those passes, and every rebuild, read history in pages
    /// (`historyPlan`, `applyHistory`). Everything else is incremental.
    ///
    /// `withheld` are the catalog's regions without a store this pass: a fix
    /// inside one of their bounds is read (it still breaks legs) but never
    /// flipped, so its region matches it once it is loaded.
    static func plan(
        for stores: [WalkedBlockStore],
        withheld: [Region] = [],
        allowsBackfill: Bool = true,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void = { _ in }
    ) throws -> Plan? {
        guard let first = stores.first else { return nil }
        for store in stores {
            try store.copyLegacyRowsIfNeeded()
        }
        let context = makeContext(first.container)
        // Before anything else is read (HistoryScope.unmatchedCount): what a history pass checks against.
        let span = try historySpan(in: context)
        let unmatched = try span.map { try unmatchedCount(through: $0.end, in: context) } ?? 0
        let states = try stateSteps(stores, in: context, allowsBackfill: allowsBackfill)
        if !states.backfills.isEmpty {
            return try first.backfillPlan(context, steps: states.backfills)
        }
        let predecessor = try newestMatched(in: context)
        let late = try lateFixes(behind: predecessor, withheld: withheld, in: context)
        try seam(.planning)
        if states.rebuilds.isEmpty, late.isEmpty {
            let new = try newFixes(first, predecessor: predecessor, withheld: withheld, in: context)
            guard !new.late.isEmpty else {
                return try incrementalPlan(new, stores: stores, in: context)
            }
            // A late fix saved since the count above makes this a history pass after all: plan it again from
            // the start, so its count holds the fix and the pass is not read and matched for nothing (QA round 4).
            return try plan(for: stores, withheld: withheld, allowsBackfill: allowsBackfill, seam: seam)
        }
        return try historyPlan(
            stores, rebuilding: states.rebuilds,
            scope: HistoryScope(
                predecessor: predecessor, withheld: withheld, late: late, span: span, unmatchedCount: unmatched
            ),
            in: context
        )
    }

    /// The incremental pass over `new`, the unmatched fixes after the
    /// predecessor, or `nil` when there are none.
    private static func incrementalPlan(
        _ new: NewFixes, stores: [WalkedBlockStore], in context: ModelContext
    ) throws -> Plan? {
        guard let first = stores.first, !new.flipped.isEmpty, let oldestNew = new.ordered.first else { return nil }
        do {
            let newIDs = Set(new.ordered.map(\.id))
            let lookBack = try new.predecessor.map {
                try first.lookBack(context, before: oldestNew, newest: $0, excluding: newIDs)
            } ?? []
            let firstNew = max(1, lookBack.count)
            let step = RegionStep(kind: .incremental, firstLegEnd: firstNew)
            return Plan(
                kind: .incremental,
                context: context,
                snapshots: lookBack + new.ordered,
                unmatched: new.flipped,
                evidenceRows: new.all,
                firstNewIndex: firstNew,
                steps: Dictionary(uniqueKeysWithValues: stores.map { ($0.region.id, step) }),
                holdableFrom: firstNew
            )
        }
    }

    /// The newest matched fix: an incremental pass's predecessor.
    private static func newestMatched(in context: ModelContext) throws -> WalkedPointSnapshot? {
        var lastMatched = FetchDescriptor<WalkedPoint>(
            predicate: #Predicate { $0.isMatched == true },
            sortBy: [SortDescriptor(\.recordedAt, order: .reverse), SortDescriptor(\.id, order: .reverse)]
        )
        lastMatched.fetchLimit = 1
        guard let time = try context.fetch(lastMatched).first?.recordedAt else { return nil }
        // Every matched fix of that timestamp, so ties settle by id as history order does.
        let group = try context.fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate {
            $0.isMatched == true && $0.recordedAt == time
        }))
        return ordered(group).last
    }

    /// The unmatched fixes sorting before `predecessor` (late or deferred
    /// deliveries), in history order, without those inside a `withheld`
    /// region's bounds (an earlier pass routed around them; they are
    /// history, not new). Read as values: there are few.
    private static func lateFixes(
        behind predecessor: WalkedPointSnapshot?,
        withheld: [Region],
        in context: ModelContext
    ) throws -> [WalkedPointSnapshot] {
        guard let predecessor else { return [] }
        let time = predecessor.recordedAt
        let rows = try context.fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate {
            $0.isMatched == false && $0.recordedAt <= time
        }))
        return ordered(rows).filter { fix in
            WalkedPointSnapshot.sortsBefore(fix, predecessor)
                && !withheld.contains { $0.bounds.contains(fix.coordinate) }
        }
    }

    /// Reads the unmatched fixes and sorts them out around `predecessor`.
    private static func newFixes(
        _ store: WalkedBlockStore,
        predecessor: WalkedPointSnapshot?,
        withheld: [Region],
        in context: ModelContext
    ) throws -> NewFixes {
        let unmatched = try store.fetchPaged(context, predicate: #Predicate { $0.isMatched == false })
        func isWithheld(_ coordinate: Coordinate) -> Bool {
            withheld.contains { $0.bounds.contains(coordinate) }
        }
        func isBehind(_ fix: WalkedPointSnapshot) -> Bool {
            predecessor.map { WalkedPointSnapshot.sortsBefore(fix, $0) } ?? false
        }
        let ordered = ordered(unmatched).filter { !(isWithheld($0.coordinate) && isBehind($0)) }
        return NewFixes(
            ordered: ordered,
            late: ordered.filter(isBehind),
            flipped: unmatched.filter { !isWithheld(Coordinate(latitude: $0.latitude, longitude: $0.longitude)) },
            all: unmatched,
            predecessor: predecessor
        )
    }

    /// The regions of `stores` whose stamp is not their file's (or that
    /// have no state), and the backfill steps of those whose day rows are
    /// behind, when `allowsBackfill`.
    private static func stateSteps(
        _ stores: [WalkedBlockStore],
        in context: ModelContext,
        allowsBackfill: Bool
    ) throws -> (rebuilds: Set<Int>, backfills: [Int: RegionStep]) {
        var rebuilds = Set<Int>()
        var backfills: [Int: RegionStep] = [:]
        for store in stores {
            guard let state = try store.fetchState(context), state.datasetStamp == store.savedStamp else {
                rebuilds.insert(store.region.id)
                continue
            }
            if allowsBackfill, state.dayIndexVersion != dayIndexVersion {
                backfills[store.region.id] = backfillStep(state)
            }
        }
        return (rebuilds, backfills)
    }

    /// Matches `plan` in each store that has a step, stages their masks, day
    /// rows and states, the flips and the ride evidence, then asks
    /// `shouldCommit` immediately before the one `save()`, so the check is as
    /// late as it can be. If the work is stale (Clear History), or anything
    /// throws, the staged changes are rolled back. Returns whether it saved.
    /// `seam` is for tests (`.beforeCheck`, `.beforeSave`, `.rebuildChunk`).
    /// Ride evidence is read once per fix for the whole pass, whatever the
    /// fix's region (#249).
    ///
    /// #251: the trailing fixes `holdBack` names form no leg, stay
    /// unmatched and get no evidence saved, so the next pass reads them
    /// again (A4). A rebuild with more rows than one chunk saves them first,
    /// in chunks (`writeChunkedRebuild`, A7); its state is written in the
    /// one last save with everything else.
    @discardableResult
    static func apply(
        _ plan: Plan,
        stores: [WalkedBlockStore],
        activity: VehicleActivity,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void = { _ in },
        shouldCommit: () -> Bool
    ) throws -> Bool {
        if plan.history != nil {
            return try applyHistory(plan, stores: stores, activity: activity, seam: seam, shouldCommit: shouldCommit)
        }
        // Only the predecessor and the new fixes of an incremental pass
        // (#192 eng E5).
        let evidence = BlockMatcher.evidence(plan.legSnapshots, activity: activity)
        var plan = plan
        plan.legEndLimit = holdBack(plan, stores: stores, activity: activity)
        let held = Set(plan.snapshots.dropFirst(plan.legEndLimit ?? plan.snapshots.count).map(\.id))
        let context = plan.context
        let matched = stores.compactMap { store -> (WalkedBlockStore, RegionStep, BlockMatcher.MatchResult)? in
            guard let step = plan.steps[store.region.id] else { return nil }
            return (store, step, store.match(step, of: plan, activity: activity))
        }
        var staged: [(WalkedBlockStore, Staged)] = []
        do {
            var chunked: [Int: ChunkedRebuild] = [:]
            for (store, step, result) in matched
            where step.kind == .rebuild && store.rowCount(result) > store.rebuildChunkSize {
                chunked[store.region.id] = try store.writeChunkedRebuild(
                    result, in: context, chunkSize: store.rebuildChunkSize, seam: seam
                )
            }
            for (store, step, result) in matched {
                staged.append((store, try store.stage(
                    step, result: result, of: plan, evidence: evidence, chunked: chunked[store.region.id]
                )))
            }
            for point in plan.unmatched where !held.contains(point.id) {
                point.isMatched = true
            }
            saveEvidence(evidence.filter { !held.contains($0.key) }, on: plan.evidenceRows)
            try seam(.beforeCheck)
            guard shouldCommit() else {
                context.rollback()
                return false
            }
            try seam(.beforeSave)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        for (store, step) in staged {
            store.didSave(step)
        }
        return true
    }
}
