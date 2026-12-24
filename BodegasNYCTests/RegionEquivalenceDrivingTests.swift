//
//  RegionEquivalenceDrivingTests.swift
//  BodegasNYCTests
//
//  `RegionEquivalenceTests` extended with driving (#251 PR B, eng A4): a
//  seeded history of walks and drives in a region with driving beside a
//  walking-only one, drives starting with walking-marked fast legs (the
//  late-start recovery reads ahead), waits, gaps, other marks and a
//  freeway, delivered in two batches split at every position, and in random
//  cuts with relaunches, each compared with one pass on both modes' rows,
//  the match state, every fix's saved evidence and every fix's matched flag.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

extension RegionEquivalenceTests {
    private typealias D = DrivingFixtures
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// Region 2 with driving: streets 20 to 24 along y = 80 (x -100 to 400) and 25 up x = 0 from y 60, and
    /// freeway 30 along y = 140 (x -100 to 400); past x = 300 is outside every region, so some legs leave it.
    private nonisolated static let drivingNorth = StreetGrid(datasetStamp: 2, regionID: 2, segments: [
        F.segment(20, [(0, 80), (100, 80)], area: D.bothModes), F.segment(21, [(100, 80), (200, 80)], area: D.bothModes),
        F.segment(22, [(-100, 80), (0, 80)], area: D.bothModes), F.segment(24, [(200, 80), (400, 80)], area: D.bothModes),
        F.segment(25, [(0, 60), (0, 80)], area: D.bothModes),
        StreetGrid.Segment(
            physicalID: 30, areaCode: D.bothModes.code, roadClass: StreetGrid.freewayClass,
            coordinates: [F.coordinate(x: -100, y: 140), F.coordinate(x: 400, y: 140)]
        )
    ])

    private nonisolated static let drivingSouth = StreetGrid(datasetStamp: 1, regionID: 1, segments: [
        F.segment(10, [(0, 0), (100, 0)]), F.segment(11, [(100, 0), (200, 0)])
    ])

    /// A seeded history: walks in both regions, drives in region 2 whose first 0 to 4 legs are marked walking
    /// (then automotive), with waits (fixes 20 to 70 s apart) or not before the automotive legs, drives marked
    /// cycling, ride or unknown, lone fast walking-marked runs, a freeway drive at 27 m/s and stop-and-go,
    /// with pauses of 15 s to a day between pieces. `marks` false saves every fix unknown (CoreMotion answers
    /// instead: `activity(for:)`).
    private static func drivingHistory(_ rng: inout SplitMix) -> [WalkedPointSnapshot] {
        var out: [WalkedPointSnapshot] = []
        var time = 0.0
        func add(_ x: Double, _ y: Double, _ ride: RideEvidence) { out.append(D.fix(x, y, time, ride)) }
        for _ in 0 ..< Int.random(in: 10 ... 18, using: &rng) {
            time += [15, 50, 130, 600, 3_600, 86_400].randomElement(using: &rng)!
            let y = 80 + Double.random(in: -3 ... 3, using: &rng)
            switch Int.random(in: 0 ..< 7, using: &rng) {
            case 0, 1:
                var x = Double.random(in: -90 ... 60, using: &rng)
                let late = Int.random(in: 0 ... 4, using: &rng)
                for leg in 0 ..< 12 where x <= 395 {
                    add(x, y, leg < late ? .walking : .automotive)
                    x += 30
                    time += 2
                    if leg + 1 == late, Bool.random(using: &rng) {
                        for _ in 0 ..< Int.random(in: 1 ... 3, using: &rng) {
                            time += Double.random(in: 20 ... 70, using: &rng)
                            add(x - 30, y, .walking)
                        }
                        time += 2 // No two fixes share a timestamp, as the recorder's never do.
                    }
                }
            case 2:
                let ride = [RideEvidence.cycling, .ride, .unknown, .walking].randomElement(using: &rng)!
                var x = Double.random(in: -90 ... 0, using: &rng)
                for _ in 0 ..< Int.random(in: 3 ... 8, using: &rng) {
                    add(x, y, ride)
                    x += 30
                    time += 2
                }
            case 3:
                var x = -95.0
                for _ in 0 ..< 18 {
                    add(x, 140, out.count % 5 == 0 ? .walking : .automotive)
                    x += 27
                    time += 1
                }
            case 4:
                var x = 0.0
                while x <= 390 {
                    add(x, y, .automotive)
                    x += 15
                    time += [15, 15, 45, 105].randomElement(using: &rng)!
                }
            default:
                let south = Bool.random(using: &rng)
                var x = Double.random(in: -50 ... 150, using: &rng)
                for _ in 0 ..< Int.random(in: 4 ... 10, using: &rng) {
                    add(x, south ? 0 : y, .walking)
                    x += 14
                    time += 10
                }
            }
        }
        return out
    }

    /// CoreMotion as `history`'s marks would have answered: a ride of the mark's kind over each leg marked
    /// automotive, cycling or ride, everything else walking.
    private static func activity(for history: [WalkedPointSnapshot]) -> VehicleActivity {
        var rides: [VehicleActivity.Ride] = []
        for (start, end) in zip(history, history.dropFirst()) where end.ride.isRide {
            rides.append(VehicleActivity.Ride(interval: DateInterval(start: start.recordedAt, end: end.recordedAt), kind: end.ride))
        }
        let span = DateInterval(start: F.baseDate.addingTimeInterval(-60), duration: 40 * 86_400)
        return VehicleActivity(rides: rides, coverage: span)
    }

    private struct DrivingSnapshot: Equatable {
        var south: D.ModeRows
        var north: D.ModeRows
        var rides: [UUID: Int]
        var matched: [UUID: Bool]
    }

    private nonisolated static func drivingSnapshot(_ container: ModelContainer) throws -> DrivingSnapshot {
        let points = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>())
        return DrivingSnapshot(
            south: try D.rows(container, region: 1),
            north: try D.rows(container, region: 2),
            rides: Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0.ride.rawValue) }),
            matched: Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0.isMatched) })
        )
    }

    private nonisolated static func drivingDifferences(_ lhs: DrivingSnapshot, _ rhs: DrivingSnapshot, order: [UUID: Int]) -> [String] {
        var found: [String] = []
        if !D.same(lhs.south, rhs.south) { found.append("region 1 rows differ") }
        if !D.same(lhs.north, rhs.north) {
            found.append("region 2 rows differ: driven \(lhs.north.walked(.driving)) vs \(rhs.north.walked(.driving)), "
                + "walked \(lhs.north.walked(.walking)) vs \(rhs.north.walked(.walking)), "
                + "metres \(lhs.north.meters(.driving)) vs \(rhs.north.meters(.driving))")
        }
        if lhs.rides != rhs.rides {
            let differing = lhs.rides.filter { rhs.rides[$0.key] != $0.value }
            let detail = differing.map { "\(order[$0.key] ?? -1): \($0.value) vs \(rhs.rides[$0.key] ?? -1)" }.sorted()
            found.append("ride evidence differs on \(differing.count) fixes (index: one pass vs batched) \(detail)")
        }
        if lhs.matched != rhs.matched { found.append("matched flags differ on \(lhs.matched.filter { rhs.matched[$0.key] != $0.value }.count) fixes") }
        return found
    }

    private nonisolated static func drivingRun(
        _ batches: [[WalkedPointSnapshot]], activity: VehicleActivity, relaunch rng: inout SplitMix?
    ) async throws -> ModelContainer {
        let container = try makeInMemoryModelContainer()
        let context = ModelContext(container)
        func actor() -> BlockMatchingActor {
            D.actor(container, south: drivingSouth, north: drivingNorth, motion: FakeMotionProvider(activity: activity))
        }
        var matcher = actor()
        for batch in batches where !batch.isEmpty {
            try D.seed(batch, in: context)
            if rng != nil, Bool.random(using: &rng!) { matcher = actor() }
            _ = await matcher.catchUp()
        }
        return container
    }

    private static func drivingFailures(seed: UInt64, marked: Bool) async throws -> [String] {
        var rng = SplitMix(state: seed &* 104_729)
        let history = drivingHistory(&rng)
        let activity = marked ? VehicleActivity.unavailable : activity(for: history)
        let fixes = marked ? history : D.marked(history, .unknown)
        var none: SplitMix?
        let order = Dictionary(uniqueKeysWithValues: fixes.enumerated().map { ($1.id, $0) })
        let expected = try drivingSnapshot(try await drivingRun([fixes], activity: activity, relaunch: &none))
        var found: [String] = []
        if expected.north.walked(.driving).isEmpty { found.append("seed \(seed): control: nothing driven") }
        found += try await inParallel(1 ..< fixes.count) { split in
            var none: SplitMix?
            let batched = try await drivingRun([Array(fixes[..<split]), Array(fixes[split...])], activity: activity, relaunch: &none)
            return drivingDifferences(expected, try drivingSnapshot(batched), order: order).map { "seed \(seed) split \(split): \($0)" }
        }.flatMap(\.self)
        var random: SplitMix? = SplitMix(state: seed)
        for variant in 0 ..< 3 {
            var cuts = Set<Int>()
            for _ in 0 ..< 4 + variant * 4 { cuts.insert(Int.random(in: 1 ..< fixes.count, using: &random!)) }
            let bounds = [0] + cuts.sorted() + [fixes.count]
            let batches = zip(bounds, bounds.dropFirst()).map { Array(fixes[$0 ..< $1]) }
            let batched = try await drivingRun(batches, activity: activity, relaunch: &random)
            found += drivingDifferences(expected, try drivingSnapshot(batched), order: order).map { "seed \(seed) cuts \(variant): \($0)" }
        }
        return found
    }

    /// protects=eng A4 (the review's tests row "batching equivalence with drives split at every position"):
    /// the saved result (both regions' rows of both modes, day metres, match state, every fix's saved ride
    /// evidence and matched flag) is the same whether a history of walks and drives is matched in one pass,
    /// in two batches split at every position (so every drive's walking-marked start is cut from its
    /// automotive legs somewhere), or in random cuts with relaunches; with marks saved on the fixes, and with
    /// unknown fixes and CoreMotion answering; fails_when=a pass flips a leg whose recovery a later fix could
    /// still change, credits a held leg twice, or any batching changes a row, a metre, a state, an evidence
    /// or a flag; the failing seed and split are printed; no_claim=made-up streets and marks; three seeds by
    /// default (`TEST_RUNNER_BODEGAS_EQUIVALENCE_SEEDS=<n>` runs 1 to n).
    @Test(arguments: [true, false])
    func everyDeliveryOfDrivesEqualsOnePass(marked: Bool) async throws {
        let seeds: [UInt64] = ProcessInfo.processInfo.environment["BODEGAS_EQUIVALENCE_SEEDS"]
            .flatMap { UInt64($0) }.map { Array(1 ... max(1, $0)) } ?? [1, 2, 3]
        var found: [String] = []
        for seed in seeds {
            found += try await Self.drivingFailures(seed: seed, marked: marked)
        }
        for failure in found.prefix(20) { print("DRIVING EQUIVALENCE marked=\(marked) \(failure)") }
        print("DRIVING EQUIVALENCE marked=\(marked) seeds=\(seeds.count) differences=\(found.count)")
        #expect(found.isEmpty, "\(found.prefix(5).joined(separator: "\n"))")
    }
}
