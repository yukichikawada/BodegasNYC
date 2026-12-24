//
//  RegionEquivalenceTests.swift
//  BodegasNYCTests
//
//  Matching per region gives the same result however history arrives (#249
//  PR 2, eng A2, A11; QA's harness): a seeded mixed history over the two
//  made-up regions of `RegionFixtures` (four blocks each), matched in one
//  pass, in batches cut at varied points with relaunches, after a forced
//  rebuild of both regions, and inserted out of order, compared on block
//  rows, day rows, day metres, match state and saved ride evidence.
//
//  Seeds 1, 2, 3 and 8 run by default (a few seconds); set
//  `TEST_RUNNER_BODEGAS_EQUIVALENCE_SEEDS=<n>` to run seeds 1 to n.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

/// SplitMix64: a seeded generator, so a failing seed replays exactly.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

@MainActor
struct RegionEquivalenceTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    private nonisolated static func southGrid(_ stamp: UInt32) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: 1, segments: [
            F.segment(10, [(0, 0), (100, 0)]), F.segment(11, [(100, 0), (200, 0)]),
            F.segment(12, [(-100, 0), (0, 0)]), F.segment(13, [(0, 0), (0, 30)])
        ])
    }

    private nonisolated static func northGrid(_ stamp: UInt32) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: 2, segments: [
            F.segment(20, [(0, 80), (100, 80)], area: .lancaster), F.segment(21, [(100, 80), (200, 80)], area: .lancaster),
            F.segment(22, [(-100, 80), (0, 80)], area: .lancaster), F.segment(23, [(0, 60), (0, 80)], area: .lancaster)
        ])
    }

    private nonisolated static func actor(_ container: ModelContainer, stamps: (UInt32, UInt32) = (1, 2), covered: Bool) -> BlockMatchingActor {
        let coverage = DateInterval(start: F.baseDate.addingTimeInterval(-86_400), duration: 60 * 86_400)
        let south = southGrid(stamps.0), north = northGrid(stamps.1)
        return BlockMatchingActor(
            container: container,
            catalog: R.catalog,
            activityProvider: FakeMotionProvider(activity: covered ? VehicleActivity(rides: [], coverage: coverage) : .unavailable),
            loadGrid: { $0.id == 1 ? south : north },
            onGridLoadFailure: { _ in }
        )
    }

    /// Whether a fixture-plane fix is in no region (the 10 m gap between them).
    private nonisolated static func isOutside(_ fix: WalkedPointSnapshot) -> Bool {
        !R.south.bounds.contains(fix.coordinate) && !R.north.bounds.contains(fix.coordinate)
    }

    /// A random history: walks in each region, runs of 2 to 4 fixes outside every region, pauses (a run in
    /// no region between two fixes of one region minutes apart), a jump from one
    /// region to the other, in-out-in crossings of the gap, and two fixes with one timestamp in two
    /// regions. Tagged fixes are the ones to cut batches around.
    private nonisolated static func history(_ rng: inout SplitMix) -> [(fix: WalkedPointSnapshot, tagged: Bool)] {
        var out: [(fix: WalkedPointSnapshot, tagged: Bool)] = []
        var time = 0.0
        func add(_ x: Double, _ y: Double, tagged: Bool = false) {
            out.append((R.fix(x, y, time), tagged))
        }
        for _ in 0 ..< Int.random(in: 18 ... 40, using: &rng) {
            time += [15, 120, 600, 3_600, 86_400, 3 * 86_400].randomElement(using: &rng)!
            switch Int.random(in: 0 ..< 8, using: &rng) {
            case 6:
                // A pause: a fix in a region, a run of fixes in no region, then the region again 400 to 900 s
                // later and within 40 m, so the leg between the two counts unless the run splits it, and the
                // later fix is past the standing-still window of the run (only the run rule can catch it).
                let x = Double.random(in: 0 ... 60, using: &rng)
                let y = Bool.random(using: &rng) ? 2.0 : 78.0
                add(x, y)
                for _ in 0 ..< Int.random(in: 2 ... 3, using: &rng) {
                    time += 10
                    add(Double.random(in: 0 ... 100, using: &rng), Double.random(in: 41 ... 49, using: &rng), tagged: true)
                }
                time += Double.random(in: 400 ... 900, using: &rng)
                add(x + Double.random(in: 10 ... 40, using: &rng), y)
                time += 10
            case 0, 1, 2, 3:
                let y = Bool.random(using: &rng) ? 0.0 : 80.0
                var x = Double.random(in: -90 ... 150, using: &rng)
                let step = Bool.random(using: &rng) ? 14.0 : -14.0
                for _ in 0 ..< Int.random(in: 4 ... 12, using: &rng) {
                    add(x, y + Double.random(in: -2 ... 2, using: &rng))
                    x += step
                    time += 10
                }
            case 4:
                for _ in 0 ..< Int.random(in: 2 ... 4, using: &rng) {
                    add(Double.random(in: 0 ... 100, using: &rng), Double.random(in: 41 ... 49, using: &rng), tagged: true)
                    time += Double.random(in: 4 ... 12, using: &rng)
                }
            case 5:
                add(50, 5)
                time += 15
                add(50, 60, tagged: true)
                time += 15
                add(60, 80)
                time += 10
            default:
                var y = 28.0
                while y < 72 {
                    add(50, y, tagged: y > 40 && y < 50)
                    y += 8
                    time += 10
                }
            }
        }
        let shared = out[Int.random(in: 0 ..< out.count, using: &rng)].fix.recordedAt
        out.append((WalkedPointSnapshot(coordinate: F.coordinate(x: 30, y: 2), recordedAt: shared), true))
        out.append((WalkedPointSnapshot(coordinate: F.coordinate(x: 30, y: 82), recordedAt: shared), true))
        return out.sorted { WalkedPointSnapshot.sortsBefore($0.fix, $1.fix) }
    }

    private struct Snapshot: Equatable {
        var south: R.Rows
        var north: R.Rows
        var rides: [UUID: Int]
    }

    private nonisolated static func snapshot(_ container: ModelContainer) throws -> Snapshot {
        let points = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>())
        return Snapshot(
            south: try R.rows(container, region: 1),
            north: try R.rows(container, region: 2),
            rides: Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0.ride.rawValue) })
        )
    }

    /// The differences between two snapshots, metres compared to 1e-6.
    private nonisolated static func differences(_ lhs: Snapshot, _ rhs: Snapshot, ignoringStamp: Bool = false, ignoringEstimate: Bool = false) -> [String] {
        var found: [String] = []
        func compare(_ name: String, _ left: R.Rows, _ right: R.Rows) {
            if left.blocks != right.blocks { found.append("\(name) blocks \(left.blocks) vs \(right.blocks)") }
            if left.dayBlocks != right.dayBlocks { found.append("\(name) day blocks differ") }
            if Set(left.days.keys) != Set(right.days.keys)
                || left.days.contains(where: { abs($0.value - (right.days[$0.key] ?? -1)) > 1e-6 }) {
                found.append("\(name) days \(left.days) vs \(right.days)")
            }
            var leftState = left.state, rightState = right.state
            if ignoringStamp { leftState?[0] = 0; rightState?[0] = 0 }
            if ignoringEstimate { leftState?[2] = 0; rightState?[2] = 0 }
            if leftState != rightState { found.append("\(name) state \(String(describing: leftState)) vs \(String(describing: rightState))") }
        }
        compare("region 1", lhs.south, rhs.south)
        compare("region 2", lhs.north, rhs.north)
        if lhs.rides != rhs.rides { found.append("ride evidence differs on \(lhs.rides.filter { rhs.rides[$0.key] != $0.value }.count) fixes") }
        return found
    }

    /// Seeds `batches` one after another, a pass after each, relaunching at random.
    private nonisolated static func run(_ batches: [[WalkedPointSnapshot]], covered: Bool, rng: inout SplitMix) async throws -> ModelContainer {
        let container = try makeInMemoryModelContainer()
        let context = ModelContext(container)
        var matcher = actor(container, covered: covered)
        for batch in batches where !batch.isEmpty {
            try F.seed(batch, in: context)
            if Bool.random(using: &rng) { matcher = actor(container, covered: covered) }
            _ = await matcher.catchUp()
        }
        return container
    }

    /// Every way of delivering one seed's history, against one pass over it.
    private nonisolated static func failures(seed: UInt64, covered: Bool) async throws -> [String] {
        var rng = SplitMix(state: seed &* 7_919)
        let tagged = history(&rng)
        let fixes = tagged.map(\.fix)
        var found: [String] = []
        let whole = try makeInMemoryModelContainer()
        try F.seed(fixes, in: ModelContext(whole))
        _ = await actor(whole, covered: covered).catchUp()
        let expected = try snapshot(whole)

        for variant in 0 ..< 4 {
            var cuts = Set<Int>()
            switch variant {
            case 0: for _ in 0 ..< 5 { cuts.insert(Int.random(in: 1 ..< fixes.count, using: &rng)) }
            case 1: for (index, entry) in tagged.enumerated() where entry.tagged && index > 0 { cuts.insert(index) }
            case 2: for (index, entry) in tagged.enumerated() where entry.tagged && index + 1 < fixes.count { cuts.insert(index + 1) }
            default: for index in 1 ..< fixes.count where index % 3 == 0 { cuts.insert(index) }
            }
            let bounds = [0] + cuts.sorted() + [fixes.count]
            let batches = zip(bounds, bounds.dropFirst()).map { Array(fixes[$0 ..< $1]) }
            let batched = try await run(batches, covered: covered, rng: &rng)
            found += differences(expected, try snapshot(batched)).map { "seed \(seed) batches \(variant): \($0)" }
            _ = await actor(batched, stamps: (5, 6), covered: covered).catchUp()
            found += differences(expected, try snapshot(batched), ignoringStamp: true, ignoringEstimate: true)
                .map { "seed \(seed) rebuild after batches \(variant): \($0)" }
        }

        for variant in 0 ..< 4 {
            var batches: [[WalkedPointSnapshot]]
            switch variant {
            case 0:
                batches = Array(repeating: [], count: Int.random(in: 2 ... 6, using: &rng))
                for fix in fixes { batches[Int.random(in: 0 ..< batches.count, using: &rng)].append(fix) }
            case 1: batches = [Array(fixes.dropFirst(fixes.count / 2)), Array(fixes.prefix(fixes.count / 2))]
            case 2:
                let gap = F.coordinate(x: 0, y: 45).latitude
                batches = [fixes.filter { $0.coordinate.latitude > gap }, fixes.filter { $0.coordinate.latitude <= gap }]
            default:
                // Every fix in no region last: runs of late fixes between fixes of one region.
                batches = [fixes.filter { !isOutside($0) }, fixes.filter(isOutside)]
            }
            let shuffled = try await run(batches, covered: covered, rng: &rng)
            found += differences(expected, try snapshot(shuffled), ignoringEstimate: true)
                .map { "seed \(seed) out of order \(variant): \($0)" }
        }
        return found
    }

    private static var seeds: [UInt64] {
        // Seed 8 holds a pause that only the late-run rule catches (checked by breaking that rule).
        guard let count = ProcessInfo.processInfo.environment["BODEGAS_EQUIVALENCE_SEEDS"].flatMap({ UInt64($0) }) else {
            return [1, 2, 3, 8]
        }
        return Array(1 ... max(1, count))
    }

    /// protects=eng A2 and A11 together, and QA's three findings in generated history: the saved result
    /// (both regions' block rows, day rows, day metres and match state, and every fix's ride evidence) is
    /// the same whether history is matched in one pass, in batches cut at random, around fixes outside every
    /// region and around region-to-region jumps (with relaunches between), after a forced rebuild of both
    /// regions, or inserted out of order (random buckets, newer half first, one region first, every fix in
    /// no region last, which makes runs of late fixes); with Motion & Fitness coverage and without;
    /// fails_when=any batching, rebuild or late delivery credits a leg one pass does not (or misses one),
    /// changes a day's metres, a state or a saved ride answer; the failing seed and way are printed;
    /// no_claim=two made-up four-block regions 10 m apart; four seeds by default (40 in the PR's local run);
    /// the estimate day is not compared after a rebuild or a late delivery (it is re-derived by design), nor
    /// the stamp after the forced rebuild.
    @Test(arguments: [false, true])
    func everyDeliveryEqualsOnePass(covered: Bool) async throws {
        let found = try await inParallel(Self.seeds) { try await Self.failures(seed: $0, covered: covered) }.flatMap(\.self)
        for failure in found.prefix(20) { print("EQUIVALENCE covered=\(covered) \(failure)") }
        print("EQUIVALENCE covered=\(covered) seeds=\(Self.seeds.count) differences=\(found.count)")
        #expect(found.isEmpty, "\(found.prefix(5).joined(separator: "\n"))")
    }
}
