//
//  RebuildScaleTestSupport.swift
//  BodegasNYCTests
//
//  Shared by the #251 PR B2 tests (windowed rebuilds, day-scoped rebuilds,
//  interrupted batched rebuilds): the two made-up regions with region 2
//  driving, a seeded mixed history laid across both regions' 4 a.m. day
//  boundaries, an actor whose page and chunk sizes a test sets, a snapshot
//  of everything a pass saves, and `ReferenceMatcher`, the matcher loop as
//  it was on `main` before PR B2 (every fix snapped once per mode, every
//  sample looked up on its own), kept here as the oracle.
//

import Foundation
import SwiftData

@testable import BodegasNYC

enum RebuildFixtures {
    private typealias D = DrivingFixtures
    private typealias F = StreetFixtures

    /// The opt-in performance switch (`TEST_RUNNER_BODEGAS_PERF_TESTS=1`) also runs the exhaustive sweeps of
    /// the #251 PR B2 tests (more seeds); without it a representative subset runs, every position of one seed.
    static var exhaustive: Bool { ProcessInfo.processInfo.environment["BODEGAS_PERF_TESTS"] == "1" }

    /// Region 2: streets 20 to 25 along y = 80 and up x = 0, freeway 30 along y = 140; region 1: streets 10 to 12.
    static let north = StreetGrid(datasetStamp: 2, regionID: 2, segments: [
        F.segment(20, [(0, 80), (100, 80)], area: D.bothModes), F.segment(21, [(100, 80), (200, 80)], area: D.bothModes),
        F.segment(22, [(-100, 80), (0, 80)], area: D.bothModes), F.segment(24, [(200, 80), (400, 80)], area: D.bothModes),
        F.segment(25, [(0, 60), (0, 80)], area: D.bothModes),
        StreetGrid.Segment(
            physicalID: 30, areaCode: D.bothModes.code, roadClass: StreetGrid.freewayClass,
            coordinates: [F.coordinate(x: -100, y: 140), F.coordinate(x: 400, y: 140)]
        )
    ])

    static func north(stamp: UInt32) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: 2, segments: (0 ..< north.segmentCount).map { index in
            StreetGrid.Segment(
                physicalID: north.physicalIDs[index], areaCode: north.areaCode(for: index),
                roadClass: north.roadClass(for: index), coordinates: north.polyline(for: index)
            )
        })
    }

    static let south = StreetGrid(datasetStamp: 1, regionID: 1, segments: [
        F.segment(10, [(0, 0), (100, 0)]), F.segment(11, [(100, 0), (200, 0)]), F.segment(12, [(-100, 0), (0, 0)])
    ])

    /// 4 a.m. in region 2's zone (Los Angeles) and region 1's (New York), seconds after `F.baseDate`
    /// (midnight in Los Angeles) on day 0.
    static let northDayStart: TimeInterval = 4 * 3_600
    static let southDayStart: TimeInterval = 1 * 3_600

    /// A seeded history over about `days` days: walks in both regions, drives in region 2 whose first legs
    /// are marked walking (some with waits of exactly 60 or 120 s, or one second more, before the automotive
    /// legs), a freeway drive, stop-and-go, rides of other kinds, fixes between the regions; about a third of
    /// the pieces start shortly before 4 a.m. in one region's zone, so they cross its day boundary. Pieces stop
    /// once `maxFixes` fixes are made (the piece under way is finished).
    static func history(_ rng: inout SplitMix, days: Int = 4, maxFixes: Int = .max) -> [WalkedPointSnapshot] {
        var out: [WalkedPointSnapshot] = []
        var time = 0.0
        func add(_ x: Double, _ y: Double, _ ride: RideEvidence) { out.append(D.fix(x, y, time, ride)) }
        while time < Double(days) * 86_400, out.count < maxFixes {
            let day = (time / 86_400).rounded(.down)
            switch Int.random(in: 0 ..< 3, using: &rng) {
            case 0: time = max(time + 15, day * 86_400 + northDayStart - Double.random(in: 20 ... 90, using: &rng))
            case 1: time = max(time + 15, day * 86_400 + southDayStart - Double.random(in: 20 ... 90, using: &rng))
            default: time += [15, 60, 61, 120, 121, 600, 5_000, 30_000].randomElement(using: &rng)!
            }
            let y = 80 + Double.random(in: -3 ... 3, using: &rng)
            switch Int.random(in: 0 ..< 8, using: &rng) {
            case 0, 1:
                var x = Double.random(in: -90 ... 60, using: &rng)
                let late = Int.random(in: 0 ... 4, using: &rng)
                for leg in 0 ..< 12 where x <= 395 {
                    add(x, y, leg < late ? .walking : .automotive)
                    x += 30
                    time += 2
                    if leg + 1 == late, Bool.random(using: &rng) {
                        time += [58, 59, 118].randomElement(using: &rng)!
                        add(x - 30, y, .walking)
                        time += 2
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
                for index in 0 ..< 18 {
                    add(x, 140, index % 5 == 0 ? .walking : .automotive)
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
            case 5:
                add(Double.random(in: -50 ... 50, using: &rng), 45, .walking)
                time += 10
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

    /// `history` followed, an hour after its last fix, by pieces every seed must hold (QA round 3), each
    /// 10 minutes apart: drives in region 2 whose walking-marked fast start (15 m/s) is followed, before the
    /// first automotive leg, by a wait of 59, exactly 60 and 61 s (the recovery's longest gap is 60 s);
    /// drives whose automotive start comes exactly 120 s, and 121 s, after the fast start's end through
    /// waits of at most 60 s (the recovery's window is 120 s); two walks in region 2 a piece gap of exactly
    /// 60 s apart, and two 61 s apart; and a fix between the regions.
    static func withFeatures(_ history: [WalkedPointSnapshot]) -> [WalkedPointSnapshot] {
        var time = (history.last?.recordedAt.timeIntervalSince(F.baseDate) ?? 0) + 3_600
        var out = history
        func add(_ x: Double, _ y: Double, _ at: TimeInterval, _ ride: RideEvidence) { out.append(D.fix(x, y, at, ride)) }
        func drive(waits: [TimeInterval]) {
            add(0, 80, time, .walking)
            add(30, 80, time + 2, .walking) // Fast (15 m/s), marked walking: recoverable.
            var at = time + 2
            for wait in waits {
                at += wait
                add(30, 80, at, .walking)
            }
            for step in 1 ... 4 { add(30 + Double(step) * 30, 80, at + Double(step) * 2, .automotive) }
            time = at + 600
        }
        drive(waits: [59])
        drive(waits: [60])
        drive(waits: [61])
        drive(waits: [60, 60]) // Automotive starts exactly 120 s after the fast leg's end.
        drive(waits: [40, 40, 41]) // 121 s.
        for gap: TimeInterval in [60, 61] {
            for step in 0 ..< 5 { add(Double(step) * 14, 80, time + Double(step) * 10, .walking) }
            time += 40 + gap
            for step in 0 ..< 5 { add(100 + Double(step) * 14, 80, time + Double(step) * 10, .walking) }
            time += 600
        }
        add(20, 45, time, .walking) // Between the regions.
        return out
    }

    /// CoreMotion as `history`'s marks would have answered (a ride of the mark's kind over each leg marked
    /// automotive, cycling or ride; walking elsewhere), over all of it.
    static func activity(for history: [WalkedPointSnapshot]) -> VehicleActivity {
        var rides: [VehicleActivity.Ride] = []
        for (start, end) in zip(history, history.dropFirst()) where end.ride.isRide {
            rides.append(VehicleActivity.Ride(interval: DateInterval(start: start.recordedAt, end: end.recordedAt), kind: end.ride))
        }
        let span = DateInterval(start: F.baseDate.addingTimeInterval(-60), duration: 40 * 86_400)
        return VehicleActivity(rides: rides, coverage: span)
    }

    static func actor(
        _ container: ModelContainer,
        northStamp: UInt32 = 2,
        activity: VehicleActivity = .unavailable,
        pageSize: Int = WalkedBlockStore.pageSize,
        chunkSize: Int = WalkedBlockStore.rebuildChunkSize,
        willCommit: @escaping @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { _ in }
    ) -> BlockMatchingActor {
        let north = north(stamp: northStamp)
        return BlockMatchingActor(
            container: container,
            catalog: D.catalog,
            activityProvider: FakeMotionProvider(activity: activity),
            loadGrid: { $0.id == 1 ? south : north },
            onGridLoadFailure: { _ in },
            willCommit: willCommit,
            rebuildChunkSize: chunkSize,
            historyPageSize: pageSize
        )
    }

    /// Everything a pass saves: both regions' rows and states, every fix's evidence and matched flag.
    struct Saved: Equatable {
        var south: DrivingFixtures.ModeRows
        var north: DrivingFixtures.ModeRows
        var rides: [UUID: Int]
        var matched: [UUID: Bool]

        func differences(from other: Saved) -> [String] {
            var found: [String] = []
            if !DrivingFixtures.same(south, other.south) { found.append("region 1 rows") }
            if !DrivingFixtures.same(north, other.north) {
                found.append(north.state != other.north.state ? "region 2 state \(String(describing: north.state)) vs \(String(describing: other.north.state))" : "region 2 rows")
            }
            if rides != other.rides { found.append("evidence on \(rides.filter { other.rides[$0.key] != $0.value }.count) fixes") }
            if matched != other.matched { found.append("flags on \(matched.filter { other.matched[$0.key] != $0.value }.count) fixes") }
            return found
        }
    }

    static func saved(_ container: ModelContainer) throws -> Saved {
        let points = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>())
        return Saved(
            south: try DrivingFixtures.rows(container, region: 1),
            north: try DrivingFixtures.rows(container, region: 2),
            rides: Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0.ride.rawValue) }),
            matched: Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0.isMatched) })
        )
    }
}

/// The matcher loop as `main` had it before #251 PR B2 (`BlockMatcher.matchByDay` at 4a04945): one call over
/// all of `points`, both of every fix's snapped positions computed whether or not a leg needs them, and every
/// sample of a leg looked up on its own with `StreetGrid.nearestSegment` (a driven sample's freeway
/// preference a second lookup). The oracle the windowed matcher and the leg lookups are held to. A driven
/// sample's lookups check its leg's direction as the matcher's do (#278); with `directionCheck: false` they
/// do not, which is the matcher before #278.
enum ReferenceMatcher {
    static func matchByDay(
        _ points: [WalkedPointSnapshot],
        grid: StreetGrid,
        activity: VehicleActivity,
        timeZone: TimeZone,
        inRegion: [Bool]?,
        filter: SegmentFilter,
        driving: BlockMatcher.DrivingFilters?,
        directionCheck: Bool = true
    ) -> BlockMatcher.MatchResult {
        guard points.count > 1 else { return BlockMatcher.MatchResult() }
        var walked = BlockMatcher.DayAccumulator(timeZone: timeZone)
        var driven = BlockMatcher.DayAccumulator(timeZone: timeZone)
        let marks = driving == nil ? nil : BlockMatcher.rideMarks(points, activity: activity)
        func snapped(_ index: Int, _ filter: SegmentFilter?) -> Coordinate? {
            guard let filter, inRegion?[index] != false else { return nil }
            return BlockMatcher.snappedPosition(of: points[index].coordinate, grid: grid, filter: filter)
        }
        var startSnapped = snapped(0, filter)
        var startDriven = snapped(0, driving?.blocks)
        for index in 1 ..< points.count {
            let start = points[index - 1], end = points[index]
            let endSnapped = snapped(index, filter)
            let endDriven = snapped(index, driving?.blocks)
            defer {
                startSnapped = endSnapped
                startDriven = endDriven
            }
            guard inRegion?[index - 1] != false, inRegion?[index] != false else { continue }
            let drives = driving != nil
            let kind = BlockMatcher.legKind(
                from: start, to: end, ride: drives ? marks!.rides[index] : .unknown,
                recovered: drives && marks!.recovered[index], drives: drives, activity: activity
            )
            switch kind {
            case .neither:
                continue
            case .walked:
                walked.day(of: end.recordedAt)
                walked.delta.meters += BlockMatcher.streetMeters(points, endingAt: index, from: startSnapped, to: endSnapped)
                BlockMatcher.credit(from: start.coordinate, to: end.coordinate, grid: grid, into: &walked.delta.masks) {
                    grid.nearestSegment(to: $0, within: BlockMatcher.matchRadiusMeters, filter: filter)
                }
            case .driven:
                guard let driving else { continue }
                driven.day(of: end.recordedAt)
                driven.delta.meters += BlockMatcher.streetMeters(points, endingAt: index, from: startDriven, to: endDriven)
                let seconds = end.recordedAt.timeIntervalSince(start.recordedAt)
                let fast = seconds > 0
                    && BlockMatcher.distance(start.coordinate, end.coordinate) / seconds > BlockMatcher.freewaySpeedMetersPerSecond
                let heading = directionCheck
                    ? BlockMatcher.drivenHeading(from: start.coordinate, to: end.coordinate) : nil
                let radius = BlockMatcher.matchRadiusMeters
                BlockMatcher.credit(from: start.coordinate, to: end.coordinate, grid: grid, into: &driven.delta.masks) { sample in
                    let nearest = grid.nearestSegment(to: sample, within: radius, filter: driving.blocks, heading: heading)
                    guard fast, let nearest, grid.roadClass(for: nearest.segment) != StreetGrid.freewayClass else { return nearest }
                    return grid.nearestSegment(
                        to: sample, within: radius, filter: driving.freeways, heading: heading
                    ) ?? nearest
                }
            }
        }
        return BlockMatcher.MatchResult(walked: walked.finish(), driven: driven.finish())
    }
}
