import Foundation

// MARK: - File parsing

/// The file's contents as flat arrays, before the derived indexes.
nonisolated struct ParsedStreets {
    var datasetStamp: UInt32
    var regionID: Int
    var blockCounts: [UInt8: Int] = [:]
    var physicalIDs: [UInt32] = []
    var areaCodes: [UInt8] = []
    var roadClasses: [UInt8] = []
    var vertexStarts: [Int32] = [0]
    var latitudes: [Double] = []
    var longitudes: [Double] = []
    /// Format 3's route section; empty for formats 1 and 2.
    var routes: [StreetGrid.Route] = []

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
    /// list, segments with a road class byte. Format 3 (`MBRS`, #251): format
    /// 2 followed by a route section.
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
            switch version {
            case 2: format = .two
            case 3: format = .three
            default: throw LoadError.unsupportedVersion(version)
            }
        } else {
            throw LoadError.badMagic
        }
        let header = try StreetFileHeader(raw, format: format)
        self.init(datasetStamp: header.stamp, regionID: header.regionID)
        blockCounts = header.blockCounts
        let end = try readSegments(raw, from: header.size, count: header.segmentCount, format: format)
        let consumed = format == .three ? try readRoutes(raw, from: end) : end
        guard consumed == raw.count else { throw LoadError.countMismatch }
    }

    /// Reads the segments; returns the offset just past the last one.
    private mutating func readSegments(
        _ raw: UnsafeRawBufferPointer,
        from start: Int,
        count: Int,
        format: StreetFileFormat
    ) throws -> Int {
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
        return offset
    }

    /// Reads format 3's route section from `start`; returns the offset just
    /// past it. Every block a route names must be one of the file's
    /// segments (`unknownRouteBlock`), and the section must fit the file
    /// (`truncatedRoutes`).
    private mutating func readRoutes(_ raw: UnsafeRawBufferPointer, from start: Int) throws -> Int {
        typealias LoadError = StreetGrid.LoadError
        guard start + 2 <= raw.count else { throw LoadError.truncatedRoutes }
        let count = Int(Self.uint16(raw, start))
        let known = Set(physicalIDs)
        var offset = start + 2
        routes.reserveCapacity(count)
        for _ in 0 ..< count {
            guard offset + 3 <= raw.count else { throw LoadError.truncatedRoutes }
            let id = Self.uint16(raw, offset)
            let nameLength = Int(raw[offset + 2])
            offset += 3
            guard offset + nameLength + 4 <= raw.count else { throw LoadError.truncatedRoutes }
            let name = String(bytes: raw[offset ..< offset + nameLength], encoding: .utf8) ?? ""
            offset += nameLength
            let blockCount = Int(Self.uint32(raw, offset))
            offset += 4
            guard offset + blockCount * 4 <= raw.count else { throw LoadError.truncatedRoutes }
            var blocks: [UInt32] = []
            blocks.reserveCapacity(blockCount)
            for index in 0 ..< blockCount {
                let block = Self.uint32(raw, offset + index * 4)
                guard known.contains(block) else { throw LoadError.unknownRouteBlock(route: id, block: block) }
                blocks.append(block)
            }
            offset += blockCount * 4
            routes.append(StreetGrid.Route(id: id, name: name, physicalIDs: blocks))
        }
        return offset
    }

    static func uint16(_ raw: UnsafeRawBufferPointer, _ offset: Int) -> UInt16 {
        UInt16(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
    }

    static func uint32(_ raw: UnsafeRawBufferPointer, _ offset: Int) -> UInt32 {
        UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
    }
}

nonisolated enum StreetFileFormat {
    case one, two, three
}

/// A street file's header, any format (2 and 3 share one).
nonisolated struct StreetFileHeader {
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
        case .two, .three:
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
