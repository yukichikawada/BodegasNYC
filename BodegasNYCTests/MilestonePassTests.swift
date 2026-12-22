//
//  MilestonePassTests.swift
//  BodegasNYCTests
//
//  Milestones found by real match passes over an in-memory store (#280 PR
//  1): old and new by date (owner D1), kept through rebuilds, and dated
//  earlier only (eng E4).
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestonePassTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures
    private typealias D = DrivingFixtures

    /// The corner grid under another stamp, its blocks 5 km away: a rebuild
    /// on it finds nothing walked.
    private static let movedGrid = StreetGrid(datasetStamp: 2, segments: [F.segment(100, [(5_000, 0), (5_100, 0)])])

    private func resave(_ container: ModelContainer, _ change: (ModelContext) throws -> Void) throws {
        let context = ModelContext(container)
        try change(context)
        try context.save()
    }

    // MARK: Old and new (D1)

    /// protects=D1 on a new install: Milestones first ran with nothing
    /// recorded, so the first walk's milestones are new (not seen, not
    /// celebrated, told to telemetry once each) and there is no reveal;
    /// fails_when=a region's first evaluation still counts as old, which
    /// would swallow a new user's first walk; no_claim=the card (PR 3).
    @Test func aNewInstallsFirstWalkIsNew() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(0))
        let actor = M.actor(container, bench.engine())
        _ = await actor.catchUp()
        #expect(try bench.saved().entries.isEmpty)

        bench.setNow(M.noon(3))
        try F.seed(M.walk100(3), in: container.mainContext)
        _ = await actor.catchUp()

        let record = try bench.saved()
        #expect(Set(record.entries.map(\.id)) == M.oneBlock)
        #expect(record.entries.allSatisfy { $0.day == M.key(3) && $0.isDayKnown && !$0.seen && !$0.celebrated })
        #expect(record.entries.allSatisfy { $0.recordedAt == M.noon(3) })
        #expect(record.reveal == .none)
        #expect(Set(bench.told) == M.oneBlock && bench.told.count == M.oneBlock.count)
    }

    /// protects=D1 on an update: walks from before the day Milestones first
    /// ran are old (seen, never celebrated, nothing to telemetry, one
    /// pending reveal), each with its real day, while a walk on that very
    /// day is new; fails_when=history sends events or celebrations, a day is
    /// the detection's, or the cutoff takes the first day itself;
    /// no_claim=the reveal card (PR 3).
    @Test func historyFromBeforeTheFirstRunIsOldAndTheFirstDayIsNew() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1) + M.walk300(5), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(5))
        _ = await M.actor(container, bench.engine()).catchUp()

        let entries = try bench.entries()
        for id in M.oneBlock {
            let entry = try #require(entries[id])
            #expect(entry.day == M.key(1) && entry.seen && entry.celebrated, "\(id)")
        }
        // The second block, on the first day: 40 percent of both.
        #expect(Set(entries.keys).subtracting(M.oneBlock) == ["coverage.1.all.25", "coverage.1.1.25"])
        #expect(entries["coverage.1.1.25"]?.day == M.key(5))
        #expect(entries["coverage.1.1.25"]?.seen == false && entries["coverage.1.1.25"]?.celebrated == false)
        #expect(Set(bench.told) == ["coverage.1.all.25", "coverage.1.1.25"])
        #expect(try bench.saved().reveal == .pending)
    }

    /// protects=D1 in a second region: with old history in one region, the
    /// first walk ever in another is new though it is that region's first
    /// evaluation, and history arriving there from before the first run is
    /// old without a second reveal; fails_when=the rule goes by region
    /// instead of by date, or the reveal comes back after it was shown;
    /// no_claim=the bundled regions.
    @Test func aFirstWalkInASecondRegionIsNew() async throws {
        let container = try makeInMemoryModelContainer()
        let context = container.mainContext
        let north = StreetGrid(datasetStamp: 2, regionID: 2, segments: [
            F.segment(20, [(0, 80), (100, 80)], area: .lancaster),
            F.segment(21, [(0, 160), (100, 160)], area: .lancaster),
            F.segment(22, [(0, 240), (100, 240)], area: .lancaster)
        ])
        let noon: (Int) -> TimeInterval = { M.noon($0).timeIntervalSince(F.baseDate) }
        try F.seed(F.walk(from: (0, 0), to: (100, 0), startTime: noon(1)), in: context)
        let bench = MilestoneBench(now: M.noon(5))
        let engine = bench.engine()
        let actor = BlockMatchingActor(
            container: container, catalog: RegionFixtures.catalog, activityProvider: FakeMotionProvider(),
            loadGrid: { $0.id == 1 ? RegionFixtures.southGrid() : north },
            onGridLoadFailure: { _ in }, milestones: engine
        )
        _ = await actor.catchUp()
        #expect(try bench.saved().entries.allSatisfy(\.seen))
        #expect(try bench.saved().evaluatedRegions == [1])
        #expect(try bench.saved().reveal == .pending)
        await engine.ledger.markRevealShown()

        bench.setNow(M.noon(8))
        try F.seed(F.walk(from: (0, 80), to: (50, 80), startTime: noon(8)), in: context)
        try F.seed(F.walk(from: (50, 80), to: (100, 80), startTime: noon(8) + 3_600), in: context)
        _ = await actor.catchUp()
        let new = try bench.saved().entries.filter { $0.id.contains(".2.") }
        #expect(new.map(\.id).contains("coverage.2.all.25"))
        #expect(new.allSatisfy { !$0.seen && $0.day == M.key(8) })
        #expect(Set(bench.told) == Set(new.map(\.id)))
        #expect(try bench.saved().evaluatedRegions == [1, 2])

        // Two walks from before the first run arrive late, on the other blocks: what they earned by
        // themselves is old, what they complete on day 8 is new, and the reveal stays shown.
        let told = bench.told
        try F.seed(F.walk(from: (0, 160), to: (100, 160), startTime: noon(2)), in: context)
        try F.seed(F.walk(from: (0, 240), to: (100, 240), startTime: noon(3)), in: context)
        _ = await actor.catchUp()
        let late = try #require(try bench.entries()["coverage.2.all.50"])
        #expect(late.seen && late.day == M.key(3))
        #expect(bench.told.dropFirst(told.count) == ["coverage.2.all.75", "coverage.2.all.100"])
        #expect(try bench.entries()["coverage.2.all.100"]?.day == M.key(8))
        #expect(try bench.saved().reveal == .shown)
    }

    /// protects=D1 and the no-day fallback (AC 3): saved blocks whose day
    /// rows are gone are dated the day they are detected and marked as such;
    /// they are old at the first evaluation of a region that had masks before
    /// the first run, and new at any later one; fails_when=an undated one is
    /// dropped, passes for a real date, or an updater's old blocks celebrate;
    /// no_claim=how a store gets such blocks.
    @Test func anUndatedMilestoneIsOldOnlyAtTheFirstEvaluation() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1), in: container.mainContext)
        _ = await M.actor(container, nil).catchUp()
        try resave(container) { try $0.delete(model: RegionDayBlock.self) }
        let bench = MilestoneBench(now: M.noon(5))
        _ = await M.actor(container, bench.engine()).catchUp()
        let old = try bench.entries()
        #expect(Set(old.keys) == M.oneBlock)
        #expect(old.values.allSatisfy { $0.day == M.key(5) && !$0.isDayKnown && $0.seen })
        #expect(bench.told.isEmpty)

        // A second block with no day row, at a later evaluation.
        try resave(container) { $0.insert(RegionBlock(region: 1, mode: .walking, physicalID: 300, mask: 0x3FF)) }
        bench.setNow(M.noon(6))
        _ = await M.actor(container, bench.engine()).catchUp()
        let later = try #require(try bench.entries()["coverage.1.1.25"])
        #expect(later.day == M.key(6) && !later.isDayKnown && !later.seen)
    }

    /// protects=`regionsWithMasks` sees rows of both modes and the legacy
    /// table, before the first pass moves them; fails_when=an updater from
    /// before regions reads as having nothing; no_claim=none.
    @Test func masksFromBeforeRegionsCount() throws {
        let container = try makeInMemoryModelContainer()
        #expect(try WalkedBlockStore.regionsWithMasks(in: container).isEmpty)
        try resave(container) {
            for id in UInt32(1) ... 3 { $0.insert(RegionBlock(region: 3, mode: .driving, physicalID: id, mask: 1)) }
            $0.insert(RegionBlock(region: 2, mode: .walking, physicalID: 1, mask: 1))
        }
        #expect(try WalkedBlockStore.regionsWithMasks(in: container) == [2, 3])
        try resave(container) { $0.insert(WalkedBlock(physicalID: 7, mask: 1)) }
        #expect(try WalkedBlockStore.regionsWithMasks(in: container) == [1, 2, 3])
    }

    // MARK: Kept (AC 4, 6, E4)

    /// protects=AC 4: a rebuild on new street data that finds nothing walked
    /// leaves every entry as it was; fails_when=a rebuild removes or redates
    /// a milestone; no_claim=the wording beside a dropped count (PR 2).
    @Test func aRebuildThatLosesTheBlocksKeepsTheMilestones() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(2))
        _ = await M.actor(container, bench.engine()).catchUp()
        let before = try bench.saved()
        #expect(before.entries.count == M.oneBlock.count)

        bench.setNow(M.noon(9))
        let rebuilt = M.actor(container, bench.engine(), grid: Self.movedGrid)
        _ = await rebuilt.catchUp()
        #expect(await rebuilt.rebuildCount == 1)
        #expect(await rebuilt.milestoneMeasures(regionID: 1)?.walkedBlocks == 0)
        #expect(try bench.saved() == before)
    }

    /// protects=AC 6 and E4: earlier fixes that arrive later, by an import
    /// (its deleted match state makes the next pass a rebuild) or as late
    /// fixes (a rebuild of some days), move the day earlier, keep the other
    /// flags, and tell nothing again; and a rebuild whose history no longer
    /// has the early day leaves the date; fails_when=the date stays, moves
    /// later, or an entry is lost or doubled; no_claim=the import's own file
    /// handling (`WalkHistoryImportTransferTests`).
    @Test(arguments: [true, false])
    func anEarlierDayMovesTheDateAndALaterOneNever(asImport: Bool) async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(5), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(5))
        let engine = bench.engine()
        let actor = M.actor(container, engine)
        _ = await actor.catchUp()
        await engine.ledger.markSeen(["coverage.1.1.10"])
        let told = bench.told

        let early = M.walk100(2)
        try F.seed(early, in: container.mainContext)
        if asImport { try resave(container) { try $0.delete(model: RegionMatchState.self) } }
        _ = await actor.catchUp()
        #expect(await actor.rebuildCount == 2)
        var entries = try bench.entries()
        #expect(Set(entries.keys) == M.oneBlock)
        #expect(entries.values.allSatisfy { $0.day == M.key(2) })
        #expect(entries.values.filter(\.seen).map(\.id) == ["coverage.1.1.10"])
        #expect(bench.told == told)

        let ids = Set(early.map(\.id))
        try resave(container) { context in
            for fix in try context.fetch(FetchDescriptor<WalkedPoint>()) where ids.contains(fix.id) {
                context.delete(fix)
            }
            try context.delete(model: RegionMatchState.self)
        }
        _ = await actor.catchUp()
        #expect(await actor.rebuildCount == 3)
        entries = try bench.entries()
        #expect(entries.count == M.oneBlock.count && entries.values.allSatisfy { $0.day == M.key(2) })
    }

    /// protects=street miles follow every pass of one process: a second walk
    /// on the same block, which moves no block count, adds its metres, and a
    /// late walk on a day already counted, whose rebuild of that day replaces
    /// its metres, adds only its own; fails_when=the metres held in memory
    /// are not kept with `didSave` (they stay at the first read), or a
    /// rebuilt day is added to what it had; no_claim=the metres themselves
    /// (#192).
    @Test func milesFollowThePassesOfOneProcess() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        _ = await M.actor(container, nil).catchUp()
        // A new process: the first match, a rebuild, would hold the day rows themselves.
        let actor = M.actor(container, MilestoneBench(now: M.noon(1)).engine())
        func check(_ laps: Double) async throws {
            let saved = try RegionFixtures.rows(container, region: 1).days.mapValues { Int(($0 * 1_000).rounded()) }
            let held = await actor.milestoneMeasures(regionID: 1)?.walkedMillimeters
            #expect(held == saved.values.reduce(0, +))
            #expect(abs(Double(held ?? 0) / 1_000 - laps * 100) < 5, "\(held ?? 0)")
        }
        _ = await actor.catchUp()
        try await check(1)
        try F.seed(M.walk100(4), in: container.mainContext)
        _ = await actor.catchUp()
        try await check(2)
        let earlier = M.noon(2).timeIntervalSince(F.baseDate) - 7_200
        try F.seed(F.walk(from: (0, 0), to: (100, 0), startTime: earlier), in: container.mainContext)
        _ = await actor.catchUp()
        #expect(await actor.scopedRebuilds(regionID: 1).contains([M.key(2)]))
        try await check(3)
    }

    // MARK: Driving, directions and next up

    /// protects=the whole path in a driving region: a freeway driven one way
    /// on day 1 and the other on day 3 is earned on day 3, its side roadway
    /// undriven, from the rows a pass wrote; v1 lists no direction (#280 D5)
    /// and turning them on adds one each and moves nothing; "next up" follows
    /// without another fetch; fails_when=driven rows, the route table or the
    /// direction data are not read, direction data alone lists directions, or
    /// the side roadway is asked for; no_claim=the shipped sidecars
    /// (`MilestoneFreewayTests`); matching itself.
    @Test(arguments: [false, true])
    func freewaysAreEarnedFromAPassInADrivingRegion(listsDirections: Bool) async throws {
        func freeway(_ id: UInt32, _ y: Double) -> StreetGrid.Segment {
            var segment = F.segment(id, [(-150, y), (200, y)], area: D.bothModes)
            segment.roadClass = StreetGrid.freewayClass
            return segment
        }
        let north = StreetGrid(
            datasetStamp: 2, regionID: 2,
            segments: [
                F.segment(20, [(0, 80), (100, 80)], area: D.bothModes),
                freeway(30, 160), freeway(31, 240), freeway(32, 290)
            ],
            routes: [StreetGrid.Route(id: 14, name: "SR-14", physicalIDs: [30, 31, 32])]
        )
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(0))
        let ledger = bench.ledger()
        let engine = MilestoneEngine(
            ledger: ledger,
            directions: { region, grid in
                region.id == 2 ? M.directions(of: grid, [(.north, [30]), (.south, [31, 32])], auxiliary: [32]) : nil
            },
            hasDirectionMilestones: listsDirections
        )
        let actor = BlockMatchingActor(
            container: container, catalog: D.catalog, activityProvider: FakeMotionProvider(),
            loadGrid: { $0.id == 1 ? RegionFixtures.southGrid() : north }, onGridLoadFailure: { _ in },
            milestones: engine
        )
        _ = await actor.catchUp()
        func drive(_ y: Double, day: Int) throws {
            let start = M.noon(day).timeIntervalSince(F.baseDate)
            let fixes = D.drive(y: y, from: -280, to: 290, spacing: 25, speed: 25, startTime: start)
            try D.seed(fixes, in: container.mainContext)
        }
        bench.setNow(M.noon(3))
        try drive(160, day: 1)
        try drive(240, day: 3)
        // Fixes after it, so the drive's end is not held back.
        let later = M.noon(3).timeIntervalSince(F.baseDate) + 7_200
        try F.seed(F.walk(from: (0, 200), to: (5, 200), startTime: later), in: container.mainContext)
        _ = await actor.catchUp()
        let days = try bench.entries().mapValues(\.day)
        var expected = ["first.driven": M.key(1), "first.freeway": M.key(1), "freeway.2.14": M.key(3)]
        if listsDirections {
            expected["freeway.2.14.north"] = M.key(1)
            expected["freeway.2.14.south"] = M.key(3)
        }
        #expect(days == expected)
        let next = await actor.nextMilestones(regionID: 2)
        #expect(next.map(\.id) == ["coverage.2.all.1", "miles.2.10"])
        #expect(await actor.nextMilestones(regionID: 9).isEmpty)
    }
}
