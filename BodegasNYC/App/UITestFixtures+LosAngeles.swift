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

    static var setsMapSpan: Bool { isEnabled && CommandLine.arguments.contains(mapSpanArgument) }

    static let mapSpan: Double = {
        let arguments = CommandLine.arguments
        guard isEnabled, let flag = arguments.firstIndex(of: mapSpanArgument), flag + 1 < arguments.count,
              let span = Double(arguments[flag + 1]) else { return 0.2 }
        return span
    }()

    /// The fixture's streets, worked out once per launch.
    static let losAngelesPlan: LosAngelesFixturePlan? = {
        guard isEnabled, let grid = try? StreetGridLoader.shared.grid(for: Region.lancaster.id) else { return nil }
        return LosAngelesFixturePlan(grid: grid)
    }()

    /// The corner's coordinate under `-UITestMapOnLosAngelesCorner`.
    static let losAngelesCornerCenter: Coordinate? = {
        guard isEnabled, CommandLine.arguments.contains(mapOnCornerArgument), let plan = losAngelesPlan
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
    /// drives the third street. Each street runs straight on from the corner
    /// for up to 5 km, so the stripes read at every band (DS3.9). Empty without `-UITestLosAngeles` or the
    /// file.
    static func losAngelesFixture(now: Date) -> [WalkedPointSnapshot] {
        guard seedsLosAngeles, let plan = losAngelesPlan else { return [] }
        return trips(plan, zone: Region.lancaster.timeZone, now: now)
    }

    /// `plan`'s walk, drives and both day at noon in `zone` on
    /// `losAngelesDayOffsets` (the Bay Area's fixture too, #252 PR B).
    static func trips(_ plan: LosAngelesFixturePlan, zone: TimeZone, now: Date) -> [WalkedPointSnapshot] {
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
/// order) where at least three street blocks of 60 to 250 m meet and three
/// of them continue straight on for at least 3 km each; those three streets
/// (walked, driven, both), each chained straight on to at most 5 km; and the
/// first blocks of the 14 that lie in Lancaster. The Bay Area's fixture
/// (#252 PR B) is the same plan in San Francisco with US 101.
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

    init?(grid: StreetGrid, area: UInt8 = Area.lancaster.code, routeID: UInt16 = 14) {
        var ends: [End: [Int]] = [:]
        var order: [End] = []
        for index in 0 ..< grid.segmentCount
        where grid.areaCode(for: index) == area && grid.roadClass(for: index) == StreetGrid.streetClass {
            let line = grid.polyline(for: index)
            for point in [line[0], line[line.count - 1]] {
                let end = End(point)
                if ends[end] == nil { order.append(end) }
                ends[end, default: []].append(index)
            }
        }
        func usable(_ index: Int) -> Bool { (60 ... 250).contains(grid.length(of: index)) }
        func path(_ start: Int, from node: End) -> (coordinates: [Coordinate], meters: Double) {
            var coordinates: [Coordinate] = []
            var meters = 0.0
            var block = start
            var here = node
            var seen: Set<Int> = []
            while meters < 5_000 {
                seen.insert(block)
                var line = grid.polyline(for: block)
                if End(line[0]) != here { line.reverse() }
                coordinates += coordinates.isEmpty ? line : Array(line.dropFirst())
                meters += grid.length(of: block)
                here = End(line[line.count - 1])
                let candidates = (ends[here] ?? []).filter { !seen.contains($0) }
                guard let next = Self.straightest(after: line, among: candidates, grid: grid, at: here) else { break }
                block = next
            }
            return (coordinates, meters)
        }
        // The corner whose third-longest street is longest (first in block
        // order on a tie): the three streets are as long as Lancaster allows.
        var found: (node: End, paths: [[Coordinate]], shortest: Double)?
        for node in order where (ends[node] ?? []).filter(usable).count >= 3 {
            let streets = (ends[node] ?? []).filter(usable).map { path($0, from: node) }
                .sorted { $0.meters > $1.meters }.prefix(3)
            let shortest = streets.last?.meters ?? 0
            if shortest > (found?.shortest ?? 0) { found = (node, streets.map(\.coordinates), shortest) }
            if shortest >= 5_000 { break }
        }
        guard let found else { return nil }
        fputs("UITestLosAngelesStreets shortest of three \(Int(found.shortest)) m\n", stderr)
        corner = found.paths[0][0]
        walked = found.paths[0]
        driven = found.paths[1]
        both = found.paths[2]
        let fourteen: [UInt32] = grid.routes.first(where: { $0.id == routeID })?.physicalIDs ?? []
        freeway = fourteen.compactMap { grid.index(ofPhysicalID: $0) }
            .filter { grid.areaCode(for: $0) == area }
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
