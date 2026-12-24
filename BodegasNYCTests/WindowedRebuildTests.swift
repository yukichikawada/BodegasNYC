//
//  WindowedRebuildTests.swift
//  BodegasNYCTests
//
//  #251 PR B2: a rebuild reads history a page at a time and matches it
//  window by window; the result must be the one-pass result exactly. Held
//  to the matcher as `main` had it (`ReferenceMatcher`), on seeded mixed
//  histories whose drives, gaps of exactly 60 and 120 s and walks cross
//  both regions' 4 a.m. day boundaries and every page boundary.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct WindowedRebuildTests {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures
    private typealias F = StreetFixtures

    /// Seeds 1 and 2 by default; 1 to 4 with `TEST_RUNNER_BODEGAS_PERF_TESTS=1`.
    private static var seeds: [UInt64] { X.exhaustive ? [1, 2, 3, 4] : [1, 2] }

    private static func flags(_ points: [WalkedPointSnapshot], _ region: Region) -> [Bool] {
        points.map { region.bounds.contains($0.coordinate) }
    }

    /// protects=PR B2's matcher changes (fixes snapped only when a leg needs them, a leg's samples looked
    /// up through its candidate lists, ride marks shared, a matcher fed in calls): `matchByDay` gives exactly
    /// the result of `main`'s loop (masks, days, metres to the last bit) on seeded mixed histories in both
    /// regions, with marks saved and with CoreMotion answering; and the same matcher fed the legs in two calls
    /// split at every leg gives it too; fails_when=a skipped snap, a dropped candidate, a reordered tie or a
    /// metre summed in another order changes any value; no_claim=made-up streets (the real-grid lookups are
    /// `LegLookupTests`); the split calls see the whole history (the store's windows are the next test).
    @Test func theMatcherGivesMainsResultInAnyNumberOfCalls() throws {
        var compared = 0
        for seed in Self.seeds {
            var rng = SplitMix(state: seed &* 7_919)
            let history = X.withFeatures(X.history(&rng, maxFixes: 130))
            for marked in [true, false] {
                let points = marked ? history : D.marked(history, .unknown)
                let activity = marked ? VehicleActivity.unavailable : X.activity(for: history)
                for (grid, region) in [(X.north, D.north), (X.south, RegionFixtures.south)] {
                    let walking = SegmentFilter.walking(in: region)
                    let driving = BlockMatcher.DrivingFilters(region: region)
                    let inRegion = Self.flags(points, region)
                    let expected = ReferenceMatcher.matchByDay(
                        points, grid: grid, activity: activity, timeZone: region.timeZone, inRegion: inRegion,
                        filter: walking, driving: driving
                    )
                    let whole = BlockMatcher.matchByDay(
                        points, grid: grid, activity: activity, timeZone: region.timeZone, inRegion: inRegion,
                        filter: walking, driving: driving
                    )
                    #expect(whole == expected, "seed \(seed) marked \(marked) region \(region.id)")
                    let marks = driving == nil ? nil : BlockMatcher.rideMarks(points, activity: activity)
                    for split in 1 ... points.count {
                        var matcher = BlockMatcher.RegionMatcher(
                            grid: grid, activity: activity, timeZone: region.timeZone, filter: walking, driving: driving
                        )
                        matcher.match(points, ends: 1 ..< split, inRegion: inRegion, marks: marks)
                        matcher.match(points, ends: split ..< points.count, inRegion: inRegion, marks: marks)
                        if matcher.finish() != expected {
                            Issue.record("seed \(seed) marked \(marked) region \(region.id) split \(split)")
                        }
                        compared += 1
                    }
                    if region.id == 2 { #expect(!expected.driven.masks.isEmpty && !expected.walked.masks.isEmpty) }
                }
            }
        }
        print("B2 matcher: \(compared) split matches compared with main's loop")
    }

    /// The seeded history with a last walk in region 1 a day later, so no drive's start is held back (eng
    /// A4) and every leg is formed.
    private static func settledHistory(seed: UInt64) -> [WalkedPointSnapshot] {
        var rng = SplitMix(state: seed &* 7_919)
        let history = X.withFeatures(X.history(&rng, maxFixes: 270))
        let end = (history.last?.recordedAt.timeIntervalSince(F.baseDate) ?? 0) + 86_400
        return history + (0 ..< 5).map { D.fix(Double($0) * 14, 0, end + Double($0) * 10, .walking) }
    }

    private nonisolated static func rebuild(
        _ history: [WalkedPointSnapshot], activity: VehicleActivity, pageSize: Int, chunkSize: Int
    ) async throws -> (X.Saved, BlockMatcher.MatchResult?) {
        let container = try makeInMemoryModelContainer()
        try D.seed(history, in: ModelContext(container))
        let actor = X.actor(container, activity: activity, pageSize: pageSize, chunkSize: chunkSize)
        _ = await actor.catchUp()
        return (try X.saved(container), nil)
    }

    /// protects=eng E3 / PR B2's windowed rebuild: a first pass over a seeded history (both regions rebuild
    /// from nothing) saves the same rows, metres, states, evidence and flags whatever the page size (1 fix to
    /// every fix in one page; pages of one fix cut every drive, gap and 4 a.m. boundary), with rows in one
    /// save or in chunks of 3, and with marks saved or CoreMotion answering; and region 2's masks and day rows
    /// are `main`'s loop over the whole history; fails_when=a leg across a page or window boundary is lost,
    /// doubled or judged without its look-back or look-ahead, evidence or a flip is missed on a page, or a
    /// day's metres differ; no_claim=made-up streets; the comparison of rows with `main`'s loop is through
    /// the matcher (`ReferenceMatcher`), not `main`'s binary.
    @Test func everyPageSizeSavesTheOnePassRows() async throws {
        var runs = 0
        for seed in Self.seeds.prefix(X.exhaustive ? 3 : 1) {
            let history = Self.settledHistory(seed: seed)
            for marked in [true, false] {
                let fixes = marked ? history : D.marked(history, .unknown)
                let activity = marked ? VehicleActivity.unavailable : X.activity(for: history)
                let (expected, _) = try await Self.rebuild(fixes, activity: activity, pageSize: 100_000, chunkSize: 100_000)
                let oracle = ReferenceMatcher.matchByDay(
                    fixes, grid: X.north, activity: activity, timeZone: D.north.timeZone,
                    inRegion: Self.flags(fixes, D.north), filter: .walking(in: D.north),
                    driving: BlockMatcher.DrivingFilters(region: D.north)
                )
                for mode in TravelMode.allCases {
                    #expect(expected.north.blocks(mode) == Dictionary(uniqueKeysWithValues: oracle[mode].masks.map {
                        (Int($0.key), Int($0.value))
                    }), "seed \(seed) marked \(marked) masks \(mode)")
                    let days = expected.north.days.filter { $0.key[0] == mode.rawValue }
                    #expect(days == Dictionary(uniqueKeysWithValues: oracle[mode].days.map {
                        ([mode.rawValue, $0.key.value], $0.value.meters)
                    }), "seed \(seed) marked \(marked) days \(mode)")
                }
                #expect(expected.matched.values.allSatisfy { $0 })
                let sizes = [1, 2, 3, 5, 8, 13, 64].flatMap { page in [3, 100_000].map { (page: page, chunk: $0) } }
                let differences = try await inParallel(sizes) { size in
                    try await Self.rebuild(fixes, activity: activity, pageSize: size.page, chunkSize: size.chunk).0
                        .differences(from: expected)
                }
                for (size, found) in zip(sizes, differences) {
                    #expect(found.isEmpty, "seed \(seed) marked \(marked) page \(size.page) chunk \(size.chunk): \(found)")
                    runs += 1
                }
            }
        }
        print("B2 windowed rebuild: \(runs) paged rebuilds equal the one-page rebuild")
    }
}
