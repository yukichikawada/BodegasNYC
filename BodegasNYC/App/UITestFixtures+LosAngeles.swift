#if DEBUG
import Foundation

// Los Angeles County walks and drives for `BodegasNYCUITests` and the design
// review's checks on real tiles (#251 PR C, DS1, DS3.9).
nonisolated extension UITestFixtures {
    /// `-UITestLosAngeles` (with `-UITestFixtures`): the in-memory store also
    /// holds `losAngelesFixture`: walked, driven and walked-and-driven
    /// Lancaster streets meeting at one corner, a drive along the 14, and a
    /// calendar with a walk-only, a drive-only and a both day.
    static let losAngelesArgument = "-UITestLosAngeles"
    /// `-UITestMapOnLosAngelesCorner`: the map opens on the fixture's corner
    /// (as `-UITestMapCenter` would), for the tile checks.
    static let mapOnCornerArgument = "-UITestMapOnLosAngelesCorner"
    /// `-UITestMapSpan <degrees>`: the launch camera's span with a fixture
    /// centre (default 0.2), so a check can open at one of the four bands.
    static let mapSpanArgument = "-UITestMapSpan"
    /// `-UITestMotionDenied`: Motion & Fitness reads denied (#251 DS3.6).
    static let motionDeniedArgument = "-UITestMotionDenied"

    static var seedsLosAngeles: Bool {
        isEnabled && CommandLine.arguments.contains(losAngelesArgument)
    }

    static var deniesMotion: Bool {
        isEnabled && CommandLine.arguments.contains(motionDeniedArgument)
    }

    static let mapSpan: Double = {
        let arguments = CommandLine.arguments
        guard isEnabled, let flag = arguments.firstIndex(of: mapSpanArgument), flag + 1 < arguments.count,
              let span = Double(arguments[flag + 1]) else { return 0.2 }
        return span
    }()

    /// The corner's coordinate under `-UITestMapOnLosAngelesCorner`.
    static let losAngelesCornerCenter: Coordinate? = {
        guard isEnabled, CommandLine.arguments.contains(mapOnCornerArgument),
              let grid = try? StreetGridLoader.shared.grid(for: Region.lancaster.id),
              let plan = LosAngelesFixturePlan(grid: grid)
        else { return nil }
        // For the tile checks' location dot (`simctl location set`).
        fputs("UITestLosAngelesCorner \(plan.corner.latitude),\(plan.corner.longitude)\n", stderr)
        return plan.corner
    }()

    /// The walk-day offsets before today: a walk-only day, a drive-only day
    /// and a day with both (DS3.4).
    static let losAngelesDayOffsets = (walkOnly: 3, driveOnly: 2, both: 1)

    /// The fixture's fixes, at noon Los Angeles time on each day: day one
    /// walks the walked street; day two drives the driven street at 12 m/s
    /// and the 14 at 29 m/s, every fix marked automotive; day three walks and
    /// drives the third street. Each street is up to 4 blocks chained
    /// straight on from the corner. Empty without `-UITestLosAngeles` or the
    /// file.
    static func losAngelesFixture(now: Date) -> [WalkedPointSnapshot] {
        guard seedsLosAngeles,
              let grid = try? StreetGridLoader.shared.grid(for: Region.lancaster.id),
              let plan = LosAngelesFixturePlan(grid: grid)
        else { return [] }
        let zone = Region.lancaster.timeZone
        let today = WalkedDayKey(date: now, in: zone)
        func noon(_ offset: Int) -> Date { today.advanced(by: -offset, in: zone).noon(in: zone) }
        var fixes: [WalkedPointSnapshot] = []
        func add(_ path: [Coordinate], from start: Date, speed: Double, ride: RideEvidence) -> Date {
            let timed = timedPath(path, speed: speed, spacing: speed < 3 ? 10 : speed * 2)
            fixes += timed.map {
                WalkedPointSnapshot(coordinate: $0.0, recordedAt: start.addingTimeInterval($0.1), ride: ride)
            }
            // The next trip starts past the 20 min gap rule.
            return start.addingTimeInterval((timed.last?.1 ?? 0) + 30 * 60)
        }
        _ = add(plan.walked, from: noon(losAngelesDayOffsets.walkOnly), speed: 1.4, ride: .unknown)
        var start = noon(losAngelesDayOffsets.driveOnly)
        start = add(plan.driven, from: start, speed: 12, ride: .automotive)
        for block in plan.freeway {
            start = add(block, from: start, speed: 29, ride: .automotive)
        }
        start = noon(losAngelesDayOffsets.both)
        start = add(plan.both, from: start, speed: 1.4, ride: .unknown)
        _ = add(plan.both, from: start, speed: 12, ride: .automotive)
        return fixes
    }

    /// `path` resampled at most `spacing` metres apart and timed at `speed`.
    private static func timedPath(
        _ path: [Coordinate], speed: Double, spacing: Double
    ) -> [(Coordinate, TimeInterval)] {
        guard let first = path.first else { return [] }
        var points = [first]
        for (start, end) in zip(path, path.dropFirst()) {
            let steps = max(1, Int((BlockMatcher.distance(start, end) / spacing).rounded(.up)))
            for step in 1 ... steps {
                let fraction = Double(step) / Double(steps)
                points.append(Coordinate(
                    latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                    longitude: start.longitude + (end.longitude - start.longitude) * fraction
                ))
            }
        }
        var elapsed: TimeInterval = 0
        var timed: [(Coordinate, TimeInterval)] = []
        for (offset, point) in points.enumerated() {
            if offset > 0 { elapsed += BlockMatcher.distance(points[offset - 1], point) / speed }
            timed.append((point, elapsed))
        }
        return timed
    }
}

/// Where the Los Angeles fixture goes: the first Lancaster corner (by block
/// order) where at least three street blocks of 60 to 250 m meet, three
/// streets leaving it (walked, driven, both), each chained straight on for
/// up to 4 blocks, and the first blocks of the 14 that lie in Lancaster.
nonisolated struct LosAngelesFixturePlan {
    let corner: Coordinate
    let walked: [Coordinate]
    let driven: [Coordinate]
    let both: [Coordinate]
    /// One centreline per freeway block, each driven as its own trip.
    let freeway: [[Coordinate]]

    private struct End: Hashable {
        let latitude: Int
        let longitude: Int

        init(_ coordinate: Coordinate) {
            latitude = Int((coordinate.latitude * 100_000).rounded())
            longitude = Int((coordinate.longitude * 100_000).rounded())
        }
    }

    init?(grid: StreetGrid) {
        let lancaster = Area.lancaster.code
        var ends: [End: [Int]] = [:]
        var order: [End] = []
        for index in 0 ..< grid.segmentCount
        where grid.areaCode(for: index) == lancaster && grid.roadClass(for: index) == StreetGrid.streetClass {
            let line = grid.polyline(for: index)
            for point in [line[0], line[line.count - 1]] {
                let end = End(point)
                if ends[end] == nil { order.append(end) }
                ends[end, default: []].append(index)
            }
        }
        func usable(_ index: Int) -> Bool { (60 ... 250).contains(grid.length(of: index)) }
        guard let node = order.first(where: { (ends[$0] ?? []).filter(usable).count >= 3 }) else { return nil }
        let first = Array((ends[node] ?? []).filter(usable).prefix(3))
        func path(_ start: Int) -> [Coordinate] {
            var coordinates: [Coordinate] = []
            var block = start
            var here = node
            var seen: Set<Int> = []
            for _ in 0 ..< 4 {
                seen.insert(block)
                var line = grid.polyline(for: block)
                if End(line[0]) != here { line.reverse() }
                coordinates += coordinates.isEmpty ? line : Array(line.dropFirst())
                here = End(line[line.count - 1])
                let candidates = (ends[here] ?? []).filter { !seen.contains($0) }
                guard let next = Self.straightest(after: line, among: candidates, grid: grid, at: here) else { break }
                block = next
            }
            return coordinates
        }
        let line = grid.polyline(for: first[0])
        corner = End(line[0]) == node ? line[0] : line[line.count - 1]
        walked = path(first[0])
        driven = path(first[1])
        both = path(first[2])
        let fourteen: [UInt32] = grid.routes.first(where: { $0.id == 14 })?.physicalIDs ?? []
        freeway = fourteen.compactMap { grid.index(ofPhysicalID: $0) }
            .filter { grid.areaCode(for: $0) == lancaster }
            .prefix(6)
            .map { grid.polyline(for: $0) }
    }

    /// The block leaving `at` that turns least from the end of `line`,
    /// within 30 degrees, if any.
    private static func straightest(
        after line: [Coordinate], among candidates: [Int], grid: StreetGrid, at node: End
    ) -> Int? {
        guard line.count >= 2 else { return nil }
        let (end, before) = (line[line.count - 1], line[line.count - 2])
        let scale = cos(end.latitude * .pi / 180)
        let arriving = ((end.longitude - before.longitude) * scale, end.latitude - before.latitude)
        var best: (index: Int, cosine: Double)?
        for candidate in candidates {
            var next = grid.polyline(for: candidate)
            if End(next[0]) != node { next.reverse() }
            guard next.count >= 2 else { continue }
            let leaving = ((next[1].longitude - next[0].longitude) * scale, next[1].latitude - next[0].latitude)
            let lengths = (arriving.0 * arriving.0 + arriving.1 * arriving.1).squareRoot()
                * (leaving.0 * leaving.0 + leaving.1 * leaving.1).squareRoot()
            guard lengths > 0 else { continue }
            let cosine = (arriving.0 * leaving.0 + arriving.1 * leaving.1) / lengths
            if cosine > cos(30 * Double.pi / 180), cosine > (best?.cosine ?? -2) { best = (candidate, cosine) }
        }
        return best?.index
    }
}

/// Motion & Fitness denied, for `-UITestMotionDenied` (#251 DS3.6): no
/// ride is ever known, as on a phone with it off.
nonisolated struct UITestDeniedMotionProvider: MotionActivityProviding {
    var authorization: MotionAuthorization { .denied }
    func requestAuthorization() async {}
    func vehicleActivity(from start: Date, to end: Date) async -> VehicleActivity { .unavailable }
}
#endif
