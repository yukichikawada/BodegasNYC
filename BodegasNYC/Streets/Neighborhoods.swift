import Foundation
import OSLog

/// A region's neighborhoods (#297 PR 0): the city's code, name, borough,
/// block count and outline of each, and which one every street block is in.
/// Read from the sidecar beside the region's street file
/// (`nyc-neighborhoods.bin`), which `scripts/build-neighborhoods.py` writes.
///
/// Read in two steps (eng E1). `read` needs no street grid, so a neighborhood
/// has its name while another region is loaded. `index(for:)` hands out the
/// blocks' neighborhoods only for the grid the sidecar was made with.
///
/// Optional data: a sidecar with any fault is refused whole.
nonisolated struct Neighborhoods: Sendable, Equatable {
    /// Each way a sidecar is refused.
    nonisolated enum LoadError: Error, Equatable {
        /// The region names a sidecar the bundle does not have.
        case missingFile(String)
        case badMagic
        case unsupportedVersion(UInt16)
        case truncated
        /// Bytes left over after the last block's index.
        case countMismatch
        case regionMismatch(Int)
        /// A code or a name that is not UTF-8; the neighborhood's position.
        case badText(Int)
        case duplicateCode(String)
        /// No ring, one with under 3 points, or a coordinate that is not
        /// finite: nothing to draw or to fit a camera to.
        case badOutline(String)
        /// A block in a neighborhood past the last one.
        case badIndex(UInt8)
        /// The stored block count is not the number of blocks in it.
        case blockCountMismatch(String)
    }

    nonisolated struct Neighborhood: Sendable, Equatable, Identifiable {
        /// The city's code ("MN0202"): what saved milestones name.
        let code: String
        let name: String
        /// Its borough, as `Area.code`. Some of its blocks may carry another.
        let areaCode: UInt8
        let blockCount: Int
        /// Outer rings, simplified to 10 m, for drawing only. Each closes
        /// back to its first point, which is not repeated.
        let outline: [[Coordinate]]

        var id: String { code }
    }

    /// Which neighborhood each block of one street grid is in.
    nonisolated struct SegmentIndex: Sendable, Equatable {
        /// 0 for none, else the position in `all` plus 1.
        fileprivate let bytes: [UInt8]

        /// The position in `Neighborhoods.all` of the neighborhood that holds
        /// the grid's block `segment` (`StreetGrid.index(ofPhysicalID:)`), or
        /// `nil` for a block in none.
        func neighborhood(ofSegment segment: Int) -> Int? {
            bytes[segment] == 0 ? nil : Int(bytes[segment]) - 1
        }
    }

    /// By ascending city code.
    let all: [Neighborhood]
    /// Each code's position in `all`.
    private let positions: [String: Int]
    private let datasetStamp: UInt32
    private let regionID: Int
    private let segments: SegmentIndex

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BodegasNYC",
        category: "Neighborhoods"
    )

    /// `region`'s bundled neighborhoods, or `nil` when it has none or the
    /// sidecar is refused. Reads the whole file: call it off the main actor,
    /// once per region.
    static func read(_ region: Region, bundle: Bundle = Bundle(for: StreetGrid.self)) -> Neighborhoods? {
        guard let name = region.neighborhoodFile else { return nil }
        do {
            guard let url = bundle.url(forResource: name, withExtension: "bin") else {
                throw LoadError.missingFile(name)
            }
            return try Neighborhoods(data: Data(contentsOf: url), region: region)
        } catch {
            logger.error("\(name, privacy: .public) refused: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// The blocks' neighborhoods, or `nil` when the sidecar was made with
    /// another street file than `grid`'s.
    func index(for grid: StreetGrid) -> SegmentIndex? {
        guard datasetStamp == grid.datasetStamp, regionID == grid.regionID,
              segments.bytes.count == grid.segmentCount else {
            Self.logger.error("""
            neighborhoods refused for region \(grid.regionID): stamp \(datasetStamp), \(segments.bytes.count) blocks; \
            the grid has stamp \(grid.datasetStamp), \(grid.segmentCount) blocks
            """)
            return nil
        }
        return segments
    }

    /// The position in `all` of the city's `code`.
    func position(of code: String) -> Int? { positions[code] }

    func neighborhood(code: String) -> Neighborhood? { positions[code].map { all[$0] } }

    // MARK: Parsing

    /// Parses a sidecar and checks all that can be checked without its grid.
    init(data: Data, region: Region) throws {
        self = try data.withUnsafeBytes { raw in
            var reader = Reader(raw: raw)
            return try Self(&reader, region: region)
        }
    }

    private init(_ reader: inout Reader, region: Region) throws {
        guard try Array(reader.bytes(4)) == Array("MBNH".utf8) else { throw LoadError.badMagic }
        let version = try reader.uint16()
        guard version == 1 else { throw LoadError.unsupportedVersion(version) }
        datasetStamp = try reader.uint32()
        regionID = Int(try reader.uint16())
        guard regionID == region.id else { throw LoadError.regionMismatch(regionID) }
        let segmentCount = Int(try reader.uint32())
        let count = Int(try reader.uint16())
        var neighborhoods: [Neighborhood] = []
        var positions: [String: Int] = [:]
        for position in 0 ..< count {
            let neighborhood = try Self.readNeighborhood(&reader, position: position)
            guard positions.updateValue(position, forKey: neighborhood.code) == nil else {
                throw LoadError.duplicateCode(neighborhood.code)
            }
            neighborhoods.append(neighborhood)
        }
        let bytes = Array(try reader.bytes(segmentCount))
        guard reader.isAtEnd else { throw LoadError.countMismatch }
        var held = [Int](repeating: 0, count: 256)
        for byte in bytes { held[Int(byte)] += 1 }
        if let beyond = held.indices.first(where: { $0 > count && held[$0] > 0 }) {
            throw LoadError.badIndex(UInt8(beyond))
        }
        for (position, neighborhood) in neighborhoods.enumerated() {
            // Past 255 no byte can name it, so it holds nothing.
            let blocks = position + 1 < held.count ? held[position + 1] : 0
            guard blocks == neighborhood.blockCount else { throw LoadError.blockCountMismatch(neighborhood.code) }
        }
        all = neighborhoods
        self.positions = positions
        segments = SegmentIndex(bytes: bytes)
    }

    private static func readNeighborhood(_ reader: inout Reader, position: Int) throws -> Neighborhood {
        let codeBytes = try reader.bytes(6)
        let areaCode = try reader.uint8()
        let nameBytes = try reader.bytes(Int(try reader.uint16()))
        guard let code = String(validating: codeBytes, as: UTF8.self),
              let name = String(validating: nameBytes, as: UTF8.self) else { throw LoadError.badText(position) }
        let blockCount = Int(try reader.uint32())
        var outline: [[Coordinate]] = []
        for _ in 0 ..< (try reader.uint16()) {
            var ring: [Coordinate] = []
            for _ in 0 ..< (try reader.uint16()) {
                let longitude = Float(bitPattern: try reader.uint32())
                let latitude = Float(bitPattern: try reader.uint32())
                guard longitude.isFinite, latitude.isFinite else { throw LoadError.badOutline(code) }
                ring.append(Coordinate(latitude: Double(latitude), longitude: Double(longitude)))
            }
            outline.append(ring)
        }
        guard !outline.isEmpty, outline.allSatisfy({ $0.count >= 3 }) else { throw LoadError.badOutline(code) }
        return Neighborhood(code: code, name: name, areaCode: areaCode, blockCount: blockCount, outline: outline)
    }

    /// Little-endian values in order; each throws `truncated` past the end.
    private struct Reader {
        let raw: UnsafeRawBufferPointer
        var offset = 0

        var isAtEnd: Bool { offset == raw.count }

        private mutating func advance(_ size: Int) throws -> Int {
            guard size <= raw.count - offset else { throw LoadError.truncated }
            defer { offset += size }
            return offset
        }

        mutating func uint8() throws -> UInt8 { raw[try advance(1)] }
        mutating func uint16() throws -> UInt16 { ParsedStreets.uint16(raw, try advance(2)) }
        mutating func uint32() throws -> UInt32 { ParsedStreets.uint32(raw, try advance(4)) }

        mutating func bytes(_ count: Int) throws -> Slice<UnsafeRawBufferPointer> {
            let start = try advance(count)
            return raw[start ..< start + count]
        }
    }
}
