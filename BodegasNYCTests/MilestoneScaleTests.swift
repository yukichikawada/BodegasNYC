//
//  MilestoneScaleTests.swift
//  BodegasNYCTests
//
//  What Milestones cost a pass (#280 eng O3, O4, E13), and what a real
//  history would have earned (the spec's calibration). Both opt-in.
//
//  `testCostOfFindingMilestones` (`TEST_RUNNER_BODEGAS_SCALE_TESTS=1`, or
//  `_PERF_TESTS=1`): the made-up driving history of
//  `DrivingScalePerformanceTests` (1,000,000 fixes, or
//  `TEST_RUNNER_BODEGAS_SCALE_FIXES`) in Los Angeles County, a tenth of that
//  walked in Manhattan and a short walk in San Francisco, in one store on
//  disk with all three regions loaded.
//
//  `testMilestonesOfACopiedStore` (`TEST_RUNNER_BODEGAS_REAL_STORE`, a folder
//  holding a store copy's `default.store`, and
//  `TEST_RUNNER_BODEGAS_REAL_STORE_OUT`, an empty folder): the source is only
//  copied. Prints counts and gaps in days, never a place, a date or an id.
//

import Foundation
import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class MilestoneScaleTests: XCTestCase {
    private typealias F = StreetFixtures

    private static func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: Schema(StreetsWalkedSchema.models), configurations: ModelConfiguration(url: url))
    }

    private static func actor(_ container: ModelContainer, _ engine: MilestoneEngine?) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container, activityProvider: FakeMotionProvider(),
            loadGrid: { try StreetGridLoader.shared.grid(for: $0.id) }, onGridLoadFailure: { _ in },
            milestones: engine
        )
    }

    private static func seed(_ fixes: [WalkedPointSnapshot], in container: ModelContainer) throws {
        for start in stride(from: 0, to: fixes.count, by: 50_000) {
            let context = WalkedBlockStore.makeContext(container)
            for fix in fixes[start ..< min(start + 50_000, fixes.count)] {
                let point = WalkedPoint(
                    id: fix.id, latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude,
                    recordedAt: fix.recordedAt
                )
                point.ride = fix.ride
                context.insert(point)
            }
            try context.save()
        }
    }

    /// One pass: its time, milestones' part of it, and their peak footprint.
    private struct Cost {
        var pass: Duration
        var milestones: Double
        var peak: Int
        var table: String
    }

    private func measure(_ actor: BlockMatchingActor, showing region: Int = 1) async -> Cost {
        let meter = ScaleStageMeter()
        let clock = ContinuousClock()
        let began = clock.now
        let outcomes = await actor.catchUp(showing: region)
        let pass = clock.now - began
        let (stages, _) = meter.stop()
        for case .failed(let message) in outcomes.values { XCTFail("the pass failed: \(message)") }
        let own = stages.filter { $0.name.hasPrefix("milestones") }
        return Cost(
            pass: pass, milestones: own.reduce(0) { $0 + $1.seconds }, peak: own.map(\.peakBytes).max() ?? 0,
            table: own.map { stage in
                let time = String(format: "%.1f", stage.seconds * 1_000)
                return "  \(stage.name): \(time) ms, peak +\(stage.peakBytes / 1_000_000) MB"
            }.joined(separator: "\n")
        )
    }

    /// protects=O3's bound: with three regions loaded, finding milestones
    /// adds at most 10 ms to an incremental pass that crosses nothing; and it
    /// reports the first evaluation, a crossing's cold day-row load and the
    /// memory of both; fails_when=the median of ten such passes is above 10
    /// ms, or a crossing does not write its milestone again; no_claim=device
    /// or Release timings; a random drive is not a person's.
    func testCostOfFindingMilestones() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_PERF_TESTS"] == "1" || environment["BODEGAS_SCALE_TESTS"] == "1",
            "set TEST_RUNNER_BODEGAS_SCALE_TESTS=1 to measure"
        )
        let folder = URL.temporaryDirectory.appending(path: "MilestoneScale-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try Self.open(folder.appending(path: "walks.store"))

        let count = DrivingScalePerformanceTests.fixCount
        let drives = DrivingScalePerformanceTests.drives(
            count: count, grid: try StreetGridLoader.shared.grid(for: 2), start: F.baseDate
        ).fixes
        let city = try StreetGridLoader.shared.grid(for: 1)
        // After the drives: nobody is in two places at once.
        func shifted(_ fixes: [WalkedPointSnapshot], after date: Date) -> [WalkedPointSnapshot] {
            let offset = date.timeIntervalSince(F.baseDate) + 86_400
            return fixes.map {
                WalkedPointSnapshot(coordinate: $0.coordinate, recordedAt: $0.recordedAt.addingTimeInterval(offset))
            }
        }
        let walks = shifted(
            WalkedBlocksPerformanceTests.manhattanWalk(fixes: count / 10, grid: city),
            after: try XCTUnwrap(drives.last).recordedAt
        )
        let bay = (0 ..< 30).map { step in
            WalkedPointSnapshot(
                coordinate: Coordinate(latitude: 37.7599 + Double(step) * 1e-4, longitude: -122.4148),
                recordedAt: walks[walks.count - 1].recordedAt.addingTimeInterval(86_400 + Double(step) * 8)
            )
        }
        try Self.seed(drives + walks + bay, in: container)
        _ = await Self.actor(container, nil).catchUp(showing: 1)

        // An update: masks and day rows are there, the ledger is not.
        let end = try XCTUnwrap(bay.last).recordedAt
        let bench = MilestoneBench(now: end.addingTimeInterval(86_400))
        let first = Self.actor(container, bench.engine())
        _ = await PeakFootprint.settle()
        let backfill = await measure(first)
        var loaded = 0
        for region in RegionCatalog.shipped.regions where await first.milestoneMeasures(regionID: region.id) != nil {
            loaded += 1
        }
        XCTAssertEqual(loaded, 3)
        let earned = try bench.saved().entries.count

        // Ten passes over blocks already walked.
        var quiet: [Cost] = []
        for pass in 1 ... 10 {
            let shift = end.timeIntervalSince(walks[0].recordedAt) + Double(pass) * 3_600
            let again = walks.prefix(10).map { fix in
                WalkedPointSnapshot(coordinate: fix.coordinate, recordedAt: fix.recordedAt.addingTimeInterval(shift))
            }
            try Self.seed(again, in: container)
            quiet.append(await measure(first))
        }
        XCTAssertEqual(try bench.saved().entries.count, earned)
        let median = quiet.map(\.milestones).sorted()[quiet.count / 2]
        XCTAssertLessThanOrEqual(median, 0.010)

        // One Los Angeles County milestone to find again, its day rows not in memory.
        var record = try bench.saved()
        let again = try XCTUnwrap(record.earned().last { $0.milestone.subject.regionID == 2 }).id
        record.entries.removeAll { $0.id == again }
        try bench.write(record)
        let second = Self.actor(container, nil)
        _ = await second.catchUp(showing: 1)
        let crossing = Self.actor(container, bench.engine())
        _ = await PeakFootprint.settle()
        let cold = await measure(crossing)
        XCTAssertNotNil(try bench.entries()[again])
        let settled = await PeakFootprint.settle()

        let rows = try ModelContext(container).fetchCount(FetchDescriptor<RegionDayBlock>())
        let slowest = quiet.map(\.milestones).max() ?? 0
        let megabytes = (backfill.peak / 1_000_000, cold.peak / 1_000_000)
        let report = """
            #280: \(count) driven, \(walks.count) walked fixes, \(rows) day blocks, \(loaded) regions loaded
            first evaluation (\(earned) found): \(backfill.milestones) s of a \(backfill.pass) pass, +\(megabytes.0) MB
            \(backfill.table)
            no crossing, 10 passes: median \(median) s, slowest \(slowest) s, of a \(quiet[5].pass) pass
            one crossing, cold: \(cold.milestones) s of a \(cold.pass) pass, +\(megabytes.1) MB
            \(cold.table)
            settled after: \(settled.footprint / 1_000_000) MB
            """
        print(report)
        XCTContext.runActivity(named: report) { _ in }
    }

    /// protects=the spec's calibration, repeatable: how many milestones of
    /// each kind a real history has earned and the days between them;
    /// fails_when=the copy does not open, a pass fails, a milestone has no
    /// day, or a second pass finds more; no_claim=whether the spacing is
    /// good (read the numbers), device timings.
    func testMilestonesOfACopiedStore() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let source = environment["BODEGAS_REAL_STORE"], let out = environment["BODEGAS_REAL_STORE_OUT"] else {
            throw XCTSkip("set TEST_RUNNER_BODEGAS_REAL_STORE and TEST_RUNNER_BODEGAS_REAL_STORE_OUT to run")
        }
        let copy = URL(fileURLWithPath: out).appending(path: "milestones-\(UUID().uuidString)/default.store")
        try StoreFileStats.copyStore(URL(fileURLWithPath: source).appending(path: "default.store"), to: copy)
        let container = try Self.open(copy)
        // Up to date first, so what is measured is milestones alone.
        _ = await Self.actor(container, nil).catchUp(showing: 1)
        let bench = MilestoneBench(now: Date())
        let actor = Self.actor(container, bench.engine())
        _ = await PeakFootprint.settle()
        let cost = await measure(actor)
        let entries = try bench.saved().entries
        XCTAssertTrue(entries.allSatisfy(\.isDayKnown))
        _ = await actor.catchUp(showing: 1)
        XCTAssertEqual(try bench.saved().entries.count, entries.count)

        var report = "#280 calibration: \(entries.count) earned; "
            + "\(cost.milestones) s, +\(cost.peak / 1_000_000) MB\n\(cost.table)"
        let earned = try bench.saved().earned()
        func line(_ name: String, _ list: [EarnedMilestone]) -> String {
            let days = Set(list.map(\.entry.day)).sorted()
            let gaps = zip(days, days.dropFirst()).map { Self.days(from: $0, to: $1) }
            let most = Dictionary(grouping: list, by: \.entry.day).values.map(\.count).max() ?? 0
            return "\(name): \(list.count) on \(days.count) days, at most \(most) a day; gaps \(gaps)"
        }
        report += "\n" + line("all", earned) + "\n" + line("big", earned.filter { $0.milestone.size == .big })
        for family in MilestoneFamily.allCases {
            let list = earned.filter { $0.milestone.family == family }
            report += "\n" + line(family.rawValue, list)
            let goals = Dictionary(grouping: list) { "\($0.milestone.goal)" }.mapValues(\.count)
            report += "; by tier \(goals.sorted { $0.key < $1.key }.map { "\($0.key) x\($0.value)" })"
        }
        var fractions: [Int] = []
        for region in RegionCatalog.shipped.regions {
            fractions += await actor.nextMilestones(regionID: region.id).map { Int($0.fraction * 100) }
        }
        report += "\nnext up, percent of the way: \(fractions.sorted(by: >))"
        print(report)
        XCTContext.runActivity(named: report) { _ in }
    }

    private static func days(from first: WalkedDayKey, to last: WalkedDayKey) -> Int {
        func date(_ key: WalkedDayKey) -> Date? {
            Calendar(identifier: .gregorian).date(from: DateComponents(
                year: key.value / 10_000, month: key.value / 100 % 100, day: key.value % 100, hour: 12
            ))
        }
        guard let from = date(first), let to = date(last) else { return -1 }
        return Int((to.timeIntervalSince(from) / 86_400).rounded())
    }
}
