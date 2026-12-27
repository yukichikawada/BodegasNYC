//
//  NeighborhoodPerformanceTests.swift
//  BodegasNYCTests
//
//  What neighborhoods add to a pass (#297 criteria 11 and 18, eng E8), over
//  New York City with 95,000 of its blocks walked on 400 days, in a store on
//  disk: as large a history as there can be. Prints `NEIGHBORHOOD-PERF`
//  lines.
//
//  Opt-in: `TEST_RUNNER_BODEGAS_NEIGHBORHOOD_TESTS=1` for these two alone, or
//  `TEST_RUNNER_BODEGAS_PERF_TESTS=1` with the other performance tests. The
//  fixture's rows are written first, which takes most of the run.
//

import Foundation
import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class NeighborhoodPerformanceTests: XCTestCase {
    private static let blockCount = 95_000
    private static let dayCount = 400

    private func skipUnlessAsked() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_NEIGHBORHOOD_TESTS"] == "1" || environment["BODEGAS_PERF_TESTS"] == "1",
            "set TEST_RUNNER_BODEGAS_NEIGHBORHOOD_TESTS=1 to measure"
        )
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
    }

    private static func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

    /// The ids walked: evenly over the city's street blocks.
    private static func walkedIDs(_ grid: StreetGrid) -> [UInt32] {
        let streets = (0 ..< grid.segmentCount).filter { grid.roadClass(for: $0) == StreetGrid.streetClass }
        precondition(streets.count >= blockCount)
        return (0 ..< blockCount).map { grid.physicalIDs[streets[$0 * streets.count / blockCount]] }
    }

    /// protects=criterion 11: every later pass's part, counting 95,000 walked blocks into 197 neighborhoods, adds
    /// under 10 ms to building the measures; fails_when=the median difference of 20 pairs is 10 ms or more;
    /// no_claim=a phone's or a Release build's time (this is Debug on a Mac).
    func testJudgingAddsUnderTenMilliseconds() throws {
        try skipUnlessAsked()
        let region = Region.newYorkCity
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        let blocks = try XCTUnwrap(NeighborhoodBlocks(region.neighborhoods, grid: grid))
        let masks = Dictionary(uniqueKeysWithValues: Self.walkedIDs(grid).map { ($0, UInt16(1_023)) })
        let summary = WalkedSummary(masks: masks, driven: [:], grid: grid, region: region)
        XCTAssertEqual(summary.walkedIDs.count, Self.blockCount)
        let clock = ContinuousClock()
        var added: [Double] = [], without: [Double] = []
        for _ in 0 ..< 20 {
            let plain = clock.measure { _ = MilestoneMeasures(summary: summary, grid: grid, region: region) }
            var counted = 0
            let judged = clock.measure {
                let measures = MilestoneMeasures(summary: summary, neighborhoods: blocks, grid: grid, region: region)
                counted = measures.neighborhoods.count
            }
            XCTAssertEqual(counted, 197)
            without.append(Self.milliseconds(plain))
            added.append(Self.milliseconds(judged) - Self.milliseconds(plain))
        }
        let line = "NEIGHBORHOOD-PERF measures: \(Self.median(without)) ms without, +\(Self.median(added)) ms, "
            + "most +\(added.max() ?? 0) ms"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        XCTAssertLessThan(Self.median(added), 10)
    }

    /// protects=criterion 18: the first pass after the update counts, reads the day rows and dates up to 788 old tiers
    /// in under 500 ms more than the same pass without neighborhoods, on a ledger already up to date; fails_when=the
    /// median of three pairs is 500 ms or more, or it dates nothing; no_claim=a phone's or a Release build's time.
    ///
    /// Not met as measured on 2026-12-26: about 900 ms, of which counting and dating are about 170 and the rest is the
    /// store's one read of 95,000 day rows. SwiftData's fetch alone takes about 550 ms; without pending changes, with
    /// fewer properties, or as four fetches side by side it was no faster. Left failing until the bound is decided.
    func testTheFirstPassAfterTheUpdate() async throws {
        try skipUnlessAsked()
        let folder = URL.temporaryDirectory.appending(path: "NeighborhoodPerf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try ModelContainer(
            for: Schema(StreetsWalkedSchema.models),
            configurations: ModelConfiguration(url: folder.appending(path: "walks.store"))
        )
        let grid = try StreetGridLoader.shared.grid(for: 1)
        try Self.writeRows(container, grid: grid)
        XCTAssertNotNil(Region.newYorkCity.neighborhoods)

        // The ledger as 1.5.0 leaves it: everything else found, dated and seen.
        let bench = MilestoneBench(now: Date())
        var old = bench.engine()
        old.neighborhoods = { _, _ in nil }
        _ = await Self.actor(container, old).catchUp(showing: 1)
        let before = try bench.saved()
        XCTAssertFalse(before.entries.isEmpty)

        var costs: [[Double]] = [[], []]
        var found = 0
        for _ in 0 ..< 3 {
            for (position, hasNeighborhoods) in [false, true].enumerated() {
                try bench.write(before)
                var engine = bench.engine()
                if !hasNeighborhoods { engine.neighborhoods = { _, _ in nil } }
                let actor = Self.actor(container, engine)
                let meter = ScaleStageMeter()
                _ = await actor.catchUp(showing: 1)
                let stages = meter.stop().0.filter { $0.name.hasPrefix("milestones") }
                costs[position].append(stages.reduce(0) { $0 + $1.seconds } * 1_000)
                let table = stages.map { "\($0.name) \(Int($0.seconds * 1_000)) ms" }.joined(separator: ", ")
                let line = "NEIGHBORHOOD-PERF first pass, neighborhoods \(hasNeighborhoods): \(table)"
                print(line)
                XCTContext.runActivity(named: line) { _ in }
                found = try bench.saved().entries.count - before.entries.count
                if !hasNeighborhoods { XCTAssertEqual(found, 0) }
            }
        }
        let added = Self.median(costs[1]) - Self.median(costs[0])
        let line = "NEIGHBORHOOD-PERF first pass: \(found) tiers dated, +\(added) ms (\(costs))"
        print(line)
        XCTContext.runActivity(named: line) { _ in }
        XCTAssertGreaterThan(found, 500)
        XCTAssertTrue(try bench.saved().entries.allSatisfy { $0.isDayKnown && $0.seen })
        XCTAssertLessThan(added, 500)
    }

    private static func actor(_ container: ModelContainer, _ engine: MilestoneEngine) -> BlockMatchingActor {
        BlockMatchingActor(
            container: container, activityProvider: FakeMotionProvider(),
            loadGrid: { try StreetGridLoader.shared.grid(for: $0.id) }, onGridLoadFailure: { _ in },
            milestones: engine
        )
    }

    /// Each block walked whole on one day, about 238 a day.
    private static func writeRows(_ container: ModelContainer, grid: StreetGrid) throws {
        let region = Region.newYorkCity
        let first = WalkedDayKey(value: 20250601)
        let days = (0 ..< dayCount).map { first.advanced(by: $0, in: region.timeZone) }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        for (position, id) in walkedIDs(grid).enumerated() {
            context.insert(RegionBlock(region: region.id, mode: .walking, physicalID: id, mask: 1_023))
            context.insert(RegionDayBlock(
                region: region.id, mode: .walking, day: days[position % dayCount], physicalID: id, mask: 1_023
            ))
            if position % 5_000 == 4_999 { try context.save() }
        }
        context.insert(RegionMatchState(
            region: region.id, datasetStamp: Int(grid.datasetStamp),
            dayIndexVersion: WalkedBlockStore.dayIndexVersion, estimatedThroughDay: nil
        ))
        try context.save()
    }
}
