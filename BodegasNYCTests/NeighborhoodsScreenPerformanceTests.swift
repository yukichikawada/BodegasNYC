//
//  NeighborhoodsScreenPerformanceTests.swift
//  BodegasNYCTests
//
//  What opening the Neighborhoods screen costs (#297 criterion 19, eng E6),
//  over New York City with two of every three blocks walked, so all 197
//  neighborhoods have a badge. Prints `NEIGHBORHOOD-PERF` lines. Opt-in, as
//  `NeighborhoodPerformanceTests`.
//

import Foundation
import SwiftUI
import XCTest

@testable import BodegasNYC

@MainActor
final class NeighborhoodsScreenPerformanceTests: XCTestCase {
    /// Every third neighborhood finished, the rest half done: as many dates as
    /// there can be.
    private func city() throws -> NeighborhoodCity {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_NEIGHBORHOOD_TESTS"] == "1" || environment["BODEGAS_PERF_TESTS"] == "1",
            "set TEST_RUNNER_BODEGAS_NEIGHBORHOOD_TESTS=1 to measure"
        )
        let all = try XCTUnwrap(Region.newYorkCity.neighborhoods).all
        let finished = Set(all.enumerated().filter { $0.offset % 3 == 0 }.map(\.element.code))
        return try XCTUnwrap(try NeighborhoodCity(
            share: { _ in 2.0 / 3 },
            tiers: { finished.contains($0) ? ["25", "50", "75", "finished"] : ["25", "50"] }
        ))
    }

    private func times(_ count: Int, _ work: () -> Void) -> [Double] {
        (0 ..< count).map { _ in
            let duration = ContinuousClock().measure(work)
            return Double(duration.components.seconds) * 1_000 + Double(duration.components.attoseconds) / 1e15
        }.sorted()
    }

    private func report(_ line: String) {
        print("NEIGHBORHOOD-PERF \(line)")
        XCTContext.runActivity(named: "NEIGHBORHOOD-PERF \(line)") { _ in }
    }

    private func text(_ times: [Double]) -> String {
        String(format: "median %.1f ms, most %.1f ms", times[times.count / 2], times.last ?? 0)
    }

    /// protects=criterion 19's first half: the badge with the most blocks (Annadale, 1,597, all walked) is drawn in
    /// under 20 ms at 80pt, and the hand-over is made without a parse; fails_when=the median of 20 is 20 ms or more;
    /// no_claim=a phone's or a Release build's time (this is Debug on a Mac).
    func testTheDensestBadge() throws {
        let city = try city()
        let whole = WalkedSummary(
            masks: Dictionary(uniqueKeysWithValues: city.grid.physicalIDs.map { ($0, UInt16(1_023)) }), driven: [:],
            grid: city.grid, region: .newYorkCity
        )
        var streets: NeighborhoodStreets?
        let handOver = times(5) {
            streets = NeighborhoodStreets(city.blocks, grid: city.grid, summary: whole, days: nil)
        }
        report("hand-over without day rows: \(text(handOver))")
        let made = try XCTUnwrap(streets)
        let densest = try XCTUnwrap(city.all.all.max { $0.blockCount < $1.blockCount })
        XCTAssertEqual(densest.blockCount, 1_597)
        func draw(_ codes: [String], _ rings: [[Coordinate]], _ size: CGSize, width: CGFloat) -> [Double] {
            let key = NeighborhoodPicture.Key(
                codes: codes, runsVersion: 0, isWalked: true, style: .badge, size: size, lineWidth: width, scale: 3
            )
            let outline = ProjectedOutline(rings: rings)
            return times(20) { XCTAssertNotNil(NeighborhoodPicture.draw(key, outline: outline, streets: made)) }
        }
        let grid = draw([densest.code], densest.outline, CGSize(width: 80, height: 80), width: 1.1)
        report("\(densest.name), 80pt: \(text(grid))")
        report("the same, 200pt: \(text(draw([densest.code], densest.outline, CGSize(width: 200, height: 200), width: 2.75)))")
        let queens = city.all.all.filter { $0.areaCode == 4 }
        let map = draw(queens.map(\.code), queens.flatMap(\.outline), CGSize(width: 150, height: 170), width: 0.55)
        report("Queens' map, every street: \(text(map))")
        XCTAssertLessThan(grid[grid.count / 2], 20)
    }

    /// protects=criterion 19's second half, for the app's own part: what the screen works out on the main actor for all
    /// 197 badges, and each borough's outlines, takes under 16 ms each; fails_when=the median of 20 is 16 ms or more;
    /// no_claim=SwiftUI's own layout (`testTheScreensLongestTurn`), a phone.
    func testOpeningTheScreen() async throws {
        let city = try city()
        var content: NeighborhoodsContent?
        let working = times(20) { content = NeighborhoodsContent(city.input) }
        XCTAssertEqual(content?.boroughs.flatMap(\.badges).count, 197)
        report("content for 197 badges: \(text(working))")
        XCTAssertLessThan(working[working.count / 2], 16)
        let outlines = NeighborhoodOutlines(city.all)
        for area in Region.newYorkCity.areas.prefix(5) {
            let whole = try XCTUnwrap(outlines[borough: area.code])
            let drawn = times(20) {
                let rest = outlines.outline(borough: area.code, in: ["MN0202"], false)
                _ = NeighborhoodShape(outline: rest, within: whole).path(
                    in: CGRect(x: 0, y: 0, width: 150, height: 300)
                )
            }
            report("\(area.name)'s outlines: \(text(drawn))")
            XCTAssertLessThan(drawn[drawn.count / 2], 16)
        }
    }

    /// Prints the longest turn of the main run loop while the screen comes up with 197 badges, the one that builds and
    /// lays it out, against the same for an empty screen. A record, not a bound: it is SwiftUI's in Debug, in a
    /// simulator.
    ///
    /// protects=that the screen comes up at all with every neighborhood on it; fails_when=no turn is seen;
    /// no_claim=a frame rate on a phone.
    func testTheScreensLongestTurn() async throws {
        let city = try city()
        let viewModel = try city.viewModel()
        let empty = try await longestTurn { NavigationStack { ScrollView { Text("Empty") } } }
        let screen = try await longestTurn {
            NavigationStack { NeighborhoodsScreen(viewModel: viewModel, onOpen: { _ in }, onDone: {}) }
        }
        report(String(format: "longest main turn: empty screen %.1f ms, 197 badges %.1f ms", empty, screen))
        XCTAssertGreaterThan(screen, 0)
    }

    private func longestTurn(@ViewBuilder _ content: () -> some View) async throws -> Double {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: content())
        var began: ContinuousClock.Instant?
        var longest = Duration.zero
        let activities: CFRunLoopActivity = [.afterWaiting, .beforeWaiting]
        let observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, 0) { _, activity in
            MainActor.assumeIsolated {
                if activity == .afterWaiting {
                    began = .now
                } else if let start = began {
                    longest = max(longest, .now - start)
                    began = nil
                }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        // The first turn, where most of it happens, is the one this runs in.
        began = .now
        window.rootViewController = host
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try await Task.sleep(for: .seconds(2))
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        window.isHidden = true
        return Double(longest.components.seconds) * 1_000 + Double(longest.components.attoseconds) / 1e15
    }
}
