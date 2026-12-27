//
//  NeighborhoodsTests.swift
//  BodegasNYCTests
//
//  New York City's neighborhoods (#297 PR 0): the bundled sidecar against
//  its street file, reading it with no grid, and every way it is refused.
//  Which neighborhood a block belongs in is tested in
//  `scripts/test_build_neighborhoods.py`.
//

import Foundation
import Testing

@testable import BodegasNYC

struct NeighborhoodsTests {
    private typealias F = StreetFixtures
    private typealias LoadError = Neighborhoods.LoadError

    // MARK: A made-up sidecar

    private struct Entry {
        var code: [UInt8] = Array("AA0101".utf8)
        var name: [UInt8] = Array("First".utf8)
        var blocks: UInt32 = 2
        var rings: [[(Float, Float)]] = [[(-74, 40), (-73, 40), (-73, 41)]]
    }

    private static let second = Entry(code: Array("AA0102".utf8), name: Array("Second · Third".utf8), blocks: 1)

    /// The first neighborhood with another last outline point (longitude, latitude).
    private static func first(lastPoint: (Float, Float)) -> Entry {
        Entry(rings: [[(-74, 40), (-73, 40), lastPoint]])
    }

    /// Two neighborhoods over four blocks: 1 and 4 in the first, 3 in the second, 2 in none.
    private static func sidecar(
        magic: String = "MBNH", version: UInt16 = 1, stamp: UInt32 = 77, region: UInt16 = 1,
        entries: [Entry] = [Entry(), second], indexes: [UInt8] = [1, 0, 2, 1]
    ) -> Data {
        var data = Data(magic.utf8)
        func append(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        append(version)
        append(stamp)
        append(region)
        append(UInt32(indexes.count))
        append(UInt16(entries.count))
        for entry in entries {
            data.append(contentsOf: entry.code)
            append(UInt8(3))
            append(UInt16(entry.name.count))
            data.append(contentsOf: entry.name)
            append(entry.blocks)
            append(UInt16(entry.rings.count))
            for ring in entry.rings {
                append(UInt16(ring.count))
                for (longitude, latitude) in ring {
                    append(longitude.bitPattern)
                    append(latitude.bitPattern)
                }
            }
        }
        data.append(contentsOf: indexes)
        return data
    }

    private static func grid(stamp: UInt32 = 77, regionID: Int = 1, blocks: UInt32 = 4) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: regionID, segments: (1 ... blocks).map { id in
            let y = Double(id) * 100
            return StreetGrid.Segment(
                physicalID: id, areaCode: 1, coordinates: [F.coordinate(x: 0, y: y), F.coordinate(x: 80, y: y)]
            )
        })
    }

    /// What `Neighborhoods.read` gives for New York City when its bundle holds `data`, or no file.
    private static func read(_ data: Data?) throws -> Neighborhoods? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "neighborhoods-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try data?.write(to: folder.appending(path: "nyc-neighborhoods.bin"))
        return Neighborhoods.read(.newYorkCity, bundle: try #require(Bundle(url: folder)))
    }

    /// protects=a sound sidecar read from a bundle gives each neighborhood's code, name, borough, count and outline,
    /// and each block's neighborhood or none; fails_when=a field is read wrong, longitude and latitude are swapped,
    /// or an index is one off; no_claim=a made-up file; the shipped one is `bundledCounts`'s.
    @Test func aSoundSidecarGivesNamesOutlinesAndBlocks() throws {
        let neighborhoods = try #require(try Self.read(Self.sidecar()))
        #expect(neighborhoods.all.map(\.code) == ["AA0101", "AA0102"])
        #expect(neighborhoods.all.map(\.name) == ["First", "Second · Third"])
        #expect(neighborhoods.all.map(\.blockCount) == [2, 1] && neighborhoods.all.map(\.areaCode) == [3, 3])
        #expect(neighborhoods.all[0].outline == [[
            Coordinate(latitude: 40, longitude: -74), Coordinate(latitude: 40, longitude: -73),
            Coordinate(latitude: 41, longitude: -73)
        ]])
        let index = try #require(neighborhoods.index(for: Self.grid()))
        #expect((0 ..< 4).map { index.neighborhood(ofSegment: $0) } == [0, nil, 1, 0])
    }

    /// protects=#297 criterion 2: a sidecar with one fault is refused for that fault, and `read` gives nil, never a
    /// part of it; fails_when=a fault loads, traps, or is taken for another; no_claim=the listed faults only; there
    /// is no checksum, so two blocks swapped between neighborhoods would load.
    @Test func eachFaultRefusesTheWholeSidecar() throws {
        let cases: [(Data, LoadError)] = [
            (Self.sidecar(magic: "MBRD"), .badMagic),
            (Self.sidecar(version: 2), .unsupportedVersion(2)),
            (Self.sidecar(region: 2), .regionMismatch(2)),
            (Self.sidecar().dropLast(), .truncated),
            (Self.sidecar() + Data([0]), .countMismatch),
            (Self.sidecar(entries: [Entry(), Entry(blocks: 1)]), .duplicateCode("AA0101")),
            (Self.sidecar(entries: [Entry(), Entry(code: Array("AA010".utf8) + [0xFF], blocks: 1)]), .badText(1)),
            (Self.sidecar(entries: [Entry(name: [0xC3, 0x28]), Self.second]), .badText(0)),
            (Self.sidecar(entries: [Entry(rings: []), Self.second]), .badOutline("AA0101")),
            (Self.sidecar(entries: [Entry(rings: [[(-74, 40), (-73, 40)]]), Self.second]), .badOutline("AA0101")),
            (Self.sidecar(entries: [Self.first(lastPoint: (.nan, 41)), Self.second]), .badOutline("AA0101")),
            (Self.sidecar(entries: [Self.first(lastPoint: (-73, .infinity)), Self.second]), .badOutline("AA0101")),
            (Self.sidecar(entries: [Self.first(lastPoint: (-.infinity, 41)), Self.second]), .badOutline("AA0101")),
            (Self.sidecar(indexes: [1, 3, 2, 1]), .badIndex(3)),
            (Self.sidecar(indexes: [1, 1, 2, 1]), .blockCountMismatch("AA0101")),
            (Self.sidecar(indexes: [1, 0, 0, 1]), .blockCountMismatch("AA0102"))
        ]
        for (data, error) in cases {
            #expect(throws: error) { try Neighborhoods(data: data, region: .newYorkCity) }
            #expect(try Self.read(data) == nil, "\(error)")
        }
    }

    /// protects=a sidecar cut short at any byte is refused as truncated; fails_when=a length is trusted past the
    /// end, or a short file loads; no_claim=a file cut and padded back to length.
    @Test func aSidecarCutShortAnywhereIsRefused() {
        let whole = Self.sidecar()
        for length in 0 ..< whole.count {
            #expect(throws: LoadError.truncated) {
                try Neighborhoods(data: whole.prefix(length), region: .newYorkCity)
            }
        }
    }

    /// protects=eng E1's second step: with a grid of another stamp, block count or region the block index is nil
    /// while the names stay; fails_when=blocks of one street file are read with another's index; no_claim=a street
    /// file changed without a new stamp or count.
    @Test func theBlockIndexNeedsTheGridItWasMadeWith() throws {
        let neighborhoods = try Neighborhoods(data: Self.sidecar(), region: .newYorkCity)
        #expect(neighborhoods.index(for: Self.grid()) != nil)
        #expect(neighborhoods.index(for: Self.grid(stamp: 78)) == nil)
        #expect(neighborhoods.index(for: Self.grid(blocks: 3)) == nil)
        #expect(neighborhoods.index(for: Self.grid(blocks: 5)) == nil)
        #expect(neighborhoods.index(for: Self.grid(regionID: 2)) == nil)
        #expect(neighborhoods.all.map(\.name) == ["First", "Second · Third"])
    }

    /// protects=a region without neighborhoods, and one whose file is missing from the bundle, read as nil;
    /// fails_when=either traps, or a region other than New York City names a file; no_claim=what a screen shows then
    /// (PR 1).
    @Test func aRegionWithoutASidecarHasNone() throws {
        #expect(RegionCatalog.shipped.regions.map(\.neighborhoodFile) == ["nyc-neighborhoods", nil, nil])
        #expect(Neighborhoods.read(.lancaster) == nil && Neighborhoods.read(.bayArea) == nil)
        #expect(try Self.read(nil) == nil)
    }

    // MARK: The bundled sidecar

    /// protects=eng test 3, criterion 21's reader half: the shipped names, codes, boroughs and outlines are read with
    /// no street grid; fails_when=the reader needs a grid, a name is not tidied, a borough's neighborhoods are lost,
    /// or an outline leaves the city; no_claim=that a row shows the name (PR 1), or that each name is right.
    @Test func bundledNamesNeedNoGrid() throws {
        let neighborhoods = try #require(Neighborhoods.read(.newYorkCity))
        let names = Dictionary(uniqueKeysWithValues: neighborhoods.all.map { ($0.code, $0.name) })
        #expect(names["MN0202"] == "Greenwich Village" && names["MN0201"] == "SoHo · Little Italy · Hudson Square")
        #expect(names["BK0301"] == "Bedford-Stuyvesant (West)" && names["BX1004"] == "Co-op City")
        #expect(names["QN0101"] == "Astoria (North) · Ditmars-Steinway")
        let perBorough = Region.newYorkCity.areas.map { area in
            neighborhoods.all.count { $0.areaCode == area.code }
        }
        // Manhattan, Brooklyn, Queens, Bronx, Staten Island.
        #expect(perBorough == [32, 53, 59, 37, 16])
        #expect(neighborhoods.all.map(\.code) == names.keys.sorted())
        for item in neighborhoods.all {
            #expect(item.outline.joined().allSatisfy(Region.newYorkCity.bounds.contains), "\(item.name)")
        }
    }

    /// protects=criterion 1: the shipped sidecar's totals, with each block placed by its midpoint by length in metres,
    /// as `build-region-streets.py` places blocks in areas; fails_when=the sidecar is built by another rule or from
    /// other data (a midpoint measured in degrees moves 13 blocks: 94,986 in all, 204 in Greenwich Village);
    /// no_claim=that the city drew a boundary on the right side of a block.
    @Test func bundledCounts() throws {
        let neighborhoods = try #require(Neighborhoods.read(.newYorkCity))
        let grid = try StreetGridLoader.shared.grid(for: Region.newYorkCity.id)
        let counts = neighborhoods.all.map(\.blockCount)
        #expect(counts.count == 197 && counts.min() == 114 && counts.max() == 1_597)
        #expect(counts.sorted()[98] == 408, "the median")
        #expect(neighborhoods.all.first { $0.code == "MN0202" }?.blockCount == 203, "Greenwich Village")
        #expect(counts.reduce(0, +) == 94_987)
        #expect(grid.segmentCount - counts.reduce(0, +) == 4_373)
    }

    /// protects=eng E7: the shipped sidecar carries the shipped street file's stamp and block count, and its indexes
    /// are in that file's order: every block it puts in a neighborhood touches that neighborhood's outline's box;
    /// fails_when=the street file is rebuilt without the sidecar, or the indexes are shifted or shuffled;
    /// no_claim=which side of a boundary a block is on.
    @Test func bundledSidecarMatchesTheStreetFile() throws {
        let neighborhoods = try #require(Neighborhoods.read(.newYorkCity))
        let grid = try StreetGridLoader.shared.grid(for: Region.newYorkCity.id)
        let index = try #require(neighborhoods.index(for: grid), "run scripts/build-neighborhoods.py")
        let boxes = neighborhoods.all.map { Self.box($0.outline.joined(), grownBy: 0.0002) }
        var astray = 0
        for segment in 0 ..< grid.segmentCount {
            guard let position = index.neighborhood(ofSegment: segment) else { continue }
            if !Self.box(grid.polyline(for: segment), grownBy: 0).overlaps(boxes[position]) { astray += 1 }
        }
        #expect(astray == 0)
    }

    private static func box(_ points: some Sequence<Coordinate>, grownBy margin: Double) -> RegionBounds {
        var box = (south: 90.0, north: -90.0, west: 180.0, east: -180.0)
        for point in points {
            box = (min(box.south, point.latitude), max(box.north, point.latitude),
                   min(box.west, point.longitude), max(box.east, point.longitude))
        }
        return RegionBounds(
            minLatitude: box.south - margin, maxLatitude: box.north + margin,
            minLongitude: box.west - margin, maxLongitude: box.east + margin
        )
    }

    /// protects=criterion 15: the shipped sidecar is under 600 KB; fails_when=outlines are written unsimplified;
    /// no_claim=its size in the compressed app.
    @Test func bundledSidecarIsSmall() throws {
        let url = try #require(Bundle(for: StreetGrid.self).url(forResource: "nyc-neighborhoods", withExtension: "bin"))
        #expect(try Data(contentsOf: url).count < 600_000)
    }
}
