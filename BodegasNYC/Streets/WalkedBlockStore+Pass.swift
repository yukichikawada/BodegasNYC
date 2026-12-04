import Foundation
import SwiftData

// One match pass over every region's store (#249 PR 2, eng A2, A11): the
// fixes are read once, in history order, and every region takes the legs
// whose two fixes are both in its bounds, in the pass's one `save()`.
//
// `isMatched` means a pass has routed the fix: every region whose bounds
// hold it has matched the legs ending at it, or no region's do. A pass flips
// every unmatched fix it read, wherever it lies, so the newest matched fix
// (the next pass's predecessor) is the newest fix in history whatever its
// region, and a leg across a batch boundary is routed by both its fixes as
// it would be in one pass.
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
    }

    /// One pass's input, gathered before the activity query.
    struct Plan {
        /// What the pass reads: `.rebuild` all history (a region rebuilds,
        /// or a late fix arrived), `.incremental` the unmatched tail and its
        /// look-back, `.backfill` every matched fix. Each region's own work
        /// is its `steps` entry.
        let kind: WalkedPassKind
        let context: ModelContext
        /// History order; for an incremental pass the matched context
        /// (#192 eng E3) first, its newest fix closing the first new leg.
        let snapshots: [WalkedPointSnapshot]
        /// The fixes this pass flips to matched: every unmatched fix it
        /// read, in any region or none.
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

    /// What the next pass over `stores` (one per region, one container)
    /// must do, or `nil` when every one is current. A region whose stamp
    /// differs from its file's (or that has none) rebuilds. A region whose
    /// day rows are behind `dayIndexVersion` backfills first, alone with any
    /// other such region, unless `allowsBackfill` is false (a backfill just
    /// failed, eng A6). An unmatched fix that sorts before the newest
    /// matched one (a late or deferred delivery) rebuilds the regions it can
    /// change (`regionsChanged(byLate:)`). Everything else is incremental.
    static func plan(for stores: [WalkedBlockStore], allowsBackfill: Bool = true) throws -> Plan? {
        guard let first = stores.first else { return nil }
        for store in stores {
            try store.copyLegacyRowsIfNeeded()
        }
        let context = makeContext(first.container)
        let states = try stateSteps(stores, in: context, allowsBackfill: allowsBackfill)
        if !states.backfills.isEmpty {
            return try first.backfillPlan(context, steps: states.backfills)
        }
        let unmatched = try first.fetchPaged(context, predicate: #Predicate { $0.isMatched == false })
        let new = ordered(unmatched)
        var lastMatched = FetchDescriptor<WalkedPoint>(
            predicate: #Predicate { $0.isMatched == true },
            sortBy: [SortDescriptor(\.recordedAt, order: .reverse), SortDescriptor(\.id, order: .reverse)]
        )
        lastMatched.fetchLimit = 1
        let predecessor = try context.fetch(lastMatched).first.map(snapshot)
        let late = predecessor.map { newest in new.filter { WalkedPointSnapshot.sortsBefore($0, newest) } } ?? []
        if states.rebuilds.isEmpty, late.isEmpty {
            guard let oldestNew = new.first else { return nil }
            let lookBack = try predecessor.map {
                try first.matchedContext(context, before: oldestNew, newest: $0)
            } ?? []
            let firstNew = max(1, lookBack.count)
            let step = RegionStep(kind: .incremental, firstLegEnd: firstNew)
            return Plan(
                kind: .incremental,
                context: context,
                snapshots: lookBack + new,
                unmatched: unmatched,
                evidenceRows: unmatched,
                firstNewIndex: firstNew,
                steps: Dictionary(uniqueKeysWithValues: stores.map { ($0.region.id, step) })
            )
        }
        return try historyPlan(
            stores, rebuilding: states.rebuilds, late: late, predecessor: predecessor, in: context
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
            guard let state = try store.fetchState(context), state.datasetStamp == Int(store.grid.datasetStamp) else {
                rebuilds.insert(store.region.id)
                continue
            }
            if allowsBackfill, state.dayIndexVersion != dayIndexVersion {
                backfills[store.region.id] = backfillStep(state)
            }
        }
        return (rebuilds, backfills)
    }

    /// A pass that reads all history: `rebuilding` regions (and those a
    /// `late` fix changes) rebuild from every fix in their bounds; the rest
    /// match only the fixes after `predecessor`, the new tail.
    private static func historyPlan(
        _ stores: [WalkedBlockStore],
        rebuilding: Set<Int>,
        late: [WalkedPointSnapshot],
        predecessor: WalkedPointSnapshot?,
        in context: ModelContext
    ) throws -> Plan {
        let all = try stores[0].fetchPaged(context, predicate: nil)
        let snapshots = ordered(all)
        let rebuilds = rebuilding.union(regionsChanged(byLate: late, in: snapshots, regions: stores.map(\.region)))
        let tailStart = predecessor.map { newest in
            snapshots.firstIndex { WalkedPointSnapshot.sortsBefore(newest, $0) } ?? snapshots.count
        } ?? 0
        var steps: [Int: RegionStep] = [:]
        for store in stores {
            if rebuilds.contains(store.region.id) {
                steps[store.region.id] = RegionStep(kind: .rebuild)
            } else if tailStart < snapshots.count {
                steps[store.region.id] = RegionStep(kind: .incremental, firstLegEnd: max(1, tailStart))
            }
        }
        return Plan(
            kind: .rebuild,
            context: context,
            snapshots: snapshots,
            unmatched: all.filter { !$0.isMatched },
            evidenceRows: all,
            steps: steps
        )
    }

    /// The regions a late fix can change (eng A2): the one whose bounds hold
    /// it, and the one whose bounds hold both of its neighbours in history
    /// (it splits the leg between them, which no region may credit now).
    /// For a history all in one region this is the rule before regions: any
    /// late fix rebuilds it. Not covered: a late fix in no region recorded
    /// within 5 minutes before one of a region's fixes, which can change
    /// that fix's standing-still test (#192); bounds reach 0.01 degrees past
    /// every street, so it takes a walk across a bounds edge.
    static func regionsChanged(
        byLate late: [WalkedPointSnapshot],
        in snapshots: [WalkedPointSnapshot],
        regions: [Region]
    ) -> Set<Int> {
        guard !late.isEmpty else { return [] }
        let lateIDs = Set(late.map(\.id))
        var changed = Set<Int>()
        func region(_ index: Int) -> Int? {
            guard snapshots.indices.contains(index) else { return nil }
            return regions.first { $0.bounds.contains(snapshots[index].coordinate) }?.id
        }
        for index in snapshots.indices where lateIDs.contains(snapshots[index].id) {
            if let own = region(index) { changed.insert(own) }
            if let before = region(index - 1), before == region(index + 1) { changed.insert(before) }
        }
        return changed
    }

    /// Matches `plan` in each store that has a step, stages their masks, day
    /// rows and states, the flips and the ride evidence, then asks
    /// `shouldCommit` immediately before the one `save()`, so the check is as
    /// late as it can be. If the work is stale (Clear History), or anything
    /// throws, the staged changes are rolled back. Returns whether it saved.
    /// `seam` is for tests (`.beforeCheck`, `.beforeSave`).
    ///
    /// Ride evidence is read once per fix for the whole pass, whatever the
    /// fix's region (#249). The regions without a store this pass are in the
    /// same save (`stageOtherRegions`): `noFixes` gain their checked state,
    /// and a region of `elsewhere` (its street file did not load) whose
    /// bounds hold a fix this pass flips loses its state.
    @discardableResult
    static func apply(
        _ plan: Plan,
        stores: [WalkedBlockStore],
        noFixes: [Int] = [],
        elsewhere: [Region] = [],
        activity: VehicleActivity,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void = { _ in },
        shouldCommit: () -> Bool
    ) throws -> Bool {
        // Only the predecessor and the new fixes of an incremental pass
        // (#192 eng E5).
        let evidence = BlockMatcher.evidence(plan.legSnapshots, activity: activity)
        let context = plan.context
        var staged: [(WalkedBlockStore, Staged)] = []
        do {
            for store in stores {
                guard let step = plan.steps[store.region.id] else { continue }
                staged.append((store, try store.stage(step, of: plan, activity: activity, evidence: evidence)))
            }
            try stageOtherRegions(noFixes: noFixes, elsewhere: elsewhere, flipped: plan.unmatched, in: context)
            for point in plan.unmatched {
                point.isMatched = true
            }
            saveEvidence(evidence, on: plan.evidenceRows)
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
