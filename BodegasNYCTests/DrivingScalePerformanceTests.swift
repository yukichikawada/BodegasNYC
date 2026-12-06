//
//  DrivingScalePerformanceTests.swift
//  BodegasNYCTests
//
//  #251 eng E3: a made-up long driving history, 1,000,000 fixes at the
//  recorder's thinned spacing (E2: one per 45 m above 7 m/s, 15 m below)
//  along real Los Angeles County streets and freeways, rebuilt in region 2
//  from an on-disk store as the first launch after the update would: time
//  and peak memory of the pass, with the row counts it wrote.
//
//  The generator drives one continuous random route over the file's street
//  graph (blocks joined at shared end points, preferring to go straight on,
//  never turning back unless at a dead end): 13 m/s on streets with one
//  block in ten crawled at 4 m/s (fixes 15 m apart), 29 m/s on freeways, the
//  first two legs of every trip marked walking (CoreMotion's late start) and
//  the rest automotive. Trips last 20 to 40 minutes, three a day, starting
//  where the last one ended, so the route keeps reaching new streets. The
//  days the history stands for are printed.
//
//  Opt-in (`TEST_RUNNER_BODEGAS_PERF_TESTS=1`, or
//  `TEST_RUNNER_BODEGAS_SCALE_TESTS=1` for this alone); it takes minutes in
//  Debug. The bar (60 s, 300 MB) is the owner's phone in Release; this test
//  only reports, and asserts what a rebuild must leave (a state, driven rows).
//
//  protects=E3's measurement: the rebuild of a long made-up driving history
//  is timed and its peak footprint reported, stage by stage (#251 PR B2), so
//  the 60 s / 300 MB bar can be judged; then one late fix a year back, whose
//  pass must rebuild days, not the region (E3's required follow-up);
//  fails_when=the rebuild fails or credits nothing (no state, no driven row),
//  or the late fix rebuilds the region whole or stays unmatched; no_claim=device timings (simulator, Debug: matching runs far
//  slower at -Onone than in Release); a random route is not a person's
//  driving (real repeats would give fewer rows).
//

import Foundation
import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class DrivingScalePerformanceTests: XCTestCase {
    private typealias F = StreetFixtures
    private typealias R = RegionFixtures

    private func skipUnlessMeasurable() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_PERF_TESTS"] == "1" || environment["BODEGAS_SCALE_TESTS"] == "1",
            "set TEST_RUNNER_BODEGAS_PERF_TESTS=1 (or _SCALE_TESTS=1, this alone) to measure"
        )
    }

    /// The grid's blocks keyed by their end points (rounded to about 1 m).
    private struct Graph {
        struct Key: Hashable { let lat: Int32, lon: Int32 }
        var ends: [Key: [Int]] = [:]
        var lines: [[Coordinate]] = []

        init(_ grid: StreetGrid) {
            lines = (0 ..< grid.segmentCount).map { grid.polyline(for: $0) }
            for (index, line) in lines.enumerated() {
                ends[Self.key(line[0]), default: []].append(index)
                ends[Self.key(line[line.count - 1]), default: []].append(index)
            }
        }

        static func key(_ point: Coordinate) -> Key {
            Key(lat: Int32((point.latitude * 100_000).rounded()), lon: Int32((point.longitude * 100_000).rounded()))
        }
    }

    private static func bearing(_ from: Coordinate, _ to: Coordinate) -> Double {
        atan2(to.latitude - from.latitude, (to.longitude - from.longitude) * cos(from.latitude * .pi / 180))
    }

    /// `count` fixes along a random route over `grid` (see the header), from `start`.
    private static func drives(count: Int, grid: StreetGrid, start: Date) -> (fixes: [WalkedPointSnapshot], days: Int) {
        var rng = SplitMix(state: 251)
        let graph = Graph(grid)
        var fixes: [WalkedPointSnapshot] = []
        fixes.reserveCapacity(count)
        var block = Int.random(in: 0 ..< grid.segmentCount, using: &rng)
        var line = graph.lines[block]
        var day = 0
        while fixes.count < count {
            for trip in 0 ..< 3 where fixes.count < count {
                var time = start.addingTimeInterval(Double(day) * 86_400 + [8.0, 13, 18][trip] * 3_600)
                let end = time.addingTimeInterval(Double.random(in: 1_200 ... 2_400, using: &rng))
                var legs = 0
                var sinceFix = 0.0
                var last = line[0]
                while time < end, fixes.count < count {
                    let freeway = grid.roadClass(for: block) == StreetGrid.freewayClass
                    let crawl = !freeway && Int.random(in: 0 ..< 10, using: &rng) == 0
                    let speed = freeway ? 29.0 : crawl ? 4 : 13
                    let spacing = speed > 7 ? 45.0 : 15
                    for point in line.dropFirst() {
                        var from = last
                        var remaining = BlockMatcher.distance(from, point)
                        while sinceFix + remaining >= spacing {
                            let step = spacing - sinceFix
                            let fraction = step / remaining
                            from = Coordinate(
                                latitude: from.latitude + (point.latitude - from.latitude) * fraction,
                                longitude: from.longitude + (point.longitude - from.longitude) * fraction
                            )
                            remaining -= step
                            time = time.addingTimeInterval(step / speed)
                            sinceFix = 0
                            legs += 1
                            fixes.append(WalkedPointSnapshot(coordinate: from, recordedAt: time, ride: legs <= 2 ? .walking : .automotive))
                        }
                        sinceFix += remaining
                        time = time.addingTimeInterval(remaining / speed)
                        last = point
                    }
                    // The next block: straight on where it can, never back unless at a dead end.
                    let node = Graph.key(last)
                    let heading = bearing(line[line.count - 2], last)
                    let next = (graph.ends[node] ?? []).filter { $0 != block }.map { index -> (Int, [Coordinate], Double) in
                        var candidate = graph.lines[index]
                        if Graph.key(candidate[0]) != node { candidate.reverse() }
                        var turn = abs(bearing(candidate[0], candidate[1]) - heading)
                        if turn > .pi { turn = 2 * .pi - turn }
                        return (index, candidate, turn)
                    }
                    if next.isEmpty {
                        line.reverse()
                    } else {
                        let straight = next.min { $0.2 < $1.2 }!
                        let pick = Int.random(in: 0 ..< 10, using: &rng) < 6 ? straight : next.randomElement(using: &rng)!
                        block = pick.0
                        line = pick.1
                    }
                }
            }
            day += 1
        }
        return (fixes, day)
    }

    /// The history's size: `TEST_RUNNER_BODEGAS_SCALE_FIXES` (#251 PR B2:
    /// 100,000 and 250,000 for the stage tables), 1,000,000 by default.
    static var fixCount: Int {
        ProcessInfo.processInfo.environment["BODEGAS_SCALE_FIXES"].flatMap(Int.init) ?? 1_000_000
    }

    func testRebuildingAMillionDrivenFixes() async throws {
        try skipUnlessMeasurable()
        let clock = ContinuousClock()
        var began = clock.now
        let grid = try StreetGridLoader.shared.grid(for: Region.lancaster.id)
        let gridLoad = clock.now - began
        began = clock.now
        let (fixes, days) = Self.drives(count: Self.fixCount, grid: grid, start: F.baseDate)
        let generated = clock.now - began
        let kilometres = zip(fixes, fixes.dropFirst()).reduce(0.0) { $0 + BlockMatcher.distance($1.0.coordinate, $1.1.coordinate) } / 1_000

        let directory = URL.temporaryDirectory.appending(path: "DrivingScale-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var report = ""
        do {
            let container = try ModelContainer(
                for: Schema(StreetsWalkedSchema.models),
                configurations: ModelConfiguration(url: directory.appending(path: "walks.store"))
            )
            began = clock.now
            for start in stride(from: 0, to: fixes.count, by: 50_000) {
                let context = WalkedBlockStore.makeContext(container)
                for fix in fixes[start ..< min(start + 50_000, fixes.count)] {
                    let point = WalkedPoint(
                        id: fix.id, latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude, recordedAt: fix.recordedAt
                    )
                    point.ride = fix.ride
                    context.insert(point)
                }
                try context.save()
            }
            let seeded = clock.now - began
            let actor = R.shippedActor(container, loader: StreetGridLoader { id in
                id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id)
            })
            let settle = await PeakFootprint.settle()
            let meter = ScaleStageMeter()
            began = clock.now
            let outcome = await actor.catchUp()
            let rebuild = clock.now - began
            let (stages, peak) = meter.stop()
            if case .failed(let message) = outcome { XCTFail("the rebuild failed: \(message)") }
            let rows = try DrivingFixtures.rows(container, region: 2)
            XCTAssertNotNil(rows.state)
            XCTAssertFalse(rows.blocks(.driving).isEmpty)
            report = "E3: \(fixes.count) fixes, \(days) days (3 trips of 20 to 40 min a day), \(Int(kilometres)) km; "
                + "grid load \(gridLoad), generated in \(generated), seeded in \(seeded); "
                + "rebuild \(rebuild), peak +\(peak / 1_000_000) MB over \(settle.footprint / 1_000_000) MB settled; "
                + "rows: \(rows.blocks(.driving).count) driven blocks (\(rows.walked(.driving).count) at 6 of 10), "
                + "\(rows.blocks(.walking).count) walked blocks, \(rows.dayBlocks.count) day blocks, \(rows.days.count) days"
                + "\nstages:\n" + ScaleStageMeter.table(stages)
            report += "\n" + (try await Self.lateFix(fixes, days: days, actor: actor, container: container))
        }
        if ProcessInfo.processInfo.environment["BODEGAS_SCALE_SPLIT"] == "1" {
            report += "\n" + Self.matcherSplit(fixes, grid: grid)
        }
        print(report)
        XCTContext.runActivity(named: report) { _ in }
    }

    /// #251 PR B2 (eng E3): one late fix a year back (or half way, in a shorter history), 5 m off the fix it
    /// follows by a second and marked automotive, then a pass: its time, footprint and the days it rebuilt.
    private static func lateFix(
        _ fixes: [WalkedPointSnapshot], days: Int, actor: BlockMatchingActor, container: ModelContainer
    ) async throws -> String {
        let target = F.baseDate.addingTimeInterval(Double(min(365, days / 2)) * 86_400 + 13 * 3_600 + 600)
        let index = fixes.firstIndex { $0.recordedAt >= target } ?? fixes.count / 2
        let after = fixes[index]
        let late = WalkedPoint(
            latitude: after.coordinate.latitude + 5 / StreetGrid.metersPerDegreeLatitude,
            longitude: after.coordinate.longitude, recordedAt: after.recordedAt.addingTimeInterval(0.5)
        )
        late.ride = .automotive
        let context = WalkedBlockStore.makeContext(container)
        context.insert(late)
        try context.save()
        let settle = await PeakFootprint.settle()
        let meter = ScaleStageMeter()
        let clock = ContinuousClock()
        let began = clock.now
        let outcome = await actor.catchUp()
        let elapsed = clock.now - began
        let (stages, peak) = meter.stop()
        if case .failed(let message) = outcome { XCTFail("the late pass failed: \(message)") }
        let scoped = await actor.scopedRebuilds(regionID: 2)
        XCTAssertEqual(scoped.count, 1, "the late fix rebuilt days, not the region")
        let unmatched = try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>(predicate: #Predicate { !$0.isMatched }))
        XCTAssertEqual(unmatched, 0)
        return "late fix at \(after.recordedAt): pass \(elapsed), peak +\(peak / 1_000_000) MB over "
            + "\(settle.footprint / 1_000_000) MB settled; days rebuilt \(scoped.last.map { $0.map(\.value).sorted() } ?? [])"
            + "\nstages:\n" + ScaleStageMeter.table(stages)
    }

    /// The matcher's time on `fixes` in memory, split (#251 PR B2): walking
    /// alone, both modes, and the snaps alone (each fix once per mode).
    private static func matcherSplit(_ generated: [WalkedPointSnapshot], grid: StreetGrid) -> String {
        // History order, as the store reads it (the generator's trips can overlap in time).
        let fixes = generated.sorted(by: WalkedPointSnapshot.sortsBefore)
        let clock = ContinuousClock()
        let region = Region.lancaster
        let walking = SegmentFilter.walking(in: region)
        let driving = BlockMatcher.DrivingFilters(region: region)
        var began = clock.now
        _ = BlockMatcher.matchByDay(fixes, grid: grid, timeZone: region.timeZone, filter: walking, driving: nil)
        let walkOnly = clock.now - began
        began = clock.now
        _ = BlockMatcher.matchByDay(fixes, grid: grid, timeZone: region.timeZone, filter: walking, driving: driving)
        let both = clock.now - began
        began = clock.now
        var hits = 0
        for fix in fixes {
            if BlockMatcher.snappedPosition(of: fix.coordinate, grid: grid, filter: walking) != nil { hits += 1 }
            if let driving, BlockMatcher.snappedPosition(of: fix.coordinate, grid: grid, filter: driving.blocks) != nil {
                hits += 1
            }
        }
        let snaps = clock.now - began
        return "matcher in memory: walking only \(walkOnly), both modes \(both), fix snaps alone \(snaps) (\(hits) hits)"
    }
}
