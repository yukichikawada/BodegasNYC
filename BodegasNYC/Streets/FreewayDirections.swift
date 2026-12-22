import Foundation

/// The way a freeway is signed.
nonisolated enum CompassDirection: UInt8, Sendable, Hashable, CaseIterable {
    case north = 0, east = 1, south = 2, west = 3

    var opposite: CompassDirection {
        switch self {
        case .north: .south
        case .east: .west
        case .south: .north
        case .west: .east
        }
    }
}

/// What the street file does not say of its freeways (#280 PR 0): which
/// blocks are side roadways and which main lanes, for every route, and which
/// way each block's traffic runs, for the routes that have it. Read from the sidecar
/// beside a region's street file (`la-county-directions.bin`), which
/// `scripts/build-region-streets.py` writes with the street file and
/// `scripts/freeway_directions.py` derives and lays out.
///
/// Optional data: the street file says nothing of direction, so its dataset
/// stamp, and everything saved under it, does not depend on this. The sidecar
/// names the stamp it was made with, and one made with another street file is
/// refused whole. A route has no directions when too little of it could be
/// told apart (under 98% of its length, or its two directions over 10%
/// apart), and a route's few untold blocks are in neither direction.
nonisolated struct FreewayDirections: Sendable, Equatable {
    /// Each way a sidecar is refused.
    nonisolated enum LoadError: Error, Equatable {
        case badMagic
        case unsupportedVersion(UInt16)
        case truncated
        /// Bytes left over after the last route.
        case countMismatch
        /// Made with a street file of another stamp.
        case stampMismatch(UInt32)
        case regionMismatch(Int)
        /// A route the grid does not have, or listed twice, or left out.
        case badRoute(UInt16)
        /// Neither none nor two opposite directions, or one with no block.
        case badDirections(route: UInt16)
        /// A block that is not in the route, or is listed twice.
        case badBlock(route: UInt16, block: UInt32)
        /// Every block is a side roadway, which leaves nothing to count.
        case noMainLanes(route: UInt16)
    }

    /// One direction of a route.
    nonisolated struct Direction: Sendable, Equatable {
        let compass: CompassDirection
        /// Ascending.
        let physicalIDs: [UInt32]
        /// Its blocks' lengths, summed (`StreetGrid.length(of:)`).
        let meters: Double
    }

    /// One of the grid's routes.
    nonisolated struct Route: Sendable, Equatable, Identifiable {
        /// The route's number (405), as `StreetGrid.Route.id`.
        let id: UInt16
        let name: String
        /// Two, opposite, by compass code; empty for a route without
        /// direction data.
        let directions: [Direction]
        /// The route's blocks in neither direction, ascending.
        let undirectedIDs: [UInt32]
        /// Its side roadways, ascending: a busway, truck or local lanes
        /// beside the main ones (#280 D6). In a direction too, where told.
        let auxiliaryIDs: [UInt32]
        /// Every other block, ascending: what a freeway milestone counts.
        let mainLaneIDs: [UInt32]
        /// The main lanes' length, both ways; more than 0.
        let mainLaneMeters: Double

        subscript(compass: CompassDirection) -> Direction? {
            directions.first { $0.compass == compass }
        }
    }

    /// Every route of the grid, by route id.
    let routes: [Route]

    func route(id: UInt16) -> Route? {
        routes.first { $0.id == id }
    }

    // MARK: Loading

    /// `grid`'s directions from `region`'s bundled sidecar, or `nil` when
    /// there is none (New York City has no freeways) or it is refused: no
    /// direction data, never a guess, and a freeway's whole length counts. Call it off the main actor, once per
    /// grid.
    static func load(
        _ region: Region,
        grid: StreetGrid,
        bundle: Bundle = Bundle(for: StreetGrid.self)
    ) -> FreewayDirections? {
        guard let name = resourceName(streetFile: region.streetFile),
              let url = bundle.url(forResource: name, withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? FreewayDirections(data: data, grid: grid)
    }

    /// `x-streets` has `x-directions` beside it.
    static func resourceName(streetFile: String) -> String? {
        let suffix = "-streets"
        guard streetFile.hasSuffix(suffix) else { return nil }
        return streetFile.dropLast(suffix.count) + "-directions"
    }

    /// Parses a sidecar and checks all of it against `grid`.
    init(data: Data, grid: StreetGrid) throws {
        routes = try data.withUnsafeBytes { raw in
            var reader = SidecarReader(raw: raw)
            return try Self.readRoutes(&reader, grid: grid)
        }
    }

    private static func readRoutes(_ reader: inout SidecarReader, grid: StreetGrid) throws -> [Route] {
        for byte in "MBRD".utf8 {
            guard try reader.uint8() == byte else { throw LoadError.badMagic }
        }
        let version = try reader.uint16()
        guard version == 1 else { throw LoadError.unsupportedVersion(version) }
        let stamp = try reader.uint32()
        guard stamp == grid.datasetStamp else { throw LoadError.stampMismatch(stamp) }
        let region = Int(try reader.uint16())
        guard region == grid.regionID else { throw LoadError.regionMismatch(region) }
        let known = Dictionary(grid.routes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var routes: [Route] = []
        for _ in 0 ..< (try reader.uint16()) {
            let id = try reader.uint16()
            guard let route = known[id], !routes.contains(where: { $0.id == id }) else { throw LoadError.badRoute(id) }
            routes.append(try readRoute(&reader, of: route, grid: grid))
        }
        guard reader.isAtEnd else { throw LoadError.countMismatch }
        if let missing = known.keys.filter({ id in !routes.contains { $0.id == id } }).min() {
            throw LoadError.badRoute(missing)
        }
        return routes.sorted { $0.id < $1.id }
    }

    private static func readRoute(
        _ reader: inout SidecarReader, of route: StreetGrid.Route, grid: StreetGrid
    ) throws -> Route {
        let count = try reader.uint8()
        guard count == 0 || count == 2 else { throw LoadError.badDirections(route: route.id) }
        var left = Set(route.physicalIDs)
        var directions: [Direction] = []
        for _ in 0 ..< count {
            guard let compass = CompassDirection(rawValue: try reader.uint8()) else {
                throw LoadError.badDirections(route: route.id)
            }
            let blocks = try reader.uint32s(count: Int(try reader.uint32()))
            guard !blocks.isEmpty else { throw LoadError.badDirections(route: route.id) }
            var meters = 0.0
            for block in blocks {
                guard left.remove(block) != nil, let index = grid.index(ofPhysicalID: block) else {
                    throw LoadError.badBlock(route: route.id, block: block)
                }
                meters += grid.length(of: index)
            }
            directions.append(Direction(compass: compass, physicalIDs: blocks.sorted(), meters: meters))
        }
        guard directions.first?.compass == directions.last?.compass.opposite || directions.isEmpty else {
            throw LoadError.badDirections(route: route.id)
        }
        directions.sort { $0.compass.rawValue < $1.compass.rawValue }
        var main = Set(route.physicalIDs)
        let auxiliary = try reader.uint32s(count: Int(try reader.uint32()))
        for block in auxiliary {
            guard main.remove(block) != nil else { throw LoadError.badBlock(route: route.id, block: block) }
        }
        let mainLanes = main.sorted()
        let mainLaneMeters = mainLanes.reduce(0.0) { sum, block in
            sum + (grid.index(ofPhysicalID: block).map { grid.length(of: $0) } ?? 0)
        }
        guard mainLaneMeters > 0 else { throw LoadError.noMainLanes(route: route.id) }
        return Route(
            id: route.id, name: route.name, directions: directions, undirectedIDs: left.sorted(),
            auxiliaryIDs: auxiliary.sorted(), mainLaneIDs: mainLanes,
            mainLaneMeters: mainLaneMeters
        )
    }
}

/// Little-endian values in order; each throws `truncated` past the end.
nonisolated private struct SidecarReader {
    let raw: UnsafeRawBufferPointer
    var offset = 0

    var isAtEnd: Bool { offset == raw.count }

    private mutating func advance(_ size: Int) throws -> Int {
        guard size <= raw.count - offset else { throw FreewayDirections.LoadError.truncated }
        defer { offset += size }
        return offset
    }

    mutating func uint8() throws -> UInt8 { raw[try advance(1)] }
    mutating func uint16() throws -> UInt16 { ParsedStreets.uint16(raw, try advance(2)) }
    mutating func uint32() throws -> UInt32 { ParsedStreets.uint32(raw, try advance(4)) }

    mutating func uint32s(count: Int) throws -> [UInt32] {
        let start = try advance(count * 4)
        return (0 ..< count).map { ParsedStreets.uint32(raw, start + $0 * 4) }
    }
}

// MARK: - Driven share

/// How much of one direction of a route has been driven (#280): by tenths, as
/// the Freeways rows count (`RouteProgress.drivenTenthMeters`).
nonisolated struct DirectionProgress: Sendable, Equatable {
    let routeID: UInt16
    let compass: CompassDirection
    /// Each block's driven tenths of its length, summed.
    let drivenTenthMeters: Double
    let totalMeters: Double

    /// 0 to 1.
    var share: Double { totalMeters > 0 ? drivenTenthMeters / totalMeters : 0 }
}

/// How much of a route's main lanes has been driven, both ways, by tenths.
nonisolated struct MainLaneProgress: Sendable, Equatable {
    let routeID: UInt16
    let drivenTenthMeters: Double
    let totalMeters: Double

    /// 0 to 1.
    var share: Double { totalMeters > 0 ? drivenTenthMeters / totalMeters : 0 }
}

nonisolated extension FreewayDirections {
    /// Every direction's driven share, by route id then compass code.
    /// `driven` is the region's driving masks (tenths by block id), as
    /// `WalkedSummary.init(masks:driven:grid:region:)` takes them; `grid` is
    /// the one this was loaded with.
    func progress(driven: [UInt32: UInt16], grid: StreetGrid) -> [DirectionProgress] {
        routes.flatMap { route in
            route.directions.map { direction in
                DirectionProgress(
                    routeID: route.id, compass: direction.compass,
                    drivenTenthMeters: Self.tenthMeters(of: direction.physicalIDs, driven: driven, grid: grid),
                    totalMeters: direction.meters
                )
            }
        }
    }

    /// Every route's main lanes' driven share, by route id, with or without
    /// directions (#280 D6): what a freeway milestone counts.
    func mainLaneProgress(driven: [UInt32: UInt16], grid: StreetGrid) -> [MainLaneProgress] {
        routes.map { route in
            MainLaneProgress(
                routeID: route.id,
                drivenTenthMeters: Self.tenthMeters(of: route.mainLaneIDs, driven: driven, grid: grid),
                totalMeters: route.mainLaneMeters
            )
        }
    }

    private static func tenthMeters(of blocks: [UInt32], driven: [UInt32: UInt16], grid: StreetGrid) -> Double {
        blocks.reduce(0) { sum, block in
            guard let mask = driven[block], let index = grid.index(ofPhysicalID: block) else { return sum }
            return sum + Double(RouteProgress.tenths(mask)) / 10 * grid.length(of: index)
        }
    }
}
