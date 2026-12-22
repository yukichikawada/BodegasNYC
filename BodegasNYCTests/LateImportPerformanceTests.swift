//
//  LateImportPerformanceTests.swift
//  BodegasNYCTests
//
//  #290: an import older than a walk the phone already holds. Every fix of
//  the file is a late fix (it sorts before the newest matched one), and
//  planning looks up the fixes before and after each that are not late.
//
//  Measured 2026-12-21 (Debug, simulator, this Mac), whole pass, before #290
//  (main 736731a) and after:
//  500 late fixes 20.8 s and 0.07 s, 1,000 80.8 s and 0.12 s, 2,000 327.9 s
//  and 0.22 s. Finding the changed days was over 99.7% of each pass before
//  and takes 0.06 s for 2,000 since. About 90,000 late fixes among 35,000 matched
//  ones: 2.3 s to find the changed days, 9.6 s in all (not run before).
//

import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class LateImportPerformanceTests: XCTestCase {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures

    /// `count` fixes over `days` daily walks back and forth along region 1's streets, one every 10 s.
    private static func dailyWalks(count: Int, days: Int) -> [WalkedPointSnapshot] {
        let perDay = count / days
        return (0 ..< days * perDay).map { index in
            let step = index % perDay
            let lap = step % 40
            let x = Double(lap < 20 ? lap : 40 - lap) * 14 - 90
            return D.fix(x, 0, Double(index / perDay) * 86_400 + 43_200 + Double(step) * 10, .walking)
        }
    }

    /// Seconds of one pass, and of the planning stage that finds the changed days within it.
    private struct Timing {
        var pass = 0.0
        var changedDays = 0.0
    }

    /// Nine matched fixes a day after the walks, then the walks delivered at once and matched in one pass.
    private func lateImport(count: Int, days: Int) async throws -> Timing {
        let container = try makeInMemoryModelContainer()
        let newest = (0 ..< 9).map { D.fix(Double($0) * 14, 0, Double(days) * 86_400 + 43_200 + Double($0) * 10, .walking) }
        try D.seed(newest, in: container.mainContext)
        let actor = X.actor(container)
        _ = await actor.catchUp()
        let late = Self.dailyWalks(count: count, days: days)
        try D.seed(late, in: container.mainContext)

        let timing = try await Self.timedPass(actor)
        let saved = try X.saved(container)
        XCTAssertEqual(saved.matched.values.filter { $0 }.count, late.count + newest.count)
        let scoped = await actor.scopedRebuilds(regionID: 1)
        XCTAssertEqual(scoped.first?.count, days + 1, "the walks' days and the next fix's")
        return timing
    }

    /// One pass of `actor`, timed.
    private static func timedPass(_ actor: BlockMatchingActor) async throws -> Timing {
        let clock = ContinuousClock()
        let marks = PassMarks()
        WalkedPassProfile.observe { marks.add($0, at: clock.now) }
        defer { WalkedPassProfile.observe(nil) }
        let start = clock.now
        _ = await actor.catchUp()
        let end = clock.now
        let planned = try XCTUnwrap(marks.first("plan: changed days"))
        return Timing(pass: (end - start) / .seconds(1), changedDays: (planned - start) / .seconds(1))
    }

    /// protects=#290: 2,000 late fixes over 10 days, behind nine newer ones, are counted in time that does
    /// not depend on every pair of late fixes; fails_when=the pass takes 15 s or more, or leaves a fix unmatched
    /// or rebuilds the region whole; no_claim=device or Release timings; a made-up walk on three made-up streets.
    func testAnImportOlderThanTheNewestWalkIsCountedInSeconds() async throws {
        for count in [500, 1_000, 2_000] {
            let timing = try await lateImport(count: count, days: 10)
            print("#290 late import: \(count) fixes, pass \(timing.pass) s, of it changed days \(timing.changedDays) s")
            XCTAssertLessThan(timing.pass, 15, "\(count) late fixes")
        }
    }

    /// protects=#290 at the size of the import cap: 90,000 late fixes, each between two of 35,000 matched ones or
    /// next to another late one, over 60 days (so the region rebuilds whole), planned and matched;
    /// fails_when=finding the changed days takes 60 s or more, or a fix is left unmatched; no_claim=device or
    /// Release timings; opt-in only (`TEST_RUNNER_BODEGAS_LATE_IMPORT_PERF_TESTS=1` or `_PERF_TESTS=1`).
    func testAnOverlappingImportAtTheCapIsPlannedInSeconds() async throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_PERF_TESTS"] == "1" || environment["BODEGAS_LATE_IMPORT_PERF_TESTS"] == "1",
            "Set TEST_RUNNER_BODEGAS_LATE_IMPORT_PERF_TESTS=1 to measure"
        )
        let all = Self.dailyWalks(count: 125_000, days: 60)
        let isEarly = { (index: Int) in index % 25 < 7 || index >= all.count - 9 }
        let container = try makeInMemoryModelContainer()
        try D.seed(all.indices.filter(isEarly).map { all[$0] }, in: container.mainContext)
        let actor = X.actor(container)
        _ = await actor.catchUp()
        try D.seed(all.indices.filter { !isEarly($0) }.map { all[$0] }, in: container.mainContext)
        let timing = try await Self.timedPass(actor)
        print("#290 overlapping import: \(all.count) fixes, pass \(timing.pass) s, of it changed days \(timing.changedDays) s")
        XCTAssertEqual(try X.saved(container).matched.values.filter { $0 }.count, all.count)
        XCTAssertLessThan(timing.changedDays, 60)
    }
}

/// The stage marks of a pass, kept from whichever thread runs it.
private final class PassMarks: @unchecked Sendable {
    private let lock = NSLock()
    private var marks: [(String, ContinuousClock.Instant)] = []

    func add(_ name: String, at time: ContinuousClock.Instant) {
        lock.withLock { marks.append((name, time)) }
    }

    func first(_ name: String) -> ContinuousClock.Instant? {
        lock.withLock { marks.first { $0.0 == name }?.1 }
    }
}
