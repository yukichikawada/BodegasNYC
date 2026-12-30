//
//  PlaceOutlinesTests.swift
//  BodegasNYCTests
//
//  The outlines place badges are drawn from (#323 PR 0): the bundled file
//  against the milestone catalog, and every way a file is refused. How the
//  outlines are made is tested in `scripts/test_build_place_outlines.py`.
//

import Foundation
import Testing

@testable import BodegasNYC

struct PlaceOutlinesTests {
    private typealias LoadError = PlaceOutlines.LoadError

    // MARK: A made-up file

    private struct Entry {
        var region: UInt16 = 1
        var code: UInt8 = 0
        /// Points as (longitude, latitude).
        var rings: [[(Float, Float)]] = [[(-74, 40.6), (-74, 40.75), (-73.75, 40.75)]]
    }

    private static let lancaster = Entry(region: 2, code: 1, rings: [
        [(-118.25, 34.5), (-118.25, 34.75), (-118, 34.75), (-118, 34.5)],
        [(-117.75, 34.5), (-117.75, 34.625), (-117.6875, 34.5)]
    ])

    private static func file(
        magic: String = "MBPO", version: UInt16 = 1, count: UInt16? = nil, _ entries: [Entry] = [Entry(), lancaster]
    ) -> Data {
        var data = Data(magic.utf8)
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(version)
        append(count ?? UInt16(entries.count))
        for entry in entries {
            append(entry.region)
            append(entry.code)
            append(UInt16(entry.rings.count))
            for ring in entry.rings {
                append(UInt16(ring.count))
                for (longitude, latitude) in ring {
                    append(longitude.bitPattern)
                    append(latitude.bitPattern)
                }
            }
        }
        return data
    }

    /// The first outline with another last point.
    private static func file(lastPoint: (Float, Float)) -> Data {
        file([Entry(rings: [[(-74, 40.6), (-74, 40.75), lastPoint]]), lancaster])
    }

    /// What `PlaceOutlines.read` gives when its bundle holds `data`, or no file.
    private static func read(_ data: Data?) throws -> PlaceOutlines? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "outlines-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try data?.write(to: folder.appending(path: "place-outlines.bin"))
        return PlaceOutlines.read(bundle: try #require(Bundle(url: folder)))
    }

    /// protects=a sound file read from a bundle gives each place its own rings, in order, by its milestone subject;
    /// fails_when=longitude and latitude are swapped, a ring is lost, or a total and an area are mixed up;
    /// no_claim=a made-up file; the shipped one is `everyPlaceHasAnOutline`'s.
    @Test func aSoundFileGivesEachPlaceItsRings() throws {
        let outlines = try #require(try Self.read(Self.file()))
        #expect(outlines.subjects == [.region(1), .area(region: 2, code: 1)])
        #expect(outlines.outline(of: .region(1)) == [[
            Coordinate(latitude: Double(Float(40.6)), longitude: -74), Coordinate(latitude: 40.75, longitude: -74),
            Coordinate(latitude: 40.75, longitude: -73.75)
        ]])
        #expect(outlines.outline(of: .area(region: 2, code: 1))?.map(\.count) == [4, 3])
        #expect(outlines.outline(of: .region(2)) == nil && outlines.outline(of: .area(region: 1, code: 1)) == nil)
        #expect(outlines.outline(of: .anywhere) == nil && outlines.outline(of: .route(region: 2, id: 405)) == nil)
    }

    /// protects=#323 criteria 1 and 16: a file with one fault is refused for that fault, and `read` gives nil, never
    /// a part of it; fails_when=a fault loads, traps, or is taken for another; no_claim=the listed faults only; there
    /// is no checksum, so a point moved inside the region would load.
    @Test func eachFaultRefusesTheWholeFile() throws {
        let noRing = Entry(rings: [])
        let twoPoints = Entry(rings: [[(-74, 40.6), (-74, 40.75)]])
        let cases: [(Data, LoadError)] = [
            (Self.file(magic: "MBNH"), .badMagic),
            (Self.file(version: 2), .unsupportedVersion(2)),
            (Self.file().dropLast(), .truncated),
            (Self.file(count: 3), .truncated),
            (Self.file() + Data([0]), .countMismatch),
            (Self.file(count: 1), .countMismatch),
            (Self.file([Entry(region: 4)]), .unknownRegion(4)),
            // Los Angeles County outside Lancaster is an area, but not a listed one.
            (Self.file([Entry(region: 2, code: 2)]), .unknownArea(region: 2, code: 2)),
            (Self.file([Entry(code: 6)]), .unknownArea(region: 1, code: 6)),
            (Self.file([Entry(), Self.lancaster, Entry()]), .duplicate(region: 1, code: 0)),
            (Self.file([noRing]), .badOutline(region: 1, code: 0)),
            (Self.file([twoPoints]), .badOutline(region: 1, code: 0))
        ]
        for (data, error) in cases {
            #expect(throws: error) { try PlaceOutlines(data: data) }
            #expect(try Self.read(data) == nil, "\(error)")
        }
        #expect(try Self.read(nil) == nil)
    }

    /// protects=#323 E4: a point that is not finite, or more than 0.05 degrees outside its own region's bounds, refuses
    /// the file, on each side; one 0.04 outside is read; fails_when=such a point loads, or another region's bounds are
    /// asked; no_claim=a wrong point inside the bounds.
    @Test func aPointOutsideItsRegionRefusesTheFile() throws {
        let bounds = Region.newYorkCity.bounds
        func points(outsideBy margin: Double) -> [(Float, Float)] {
            [
                (Float(bounds.minLongitude - margin), 40.7), (Float(bounds.maxLongitude + margin), 40.7),
                (-74, Float(bounds.minLatitude - margin)), (-74, Float(bounds.maxLatitude + margin))
            ]
        }
        let notFinite: [(Float, Float)] = [
            (.nan, 40.7), (-74, .nan), (.infinity, 40.7), (-.infinity, 40.7), (-74, .infinity), (-74, -.infinity)
        ]
        // The last two: in Lancaster, and with longitude and latitude swapped.
        for point in notFinite + points(outsideBy: 0.06) + [(-118.1, 34.7), (40.7, -74)] {
            let data = Self.file(lastPoint: point)
            #expect(throws: LoadError.badPoint(region: 1, code: 0)) { try PlaceOutlines(data: data) }
            #expect(try Self.read(data) == nil, "\(point)")
        }
        for point in points(outsideBy: 0.04) {
            #expect(try Self.read(Self.file(lastPoint: point)) != nil, "\(point)")
        }
    }

    /// protects=a file cut short at any byte is refused as truncated; fails_when=a length is trusted past the end, or
    /// a short file loads; no_claim=a file cut and padded back to length.
    @Test func aFileCutShortAnywhereIsRefused() {
        let whole = Self.file()
        for length in 0 ..< whole.count {
            #expect(throws: LoadError.truncated) { try PlaceOutlines(data: whole.prefix(length)) }
        }
    }

    // MARK: The bundled file

    /// protects=#323 criterion 1: the shipped file has an outline for every place with milestones, 6, 2 and 3 by region,
    /// and for nothing else, read with no street grid; fails_when=a place is added to the catalog without an outline,
    /// or an area's code changes; no_claim=that each outline is the right place's (`eachOutlineIsItsPlaces`).
    @Test func everyPlaceHasAnOutline() throws {
        let outlines = try #require(PlaceOutlines.read(), "run scripts/build-place-outlines.py")
        let places = RegionCatalog.shipped.regions.map(MilestoneCatalog.places)
        #expect(places.map(\.count) == [6, 2, 3])
        #expect(outlines.subjects == Set(places.joined()))
    }

    /// protects=how many pieces each badge has: San Francisco with Treasure Island, New York City with Staten Island
    /// apart, every other place in one; fails_when=a speck (the Farallon Islands, Catalina) is written, a county border
    /// is left in a merged outline, or Treasure Island is lost; no_claim=how a badge looks.
    @Test func piecesOfEachPlace() throws {
        let outlines = try #require(PlaceOutlines.read())
        let two: Set<MilestoneSubject> = [.region(1), .area(region: 3, code: 1)]
        for subject in outlines.subjects {
            #expect(outlines.outline(of: subject)?.count == (two.contains(subject) ? 2 : 1), "\(subject)")
        }
    }

    /// protects=each shipped outline is its own place's: it holds a point in the middle of that place and none of the
    /// region's other listed places' points; criterion 20: every piece reaches into its region's bounds;
    /// fails_when=two places' outlines are swapped, or a piece is outside; no_claim=the edges, which the build script
    /// holds against the street blocks.
    @Test func eachOutlineIsItsPlaces() throws {
        let outlines = try #require(PlaceOutlines.read())
        let inside: [MilestoneSubject: Coordinate] = [
            .area(region: 1, code: 1): Coordinate(latitude: 40.7549, longitude: -73.9840), // Bryant Park
            .area(region: 1, code: 2): Coordinate(latitude: 40.8506, longitude: -73.8770), // the Bronx Zoo
            .area(region: 1, code: 3): Coordinate(latitude: 40.6602, longitude: -73.9690), // Prospect Park
            .area(region: 1, code: 4): Coordinate(latitude: 40.7282, longitude: -73.7949), // Fresh Meadows
            .area(region: 1, code: 5): Coordinate(latitude: 40.5795, longitude: -74.1502), // New Springville
            .area(region: 2, code: 1): Coordinate(latitude: 34.6981, longitude: -118.1367), // downtown Lancaster
            .area(region: 3, code: 1): Coordinate(latitude: 37.7599, longitude: -122.4148), // the Mission
            .area(region: 3, code: 2): Coordinate(latitude: 37.6941, longitude: -122.0864) // Castro Valley Boulevard
        ]
        #expect(outlines.subjects == Set(inside.keys).union([.region(1), .region(2), .region(3)]))
        for subject in outlines.subjects {
            let rings = try #require(outlines.outline(of: subject))
            let region = try #require(subject.regionID.flatMap(RegionCatalog.shipped.region))
            #expect(rings.allSatisfy { $0.contains(where: region.bounds.contains) }, "\(subject)")
            for (place, point) in inside {
                let belongs = subject == place || subject == place.regionID.map(MilestoneSubject.region)
                #expect(Self.holds(rings, point) == belongs, "\(place) in \(subject)")
            }
        }
    }

    /// Whether `point` is in one of `rings`, by even-odd.
    private static func holds(_ rings: [[Coordinate]], _ point: Coordinate) -> Bool {
        rings.contains { ring in
            zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(false) { inside, edge in
                let (start, end) = edge
                guard (start.latitude > point.latitude) != (end.latitude > point.latitude) else { return inside }
                let along = (point.latitude - start.latitude) / (end.latitude - start.latitude)
                return point.longitude < start.longitude + along * (end.longitude - start.longitude) ? !inside : inside
            }
        }
    }

    /// protects=#323 criterion 2: the shipped file is under 200 KB; fails_when=outlines are written unsimplified from
    /// a finer source; no_claim=its size in the compressed app.
    @Test func bundledFileIsSmall() throws {
        let url = try #require(Bundle(for: StreetGrid.self).url(forResource: "place-outlines", withExtension: "bin"))
        #expect(try Data(contentsOf: url).count < 200_000)
    }
}
