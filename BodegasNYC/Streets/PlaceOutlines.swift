import Foundation
import OSLog

/// The outline of every place that has milestones (#323 PR 0): each region's
/// total and its listed areas (`MilestoneCatalog.places(in:)`), for drawing
/// their badges. Read from `place-outlines.bin`, which
/// `scripts/build-place-outlines.py` writes; it needs no street grid.
///
/// Optional data: a file with any fault is refused whole.
nonisolated struct PlaceOutlines: Sendable, Equatable {
    /// Each way the file is refused.
    nonisolated enum LoadError: Error, Equatable {
        case missingFile
        case badMagic
        case unsupportedVersion(UInt16)
        case truncated
        /// Bytes left over after the last outline.
        case countMismatch
        /// Not a region of the catalog.
        case unknownRegion(Int)
        /// Neither 0, the region's total, nor one of its listed areas.
        case unknownArea(region: Int, code: UInt8)
        case duplicate(region: Int, code: UInt8)
        /// No ring, or one with under 3 points: nothing to draw.
        case badOutline(region: Int, code: UInt8)
        /// A coordinate that is not finite, or outside the region's bounds
        /// grown by `boundsMargin`: it would scale the badge to nothing.
        case badPoint(region: Int, code: UInt8)
    }

    static let resourceName = "place-outlines"

    /// How far past its region's bounds an outline may run, in degrees. The
    /// bounds are the streets', and a county goes on past its last street.
    static let boundsMargin = 0.05

    /// Outer rings, largest first, simplified to 50 m, for drawing only. Each
    /// closes back to its first point, which is not repeated.
    private let outlines: [MilestoneSubject: [[Coordinate]]]

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BodegasNYC",
        category: "PlaceOutlines"
    )

    /// The bundled outlines, or `nil` when the file is missing or refused.
    /// Reads the whole file: call it off the main actor, once.
    static func read(bundle: Bundle = Bundle(for: StreetGrid.self)) -> PlaceOutlines? {
        do {
            guard let url = bundle.url(forResource: resourceName, withExtension: "bin") else {
                throw LoadError.missingFile
            }
            return try PlaceOutlines(data: Data(contentsOf: url))
        } catch {
            logger.error("\(resourceName, privacy: .public) refused: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// `subject`'s rings, or `nil` for one that is not a place.
    func outline(of subject: MilestoneSubject) -> [[Coordinate]]? { outlines[subject] }

    /// Every place that has an outline.
    var subjects: Set<MilestoneSubject> { Set(outlines.keys) }

    // MARK: Parsing

    init(data: Data, catalog: RegionCatalog = .shipped) throws {
        outlines = try data.withUnsafeBytes { raw in
            var reader = Reader(raw: raw)
            return try Self.readOutlines(&reader, catalog: catalog)
        }
    }

    private static func readOutlines(
        _ reader: inout Reader, catalog: RegionCatalog
    ) throws -> [MilestoneSubject: [[Coordinate]]] {
        for byte in "MBPO".utf8 {
            guard try reader.uint8() == byte else { throw LoadError.badMagic }
        }
        let version = try reader.uint16()
        guard version == 1 else { throw LoadError.unsupportedVersion(version) }
        var outlines: [MilestoneSubject: [[Coordinate]]] = [:]
        for _ in 0 ..< (try reader.uint16()) {
            let regionID = Int(try reader.uint16())
            let code = try reader.uint8()
            guard let region = catalog.region(id: regionID) else { throw LoadError.unknownRegion(regionID) }
            guard code == 0 || region.listedAreas.contains(where: { $0.code == code }) else {
                throw LoadError.unknownArea(region: regionID, code: code)
            }
            let subject: MilestoneSubject = code == 0 ? .region(regionID) : .area(region: regionID, code: code)
            let rings = try readRings(&reader, region: region, code: code)
            guard outlines.updateValue(rings, forKey: subject) == nil else {
                throw LoadError.duplicate(region: regionID, code: code)
            }
        }
        guard reader.isAtEnd else { throw LoadError.countMismatch }
        return outlines
    }

    private static func readRings(_ reader: inout Reader, region: Region, code: UInt8) throws -> [[Coordinate]] {
        let bounds = region.bounds.grown(by: boundsMargin)
        var rings: [[Coordinate]] = []
        for _ in 0 ..< (try reader.uint16()) {
            var ring: [Coordinate] = []
            for _ in 0 ..< (try reader.uint16()) {
                let longitude = Double(Float(bitPattern: try reader.uint32()))
                let latitude = Double(Float(bitPattern: try reader.uint32()))
                let point = Coordinate(latitude: latitude, longitude: longitude)
                // `contains` is false for a value that is not finite.
                guard bounds.contains(point) else { throw LoadError.badPoint(region: region.id, code: code) }
                ring.append(point)
            }
            rings.append(ring)
        }
        guard !rings.isEmpty, rings.allSatisfy({ $0.count >= 3 }) else {
            throw LoadError.badOutline(region: region.id, code: code)
        }
        return rings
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
    }
}

private nonisolated extension RegionBounds {
    func grown(by degrees: Double) -> RegionBounds {
        RegionBounds(
            minLatitude: minLatitude - degrees, maxLatitude: maxLatitude + degrees,
            minLongitude: minLongitude - degrees, maxLongitude: maxLongitude + degrees
        )
    }
}
