//
//  TrophyCasePerformanceTests.swift
//  BodegasNYCTests
//
//  What the trophy case costs (#323 criterion 7, eng E9). Prints
//  `TROPHY-PERF` lines. Opt-in, as `NeighborhoodsScreenPerformanceTests`.
//

import Foundation
import SwiftUI
import XCTest

@testable import BodegasNYC

@MainActor
final class TrophyCasePerformanceTests: XCTestCase {
    override func setUp() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_TROPHY_TESTS"] == "1" || environment["BODEGAS_PERF_TESTS"] == "1",
            "set TEST_RUNNER_BODEGAS_TROPHY_TESTS=1 to measure"
        )
    }

    private func times(_ count: Int, _ work: () -> Void) -> [Double] {
        (0 ..< count).map { _ in
            let duration = ContinuousClock().measure(work)
            return Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
        }.sorted()
    }

    /// The median, printed.
    private func report(_ name: String, _ times: [Double]) -> Double {
        let line = String(format: "%@: median %.1f ms, most %.1f ms", name, times[times.count / 2], times.last ?? 0)
        print("TROPHY-PERF \(line)")
        XCTContext.runActivity(named: "TROPHY-PERF \(line)") { _ in }
        return times[times.count / 2]
    }

    /// protects=criterion 7's pictures: a place badge with 2,000 walked blocks is drawn in under 20 ms and one with
    /// 95,000 in under 300; fails_when=the median is over; no_claim=a phone's or a Release build's time (this is Debug
    /// on a Mac).
    func testAPlacesPicture() throws {
        for (blocks, limit) in [(2_000, 20.0), (95_000, 300.0)] {
            var left = blocks
            var walked: [UInt8: Int] = [:]
            for (code, total) in [(UInt8(1), 9_300), (2, 13_987), (3, 23_462), (5, 14_729), (4, 37_882)] {
                walked[code] = min(left, total)
                left -= min(left, total)
            }
            let city = try XCTUnwrap(try TrophyCity(walked: [1: walked], earned: []))
            let streets = try XCTUnwrap(city.streets[1]), outline = try XCTUnwrap(city.outlines[.region(1)])
            XCTAssertEqual(streets.lines(of: .region(1), .walking).map(\.self).count, blocks)
            let key = PlacePicture.Key(
                subject: .region(1), runsVersion: 0, mode: .walking, style: .badge, side: 80, lineWidth: 1.1, scale: 3
            )
            let drawn = times(10) { XCTAssertNotNil(PlacePicture.draw(key, outline: outline, streets: streets)) }
            XCTAssertLessThan(report("\(blocks) blocks at 80pt", drawn), limit)
            let summary = try XCTUnwrap(city.counts[1]), grid = try StreetGridLoader.shared.grid(for: 1)
            _ = report("hand-over of \(blocks)", times(5) { _ = PlaceStreets(grid: grid, summary: summary) })
        }
        let read = try XCTUnwrap(PlaceOutlines.read())
        _ = report("every outline, off the main actor", times(3) { _ = PlaceBadgeOutlines(read) })
    }

    /// protects=criterion 7's opening, for the app's own part: the content of every badge, and every outline fitted to
    /// its badge, each take under 16 ms on the main actor; fails_when=a median is 16 ms or more; no_claim=SwiftUI's own
    /// layout (printed only), a phone.
    func testOpeningTheScreen() async throws {
        let city = try XCTUnwrap(try TrophyCity.everyBadge(version: 323_500))
        let viewModel = try city.viewModel()
        XCTAssertGreaterThan(viewModel.trophyCase.panels.count, 3)
        XCTAssertLessThan(report("content", times(20) { _ = viewModel.trophyCase }), 16)
        let outlines = try XCTUnwrap(PlaceOutlines.read()).subjects.compactMap { city.outlines[$0]?.whole }
        XCTAssertEqual(outlines.count, 11)
        let frame = CGRect(x: 0, y: 0, width: 80, height: 80)
        XCTAssertLessThan(report("11 outlines", times(20) {
            for outline in outlines { _ = NeighborhoodShape(outline: outline, style: .badge).path(in: frame) }
        }), 16)
        XCTAssertLessThan(report("4 glyphs", times(20) {
            for first in TrophyCaseContent.First.allCases { _ = FirstGlyph(first: first).path(in: frame) }
        }), 16)
    }
}
