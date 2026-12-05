import Foundation

/// Every street block of one region (#108, #249) plus a uniform grid of about
/// 100 m cells for nearest-segment lookups. New York City's is
/// `BodegasNYC/Resources/nyc-streets.bin` (format 1, built by
/// `scripts/build-street-segments.py` from the CSCL centerline); a new
/// region's file is format 2, or format 3 with freeway routes
/// (`scripts/build-region-streets.py`; parsed in `StreetGridFile.swift`).
///
/// Immutable once built, so one instance is shared between the matching actor
/// and the map overlay. Loaded off the main actor, once, on first use: only
/// when Streets Walked has history or is turned on, never at launch for
/// people who never opt in.
///
/// Planar math uses a local equirectangular plane centred on the query
/// (x = Δlon · cos(lat) · 111,320 m, y = Δlat · 110,540 m), under 0.1% off at
/// NYC scale.
nonisolated final class StreetGrid: Sendable {
    /// Each way a file fails to load, distinct (#249 AC 5).
    nonisolated enum LoadError: Error, Equatable {
        case missingResource
        case badMagic
        case unsupportedVersion(UInt16)
        case truncated
        /// More areas than `AreaCellMask` has bits (format 2).
        case tooManyAreas(UInt8)
        /// An area code outside 1 to 8, listed twice, or on a segment but
        /// not in the header.
        case badArea(UInt8)
        case countMismatch
        /// The file's region id is not the region it was loaded for.
        case regionMismatch(Int)
        /// Format 3: a route names a block that is not one of the file's
        /// segments (#251).
        case unknownRouteBlock(route: UInt16, block: UInt32)
        /// Format 3: the route section ends before its counts say.
        case truncatedRoutes
        /// Format 3: two routes share an id.
        case duplicateRouteID(UInt16)
        /// Format 3: a block is listed twice, in one route or two.
        case blockInTwoRoutes(block: UInt32)
        /// Format 3: a route lists no block.
        case emptyRoute(UInt16)
        /// Format 3: a route names a block that is not a freeway.
        case routeBlockNotFreeway(route: UInt16, block: UInt32)
        /// Format 3: a route's name is not valid UTF-8.
        case badRouteName(UInt16)
        /// Format 3: a freeway block is in no route (the lowest such id).
        case unroutedFreewayBlock(UInt32)
    }

    /// One block as the tests and the binary parser describe it.
    nonisolated struct Segment: Sendable, Equatable {
        var physicalID: UInt32
        var areaCode: UInt8
        /// `StreetGrid.streetClass` or `freewayClass`.
        var roadClass: UInt8 = 0
        var coordinates: [Coordinate]
    }

    /// One freeway route of a format 3 file (#251): its number (405), its
    /// name in the file ("I-405") and its blocks, ascending.
    nonisolated struct Route: Sendable, Equatable {
        var id: UInt16
        var name: String
        var physicalIDs: [UInt32]
    }

    /// The road class of a street block, and of every format 1 block.
    static let streetClass: UInt8 = 0
    /// The road class of a freeway block (#251).
    static let freewayClass: UInt8 = 1

    /// A sample's nearest block: its index, how far along it the projection
    /// lands (0...1, start to end), the distance in metres, and the
    /// projected point itself on the block's centerline (#192 eng E1: a
    /// fix's snapped position, which day miles are measured between).
    nonisolated struct Match: Sendable, Equatable {
        var segment: Int
        var fraction: Double
        var distance: Double
        var coordinate: Coordinate
    }

    static let metersPerDegreeLatitude = 110_540.0
    static let metersPerDegreeLongitudeAtEquator = 111_320.0
    /// About 133 m x 135 m at NYC's latitude: larger than the 30 m match
    /// radius, so the 3x3 neighbourhood of a sample's cell holds every edge
    /// within the radius (eng A1).
    static let cellLatitudeDegrees = 0.0012
    static let cellLongitudeDegrees = 0.0016
    /// Two distances within this are a tie, which goes to the lower
    /// `physicalid` (spec Implementation 3).
    static let tieMeters = 0.01

    let datasetStamp: UInt32
    /// The catalog region the file is for: 1 for every format 1 file.
    let regionID: Int
    /// Blocks per area code, from the file's header.
    let blockCounts: [UInt8: Int]
    /// Street blocks (road class 0) per area code, counted from the
    /// segments: an area's total on screen (#251; freeways are in none).
    /// Every area of the header is listed, at 0 when it has no street.
    let streetBlockCounts: [UInt8: Int]
    let physicalIDs: [UInt32]
    let areaCodes: [UInt8]
    let roadClasses: [UInt8]
    /// Format 3's freeway routes, by id; empty for formats 1 and 2.
    let routes: [Route]
    /// `vertexStarts[i] ..< vertexStarts[i + 1]` are segment `i`'s vertices.
    fileprivate let vertexStarts: [Int32]
    fileprivate let latitudes: [Double]
    fileprivate let longitudes: [Double]
    /// Metres along the segment at each vertex (the segment's own plane).
    fileprivate let cumulativeMeters: [Double]
    /// The segment each vertex belongs to.
    fileprivate let vertexSegment: [Int32]
    fileprivate let indexByPhysicalID: [UInt32: Int32]
    fileprivate let cells: StreetGridCells

    var segmentCount: Int { physicalIDs.count }
    var totalBlockCount: Int { blockCounts.values.reduce(0, +) }

    // MARK: Loading

    /// `region`'s bundled street file. Throws `missingResource` if it is not
    /// in the app, `regionMismatch` if the file names another region.
    static func load(_ region: Region, bundle: Bundle = Bundle(for: StreetGrid.self)) throws -> StreetGrid {
        guard let url = bundle.url(forResource: region.streetFile, withExtension: "bin") else {
            throw LoadError.missingResource
        }
        let grid = try StreetGrid(data: Data(contentsOf: url, options: .mappedIfSafe))
        guard grid.regionID == region.id else { throw LoadError.regionMismatch(grid.regionID) }
        return grid
    }

    /// Parses either street file layout (see the scripts' docstrings).
    convenience init(data: Data) throws {
        let parsed = try data.withUnsafeBytes { raw -> ParsedStreets in
            try ParsedStreets(raw)
        }
        self.init(parsed: parsed)
    }

    /// Builds a grid from explicit segments (tests, fixtures). Header counts
    /// are the segments' own per-area counts.
    convenience init(datasetStamp: UInt32 = 1, regionID: Int = 1, segments: [Segment], routes: [Route] = []) {
        var parsed = ParsedStreets(datasetStamp: datasetStamp, regionID: regionID)
        parsed.routes = routes
        for segment in segments.sorted(by: { $0.physicalID < $1.physicalID }) {
            parsed.append(segment)
            parsed.blockCounts[segment.areaCode, default: 0] += 1
        }
        self.init(parsed: parsed)
    }

    init(parsed: ParsedStreets) {
        datasetStamp = parsed.datasetStamp
        regionID = parsed.regionID
        blockCounts = parsed.blockCounts
        physicalIDs = parsed.physicalIDs
        areaCodes = parsed.areaCodes
        roadClasses = parsed.roadClasses
        routes = parsed.routes
        var streets = parsed.blockCounts.mapValues { _ in 0 }
        for (code, roadClass) in zip(parsed.areaCodes, parsed.roadClasses) where roadClass == Self.streetClass {
            streets[code, default: 0] += 1
        }
        streetBlockCounts = streets
        vertexStarts = parsed.vertexStarts
        latitudes = parsed.latitudes
        longitudes = parsed.longitudes

        let vertexCount = parsed.latitudes.count
        var cumulative = [Double](repeating: 0, count: vertexCount)
        var owner = [Int32](repeating: 0, count: vertexCount)
        var byID: [UInt32: Int32] = [:]
        byID.reserveCapacity(parsed.physicalIDs.count)
        for segment in 0 ..< parsed.physicalIDs.count {
            byID[parsed.physicalIDs[segment]] = Int32(segment)
            let start = Int(parsed.vertexStarts[segment])
            let end = Int(parsed.vertexStarts[segment + 1])
            guard start < end else { continue }
            let scaleX = cos(parsed.latitudes[start] * .pi / 180) * Self.metersPerDegreeLongitudeAtEquator
            owner[start] = Int32(segment)
            for vertex in (start + 1) ..< end {
                owner[vertex] = Int32(segment)
                let deltaX = (parsed.longitudes[vertex] - parsed.longitudes[vertex - 1]) * scaleX
                let deltaY = (parsed.latitudes[vertex] - parsed.latitudes[vertex - 1]) * Self.metersPerDegreeLatitude
                cumulative[vertex] = cumulative[vertex - 1] + (deltaX * deltaX + deltaY * deltaY).squareRoot()
            }
        }
        cumulativeMeters = cumulative
        vertexSegment = owner
        indexByPhysicalID = byID
        cells = StreetGridCells(
            latitudes: parsed.latitudes,
            longitudes: parsed.longitudes,
            vertexStarts: parsed.vertexStarts,
            physicalIDs: parsed.physicalIDs,
            kinds: zip(parsed.areaCodes, parsed.roadClasses).map { SegmentFilter.kind(areaCode: $0, roadClass: $1) }
        )
    }
}

// MARK: - Queries

nonisolated extension StreetGrid {
    func index(ofPhysicalID physicalID: UInt32) -> Int? {
        indexByPhysicalID[physicalID].map(Int.init)
    }

    /// The area code of the block at `index`.
    func areaCode(for index: Int) -> UInt8 { areaCodes[index] }

    /// The road class of the block at `index`: 0 for every format 1 block.
    func roadClass(for index: Int) -> UInt8 { roadClasses[index] }

    /// Which of `areas` have street blocks in each lookup cell (#213 PR 2,
    /// eng R6), over the same cells `nearestSegment` uses. A full pass over
    /// the cells: built once, by `BlockMatchingActor`, off the main actor.
    func areaMask(areas: [Area]) -> AreaCellMask {
        cells.areaMask(areas: areas)
    }

    /// The vertices' bounding box: `(minLatitude, maxLatitude, minLongitude,
    /// maxLongitude)`; zeros for an empty grid.
    var vertexBounds: RegionBounds {
        RegionBounds(
            minLatitude: latitudes.min() ?? 0,
            maxLatitude: latitudes.max() ?? 0,
            minLongitude: longitudes.min() ?? 0,
            maxLongitude: longitudes.max() ?? 0
        )
    }

    func polyline(for index: Int) -> [Coordinate] {
        (Int(vertexStarts[index]) ..< Int(vertexStarts[index + 1])).map {
            Coordinate(latitude: latitudes[$0], longitude: longitudes[$0])
        }
    }

    /// The block's length in metres along its centerline.
    func length(of index: Int) -> Double {
        cumulativeMeters[Int(vertexStarts[index + 1]) - 1]
    }

    /// The nearest block edge to `coordinate` within `radius` metres among
    /// the blocks `filter` admits, with ties (within 0.01 m) going to the
    /// lower `physicalid`. A block the filter turns away is never a
    /// candidate, so it cannot hide an admitted one behind it (#251 eng A1).
    func nearestSegment(to coordinate: Coordinate, within radius: Double, filter: SegmentFilter = .all) -> Match? {
        guard let hit = cells.nearestEdge(to: coordinate, within: radius, filter: filter) else { return nil }
        let edge = hit.vertex
        let edgeFraction = hit.fraction
        let distance = hit.distance
        let segment = Int(vertexSegment[edge])
        let total = cumulativeMeters[Int(vertexStarts[segment + 1]) - 1]
        let edgeStart = cumulativeMeters[edge]
        let along = edgeStart + edgeFraction * (cumulativeMeters[edge + 1] - edgeStart)
        let fraction = total > 0 ? min(1, max(0, along / total)) : 0
        // Linear in degrees is linear in the local plane, so this is the
        // planar projection the distance was measured to.
        let projected = Coordinate(
            latitude: latitudes[edge] + edgeFraction * (latitudes[edge + 1] - latitudes[edge]),
            longitude: longitudes[edge] + edgeFraction * (longitudes[edge + 1] - longitudes[edge])
        )
        return Match(segment: segment, fraction: fraction, distance: distance, coordinate: projected)
    }
}

// MARK: - Memory (#251 PR A2)

nonisolated extension StreetGrid {
    /// The bytes each array holds, count times element stride (a
    /// dictionary's by its capacity, keys and values only): where a grid's
    /// memory goes, for `StreetGridMemoryTests`. Not resident bytes: the
    /// allocator's rounding and the process's other memory are not in it.
    var memoryBreakdown: [(name: String, bytes: Int)] {
        func size<T>(_ array: [T]) -> Int { array.count * MemoryLayout<T>.stride }
        return [
            ("latitudes", size(latitudes)),
            ("longitudes", size(longitudes)),
            ("cumulativeMeters", size(cumulativeMeters)),
            ("vertexSegment", size(vertexSegment)),
            ("vertexStarts", size(vertexStarts)),
            ("physicalIDs", size(physicalIDs)),
            ("areaCodes", size(areaCodes)),
            ("roadClasses", size(roadClasses)),
            ("indexByPhysicalID", indexByPhysicalID.capacity * (MemoryLayout<UInt32>.stride + MemoryLayout<Int32>.stride)),
            ("cells.starts", size(cells.starts)),
            ("cells.edges", size(cells.edges)),
            ("cells.records", size(cells.records)),
            ("cells.kinds", size(cells.kinds))
        ]
    }
}
