//
//  RegionMatchingTests.swift
//  BodegasNYCTests
//
//  Matching per region (#249 PR 2) on two made-up regions 10 m apart
//  (`RegionFixtures`), so a leg can cross between them, or leave them, and
//  still be short and slow enough to count: legs formed in time order over
//  every fix and then routed (A2, AC 10), a rebuild of one region leaves the
//  other row for row (A11), ride evidence read once per pass, and Clear
//  History in both.
//

import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BodegasNYC

@MainActor
struct RegionMatchingTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// `A, outside, A` (A2): a1 and a2 are 40 m apart along block 10, 24 s apart; o, 12 s after a1, is in
    /// the gap between the regions, 36 m from each.
    private static let a1 = R.fix(40, 10, 0)
    private static let outside = R.fix(60, 45, 12)
    private static let a2 = R.fix(80, 10, 24)

    /// protects=A2 in one batch: a fix in no region between two of region 1's fixes breaks the leg between
    /// them, so nothing is credited and no metres are added; the same two fixes without it are credited
    /// (control); fails_when=the legs are formed per region after dropping the other fixes (a1 to a2 would be
    /// credited), or a leg with one end outside is credited because its samples reach a street;
    /// no_claim=bounds 10 m apart stand in for real neighbours (New York City and Lancaster are a continent
    /// apart, so no real leg can cross between them).
    @Test func aFixOutsideBetweenTwoFixesInARegionCreditsNothing() async throws {
        let control = try makeInMemoryModelContainer()
        try F.seed([Self.a1, Self.a2], in: control.mainContext)
        _ = await R.actor(control).catchUp()
        #expect(try R.rows(control, region: 1).blocks[10] != nil, "control: the leg alone is credited")
        #expect(try R.rows(control, region: 1).days.values.reduce(0, +) > 0)

        let container = try makeInMemoryModelContainer()
        try F.seed([Self.a1, Self.outside, Self.a2], in: container.mainContext)
        let actor = R.actor(container)
        #expect(R.summary(await actor.catchUp())?.walkedIDs == [])
        let south = try R.rows(container, region: 1)
        #expect(south.blocks.isEmpty && south.dayBlocks.isEmpty && south.days.values.allSatisfy { $0 == 0 })
        #expect(try R.rows(container, region: 2).blocks.isEmpty)
        let unmatched = try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>(predicate: #Predicate { !$0.isMatched }))
        #expect(unmatched == 0, "the fix in no region is routed and flipped too")
    }

    /// protects=A2 across a batch boundary: a1 and o are matched in one pass, a2 arrives later; the next
    /// pass's first leg starts at o (the newest fix in history, whatever its region), so it credits nothing,
    /// exactly as the one-batch history does; fails_when=the predecessor of a2 is the newest fix of its own
    /// region (a1), so a1 to a2 is credited across the boundary, or the pass rebuilds; no_claim=the made-up
    /// regions (see the one-batch test).
    @Test func aFixOutsideAtABatchBoundaryCreditsNothing() async throws {
        let container = try makeInMemoryModelContainer()
        let actor = R.actor(container)
        try F.seed([Self.a1, Self.outside], in: container.mainContext)
        _ = await actor.catchUp()
        try F.seed([Self.a2], in: container.mainContext)
        #expect(R.summary(await actor.catchUp())?.walkedIDs == [])
        let south = try R.rows(container, region: 1)
        #expect(south.blocks.isEmpty && south.days.values.allSatisfy { $0 == 0 })
        #expect(await actor.rebuildCount == 1, "one rebuild (the first pass on an empty cache), then incremental")
    }

    /// protects=AC 10: a leg from a fix in region 1 to one in region 2, 55 m in 15 s (short and slow enough
    /// to count), credits no block and adds no metres in either region, though its samples pass within 30 m of
    /// a street in each; fails_when=a cross-region leg is credited to the region of either fix; no_claim=the
    /// made-up regions stand in for New York City and Lancaster (`LancasterMatchingTests` checks the real
    /// pair, where the leg is too long to count anyway).
    @Test func aLegBetweenTwoRegionsCreditsNeither() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed([R.fix(50, 10, 0), R.fix(50, 65, 15)], in: container.mainContext)
        let actor = R.actor(container)
        _ = await actor.catchUp()
        for region in [1, 2] {
            let rows = try R.rows(container, region: region)
            #expect(rows.blocks.isEmpty && rows.dayBlocks.isEmpty, "region \(region)")
            #expect(rows.days.values.allSatisfy { $0 == 0 }, "region \(region)")
        }
        // Control: the same leg with both ends in region 2 is credited there.
        let control = try makeInMemoryModelContainer()
        try F.seed([R.fix(50, 55, 0), R.fix(50, 110, 15)], in: control.mainContext)
        _ = await R.actor(control).catchUp()
        #expect(try R.rows(control, region: 2).blocks[20] != nil)
    }

    /// Walks in both regions, a day apart: block 10 end to end in region 1, block 20 in region 2.
    private static func seedBothRegions(_ container: ModelContainer) throws {
        try F.seed(F.walk(from: (0, 0), to: (100, 0)), in: container.mainContext)
        try F.seed(F.walk(from: (0, 80), to: (100, 80), startTime: 86_400), in: container.mainContext)
    }

    /// protects=A11: a rebuild of one region (region 2's street file changed: a new stamp) deletes and
    /// rewrites only that region's rows, choosing its fixes by bounds though every fix is already matched, so
    /// region 2's rows come back equal; region 1's blocks, day rows, metres and state are row-for-row equal
    /// and region 1 does not rebuild; fails_when=a rebuild touches another region's rows, rebuilds every
    /// region, or selects its fixes by `isMatched` (region 2 would come back empty); no_claim=two one-block
    /// regions; the size of a real rebuild is `RegionRetroactivePassPerformanceTests`'s.
    @Test func aRebuildOfOneRegionLeavesTheOtherRowForRow() async throws {
        let container = try makeInMemoryModelContainer()
        try Self.seedBothRegions(container)
        let first = R.actor(container)
        _ = await first.catchUp()
        let south = try R.rows(container, region: 1)
        let north = try R.rows(container, region: 2)
        #expect(south.walkedIDs == [10] && north.walkedIDs == [20])
        #expect(north.days.count == 1 && south.days.count == 1)

        let refreshed = R.actor(container, northStamp: 3)
        _ = await refreshed.catchUp()
        #expect(await refreshed.rebuildCount(regionID: 2) == 1)
        #expect(await refreshed.rebuildCount(regionID: 1) == 0)
        #expect(try R.rows(container, region: 1) == south)
        var expected = north
        expected.state?[0] = 3
        #expect(try R.rows(container, region: 2) == expected)
        guard case .updated(let summary, _) = await refreshed.summary(regionID: 2) else {
            Issue.record("no summary for region 2")
            return
        }
        #expect(summary.walkedIDs == [20])
    }

    /// protects=point 5 of the brief (E2 per fix): one pass over both regions asks Motion & Fitness once,
    /// for the pass's whole span, and saves each leg's evidence on its end fix whatever its region, as one
    /// region's pass would; fails_when=each region's step queries CoreMotion again, or evidence is saved only
    /// on the fixes of one region; no_claim=a fake CoreMotion that reports walking throughout.
    @Test func ridesAreAskedOncePerPassForEveryRegion() async throws {
        let container = try makeInMemoryModelContainer()
        try Self.seedBothRegions(container)
        let coverage = DateInterval(start: F.baseDate.addingTimeInterval(-60), duration: 3 * 86_400)
        let motion = FakeMotionProvider(activity: VehicleActivity(rides: [], coverage: coverage))
        let actor = R.actor(container, motion: motion)
        _ = await actor.catchUp()
        #expect(motion.queries == 1)
        let points = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>(sortBy: [SortDescriptor(\.recordedAt)]))
        #expect(points.dropFirst().allSatisfy { $0.ride == .walking })
        #expect(points.first?.ride == .unknown, "the first fix ends no leg")
        #expect(try R.rows(container, region: 2).walkedIDs == [20])
    }

    /// protects=a region whose street file fails to load (eng failure modes: "region shows no blocks, NYC
    /// unaffected") never blocks the screens' region: region 1 still counts, the failure is reported, and
    /// the pass that flips region 2's new fixes without matching them deletes region 2's state in the same
    /// save, so once the file loads region 2 rebuilds from its bounds and credits them; a file that holds
    /// another region's id counts as a failure, not a crash; fails_when=region 1 reads unavailable, region
    /// 2's fixes are lost for good (state kept, fixes flipped), or a mismatched file stops the app;
    /// no_claim=the failure is injected by the loader closure, not a damaged bundle.
    @Test func aRegionWhoseFileFailsIsRebuiltOnceItLoads() async throws {
        let container = try makeInMemoryModelContainer()
        try Self.seedBothRegions(container)
        _ = await R.actor(container).catchUp()
        #expect(try R.rows(container, region: 2).walkedIDs == [20])
        try F.seed(F.walk(from: (0, 70), to: (100, 70), startTime: 2 * 86_400), in: container.mainContext)

        let failures = Mutex<[Error]>([])
        let broken = BlockMatchingActor(
            container: container,
            catalog: R.catalog,
            activityProvider: FakeMotionProvider(),
            // Region 2's loader hands back region 1's grid.
            loadGrid: { _ in R.southGrid() },
            onGridLoadFailure: { error in failures.withLock { $0.append(error) } }
        )
        #expect(R.summary(await broken.catchUp())?.walkedIDs == [10])
        #expect(failures.withLock { $0.map { $0 as? StreetGrid.LoadError } } == [.regionMismatch(1)])
        #expect(try R.rows(container, region: 2).state == nil)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>(predicate: #Predicate { !$0.isMatched })) == 0)

        let mended = R.actor(container)
        _ = await mended.catchUp()
        #expect(await mended.rebuildCount(regionID: 2) == 1)
        #expect(await mended.rebuildCount(regionID: 1) == 0)
        let north = try R.rows(container, region: 2)
        #expect(north.walkedIDs == [20] && north.days.count == 2)
    }

    /// protects=Clear History in every region: the cache clear empties both regions' rows and states on
    /// disk and both stores' summaries in memory; fails_when=only the screens' region forgets its blocks, so
    /// a later read of region 2 shows cleared history; no_claim=the view model's ordering of the clear.
    @Test func clearHistoryEmptiesEveryRegion() async throws {
        let container = try makeInMemoryModelContainer()
        try Self.seedBothRegions(container)
        let actor = R.actor(container)
        _ = await actor.catchUp()
        _ = await actor.summary(regionID: 2)
        let context = ModelContext(container)
        try context.delete(model: WalkedPoint.self)
        try context.save()
        actor.invalidate()
        _ = await actor.clearCache()
        for region in [1, 2] {
            #expect(try R.rows(container, region: region) == R.Rows(), "region \(region)")
        }
        guard case .updated(let summary, _) = await actor.summary(regionID: 2) else {
            Issue.record("no summary for region 2")
            return
        }
        #expect(summary.walkedIDs.isEmpty)
    }
}
