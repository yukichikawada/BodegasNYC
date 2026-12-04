import Foundation

/// Every street block of one region (#108, #249) plus a uniform grid of about
/// 100 m cells for nearest-segment lookups. New York City's is
/// `BodegasNYC/Resources/nyc-streets.bin` (format 1, built by
/// `scripts/build-street-segments.py` from the CSCL centerline); a new
/// region's file is format 2 (`scripts/build-region-streets.py`).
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
    }

    /// One block as the tests and the binary parser describe it.
    nonisolated struct Segment: Sendable, Equatable {
        var physicalID: UInt32
        var areaCode: UInt8
        /// 0 = street; 1 = freeway, reserved for stage 2 (#249).
        var roadClass: UInt8 = 0
        var coordinates: [Coordinate]
    }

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
    let physicalIDs: [UInt32]
    let areaCodes: [UInt8]
    let roadClasses: [UInt8]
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
    convenience init(datasetStamp: UInt32 = 1, regionID: Int = 1, segments: [Segment]) {
        var parsed = ParsedStreets(datasetStamp: datasetStamp, regionID: regionID)
        for segment in segments.sorted(by: { $0.physicalID < $1.physicalID }) {
            parsed.append(segment)
            parsed.blockCounts[segment.areaCode, default: 0] += 1
        }
        self.init(parsed: parsed)
    }

    fileprivate init(parsed: ParsedStreets) {
        datasetStamp = parsed.datasetStamp
        regionID = parsed.regionID
        blockCounts = parsed.blockCounts
        physicalIDs = parsed.physicalIDs
        areaCodes = parsed.areaCodes
        roadClasses = parsed.roadClasses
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
            physicalIDs: parsed.physicalIDs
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

    /// Which of `areas` have streets in each lookup cell (#213 PR 2, eng
    /// R6), over the same cells `nearestSegment` uses. A full pass over the
    /// cells: built once, by `BlockMatchingActor`, off the main actor.
    func areaMask(areas: [Area]) -> AreaCellMask {
        cells.areaMask(areas: areas) { vertex in areaCodes[Int(vertexSegment[vertex])] }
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

    /// The nearest block edge to `coordinate` within `radius` metres, with
    /// ties (within 0.01 m) going to the lower `physicalid`.
    func nearestSegment(to coordinate: Coordinate, within radius: Double) -> Match? {
        guard let hit = cells.nearestEdge(to: coordinate, within: radius) else { return nil }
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

// MARK: - File parsing

/// The file's contents as flat arrays, before the derived indexes.
nonisolated private struct ParsedStreets {
    var datasetStamp: UInt32
    var regionID: Int
    var blockCounts: [UInt8: Int] = [:]
    var physicalIDs: [UInt32] = []
    var areaCodes: [UInt8] = []
    var roadClasses: [UInt8] = []
    var vertexStarts: [Int32] = [0]
    var latitudes: [Double] = []
    var longitudes: [Double] = []

    init(datasetStamp: UInt32, regionID: Int) {
        self.datasetStamp = datasetStamp
        self.regionID = regionID
    }

    mutating func append(_ segment: StreetGrid.Segment) {
        physicalIDs.append(segment.physicalID)
        areaCodes.append(segment.areaCode)
        roadClasses.append(segment.roadClass)
        for coordinate in segment.coordinates {
            latitudes.append(coordinate.latitude)
            longitudes.append(coordinate.longitude)
        }
        vertexStarts.append(Int32(latitudes.count))
    }

    /// Format 1 (`NYCS`): New York City, five fixed borough counts, segments
    /// with no road class. Format 2 (`MBRS`): a region id and a counted area
    /// list, segments with a road class byte.
    init(_ raw: UnsafeRawBufferPointer) throws {
        typealias LoadError = StreetGrid.LoadError
        guard raw.count >= 6 else { throw LoadError.truncated }
        let magic = Array(raw[0 ..< 4])
        let version = Self.uint16(raw, 4)
        let format: StreetFileFormat
        if magic == Array("NYCS".utf8) {
            guard version == 1 else { throw LoadError.unsupportedVersion(version) }
            format = .one
        } else if magic == Array("MBRS".utf8) {
            guard version == 2 else { throw LoadError.unsupportedVersion(version) }
            format = .two
        } else {
            throw LoadError.badMagic
        }
        let header = try StreetFileHeader(raw, format: format)
        self.init(datasetStamp: header.stamp, regionID: header.regionID)
        blockCounts = header.blockCounts
        try readSegments(raw, from: header.size, count: header.segmentCount, format: format)
    }

    private mutating func readSegments(
        _ raw: UnsafeRawBufferPointer,
        from start: Int,
        count: Int,
        format: StreetFileFormat
    ) throws {
        typealias LoadError = StreetGrid.LoadError
        let fixed = format == .one ? 7 : 8
        physicalIDs.reserveCapacity(count)
        areaCodes.reserveCapacity(count)
        roadClasses.reserveCapacity(count)
        vertexStarts.reserveCapacity(count + 1)
        var offset = start
        for _ in 0 ..< count {
            guard offset + fixed <= raw.count else { throw LoadError.truncated }
            let code = raw[offset + 4]
            guard blockCounts[code] != nil else { throw LoadError.badArea(code) }
            let roadClass: UInt8 = format == .one ? 0 : raw[offset + 5]
            let vertexCount = Int(Self.uint16(raw, offset + fixed - 2))
            guard vertexCount >= 2, offset + fixed + vertexCount * 8 <= raw.count else { throw LoadError.truncated }
            physicalIDs.append(Self.uint32(raw, offset))
            areaCodes.append(code)
            roadClasses.append(roadClass)
            offset += fixed
            for vertex in 0 ..< vertexCount {
                longitudes.append(Double(Float(bitPattern: Self.uint32(raw, offset + vertex * 8))))
                latitudes.append(Double(Float(bitPattern: Self.uint32(raw, offset + vertex * 8 + 4))))
            }
            offset += vertexCount * 8
            vertexStarts.append(Int32(latitudes.count))
        }
        guard offset == raw.count else { throw LoadError.countMismatch }
    }

    static func uint16(_ raw: UnsafeRawBufferPointer, _ offset: Int) -> UInt16 {
        UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
    }

    static func uint32(_ raw: UnsafeRawBufferPointer, _ offset: Int) -> UInt32 {
        UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
    }
}

nonisolated private enum StreetFileFormat {
    case one, two
}

/// A street file's header, either format.
nonisolated private struct StreetFileHeader {
    var stamp: UInt32
    var regionID: Int
    var segmentCount: Int
    var blockCounts: [UInt8: Int] = [:]
    /// Where the first segment starts.
    var size: Int

    /// Format 1's five counts are in code order (CSCL `boroughcode` 1 to 5).
    static let formatOneSize = 4 + 2 + 4 + 4 + 5 * 4
    /// Magic, version, stamp, region id, segment count, area count.
    static let formatTwoFixedSize = 4 + 2 + 4 + 2 + 4 + 1

    init(_ raw: UnsafeRawBufferPointer, format: StreetFileFormat) throws {
        typealias LoadError = StreetGrid.LoadError
        switch format {
        case .one:
            guard raw.count >= Self.formatOneSize else { throw LoadError.truncated }
            stamp = ParsedStreets.uint32(raw, 6)
            regionID = RegionCatalog.legacyRegionID
            segmentCount = Int(ParsedStreets.uint32(raw, 10))
            for code in UInt8(1) ... 5 {
                blockCounts[code] = Int(ParsedStreets.uint32(raw, 14 + Int(code - 1) * 4))
            }
            size = Self.formatOneSize
        case .two:
            guard raw.count >= Self.formatTwoFixedSize else { throw LoadError.truncated }
            stamp = ParsedStreets.uint32(raw, 6)
            regionID = Int(ParsedStreets.uint16(raw, 10))
            segmentCount = Int(ParsedStreets.uint32(raw, 12))
            let areaCount = raw[16]
            guard areaCount <= Area.maxCode else { throw LoadError.tooManyAreas(areaCount) }
            size = Self.formatTwoFixedSize + Int(areaCount) * 5
            guard raw.count >= size else { throw LoadError.truncated }
            for index in 0 ..< Int(areaCount) {
                let offset = Self.formatTwoFixedSize + index * 5
                let code = raw[offset]
                guard (1 ... Area.maxCode).contains(code), blockCounts[code] == nil else {
                    throw LoadError.badArea(code)
                }
                blockCounts[code] = Int(ParsedStreets.uint32(raw, offset + 1))
            }
        }
    }
}
