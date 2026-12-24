//
//  LateImportTests.swift
//  BodegasNYCTests
//
//  #290: many late fixes in one pass (an import older than, or interleaved
//  with, what the phone holds). The linear search for the days they change
//  must give what the search it replaced gave (`LateFixReference`), and what
//  the pass then saves must be what a whole rebuild saves.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct LateImportTests {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures

    /// A seeded history of both regions with some fixes sharing a timestamp: about one in eight fixes gets a
    /// twin a few metres away at the same time (the ids, random, order them), and one gets three.
    private static func history(seed: UInt64) -> [WalkedPointSnapshot] {
        var rng = SplitMix(state: seed &* 7_919)
        var fixes = DayScopedRebuildTests.history(seed: seed)
        let times = fixes.indices.filter { _ in Int.random(in: 0 ..< 8, using: &rng) == 0 }
        let twins = times.map { twin(of: fixes[$0]) } + (0 ..< 3).map { _ in twin(of: fixes[fixes.count / 2]) }
        fixes += twins
        return fixes.sorted(by: WalkedPointSnapshot.sortsBefore)
    }

    private static func twin(of fix: WalkedPointSnapshot) -> WalkedPointSnapshot {
        WalkedPointSnapshot(
            coordinate: Coordinate(latitude: fix.coordinate.latitude + 0.00002, longitude: fix.coordinate.longitude),
            recordedAt: fix.recordedAt, ride: fix.ride
        )
    }

    /// Named choices of late fixes, as indices into a history of `fixes`: every place a run of them can sit.
    private static func choices(_ fixes: [WalkedPointSnapshot], seed: UInt64) -> [(String, Set<Int>)] {
        let count = fixes.count
        let sharing = fixes.indices.filter { index in
            (index > 0 && fixes[index - 1].recordedAt == fixes[index].recordedAt)
                || (index + 1 < count && fixes[index + 1].recordedAt == fixes[index].recordedAt)
        }
        var out: [(String, Set<Int>)] = [
            ("the first", [0]), ("the first run", Set(0 ..< 9)),
            ("the last before the newest", [count - 2]), ("the last run before the newest", Set(count - 12 ..< count - 1)),
            ("all but the newest", Set(0 ..< count - 1)), ("all but the oldest and newest", Set(1 ..< count - 1)),
            ("every other one", Set(stride(from: 0, to: count - 1, by: 2))),
            ("all sharing a timestamp", Set(sharing).subtracting([count - 1])),
            ("one of each shared timestamp", Set(stride(from: 0, to: sharing.count, by: 2).map { sharing[$0] })
                .subtracting([count - 1]))
        ]
        var rng = SplitMix(state: seed &* 104_729)
        for round in 0 ..< 12 {
            // Runs of 1 to 30 late fixes with runs of 1 to 10 others between them.
            var late = Set<Int>()
            var index = Int.random(in: 0 ..< 10, using: &rng)
            while index < count - 1 {
                let run = Int.random(in: 1 ... 30, using: &rng)
                late.formUnion(index ..< min(index + run, count - 1))
                index += run + Int.random(in: 1 ... 10, using: &rng)
            }
            out.append(("random runs \(round)", late))
        }
        return out
    }

    /// protects=#290: for late fixes at the very start, at the very end, in runs, alternating with others, sharing
    /// a timestamp with each other or with others, and everywhere (nothing before them, or nothing after them),
    /// `daysChanged(byLate:)` gives the days per region the search it replaced gave; fails_when=a fix before or
    /// after a late one is taken wrongly (another late fix, the wrong side of a tie, none when there is one) or
    /// one of the four rules reaches other days; no_claim=made-up histories of about 100 fixes, two by
    /// default and six with `TEST_RUNNER_BODEGAS_PERF_TESTS=1`; that the old search was itself right (the
    /// day-scoped tests compare it with whole rebuilds).
    @Test func theDaysLateFixesChangeAreThoseOfTheSearchItReplaced() async throws {
        let regions = D.catalog.regions
        var cases = 0, days = 0
        let seeds: [UInt64] = X.exhaustive ? Array(1 ... 6) : [1, 2]
        for seed in seeds {
            let fixes = Self.history(seed: seed)
            let container = try makeInMemoryModelContainer()
            try D.seed(fixes, in: container.mainContext)
            let everything = [("everything", Set(fixes.indices)), ("the newest too", Set(fixes.count - 6 ..< fixes.count))]
            // The choices only read the store, each through a context of its own.
            let counts = try await inParallel(Self.choices(fixes, seed: seed) + everything) { name, chosen in
                let context = WalkedBlockStore.makeContext(container)
                let late = chosen.sorted().map { fixes[$0] }
                let expected = try LateFixReference.daysChanged(byLate: late, regions: regions, in: context)
                let found = try WalkedBlockStore.daysChanged(byLate: late, regions: regions, in: context)
                #expect(found == expected, "seed \(seed), \(name)")
                return expected.values.compactMap { $0?.count }.reduce(0, +)
            }
            cases += counts.count
            days += counts.reduce(0, +)
        }
        #expect(cases == seeds.count * 23 && days > cases)
    }

    /// protects=#290 where the nearest fix is far from the late one (looked up past the fixes read around it) and
    /// shares its timestamp: with three fixes at one time each day, in region 1, in region 2 and between them, in
    /// random id orders, and any of them late, `daysChanged(byLate:)` gives what the search it replaced gave;
    /// fails_when=a tie past the edge is taken from the wrong side, or a late fix met there gives another's answer
    /// (checked once to fail with that tie reversed); no_claim=six days, 200 seeded choices of late fixes.
    @Test func aSharedTimestampFarFromTheLateFixIsTakenInHistoryOrder() throws {
        var rng = SplitMix(state: 290)
        let fixes = (0 ..< 6).flatMap { day in
            [0.0, 80, 45].shuffled(using: &rng).map { D.fix(20, $0, Double(day) * 86_400 + 43_200, .walking) }
        }.sorted(by: WalkedPointSnapshot.sortsBefore)
        let container = try makeInMemoryModelContainer()
        try D.seed(fixes, in: container.mainContext)
        let context = WalkedBlockStore.makeContext(container)
        for round in 0 ..< 200 {
            let odds = Int.random(in: 2 ... 6, using: &rng)
            let late = fixes.filter { _ in Int.random(in: 0 ..< 8, using: &rng) < odds }
            let expected = try LateFixReference.daysChanged(byLate: late, regions: D.catalog.regions, in: context)
            let found = try WalkedBlockStore.daysChanged(byLate: late, regions: D.catalog.regions, in: context)
            #expect(found == expected, "round \(round)")
        }
    }

    /// protects=#290 with `maxScopedDays` as it was: one-walk days in a row, all late, change days up to the
    /// limit and pass `nil` (rebuild whole) beyond it, exactly where the search it replaced did;
    /// fails_when=the limit moves or is applied to something else than the days found; no_claim=region 1 only.
    @Test func moreDaysThanTheLimitStillRebuildWhole() throws {
        var outcomes: [Bool] = []
        for days in 30 ... 31 {
            let fixes = (0 ... days).flatMap { day in
                (0 ..< 4).map { D.fix(Double($0) * 14, 0, Double(day) * 86_400 + 43_200 + Double($0) * 10, .walking) }
            }
            let container = try makeInMemoryModelContainer()
            try D.seed(fixes, in: container.mainContext)
            let context = WalkedBlockStore.makeContext(container)
            let late = Array(fixes.dropLast(4)) // Every day but the newest, whose first fix ends the leg after them.
            let expected = try LateFixReference.daysChanged(byLate: late, regions: D.catalog.regions, in: context)
            let found = try WalkedBlockStore.daysChanged(byLate: late, regions: D.catalog.regions, in: context)
            #expect(found == expected, "\(days) days")
            outcomes.append(try #require(found[1]) == nil)
        }
        #expect(outcomes == [false, true]) // One more day than are late: the limit is 31.
    }

    /// protects=#290 end to end: each choice of late fixes delivered after the rest was matched, in one pass,
    /// leaves both regions' masks, day rows, metres and states, every fix's evidence and every matched flag as
    /// the same delivery with both regions rebuilt whole, and as one pass over the whole history; and that pass
    /// rebuilt the days the replaced search names (whole, a region with no earlier fix); fails_when=a changed day is missed or the late
    /// fixes are matched otherwise; no_claim=ride marks are saved on the fixes and CoreMotion is unavailable, as
    /// for an import; two seeded histories.
    @Test(arguments: [UInt64(1), 2]) func aBatchOfLateFixesSavesWhatAWholeRebuildSaves(seed: UInt64) async throws {
        let fixes = Self.history(seed: seed)
        let whole = try makeInMemoryModelContainer()
        try D.seed(fixes, in: whole.mainContext)
        _ = await X.actor(whole).catchUp()
        let onePass = try X.saved(whole)
        let scopedPasses = try await inParallel(Self.choices(fixes, seed: seed)) { name, chosen in
            var scopedPasses = 0
            let late = chosen.sorted().map { fixes[$0] }
            let early = fixes.indices.filter { !chosen.contains($0) }.map { fixes[$0] }

            let container = try makeInMemoryModelContainer()
            let context = ModelContext(container)
            try D.seed(early, in: context)
            let actor = X.actor(container)
            _ = await actor.catchUp()
            try D.seed(late, in: context)
            let expected = try LateFixReference.daysChanged(
                byLate: late, regions: D.catalog.regions, in: WalkedBlockStore.makeContext(container)
            )
            _ = await actor.catchUp()
            let saved = try X.saved(container)
            for region in D.catalog.regions {
                // A region with no fix before the import has no state: it rebuilds whole.
                let hadState = early.contains { region.bounds.contains($0.coordinate) }
                let days = hadState ? expected[region.id] ?? nil : nil
                let scoped = await actor.scopedRebuilds(regionID: region.id)
                #expect(scoped == [days].compactMap { $0 }, "\(name), region \(region.id)")
                scopedPasses += scoped.count
            }

            let reference = try makeInMemoryModelContainer()
            let referenceContext = ModelContext(reference)
            try D.seed(early, in: referenceContext)
            _ = await X.actor(reference).catchUp()
            try D.seed(late, in: referenceContext)
            try referenceContext.delete(model: RegionMatchState.self)
            try referenceContext.save()
            _ = await X.actor(reference).catchUp()
            #expect(saved.differences(from: try X.saved(reference)).isEmpty, "\(name) vs whole rebuild")
            #expect(saved.differences(from: onePass).isEmpty, "\(name) vs one pass")
            return scopedPasses
        }.reduce(0, +)
        #expect(scopedPasses > 20)
    }
}
