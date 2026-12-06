//
//  StreetGridResults.swift
//  BodegasNYCTests
//
//  What a street grid answers, recorded so a later grid can be held to it
//  bit for bit (#251 PR A2): seeded nearest-block queries and their exact
//  results, plus SHA-256 digests over everything else the grid hands out.
//  `StreetGridIdentityTests` writes the fixture from one build and checks
//  another build against it. File layout in
//  `Fixtures/grid-results/grid-results.md`.
//

import CryptoKit
import Foundation

@testable import BodegasNYC

/// SplitMix64: a fixed, seedable sequence, the same on every run and build.
struct SeededGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// 0 ..< 1, 53 bits.
    mutating func unit() -> Double { Double(next() >> 11) * 0x1p-53 }

    /// -1 ..< 1.
    mutating func signed() -> Double { unit() * 2 - 1 }

    mutating func index(_ count: Int) -> Int { Int(next() % UInt64(count)) }
}

/// One grid's recorded answers.
struct GridResults: Equatable {
    /// Which grid: 1 New York City, 2 the county file, 3 `lancaster-format-2.bin`.
    var tag: UInt8
    /// SHA-256 over the grid's facts: every block's id, area, class,
    /// polyline bits and length bits, the id lookup, the vertex bounds and
    /// the area masks (`gridFacts`).
    var gridDigest: [UInt8]
    /// SHA-256 over every query's snapped coordinate bits, in query order.
    var snapDigest: [UInt8]
    var records: [Record]

    /// One query's result: the block index (`UInt32.max` for no match) and
    /// the fraction's and distance's bits.
    struct Record: Equatable {
        var segment: UInt32
        var fraction: UInt64
        var distance: UInt64
    }

    static let recordSize = 20
    static let none = UInt32.max

    /// The query set for a grid, fixed by `tag`'s seed: a quarter at an
    /// exact vertex (where blocks meet, so ties), a quarter on a random edge
    /// pushed up to 40 m off it, a quarter within 60 m of a vertex, a
    /// quarter anywhere in the vertex bounds. Radius 30 m (the matcher's) or
    /// 15 m; the filter rotates through `filters`, and a query with a
    /// filter that admits only some blocks starts from one of those.
    static func queries(
        grid: StreetGrid, tag: UInt8, count: Int, filters: [SegmentFilter]
    ) -> [Query] {
        var random = SeededGenerator(seed: 0x5EED_0000 + UInt64(tag))
        let admitted = filters.map { filter in
            (0 ..< grid.segmentCount).filter {
                filter.admits(areaCode: grid.areaCode(for: $0), roadClass: grid.roadClass(for: $0))
            }
        }
        let bounds = grid.vertexBounds
        return (0 ..< count).map { query in
            let pick = (query / 4) % filters.count
            let pool = admitted[pick]
            let segment = pool.isEmpty ? random.index(grid.segmentCount) : pool[random.index(pool.count)]
            let line = grid.polyline(for: segment)
            let point: Coordinate
            switch query % 4 {
            case 0:
                point = line[random.index(line.count)]
            case 1:
                let edge = random.index(line.count - 1)
                let along = random.unit()
                let head = line[edge], tail = line[edge + 1]
                point = offset(
                    Coordinate(
                        latitude: head.latitude + along * (tail.latitude - head.latitude),
                        longitude: head.longitude + along * (tail.longitude - head.longitude)
                    ),
                    east: random.signed() * 40, north: random.signed() * 40
                )
            case 2:
                point = offset(line[random.index(line.count)], east: random.signed() * 60, north: random.signed() * 60)
            default:
                point = Coordinate(
                    latitude: bounds.minLatitude + random.unit() * (bounds.maxLatitude - bounds.minLatitude),
                    longitude: bounds.minLongitude + random.unit() * (bounds.maxLongitude - bounds.minLongitude)
                )
            }
            let radius = (query / 16) % 3 == 2 ? 15.0 : BlockMatcher.matchRadiusMeters
            return Query(coordinate: point, radius: radius, filter: filters[pick])
        }
    }

    struct Query {
        var coordinate: Coordinate
        var radius: Double
        var filter: SegmentFilter
    }

    private static func offset(_ point: Coordinate, east: Double, north: Double) -> Coordinate {
        Coordinate(
            latitude: point.latitude + north / StreetGrid.metersPerDegreeLatitude,
            longitude: point.longitude
                + east / (cos(point.latitude * .pi / 180) * StreetGrid.metersPerDegreeLongitudeAtEquator)
        )
    }

    /// Runs the queries on `grid` and digests its facts.
    static func record(
        grid: StreetGrid, tag: UInt8, count: Int, filters: [SegmentFilter], maskAreas: [[Area]]
    ) -> GridResults {
        var snaps: [UInt64] = []
        snaps.reserveCapacity(count * 2)
        let records = queries(grid: grid, tag: tag, count: count, filters: filters).map { query in
            let match = grid.nearestSegment(to: query.coordinate, within: query.radius, filter: query.filter)
            guard let match else {
                snaps.append(contentsOf: [UInt64.max, UInt64.max])
                return Record(segment: none, fraction: 0, distance: 0)
            }
            snaps.append(contentsOf: [match.coordinate.latitude.bitPattern, match.coordinate.longitude.bitPattern])
            return Record(
                segment: UInt32(match.segment), fraction: match.fraction.bitPattern, distance: match.distance.bitPattern
            )
        }
        return GridResults(
            tag: tag,
            gridDigest: digest(gridFacts(grid, maskAreas: maskAreas)),
            snapDigest: digest(snaps),
            records: records
        )
    }

    /// Every block's id, area, class, index lookup, length bits and
    /// polyline bits; the vertex bounds; and each area mask's grid and cells.
    static func gridFacts(_ grid: StreetGrid, maskAreas: [[Area]]) -> [UInt64] {
        var facts: [UInt64] = [UInt64(grid.segmentCount)]
        facts.reserveCapacity(grid.segmentCount * 16)
        for segment in 0 ..< grid.segmentCount {
            let physicalID = grid.physicalIDs[segment]
            facts.append(UInt64(physicalID))
            facts.append(UInt64(grid.areaCode(for: segment)) << 8 | UInt64(grid.roadClass(for: segment)))
            facts.append(grid.index(ofPhysicalID: physicalID).map { UInt64($0) } ?? UInt64.max)
            facts.append(grid.length(of: segment).bitPattern)
            let line = grid.polyline(for: segment)
            facts.append(UInt64(line.count))
            for point in line {
                facts.append(point.latitude.bitPattern)
                facts.append(point.longitude.bitPattern)
            }
        }
        for absent: UInt32 in [0, .max] {
            facts.append(grid.index(ofPhysicalID: absent).map { UInt64($0) } ?? UInt64.max)
        }
        let bounds = grid.vertexBounds
        facts += [bounds.minLatitude, bounds.maxLatitude, bounds.minLongitude, bounds.maxLongitude].map(\.bitPattern)
        for areas in maskAreas {
            let mask = grid.areaMask(areas: areas)
            facts += [mask.originLatitude.bitPattern, mask.originLongitude.bitPattern]
            facts += [UInt64(mask.rows), UInt64(mask.columns), UInt64(mask.cells.count)]
            var word: UInt64 = 0
            for (index, cell) in mask.cells.enumerated() {
                word = word << 8 | UInt64(cell)
                if index % 8 == 7 {
                    facts.append(word)
                    word = 0
                }
            }
            facts.append(word)
        }
        return facts
    }

    static func digest(_ words: [UInt64]) -> [UInt8] {
        words.withUnsafeBytes { Array(SHA256.hash(data: $0)) }
    }

    // MARK: File

    static let magic = Array("GRR1".utf8)

    static func encode(_ grids: [GridResults]) -> Data {
        var data = Data(magic)
        data.append(UInt8(grids.count))
        for grid in grids {
            data.append(grid.tag)
            append(UInt32(grid.records.count), to: &data)
            data.append(contentsOf: grid.gridDigest)
            data.append(contentsOf: grid.snapDigest)
            for record in grid.records {
                append(record.segment, to: &data)
                append(record.fraction, to: &data)
                append(record.distance, to: &data)
            }
        }
        return data
    }

    static func decode(_ data: Data) throws -> [GridResults] {
        let bytes = [UInt8](data)
        guard bytes.count >= 5, Array(bytes[0 ..< 4]) == magic else { throw CocoaError(.fileReadCorruptFile) }
        var offset = 5
        func read<T: FixedWidthInteger>(_: T.Type) throws -> T {
            let size = MemoryLayout<T>.size
            guard offset + size <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
            let value = bytes[offset ..< offset + size].reversed().reduce(T(0)) { $0 << 8 | T($1) }
            offset += size
            return value
        }
        func digest() throws -> [UInt8] {
            guard offset + 32 <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
            defer { offset += 32 }
            return Array(bytes[offset ..< offset + 32])
        }
        var grids: [GridResults] = []
        for _ in 0 ..< Int(bytes[4]) {
            let tag = try read(UInt8.self)
            let count = Int(try read(UInt32.self))
            let gridDigest = try digest()
            let snapDigest = try digest()
            var records: [Record] = []
            records.reserveCapacity(count)
            for _ in 0 ..< count {
                records.append(Record(
                    segment: try read(UInt32.self), fraction: try read(UInt64.self), distance: try read(UInt64.self)
                ))
            }
            grids.append(GridResults(tag: tag, gridDigest: gridDigest, snapDigest: snapDigest, records: records))
        }
        guard offset == bytes.count else { throw CocoaError(.fileReadCorruptFile) }
        return grids
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}
