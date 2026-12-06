//
//  StreetGridMemoryTests.swift
//  BodegasNYCTests
//
//  What a street grid costs to hold and to load (#251 PR A2, spec PR A
//  item 5, eng A10): New York City's and the Los Angeles County file, each
//  loaded fresh (not through `StreetGridLoader.shared`) three times. Prints
//  the resident footprint (`phys_footprint`) the first load added once it
//  settled, the peak while loading, each load's time, and the grid's own
//  arrays by count times stride (`StreetGrid.memoryBreakdown`), one
//  `GRID-MEMORY` line each, so a run's log answers where the bytes are.
//
//  Like `WalkedBlocksPerformanceTests`, Debug runs skip unless opted in
//  (`TEST_RUNNER_BODEGAS_PERF_TESTS=1`, or `TEST_RUNNER_BODEGAS_GRID_MEMORY_TESTS=1`
//  for this class alone).
//
//  Measured 2026-12-05 (Debug, iPhone 17 Pro simulator, this Mac): county
//  grid 102.1 MB added (peak 180.8 MB) and 2.35 s per load on 8c59d99's
//  layout; 27.8 MB (peak 33.8 MB) and 2.16 s since PR A2. New York 15.4 MB
//  and 0.44 s before, 2.9 MB and 0.40 s after. Debug load time is the
//  unoptimized parse loop; `scripts/measure-street-grid.sh` times the same
//  code built -O (county 0.125 s before, 0.051 s after, on this Mac).
//
//  protects=the county grid's resident cost after load stays under the
//  spec's 60 MB, and a load stays inside its time ceiling, on the test host.
//  fails_when=the footprint the county grid adds, settled, is 60 MB or more;
//  or a load's median time passes 2 s (Release) or 8 s (opted-in Debug:
//  the parse and index loops run unoptimized there).
//  no_claim=the owner's phone (the spec's 60 MB and 2 s are a device
//  target; this is the simulator on this Mac); New York's footprint is
//  reported, not held to a number.
//

import XCTest

@testable import BodegasNYC

@MainActor
final class StreetGridMemoryTests: XCTestCase {
    private func skipUnlessMeasurable() throws {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_PERF_TESTS"] == "1" || environment["BODEGAS_GRID_MEMORY_TESTS"] == "1",
            "Debug build: set TEST_RUNNER_BODEGAS_PERF_TESTS=1 (or _GRID_MEMORY_TESTS=1, this class alone) to measure"
        )
        #endif
    }

    private static let loadCeiling: Duration = {
        #if DEBUG
        .seconds(8)
        #else
        .seconds(2)
        #endif
    }()

    private static let countyFootprintCeiling = 60 * 1_048_576

    private struct Measurement {
        var footprint: Int
        var peak: Int
        var times: [Duration]
        var median: Duration { times.sorted()[times.count / 2] }
    }

    private func measure(_ region: Region) async throws -> Measurement {
        var times: [Duration] = []
        var footprint = 0
        var peak = 0
        let clock = ContinuousClock()
        for attempt in 0 ..< 3 {
            let before = await PeakFootprint.settle().footprint
            let meter = PeakFootprint()
            let start = clock.now
            let grid = try StreetGrid.load(region)
            times.append(clock.now - start)
            let loadPeak = meter.stop()
            if attempt == 0 {
                footprint = await PeakFootprint.settle().footprint - before
                peak = loadPeak
                Self.report(region: region, grid: grid)
            }
            withExtendedLifetime(grid) {}
        }
        let result = Measurement(footprint: footprint, peak: peak, times: times)
        print(String(
            format: "GRID-MEMORY %@ footprint=%.1f MB peak=%.1f MB load=[%@] median=%@",
            region.streetFile, Self.megabytes(footprint), Self.megabytes(peak),
            times.map { "\($0)" }.joined(separator: ", "), "\(result.median)"
        ))
        return result
    }

    private static func report(region: Region, grid: StreetGrid) {
        let parts = grid.memoryBreakdown
        for part in parts {
            print(String(format: "GRID-MEMORY %@ %@ %.2f MB", region.streetFile, part.name, megabytes(part.bytes)))
        }
        let total = parts.reduce(0) { $0 + $1.bytes }
        print(String(
            format: "GRID-MEMORY %@ arrays=%.1f MB segments=%d", region.streetFile, megabytes(total), grid.segmentCount
        ))
    }

    private static func megabytes(_ bytes: Int) -> Double { Double(bytes) / 1_048_576 }

    func testCountyGridFootprintAndLoadTime() async throws {
        try skipUnlessMeasurable()
        let county = try await measure(.lancaster)
        XCTAssertLessThan(county.footprint, Self.countyFootprintCeiling, "county grid footprint after load")
        XCTAssertLessThan(county.median, Self.loadCeiling, "county grid median load")
    }

    func testNewYorkGridFootprintAndLoadTime() async throws {
        try skipUnlessMeasurable()
        let newYork = try await measure(.newYorkCity)
        XCTAssertLessThan(newYork.median, Self.loadCeiling, "New York grid median load")
    }
}
