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
    var vertices = GridVertices()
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
            vertices.append(coordinate)
        }
        vertexStarts.append(Int32(vertices.count))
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
        vertices.reserveCapacity(Self.vertexCount(raw, from: start, count: count, fixed: fixed))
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
                vertices.append(
                    latitude: Float(bitPattern: Self.uint32(raw, offset + vertex * 8 + 4)),
                    longitude: Float(bitPattern: Self.uint32(raw, offset + vertex * 8))
                )
            }
            offset += vertexCount * 8
            vertexStarts.append(Int32(vertices.count))
        }
        return offset
    }

    /// The vertices the first `count` segments from `start` hold, read from
    /// their counts alone, so the vertex store is allocated once at its
    /// size. Stops early where the file is short (`readSegments` throws).
    private static func vertexCount(_ raw: UnsafeRawBufferPointer, from start: Int, count: Int, fixed: Int) -> Int {
        var total = 0
        var offset = start
        for _ in 0 ..< count {
            guard offset + fixed <= raw.count else { break }
            let vertices = Int(uint16(raw, offset + fixed - 2))
            total += vertices
            offset += fixed + vertices * 8
        }
        return total
    }

    /// Reads format 3's route section from `start`; returns the offset just
    /// past it. The section must fit the file (`truncatedRoutes`); route ids
    /// are distinct (`duplicateRouteID`), names valid UTF-8 (`badRouteName`),
    /// no route empty (`emptyRoute`); every block a route names is one of the
    /// file's segments (`unknownRouteBlock`) and a freeway
    /// (`routeBlockNotFreeway`), in one route once (`blockInTwoRoutes`); and
    /// every freeway block is in a route (`unroutedFreewayBlock`).
    private mutating func readRoutes(_ raw: UnsafeRawBufferPointer, from start: Int) throws -> Int {
        typealias LoadError = StreetGrid.LoadError
        guard start + 2 <= raw.count else { throw LoadError.truncatedRoutes }
        let count = Int(Self.uint16(raw, start))
        var classes: [UInt32: UInt8] = [:]
        classes.reserveCapacity(physicalIDs.count)
        for (id, roadClass) in zip(physicalIDs, roadClasses) { classes[id] = roadClass }
        var ids: Set<UInt16> = []
        var routed: Set<UInt32> = []
        var offset = start + 2
        routes.reserveCapacity(count)
        for _ in 0 ..< count {
            let route = try Self.readRoute(raw, at: &offset)
            guard ids.insert(route.id).inserted else { throw LoadError.duplicateRouteID(route.id) }
            guard !route.physicalIDs.isEmpty else { throw LoadError.emptyRoute(route.id) }
            for block in route.physicalIDs {
                guard let roadClass = classes[block] else {
                    throw LoadError.unknownRouteBlock(route: route.id, block: block)
                }
                guard roadClass == StreetGrid.freewayClass else {
                    throw LoadError.routeBlockNotFreeway(route: route.id, block: block)
                }
                guard routed.insert(block).inserted else { throw LoadError.blockInTwoRoutes(block: block) }
            }
            routes.append(route)
        }
        let unrouted = zip(physicalIDs, roadClasses).filter { $1 == StreetGrid.freewayClass && !routed.contains($0) }
        if let block = unrouted.map(\.0).min() { throw LoadError.unroutedFreewayBlock(block) }
        return offset
    }

    /// One route record at `offset`, which it moves past the record.
    private static func readRoute(_ raw: UnsafeRawBufferPointer, at offset: inout Int) throws -> StreetGrid.Route {
        typealias LoadError = StreetGrid.LoadError
        guard offset + 3 <= raw.count else { throw LoadError.truncatedRoutes }
        let id = uint16(raw, offset)
        let nameLength = Int(raw[offset + 2])
        offset += 3
        guard offset + nameLength + 4 <= raw.count else { throw LoadError.truncatedRoutes }
        guard let name = String(validating: Array(raw[offset ..< offset + nameLength]), as: UTF8.self) else {
            throw LoadError.badRouteName(id)
        }
        offset += nameLength
        let blockCount = Int(uint32(raw, offset))
        offset += 4
        guard offset + blockCount * 4 <= raw.count else { throw LoadError.truncatedRoutes }
        let blocks = (0 ..< blockCount).map { uint32(raw, offset + $0 * 4) }
        offset += blockCount * 4
        return StreetGrid.Route(id: id, name: name, physicalIDs: blocks)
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
