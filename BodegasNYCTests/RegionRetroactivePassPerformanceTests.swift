//
//  RegionRetroactivePassPerformanceTests.swift
//  BodegasNYCTests
//
//  The retroactive pass (#249 PR 2 item 5, eng Performance): on the first
//  launch after the update, Lancaster has no match state, so one pass reads
//  every fix (100,000 in all, the import cap) and rebuilds Lancaster from
//  the ones in its bounds, in one save. Two Lancaster histories are timed:
//  every one of its street blocks walked once (8,484 until #251 PR A folded
//  short connectors, 8,112 since; the largest result Lancaster can have) and
//  its first 1,000. New York City's fixes are matched already and its state
//  is current, so it takes no step. The timings below are from the 8,484-
//  block Lancaster-only file; since #251 PR A the grid is the whole county's,
//  which this pass now also loads and plans with (not re-measured here).
//
//  Like `WalkedBlocksPerformanceTests`, Debug runs skip unless opted in
//  (`TEST_RUNNER_BODEGAS_PERF_TESTS=1`, or `TEST_RUNNER_BODEGAS_REGION_PERF_TESTS=1`
//  for these two alone); the times are printed with the
//  row counts, and the plan, match and save parts apart.
//
//  Measured 2026-12-04 (Debug, simulator, this Mac): 1,000 blocks 2.2 s in
//  all (plan 1.2 s, match 0.8 s, save 0.2 s; 2,135 rows inserted); all 8,484
//  blocks 17.9 s (plan 1.2 s, match 6.4 s, save 10.2 s; 21,963 rows). The
//  full-Lancaster save alone is over the 3 s rebuild ceiling: the one-save,
//  unique-key cost PR 1 measured (owner decision 2026-12-04), so that case
//  is guarded, not held to 3 s.
//
//  protects=the retroactive pass's cost is measured at a realistic and at
//  Lancaster's largest result and reported; region 1 is untouched and every
//  walked block is credited.
//  fails_when=a run credits under 99% of the walked blocks or touches region
//  1; the 1,000-block pass passes 3 s (Release) or 20 s (opted-in Debug);
//  the every-block pass passes 30 s (Release) or 60 s (Debug).
//  no_claim=device timings; a Debug run's match time (about 40x slower at
//  -Onone than Release; SwiftData's save is not compiled with the app).
//

import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class RegionRetroactivePassPerformanceTests: XCTestCase {
    private typealias F = StreetFixtures

    private func skipUnlessMeasurable() throws {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_PERF_TESTS"] == "1" || environment["BODEGAS_REGION_PERF_TESTS"] == "1",
            "Debug build: set TEST_RUNNER_BODEGAS_PERF_TESTS=1 (or _REGION_PERF_TESTS=1, these alone) to measure"
        )
        #endif
    }

    private static func ceiling(release: Duration, debug: Duration) -> Duration {
        #if DEBUG
        debug
        #else
        release
        #endif
    }

    /// Lancaster's street blocks (area 1, road class 0) in file order: the
    /// county file also holds the rest of the county and freeways since #251.
    private static func lancasterStreets(_ grid: StreetGrid) -> [Int] {
        (0 ..< grid.segmentCount).filter {
            grid.areaCode(for: $0) == Area.lancaster.code && grid.roadClass(for: $0) == StreetGrid.streetClass
        }
    }

    /// Lancaster's first `blocks` street blocks in file order, each walked end
    /// to end with a fix every 20 m at 1.4 m/s and 25 minutes between blocks.
    private static func lancasterWalk(blocks: Int, grid: StreetGrid, start: Date) -> [WalkedPointSnapshot] {
        var walk: [WalkedPointSnapshot] = []
        var time = start
        for index in lancasterStreets(grid).prefix(blocks) {
            let line = grid.polyline(for: index)
            for (from, to) in zip(line, line.dropFirst()) {
                let meters = BlockMatcher.distance(from, to)
                let steps = max(1, Int((meters / 20).rounded(.up)))
                for step in 0 ..< steps {
                    let fraction = Double(step) / Double(steps)
                    walk.append(WalkedPointSnapshot(
                        coordinate: Coordinate(
                            latitude: from.latitude + (to.latitude - from.latitude) * fraction,
                            longitude: from.longitude + (to.longitude - from.longitude) * fraction
                        ),
                        recordedAt: time
                    ))
                    time.addTimeInterval(meters / Double(steps) / 1.4)
                }
            }
            if let last = line.last { walk.append(WalkedPointSnapshot(coordinate: last, recordedAt: time)) }
            time.addTimeInterval(25 * 60)
        }
        return walk
    }

    /// Seeds `walk` as fixes a build without Lancaster already matched.
    private static func seedMatched(_ walk: [WalkedPointSnapshot], in context: ModelContext) throws {
        for snapshot in walk {
            let point = WalkedPoint(
                id: snapshot.id,
                latitude: snapshot.coordinate.latitude,
                longitude: snapshot.coordinate.longitude,
                recordedAt: snapshot.recordedAt
            )
            point.isMatched = true
            context.insert(point)
        }
        try context.save()
    }

    private func measureRetroactivePass(lancasterBlocks: Int, ceiling: Duration) throws {
        try skipUnlessMeasurable()
        let lancaster = try StreetGridLoader.bundled(2)
        let newYork = try StreetGrid.load(.newYorkCity)
        let lancasterWalk = Self.lancasterWalk(blocks: lancasterBlocks, grid: lancaster, start: F.baseDate)
        let newYorkWalk = WalkedBlocksPerformanceTests.manhattanWalk(fixes: 100_000 - lancasterWalk.count, grid: newYork)
            .map { WalkedPointSnapshot(coordinate: $0.coordinate, recordedAt: $0.recordedAt.addingTimeInterval(-400 * 86_400)) }
        let container = try makeInMemoryModelContainer()
        try Self.seedMatched(newYorkWalk + lancasterWalk, in: container.mainContext)
        // New York's cache is current (its rows are not what is timed).
        container.mainContext.insert(RegionMatchState(
            region: 1, datasetStamp: Int(F.cornerGrid().datasetStamp),
            dayIndexVersion: WalkedBlockStore.dayIndexVersion, estimatedThroughDay: nil
        ))
        try container.mainContext.save()

        let stores = [
            WalkedBlockStore(container: container, grid: F.cornerGrid(), region: .newYorkCity),
            WalkedBlockStore(container: container, grid: lancaster, region: .lancaster)
        ]
        let clock = ContinuousClock()
        let start = clock.now
        let plan = try XCTUnwrap(WalkedBlockStore.plan(for: stores))
        let planned = clock.now
        var saveStart = planned
        XCTAssertEqual(plan.steps, [2: WalkedBlockStore.RegionStep(kind: .rebuild)])
        XCTAssertTrue(try WalkedBlockStore.apply(
            plan, stores: stores, activity: .unavailable, seam: { if $0 == .beforeSave { saveStart = clock.now } }
        ) { true })
        let end = clock.now

        let context = ModelContext(container)
        let blocks = try context.fetchCount(FetchDescriptor<RegionBlock>(predicate: #Predicate { $0.region == 2 }))
        let dayBlocks = try context.fetchCount(FetchDescriptor<RegionDayBlock>(predicate: #Predicate { $0.region == 2 }))
        let days = try context.fetchCount(FetchDescriptor<RegionDay>(predicate: #Predicate { $0.region == 2 }))
        print("""
            Retroactive pass, \(lancasterBlocks) Lancaster blocks: \(end - start) in all \
            (plan \(planned - start), match and stage \(saveStart - planned), save \(end - saveStart)); \
            fixes \(newYorkWalk.count) New York + \(lancasterWalk.count) Lancaster; \
            rows inserted \(blocks) blocks, \(dayBlocks) day blocks, \(days) days
            """)
        // A block that ties another along its whole length (a shared-end-point pair) can lose every
        // tenth to the lower id, so not quite every walked block need count.
        let walked = try stores[1].summary().walkedIDs.count
        print("walked \(walked) of \(lancasterBlocks)")
        XCTAssertGreaterThan(Double(walked), 0.99 * Double(min(lancasterBlocks, Self.lancasterStreets(lancaster).count)))
        XCTAssertEqual(stores[0].rebuildCount, 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<RegionBlock>(predicate: #Predicate { $0.region == 1 })), 0)
        XCTAssertLessThan(end - start, ceiling)
    }

    /// protects=QA finding 2's decision: the once-per-launch scan "does any fix lie in Lancaster's bounds"
    /// (`WalkedBlockStore.hasWork(scanningHistory:)`) on a file-backed store of 100,000 New York fixes, none
    /// in Lancaster, timed on a freshly opened container (a launch) and again warm, against a 50 ms budget;
    /// fails_when=the scan takes over 50 ms (Release) or 200 ms (opted-in Debug); no_claim=device timings;
    /// SQLite runs the scan, so Debug and Release should be alike.
    func testBoundsScanOfAHundredThousandFixes() async throws {
        try skipUnlessMeasurable()
        let directory = URL.temporaryDirectory.appending(path: "BoundsScan-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "streets-walked.store")
        func open() throws -> ModelContainer {
            try ModelContainer(for: Schema(StreetsWalkedSchema.models), configurations: ModelConfiguration(url: url))
        }
        do {
            let walk = WalkedBlocksPerformanceTests.manhattanWalk(fixes: 100_000, grid: try StreetGrid.load(.newYorkCity))
            try Self.seedMatched(walk, in: ModelContext(try open()))
        }
        let clock = ContinuousClock()
        var times: [Duration] = []
        for _ in 0 ..< 5 {
            let container = try open()
            let start = clock.now
            let found = try WalkedBlockStore.hasWork(.lancaster, scanningHistory: true, in: container)
            times.append(clock.now - start)
            XCTAssertFalse(found)
            let warm = clock.now
            _ = try WalkedBlockStore.hasWork(.lancaster, scanningHistory: true, in: container)
            times.append(clock.now - warm)
        }
        print("Bounds scan of 100,000 fixes, cold then warm per launch: \(times)")
        XCTAssertLessThan(times.sorted()[times.count / 2], Self.ceiling(release: .milliseconds(50), debug: .milliseconds(200)))
    }

    func testRetroactivePassOfEveryLancasterBlock() throws {
        try measureRetroactivePass(lancasterBlocks: 8_112, ceiling: Self.ceiling(release: .seconds(30), debug: .seconds(60)))
    }

    func testRetroactivePassOfAThousandLancasterBlocks() throws {
        try measureRetroactivePass(lancasterBlocks: 1_000, ceiling: Self.ceiling(release: .seconds(3), debug: .seconds(20)))
    }
}
