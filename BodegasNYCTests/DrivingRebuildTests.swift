//
//  DrivingRebuildTests.swift
//  BodegasNYCTests
//
//  How driving's passes save (#251 PR B, eng A4, A7): the incremental
//  hold-back of a drive's possible late start, a rebuild saved in chunks
//  and interrupted at every chunk, the 40,000-row save bar, and walks and
//  drives on both sides of the Lancaster city line through the shipped
//  catalog.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct DrivingRebuildTests {
    private typealias D = DrivingFixtures
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// Region 2: street 20 (x 0 to 100) and street 21 (x 100 to 280) along y = 80 (the region ends at x 300).
    private static func northGrid(stamp: UInt32 = 2) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: 2, segments: [
            F.segment(20, [(0, 80), (100, 80)], area: D.bothModes),
            F.segment(21, [(100, 80), (280, 80)], area: D.bothModes)
        ])
    }

    private static func actor(
        _ container: ModelContainer,
        northStamp: UInt32 = 2,
        chunk: Int = WalkedBlockStore.rebuildChunkSize,
        willCommit: @escaping @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { _ in }
    ) -> BlockMatchingActor {
        D.actor(
            container, south: R.southGrid(), north: northGrid(stamp: northStamp),
            rebuildChunkSize: chunk, willCommit: willCommit
        )
    }

    /// Three legs over street 20 at 15 m/s marked walking (CoreMotion late), then the drive marked
    /// automotive over street 21.
    private static let lateStartDrive: [WalkedPointSnapshot] =
        D.drive(y: 80, from: 0, to: 90, spacing: 30, speed: 15, startTime: 0, ride: .walking)
            + D.drive(y: 80, from: 120, to: 270, spacing: 30, speed: 15, startTime: 8)

    private static func matched(_ container: ModelContainer) throws -> [UUID: Bool] {
        Dictionary(uniqueKeysWithValues: try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>()).map { ($0.id, $0.isMatched) })
    }

    // MARK: Hold-back (A4)

    /// protects=eng A4: a pass that reads only the walking-marked fast start of a drive (the automotive fixes
    /// not yet recorded) credits nothing, leaves those fixes unmatched and saves no evidence on them; the next
    /// pass, with the automotive fixes, credits street 20 as driven, and the rows equal one pass over the whole
    /// drive; fails_when=the first pass flips the start and the next pass cannot recover it (street 20 lost),
    /// or a held fix is credited twice (metres doubled); no_claim=held fixes are released only by a later fix
    /// (the last walking-marked fast fixes before recording stops stay unmatched; they credit nothing either
    /// way), which the seeded batching test covers at every split.
    @Test func aDrivesLateStartIsHeldForTheNextPass() async throws {
        let start = Array(Self.lateStartDrive.prefix(4))
        let rest = Array(Self.lateStartDrive.dropFirst(4))
        let batched = try makeInMemoryModelContainer()
        try D.seed(D.marked(start, .unknown), in: batched.mainContext)
        let motion = FakeMotionProvider(activity: VehicleActivity(
            rides: [VehicleActivity.Ride(interval: DateInterval(start: F.baseDate.addingTimeInterval(6), duration: 60), kind: .automotive)],
            coverage: DateInterval(start: F.baseDate.addingTimeInterval(-60), duration: 3_600)
        ))
        let actor = D.actor(batched, south: R.southGrid(), north: Self.northGrid(), motion: motion)
        _ = await actor.catchUp()
        let held = try Self.matched(batched)
        #expect(start.dropFirst().allSatisfy { held[$0.id] == false }, "the fast walking-marked fixes are held")
        #expect(try ModelContext(batched).fetch(FetchDescriptor<WalkedPoint>()).allSatisfy { $0.ride == .unknown })
        #expect(try D.rows(batched, region: 2).blocks.isEmpty)

        try D.seed(D.marked(rest, .unknown), in: batched.mainContext)
        _ = await actor.catchUp()
        let rows = try D.rows(batched, region: 2)
        #expect(rows.walked(.driving) == [20, 21])

        let whole = try makeInMemoryModelContainer()
        try D.seed(D.marked(Self.lateStartDrive, .unknown), in: whole.mainContext)
        _ = await D.actor(whole, south: R.southGrid(), north: Self.northGrid(), motion: motion).catchUp()
        #expect(D.same(rows, try D.rows(whole, region: 2)))
        #expect(try Self.matched(batched) == Self.matched(whole))
    }

    // MARK: Chunked rebuild (A7)

    /// A history in region 2 with a walk and a drive on two days: rows of both modes.
    private static let history: [WalkedPointSnapshot] =
        D.drive(y: 80, from: 0, to: 100, spacing: 10, speed: 1.4, startTime: 0, ride: .walking)
            + D.drive(y: 80, from: 0, to: 270, spacing: 30, speed: 15, startTime: 2_000)
            + D.drive(y: 80, from: 270, to: 0, spacing: 30, speed: 15, startTime: 86_400)

    private struct Interrupted: Error {}

    /// Whether a seam threw, read after the pass.
    private final class Hit: @unchecked Sendable {
        private let lock = NSLock()
        private var marked = false
        func mark() { lock.withLock { marked = true } }
        var isMarked: Bool { lock.withLock { marked } }
    }

    /// protects=eng A7 (spec AC 14's second half): a rebuild saved in chunks (3 inserts each here, so this
    /// history's 11 rows take 4 chunk saves after the updates' save) and interrupted before any one of
    /// those saves (a first match, and a rebuild after a stamp change over the walk's saved rows, which stay
    /// in place while the drives' rows are inserted) leaves region 2 with no
    /// match state, a fresh store reads it as empty (no partial result is ever shown), and the next launch
    /// rebuilds it to exactly the rows of an uninterrupted pass; fails_when=a state exists with rows missing,
    /// a partial result is read as a summary, or the second run differs; no_claim=the interruption is a throw
    /// between saves, not a kill inside one.
    @Test func aRebuildInterruptedAtAnyChunkLeavesNoStateAndRebuildsTheSame() async throws {
        let expected = try makeInMemoryModelContainer()
        try D.seed(Self.history, in: expected.mainContext)
        _ = await Self.actor(expected, northStamp: 3, chunk: 3).catchUp()
        let rows = try D.rows(expected, region: 2)
        let rowCount = rows.blocks.count + rows.dayBlocks.count + rows.days.count
        #expect(rowCount == 11 && rows.walked(.driving) == [20, 21] && rows.walked(.walking) == [20])

        for overSavedRows in [false, true] {
            var chunk = 0
            while true {
                let container = try makeInMemoryModelContainer()
                if overSavedRows {
                    // The walk saved first, so the rebuild keeps its rows in place and inserts the drives'.
                    try D.seed(Array(Self.history.prefix(11)), in: container.mainContext)
                    _ = await Self.actor(container, chunk: 3).catchUp()
                    try D.seed(Array(Self.history.dropFirst(11)), in: container.mainContext)
                } else {
                    try D.seed(Self.history, in: container.mainContext)
                }
                let hit = Hit()
                let broken = Self.actor(container, northStamp: 3, chunk: 3) { [chunk] point in
                    if point == .rebuildChunk(chunk) {
                        hit.mark()
                        throw Interrupted()
                    }
                }
                let outcome = await broken.catchUp()
                guard hit.isMarked else { break }
                if case .failed = outcome {} else { Issue.record("chunk \(chunk): the pass did not fail") }
                #expect(try D.rows(container, region: 2).state == nil, "chunk \(chunk), over rows \(overSavedRows)")
                let fresh = try #require(R.summary(await Self.actor(container, northStamp: 3).summary(regionID: 2)))
                #expect(fresh.walkedIDs.isEmpty && fresh.drivenIDs.isEmpty, "chunk \(chunk): a partial result is shown")
                _ = await Self.actor(container, northStamp: 3, chunk: 3).catchUp()
                #expect(D.same(try D.rows(container, region: 2), rows), "chunk \(chunk), over rows \(overSavedRows)")
                chunk += 1
            }
            print("A7: interrupted at chunks 0 to \(chunk - 1), over saved rows \(overSavedRows)")
            #expect(chunk >= (overSavedRows ? 4 : 5))
        }
    }

    /// protects=spec AC 14's first half (eng A7): a chunked rebuild of 40,000 rows (both modes: 10,000 blocks,
    /// 29,900 day blocks, 100 days) into an on-disk store finishes its saves in under 15 s on the simulator,
    /// and a second rebuild to the same rows (all kept in place, nothing inserted) too; every row and the state
    /// are saved; fails_when=chunked saves cost the square of the rows again, or the state is missing;
    /// no_claim=device timings; made-up rows, matching not included (the saves alone are the bar).
    @Test func aFortyThousandRowRebuildSavesInUnderFifteenSeconds() throws {
        let directory = URL.temporaryDirectory.appending(path: "DrivingRebuild-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var elapsed: [Duration] = []
        do {
            let container = try ModelContainer(
                for: Schema(StreetsWalkedSchema.models),
                configurations: ModelConfiguration(url: directory.appending(path: "walks.store"))
            )
            let store = WalkedBlockStore(container: container, grid: Self.northGrid(), region: D.north)
            var result = BlockMatcher.MatchResult()
            for mode in TravelMode.allCases {
                var part = BlockMatcher.ModeResult()
                for index in 0 ..< 5_000 { part.masks[UInt32(1_000_000 + index)] = 0x3FF }
                for day in 0 ..< 50 {
                    var delta = BlockMatcher.DayDelta(meters: 1_000)
                    for index in 0 ..< 299 { delta.masks[UInt32(1_000_000 + day * 50 + index)] = 0x3FF }
                    part.days[WalkedDayKey(value: 20_260_101 + day)] = delta
                }
                if mode == .walking { result.walked = part } else { result.driven = part }
            }
            #expect(store.rowCount(result) == 40_000)
            let clock = ContinuousClock()
            for _ in 0 ..< 2 {
                let began = clock.now
                let context = WalkedBlockStore.makeContext(container)
                let step = WalkedBlockStore.RegionStep(kind: .rebuild)
                let plan = WalkedBlockStore.Plan(
                    kind: .rebuild, context: context, snapshots: [], unmatched: [], evidenceRows: [], steps: [2: step]
                )
                let chunked = try store.writeChunkedRebuild(result, in: context, chunkSize: 2_000) { _ in }
                _ = try store.stage(step, result: result, of: plan, evidence: [:], chunked: chunked)
                try context.save()
                elapsed.append(clock.now - began)
            }
            let rows = try D.rows(container, region: 2)
            #expect(rows.blocks.count + rows.dayBlocks.count + rows.days.count == 40_000)
            #expect(rows.state?[0] == 2 | WalkedBlockStore.drivingMatcherVersion << 32)
        }
        print("AC 14: 40,000-row chunked rebuild saves \(elapsed[0]) into an empty store, \(elapsed[1]) over the same rows")
        #expect(elapsed.allSatisfy { $0 < .seconds(15) })
    }

    // MARK: The Lancaster line (real streets)

    /// A Lancaster street block (136 m, area 1) and the county block continuing it straight past the city
    /// line (147 m, area 2), no other block within 40 m of their midpoints.
    private static let acrossTheLine: [UInt32] = [141_829_678, 141_829_679]

    /// protects=#251 AC 10 and eng E1 through the shipped catalog and store: a walk across the Lancaster city
    /// line credits walking on both sides, a drive across it credits driving on both sides, and each block
    /// reads as both in its own area's counts (Lancaster 1, county 1; walked, driven and either each 1); a
    /// walk along a frontage street 26 to 29 m from I-10 credits the street and never the freeway;
    /// fails_when=an area's mode is missing, a block is counted in the other area or twice, or walking
    /// credits a freeway; no_claim=centreline fixes; a drive in New York City is
    /// `DrivingStoreTests.aDriveInNewYorkCreditsNothingAndItsStampIsUnchanged`.
    @Test func walksAndDrivesCountOnBothSidesOfTheLancasterLine() async throws {
        let grid = try StreetGridLoader.shared.grid(for: Region.lancaster.id)
        #expect(Self.acrossTheLine.map { grid.areaCode(for: grid.index(ofPhysicalID: $0)!) } == [1, 2])
        let walk = D.marked(R.centrelineWalk(Self.acrossTheLine, grid: grid, start: F.baseDate), .walking)
        let drive = D.marked(R.centrelineWalk(
            Self.acrossTheLine, grid: grid, start: F.baseDate.addingTimeInterval(3_600), speed: 15, interval: 2
        ), .automotive)
        let frontage = D.marked(R.centrelineWalk(
            [D.frontageStreet], grid: grid, start: F.baseDate.addingTimeInterval(7_200)
        ), .walking)
        let container = try makeInMemoryModelContainer()
        try D.seed(walk + drive + frontage, in: container.mainContext)
        let actor = R.shippedActor(container, loader: StreetGridLoader { id in
            id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id)
        })
        _ = await actor.catchUp()
        let rows = try D.rows(container, region: 2)
        #expect(rows.walked(.walking).isSuperset(of: Self.acrossTheLine.map(Int.init) + [Int(D.frontageStreet)]))
        #expect(rows.blocks(.walking)[Int(D.frontageFreeway)] == nil)
        #expect(rows.walked(.driving) == Set(Self.acrossTheLine.map(Int.init)))
        let summary = try #require(R.summary(await actor.summary(regionID: 2)))
        let lancaster = try #require(summary.modeCounts.first { $0.area == .lancaster })
        let county = try #require(summary.modeCounts.first { $0.area == .losAngelesCounty })
        #expect(lancaster.walked == 1 && lancaster.driven == 1 && lancaster.either == 1)
        #expect(county.driven == 1 && county.either == county.walked && county.walked >= 2)
        #expect(try R.rows(container, region: 1).blocks.isEmpty)
    }
}
