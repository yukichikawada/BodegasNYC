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
        // Region 2's area walks and drives (#251 PR B), so its saved stamp carries the matcher version (eng A6).
        expected.state?[0] = 3 | WalkedBlockStore.drivingMatcherVersion << 32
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
    /// unaffected") never blocks the screens' region: region 1 still counts its later walk, the failure is
    /// reported, and region 2's new fixes stay unmatched (a pass never flips a fix of a region it did not
    /// match); once the file loads, those fixes, now older than region 1's, rebuild region 2 alone and are
    /// credited; a file that holds another region's id counts as a failure, not a crash; fails_when=region 1
    /// reads unavailable, region 2's fixes are flipped and so lost for good, region 1 rebuilds, or a
    /// mismatched file stops the app; no_claim=the failure is injected by the loader closure, not a damaged
    /// bundle.
    @Test func aRegionWhoseFileFailsIsRebuiltOnceItLoads() async throws {
        let container = try makeInMemoryModelContainer()
        try Self.seedBothRegions(container)
        _ = await R.actor(container).catchUp()
        #expect(try R.rows(container, region: 2).walkedIDs == [20])
        let northWalk = F.walk(from: (0, 70), to: (100, 70), startTime: 2 * 86_400)
        try F.seed(northWalk, in: container.mainContext)
        try F.seed(F.walk(from: (0, 5), to: (100, 5), startTime: 3 * 86_400), in: container.mainContext)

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
        let unmatched = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate { !$0.isMatched }))
        #expect(Set(unmatched.map(\.id)) == Set(northWalk.map(\.id)))
        #expect(try R.rows(container, region: 1).days.count == 2)

        let mended = R.actor(container)
        _ = await mended.catchUp()
        #expect(await mended.rebuildCount(regionID: 2) == 1)
        #expect(await mended.rebuildCount(regionID: 1) == 0)
        let north = try R.rows(container, region: 2)
        #expect(north.walkedIDs == [20] && north.days.count == 2)
    }

    /// protects=finding 2 of QA (the invariant): fixes inside a region's bounds that are already matched
    /// while that region has no state (a build without the region matched them, or a downgrade and
    /// re-upgrade) are credited on the next launch, by its once-per-launch scan; fails_when=a remembered
    /// "checked, no fixes" mark or a missing scan hides them; no_claim=the made-up regions.
    @Test func fixesMatchedWithoutTheirRegionAreCreditedNextLaunch() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(F.walk(from: (0, 0), to: (100, 0)), in: container.mainContext)
        _ = await R.actor(container).catchUp()
        try F.seed(F.walk(from: (0, 80), to: (100, 80), startTime: 86_400), in: container.mainContext)
        let context = ModelContext(container)
        for point in try context.fetch(FetchDescriptor<WalkedPoint>()) { point.isMatched = true }
        try context.save()
        _ = await R.actor(container).catchUp()
        #expect(try R.rows(container, region: 2).walkedIDs == [20])
    }

    /// protects=finding 2 of QA (the race): a pass that does not match a region (`withheld`: its check ran
    /// before the fix arrived) leaves that region's new fixes unmatched while it flips the rest, so the next
    /// pass loads the region and credits them; fails_when=the pass flips a fix of a region it did not match
    /// (it would never be credited); no_claim=the race itself is staged by planning without the region.
    @Test func aPassNeverFlipsAFixOfARegionItDidNotMatch() async throws {
        let container = try makeInMemoryModelContainer()
        try Self.seedBothRegions(container)
        let south = WalkedBlockStore(container: container, grid: R.southGrid(), region: R.south)
        let plan = try #require(try WalkedBlockStore.plan(for: [south], withheld: [R.north]))
        #expect(try WalkedBlockStore.apply(plan, stores: [south], activity: .unavailable) { true })
        let points = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>())
        #expect(points.allSatisfy { $0.isMatched == !R.north.bounds.contains(Coordinate(latitude: $0.latitude, longitude: $0.longitude)) })
        #expect(try WalkedBlockStore.plan(for: [south], withheld: [R.north]) == nil, "nothing left to flip")
        _ = await R.actor(container).catchUp()
        #expect(try R.rows(container, region: 2).walkedIDs == [20])
        #expect(try R.rows(container, region: 1).walkedIDs == [10])
    }

    /// protects=finding 1 of QA: two late fixes in a row outside every region, between two of region 1's
    /// fixes, rebuild region 1, so the leg they split is no longer credited, as in one pass; fails_when=only
    /// each late fix's direct neighbours are read (neither has two in region 1). a2 comes 400 s after the
    /// late fixes, past the standing-still window, so only the run rule can catch it; no_claim=made-up
    /// regions.
    @Test func twoAdjacentLateFixesSplitALeg() async throws {
        let a1 = R.fix(40, 10, 0), o1 = R.fix(55, 45, 8), o2 = R.fix(65, 46, 16), a2 = R.fix(80, 10, 400)
        let reference = try makeInMemoryModelContainer()
        try F.seed([a1, o1, o2, a2], in: reference.mainContext)
        _ = await R.actor(reference).catchUp()
        let container = try makeInMemoryModelContainer()
        try F.seed([a1, a2], in: container.mainContext)
        let actor = R.actor(container)
        _ = await actor.catchUp()
        #expect(try R.rows(container, region: 1).blocks[10] != nil, "credited before the late fixes")
        try F.seed([o1, o2], in: container.mainContext)
        _ = await actor.catchUp()
        #expect(try R.rows(container, region: 1) == R.rows(reference, region: 1))
        #expect(try R.rows(container, region: 1).blocks.isEmpty)
    }

    /// protects=finding 3 of QA: a late fix in one region recorded within the 5-minute standing-still
    /// window before another region's fix rebuilds that region too, because that fix's look-back now reads
    /// it (#192), so blocks, day rows and metres equal one pass. The late fix splits no region 2 leg (the
    /// fix before it is region 1's), so only the standing-still rule can catch it: without it in the
    /// look-back, region 2's last fix reads as standing still and its 3 m leg adds nothing; fails_when=only
    /// the late fix's own region and the leg it splits are rebuilt; no_claim=fixes 75 m apart in two
    /// regions seconds apart are made up (QA's seed 36 found it in generated history).
    @Test func aLateFixInOneRegionChangesAnotherRegionsStandingStill() async throws {
        let north = [R.fix(50, 5, -1_000), R.fix(50, 80, 10), R.fix(52, 80, 250), R.fix(55, 80, 280)]
        let south = R.fix(50, 5, 5)
        let reference = try makeInMemoryModelContainer()
        try F.seed(north + [south], in: reference.mainContext)
        _ = await R.actor(reference).catchUp()
        #expect(try R.rows(reference, region: 2).days.values.reduce(0, +) > 0, "the last leg counts in one pass")
        let container = try makeInMemoryModelContainer()
        try F.seed(north, in: container.mainContext)
        let actor = R.actor(container)
        _ = await actor.catchUp()
        try F.seed([south], in: container.mainContext)
        _ = await actor.catchUp()
        for region in [1, 2] {
            #expect(try R.rows(container, region: region) == R.rows(reference, region: region), "region \(region)")
        }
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
