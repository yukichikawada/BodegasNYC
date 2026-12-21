import Darwin
import Foundation

// The matcher's time on a made-up driving history, with the app's matcher and
// street grid code built optimized (-O) for this Mac (#251 PR B2): a stand-in
// for a Release build, not a phone measurement. The history is the one
// `DrivingScalePerformanceTests` generates (same route rules and seed). For
// each size it times `BlockMatcher.matchByDay` for region 2 (both modes, as a
// rebuild runs it) and the loop as `main` had it before PR B2 (`reference`),
// and checks the two agree. The fixes are sorted into history order first.
// Usage: scripts/measure-matcher.sh [--bay] [fixes ...]   (default 100000 250000 1000000)

func seconds(_ duration: Duration) -> String {
    let parts = duration.components
    return String(format: "%.2f s", Double(parts.seconds) + Double(parts.attoseconds) * 1e-18)
}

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

struct Graph {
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

func bearing(_ from: Coordinate, _ to: Coordinate) -> Double {
    atan2(to.latitude - from.latitude, (to.longitude - from.longitude) * cos(from.latitude * .pi / 180))
}

/// `DrivingScalePerformanceTests.drives`, unchanged.
func drives(count: Int, grid: StreetGrid, start: Date) -> [WalkedPointSnapshot] {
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
    return fixes
}

/// The loop as `main` had it at 4a04945 (as `BodegasNYCTests/RebuildScaleTestSupport.swift`'s `ReferenceMatcher`);
/// with `legLookups`, its samples looked up through PR B2's per-leg lookups instead (everything else as
/// `main`), so the lookups' own cost shows.
func reference(
    _ points: [WalkedPointSnapshot], grid: StreetGrid, timeZone: TimeZone, inRegion: [Bool],
    filter: SegmentFilter, driving: BlockMatcher.DrivingFilters, legLookups: Bool = false
) -> BlockMatcher.MatchResult {
    let activity = VehicleActivity.unavailable
    var walked = BlockMatcher.DayAccumulator(timeZone: timeZone)
    var driven = BlockMatcher.DayAccumulator(timeZone: timeZone)
    let marks = BlockMatcher.rideMarks(points, activity: activity)
    func snapped(_ index: Int, _ filter: SegmentFilter) -> Coordinate? {
        guard inRegion[index] else { return nil }
        return BlockMatcher.snappedPosition(of: points[index].coordinate, grid: grid, filter: filter)
    }
    var startSnapped = snapped(0, filter)
    var startDriven = snapped(0, driving.blocks)
    for index in 1 ..< points.count {
        let start = points[index - 1], end = points[index]
        let endSnapped = snapped(index, filter)
        let endDriven = snapped(index, driving.blocks)
        defer {
            startSnapped = endSnapped
            startDriven = endDriven
        }
        guard inRegion[index - 1], inRegion[index] else { continue }
        let kind = BlockMatcher.legKind(
            from: start, to: end, ride: marks.rides[index], recovered: marks.recovered[index], drives: true, activity: activity
        )
        switch kind {
        case .neither:
            continue
        case .walked:
            walked.day(of: end.recordedAt)
            walked.delta.meters += BlockMatcher.streetMeters(points, endingAt: index, from: startSnapped, to: endSnapped)
            if legLookups {
                BlockMatcher.creditLeg(from: start.coordinate, to: end.coordinate, grid: grid, filter: filter, into: &walked.delta.masks)
            } else {
                BlockMatcher.credit(from: start.coordinate, to: end.coordinate, grid: grid, into: &walked.delta.masks) {
                    grid.nearestSegment(to: $0, within: BlockMatcher.matchRadiusMeters, filter: filter)
                }
            }
        case .driven:
            driven.day(of: end.recordedAt)
            driven.delta.meters += BlockMatcher.streetMeters(points, endingAt: index, from: startDriven, to: endDriven)
            let seconds = end.recordedAt.timeIntervalSince(start.recordedAt)
            let fast = seconds > 0
                && BlockMatcher.distance(start.coordinate, end.coordinate) / seconds > BlockMatcher.freewaySpeedMetersPerSecond
            if legLookups {
                BlockMatcher.creditDrivenLeg(
                    from: start.coordinate, to: end.coordinate, grid: grid, filters: driving, prefersFreeway: fast,
                    into: &driven.delta.masks
                )
                continue
            }
            // A driven sample's lookups check its leg's direction, as the matcher's do (#278).
            let heading = BlockMatcher.drivenHeading(from: start.coordinate, to: end.coordinate)
            let radius = BlockMatcher.matchRadiusMeters
            BlockMatcher.credit(from: start.coordinate, to: end.coordinate, grid: grid, into: &driven.delta.masks) { sample in
                let nearest = grid.nearestSegment(to: sample, within: radius, filter: driving.blocks, heading: heading)
                guard fast, let nearest, grid.roadClass(for: nearest.segment) != StreetGrid.freewayClass else { return nearest }
                let freeway = grid.nearestSegment(to: sample, within: radius, filter: driving.freeways, heading: heading)
                return freeway ?? nearest
            }
        }
    }
    return BlockMatcher.MatchResult(walked: walked.finish(), driven: driven.finish())
}

let clock = ContinuousClock()
// `--bay` (#252 PR B): region 3, the Bay Area's file, instead of region 2.
let bay = CommandLine.arguments.contains("--bay")
let region = bay
    ? Region(
        id: 3, streetFile: "bay-area-streets", timeZone: TimeZone(identifier: "America/Los_Angeles")!,
        bounds: RegionBounds(minLatitude: 36.9073, maxLatitude: 38.1097, minLongitude: -122.5292, maxLongitude: -121.1996),
        areas: [1, 2, 3].map { Area(code: $0, modes: [.walking, .driving]) }
    )
    : Region(
        id: 2, streetFile: "la-county-streets", timeZone: TimeZone(identifier: "America/Los_Angeles")!,
        bounds: RegionBounds(minLatitude: 32.7962, maxLatitude: 34.8333, minLongitude: -118.9546, maxLongitude: -117.6396),
        areas: [Area(code: 1, modes: [.walking, .driving]), Area(code: 2, modes: [.walking, .driving])]
    )
let data = try Data(contentsOf: URL(filePath: "BodegasNYC/Resources/\(region.streetFile).bin"), options: .mappedIfSafe)
let grid = try StreetGrid(data: data)
print("region \(region.id), \(region.streetFile).bin")
let walking = SegmentFilter.walking(in: region)
let driving = BlockMatcher.DrivingFilters(region: region)!
let sizes = CommandLine.arguments.dropFirst().compactMap { Int($0) }
for size in sizes.isEmpty ? [100_000, 250_000, 1_000_000] : sizes {
    // History order, as the store reads it: a trip that runs past the next one's start leaves the
    // generator's output out of time order.
    let fixes = drives(count: size, grid: grid, start: Date(timeIntervalSince1970: 1_800_000_000))
        .sorted(by: WalkedPointSnapshot.sortsBefore)
    let inRegion = fixes.map { region.bounds.contains($0.coordinate) }
    // Three runs of each, interleaved; medians.
    var times: [[Duration]] = [[], [], []]
    var results: [BlockMatcher.MatchResult] = []
    for _ in 0 ..< 3 {
        for variant in 0 ..< 3 {
            let start = clock.now
            let result = switch variant {
            case 0: BlockMatcher.matchByDay(
                fixes, grid: grid, timeZone: region.timeZone, inRegion: inRegion, filter: walking, driving: driving
            )
            default: reference(
                fixes, grid: grid, timeZone: region.timeZone, inRegion: inRegion, filter: walking, driving: driving,
                legLookups: variant == 2
            )
            }
            times[variant].append(clock.now - start)
            results.append(result)
        }
    }
    let medians = times.map { seconds($0.sorted()[1]) }
    print("\(size) fixes: matchByDay \(medians[0]); main's loop \(medians[1]); main's loop with leg lookups "
        + "\(medians[2]); \(results[0].driven.masks.count) driven blocks, \(results[0].driven.days.count) days; "
        + "same result: \(results.allSatisfy { $0 == results[0] })")
}
