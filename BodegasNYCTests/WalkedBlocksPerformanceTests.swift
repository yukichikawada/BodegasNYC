//
//  WalkedBlocksPerformanceTests.swift
//  BodegasNYCTests
//
//  The budgets of #108 spec Implementation 4 / AC10b, measured with
//  XCTMeasure (median of the default 10 iterations) on the real bundle:
//  StreetGrid load under 500 ms and 40 MB, a full rebuild of 100,000 fixes
//  under 3 s, an incremental pass of 10 fixes under 5 ms. The budgets are
//  Release numbers and are asserted in Release builds.
//
//  `scripts/run-tests.sh` builds Debug (-Onone), where the matcher runs about
//  40x slower (macOS harness, same sources: 100,000 fixes match in 0.13 s at
//  -O, 6.0 s at -Onone) and the 100,000-fix test alone takes over a minute,
//  past the script's 3-minute cap. So in Debug these tests skip unless
//  opted in (`TEST_RUNNER_BODEGAS_PERF_TESTS=1 TEST_TIMEOUT_SECONDS=900
//  scripts/run-tests.sh`), and then assert Debug ceilings (`debugCeiling`)
//  as a regression guard.
//
//  protects: the matcher and cache stay inside their budgets.
//  fails_when: a median exceeds its budget (Release) or its Debug ceiling
//  (opted-in Debug run); each test times itself on its own clock, so a
//  regression fails the run rather than only logging.
//  no_claim: device timings, or Release timings from a Debug run.
//

import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class WalkedBlocksPerformanceTests: XCTestCase {
    /// One seeded 100,000-fix Manhattan history, shared by the cache tests.
    private static var seeded: (container: ModelContainer, grid: StreetGrid, walk: [WalkedPointSnapshot])?

    private static func seededHistory() throws -> (container: ModelContainer, grid: StreetGrid, walk: [WalkedPointSnapshot]) {
        if let seeded { return seeded }
        let grid = try StreetGrid.load(.newYorkCity)
        let walk = manhattanWalk(fixes: 100_000, grid: grid)
        let container = try makeInMemoryModelContainer()
        try StreetFixtures.seed(walk, in: container.mainContext)
        seeded = (container, grid, walk)
        return (container, grid, walk)
    }

    /// Walks Manhattan block after block along each centerline, a fix every
    /// 10 m at 1.4 m/s, with a 25-minute gap between blocks, until `fixes`.
    static func manhattanWalk(fixes: Int, grid: StreetGrid) -> [WalkedPointSnapshot] {
        var walk: [WalkedPointSnapshot] = []
        walk.reserveCapacity(fixes)
        var time = StreetFixtures.baseDate
        var index = 0
        while walk.count < fixes {
            defer { index = (index + 1) % grid.segmentCount }
            guard grid.areaCode(for: index) == Area.manhattan.code else { continue }
            let line = grid.polyline(for: index)
            for (start, end) in zip(line, line.dropFirst()) {
                let meters = BlockMatcher.distance(start, end)
                let steps = max(1, Int((meters / 10).rounded(.up)))
                for step in 0 ..< steps where walk.count < fixes {
                    let fraction = Double(step) / Double(steps)
                    walk.append(WalkedPointSnapshot(
                        coordinate: Coordinate(
                            latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                            longitude: start.longitude + (end.longitude - start.longitude) * fraction
                        ),
                        recordedAt: time
                    ))
                    time.addTimeInterval(meters / Double(steps) / 1.4)
                }
            }
            time.addTimeInterval(25 * 60)
        }
        return walk
    }

    private static func median(_ values: [Duration]) -> Duration {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    /// Debug runs skip unless opted in (see the header).
    private func skipUnlessMeasurable() throws {
        #if DEBUG
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BODEGAS_PERF_TESTS"] == "1",
            "Debug build: set TEST_RUNNER_BODEGAS_PERF_TESTS=1 to measure"
        )
        #endif
    }

    /// The Release budget, or in Debug the budget times the measured -Onone
    /// slowdown with headroom.
    private static func ceiling(release: Duration, debug: Duration) -> Duration {
        #if DEBUG
        debug
        #else
        release
        #endif
    }

    private var manualOptions: XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        return options
    }

    func testStreetGridLoadBudget() throws {
        try skipUnlessMeasurable()
        var times: [Duration] = []
        let clock = ContinuousClock()
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            let start = clock.now
            let grid = try? StreetGrid.load(.newYorkCity)
            times.append(clock.now - start)
            XCTAssertNotNil(grid)
        }
        print("StreetGrid load median: \(Self.median(times))")
        XCTAssertLessThan(Self.median(times), Self.ceiling(release: .milliseconds(500), debug: .seconds(2)))
    }

    func testFullRebuildOfOneHundredThousandFixesBudget() throws {
        try skipUnlessMeasurable()
        let (container, grid, _) = try Self.seededHistory()
        let store = WalkedBlockStore(container: container, grid: grid, region: .newYorkCity)
        var times: [Duration] = []
        let clock = ContinuousClock()
        measure(metrics: [XCTClockMetric()], options: manualOptions) {
            // A new dataset stamp: drop the saved one so the next pass rebuilds.
            let context = ModelContext(container)
            for state in (try? context.fetch(FetchDescriptor<RegionMatchState>())) ?? [] {
                context.delete(state)
            }
            try? context.save()
            startMeasuring()
            let start = clock.now
            do {
                let plan = try XCTUnwrap(store.plan())
                XCTAssertEqual(plan.kind, .rebuild)
                XCTAssertTrue(try store.apply(plan, activity: .unavailable) { true })
            } catch {
                XCTFail("rebuild threw \(error)")
            }
            times.append(clock.now - start)
            stopMeasuring()
        }
        // The first iteration is the post-update backfill (every fix flips);
        // the rest are data-refresh rebuilds.
        print("Full rebuild of 100,000 fixes: first \(times[0]), median \(Self.median(times))")
        XCTAssertLessThan(Self.median(times), Self.ceiling(release: .seconds(3), debug: .seconds(20)))
        XCTAssertGreaterThan(try XCTUnwrap(store.summary()).walkedIDs.count, 5_000)
    }

    /// protects: #170 AC 8 and eng A11: Your Walks' first `history()` on the
    /// 100,000-fix seed (over 5,000 walked blocks; every day row read and
    /// built) stays under 500 ms, and a read after a pass that changed a day
    /// (built again from the rows held in memory, no fetch) under 150 ms.
    /// fails_when: a median passes 500 / 150 ms (Release) or 5 s / 1.5 s
    /// (opted-in Debug).
    /// no_claim: device timings; the sheet's own layout cost.
    func testHistoryLoadBudget() throws {
        try skipUnlessMeasurable()
        let (container, grid, _) = try Self.seededHistory()
        let warm = WalkedBlockStore(container: container, grid: grid, region: .newYorkCity)
        if let plan = try warm.plan() {
            try warm.apply(plan, activity: .unavailable) { true }
        }
        var firsts: [Duration] = []
        var laters: [Duration] = []
        var dayCount = 0
        let clock = ContinuousClock()
        measure(metrics: [XCTClockMetric()], options: manualOptions) {
            let store = WalkedBlockStore(container: container, grid: grid, region: .newYorkCity)
            startMeasuring()
            var start = clock.now
            let history = try? store.history(mode: .walking)
            firsts.append(clock.now - start)
            stopMeasuring()
            dayCount = history?.days.count ?? 0
            XCTAssertGreaterThan(history?.cumulative.last?.count ?? 0, 5_000)
            // A repeat walk on the last day: meters change, the cache drops.
            guard let last = history?.days.last?.day else { return XCTFail("no days") }
            store.didSave([.walking: .merged([last: BlockMatcher.DayDelta(masks: [:], meters: 10)])], estimatedThroughDay: nil)
            start = clock.now
            XCTAssertNotNil(try? store.history(mode: .walking))
            laters.append(clock.now - start)
        }
        let report = "history() first load median \(Self.median(firsts)), after a pass \(Self.median(laters)), \(dayCount) days"
        print(report)
        XCTContext.runActivity(named: report) { _ in }
        XCTAssertLessThan(Self.median(firsts), Self.ceiling(release: .milliseconds(500), debug: .seconds(5)))
        XCTAssertLessThan(Self.median(laters), Self.ceiling(release: .milliseconds(150), debug: .milliseconds(1_500)))
    }

    /// protects: an incremental pass of 10 fixes on a 100,000-fix history
    /// (over 5,000 saved masks) stays inside its budget on a warm store.
    /// fails_when: the median passes 5 ms (Release) or 30 ms (opted-in Debug).
    /// no_claim: the first pass after launch (the next test).
    func testIncrementalPassOfTenFixesBudget() throws {
        try skipUnlessMeasurable()
        let (times, plans) = try measureIncrementalPasses(freshStoreEachPass: false)
        let report = "Incremental pass of 10 fixes median: \(Self.median(times)) (plan \(Self.median(plans)))"
        print(report)
        XCTContext.runActivity(named: report) { _ in }
        XCTAssertLessThan(Self.median(times), Self.ceiling(release: .milliseconds(5), debug: .milliseconds(30)))
    }

    /// protects: the first incremental pass after launch (a new
    /// `WalkedBlockStore`, nothing cached) costs about what a warm one does:
    /// it reads only the masks of the blocks its fixes touch, not every
    /// saved mask (#113 item 4: 29 ms of a 36 ms device pass was loading all
    /// 5,006 masks).
    /// fails_when: the median passes 5 ms (Release) or 30 ms (opted-in Debug).
    /// no_claim: the summary that follows, which reads every mask once per
    /// launch because it counts all of them.
    func testFirstIncrementalPassAfterLaunchOfTenFixesBudget() throws {
        try skipUnlessMeasurable()
        let (times, plans) = try measureIncrementalPasses(freshStoreEachPass: true)
        let report = "First incremental pass after launch, 10 fixes median: \(Self.median(times)) (plan \(Self.median(plans)))"
        print(report)
        XCTContext.runActivity(named: report) { _ in }
        XCTAssertLessThan(Self.median(times), Self.ceiling(release: .milliseconds(5), debug: .milliseconds(30)))
    }

    /// protects: #220 eng D2: one Rewind day change (the card's text and the
    /// layer, base and new runs with the base's spatial index, from the
    /// day-ordered prefix) on a synthetic 365-day, 5,000-block history over
    /// the real bundle stays under 16 ms. The day measured is yesterday, so
    /// nearly every block is in the base.
    /// fails_when: the median passes 16 ms (Release) or 300 ms (opted-in
    /// Debug; measured 37 ms on the simulator in Debug, 2026-12-01).
    /// no_claim: device timings (the owner's drag check, D2); the map's
    /// redraw of the new runs; building the prefix, once per history version.
    func testRewindDayChangeBudget() throws {
        try skipUnlessMeasurable()
        let grid = try StreetGrid.load(.newYorkCity)
        let history = Self.rewindHistory(grid: grid, days: 365, blocks: 5_000)
        XCTAssertEqual(history.cumulative.last?.count, 5_000)
        let prefix = WalkRewindPrefix(history: history)
        let today = try XCTUnwrap(history.days.last?.day).advanced(by: 1, in: .newYork)
        let range = try XCTUnwrap(WalkRewind(history: history, today: today))
        let yesterday = today.advanced(by: -1, in: .newYork)
        var times: [Duration] = []
        var layer = WalkRewindLayer.empty(yesterday)
        let clock = ContinuousClock()
        measure(metrics: [XCTClockMetric()], options: manualOptions) {
            startMeasuring()
            let start = clock.now
            _ = range.card(for: yesterday, liveTotal: nil)
            layer = prefix.layer(through: yesterday, liveIDs: nil, grid: grid)
            times.append(clock.now - start)
            stopMeasuring()
        }
        let report = "Rewind day change median: \(Self.median(times)), \(layer.base.runs.count) base runs"
        print(report)
        XCTContext.runActivity(named: report) { _ in }
        XCTAssertFalse(layer.base.runs.isEmpty)
        XCTAssertFalse(layer.new.isEmpty)
        XCTAssertLessThan(Self.median(times), Self.ceiling(release: .milliseconds(16), debug: .milliseconds(300)))
    }

    /// `blocks` Manhattan blocks of the bundle, in file order, spread over
    /// `days` consecutive days ending 2026-11-29, each day also re-walking
    /// ten blocks first walked earlier.
    static func rewindHistory(grid: StreetGrid, days: Int, blocks: Int) -> WalkedHistory {
        var ids: [UInt32] = []
        var seen: Set<UInt32> = []
        for index in 0 ..< grid.segmentCount where ids.count < blocks && grid.areaCode(for: index) == Area.manhattan.code {
            let id = grid.physicalIDs[index]
            if seen.insert(id).inserted { ids.append(id) }
        }
        let first = WalkedDayKey(value: 20261129).advancedNumerically(by: -(days - 1))
        var masks: [WalkedDayKey: [UInt32: UInt16]] = [:]
        for offset in 0 ..< days {
            let day = first.advancedNumerically(by: offset)
            let range = ids.count * offset / days ..< ids.count * (offset + 1) / days
            var dayMasks: [UInt32: UInt16] = [:]
            for id in ids[range] { dayMasks[id] = 0x3FF }
            for repeatIndex in stride(from: 0, to: range.lowerBound, by: max(1, range.lowerBound / 10)).prefix(10) {
                dayMasks[ids[repeatIndex]] = 0x3FF
            }
            masks[day] = dayMasks
        }
        return WalkedHistory.build(dayMasks: masks, dayMeters: [:], grid: grid, estimatedThroughDay: nil, version: 1)
    }

    /// Times `plan()` + `apply()` of ten new fixes walking north from the end
    /// of the seeded history, once per measure iteration. Returns the whole
    /// pass and the plan alone.
    private func measureIncrementalPasses(freshStoreEachPass: Bool) throws -> (passes: [Duration], plans: [Duration]) {
        let (container, grid, _) = try Self.seededHistory()
        var store = WalkedBlockStore(container: container, grid: grid, region: .newYorkCity)
        if let plan = try store.plan() {
            try store.apply(plan, activity: .unavailable) { true }
        }
        XCTAssertGreaterThan(try store.summary().walkedIDs.count, 5_000)
        let newest = try XCTUnwrap(container.mainContext.fetch(Self.newestFix).first)
        var next = newest.recordedAt
        let anchor = Coordinate(latitude: newest.latitude, longitude: newest.longitude)
        var times: [Duration] = []
        var plans: [Duration] = []
        let clock = ContinuousClock()
        measure(metrics: [XCTClockMetric()], options: manualOptions) {
            // Ten new fixes walking north from the end of history.
            let fixes = (1 ... 10).map { step -> WalkedPointSnapshot in
                next.addTimeInterval(7)
                return WalkedPointSnapshot(
                    coordinate: Coordinate(latitude: anchor.latitude + Double(step) * 0.00009, longitude: anchor.longitude),
                    recordedAt: next
                )
            }
            try? StreetFixtures.seed(fixes, in: container.mainContext)
            if freshStoreEachPass { store = WalkedBlockStore(container: container, grid: grid, region: .newYorkCity) }
            startMeasuring()
            let start = clock.now
            do {
                let plan = try XCTUnwrap(store.plan())
                plans.append(clock.now - start)
                XCTAssertEqual(plan.kind, .incremental)
                XCTAssertEqual(plan.unmatched.count, 10)
                XCTAssertTrue(try store.apply(plan, activity: .unavailable) { true })
            } catch {
                XCTFail("incremental pass threw \(error)")
            }
            times.append(clock.now - start)
            stopMeasuring()
        }
        return (times, plans)
    }

    private static var newestFix: FetchDescriptor<WalkedPoint> {
        var descriptor = FetchDescriptor<WalkedPoint>(sortBy: [SortDescriptor(\.recordedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return descriptor
    }
}
