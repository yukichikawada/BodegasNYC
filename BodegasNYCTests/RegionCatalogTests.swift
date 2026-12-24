//
//  RegionCatalogTests.swift
//  BodegasNYCTests
//
//  The region catalog (#249 spec PR 1 item 1, eng A3): New York City's
//  bounds, areas and codes against the bundled file, lookup by coordinate,
//  and the rule that no two regions overlap.
//

import Foundation
import Testing

@testable import BodegasNYC

struct RegionCatalogTests {
    /// protects=the catalog's NYC bounds are the street file's vertex box grown by 0.01 degrees, written as
    /// literals rounded outward by at most 0.0001; fails_when=a literal drifts from the file, is rounded inward
    /// (a street vertex would fall outside its own region), or the margin is not applied; no_claim=that 0.01
    /// degrees is the right margin for GPS at the city's edge (spec choice).
    @Test func newYorkCityBoundsAreTheFileBoxGrownByATenthOfADegree() throws {
        let file = try StreetGrid.load(.newYorkCity).vertexBounds
        let bounds = Region.newYorkCity.bounds
        let tolerance = 0.000_1
        #expect(bounds.minLatitude <= file.minLatitude - 0.01 && bounds.minLatitude >= file.minLatitude - 0.01 - tolerance)
        #expect(bounds.maxLatitude >= file.maxLatitude + 0.01 && bounds.maxLatitude <= file.maxLatitude + 0.01 + tolerance)
        #expect(bounds.minLongitude <= file.minLongitude - 0.01 && bounds.minLongitude >= file.minLongitude - 0.01 - tolerance)
        #expect(bounds.maxLongitude >= file.maxLongitude + 0.01 && bounds.maxLongitude <= file.maxLongitude + 0.01 + tolerance)
    }

    /// protects=eng A3: NYC's areas are listed in today's display order with the codes the file writes
    /// (Manhattan 1, Bronx 2, Brooklyn 3, Queens 4, Staten Island 5), and each named borough's bundled count
    /// is 9,300 / 23,462 / 37,882 / 13,987 / 14,729; fails_when=a code points at another borough's blocks (a
    /// borough would show another's total), the order follows the codes, or a header count and the segments
    /// disagree; no_claim=that the 2026-10 CSCL counts are current.
    @Test func newYorkCityAreasCarryTheFileCodesAndBoroughCounts() throws {
        let region = Region.newYorkCity
        #expect(region.areas.map(\.name) == ["Manhattan", "Brooklyn", "Queens", "Bronx", "Staten Island"])
        #expect(region.areas.map(\.code) == [1, 3, 4, 2, 5])
        #expect(region.areas.map(\.shortName) == ["MN", "BK", "QN", "BX", "SI"])
        #expect(region.areas.allSatisfy { $0.modes == [.walking] })
        let grid = try StreetGrid.load(region)
        let byName = Dictionary(uniqueKeysWithValues: region.areas.map { ($0.name, grid.blockCounts[$0.code]) })
        #expect(byName == [
            "Manhattan": 9_300, "Brooklyn": 23_462, "Queens": 37_882, "Bronx": 13_987, "Staten Island": 14_729
        ])
        var segments: [UInt8: Int] = [:]
        for code in grid.areaCodes { segments[code, default: 0] += 1 }
        #expect(segments == grid.blockCounts)
        #expect(grid.regionID == region.id && grid.roadClasses.allSatisfy { $0 == 0 })
    }

    /// protects=the rest of NYC's entry: id 1, "NYC", New York's zone, blocks, today's fallback camera and its
    /// street file; fails_when=a field that saved rows, day keys or the map read changes; no_claim=that any
    /// screen reads `center`, `span` or `distanceStyle` yet (PR 3).
    @Test func newYorkCityEntry() {
        let region = Region.newYorkCity
        #expect(region.id == 1 && region.id == RegionCatalog.legacyRegionID)
        #expect(region.name == "New York City" && region.shortName == "NYC")
        #expect(region.timeZone.identifier == "America/New_York")
        #expect(region.center == Coordinate(latitude: 40.7128, longitude: -74.0060) && region.span == 0.2)
        #expect(region.distanceStyle == .blocks && region.streetFile == "nyc-streets")
        // #252 PR B: the Bay Area is region 3.
        #expect(RegionCatalog.shipped.regions.map(\.id) == [1, 2, 3])
        #expect(RegionCatalog.shipped.firstRun == region, "New York City on a first run (spec PR 3 item 1)")
    }

    /// protects=`region(containing:)` with two regions: a Midtown fix is in New York City, a fix in downtown
    /// Lancaster and one in downtown Los Angeles in region 2 (the county's box since #251 PR A), one in the
    /// Atlantic or in San Diego in neither, and an edge counts as inside; fails_when=lookup ignores the bounds,
    /// returns the first region for every coordinate, or treats an edge as outside; no_claim=whether a fix
    /// inside a box has streets near it (A7, `RegionAvailabilityTests`).
    @Test func regionContainingACoordinate() {
        let catalog = RegionCatalog.shipped
        #expect(catalog.region(containing: Coordinate(latitude: 40.7549, longitude: -73.9840))?.id == 1)
        #expect(catalog.region(containing: Coordinate(latitude: 34.6868, longitude: -118.1542))?.id == 2)
        #expect(catalog.region(containing: Coordinate(latitude: 40.3, longitude: -73.5)) == nil)
        #expect(catalog.region(containing: Coordinate(latitude: 34.0522, longitude: -118.2437))?.id == 2)
        #expect(catalog.region(containing: Coordinate(latitude: 32.7157, longitude: -117.1611)) == nil)
        let bounds = Region.newYorkCity.bounds
        #expect(catalog.region(containing: Coordinate(latitude: bounds.minLatitude, longitude: bounds.maxLongitude))?.id == 1)
        let lancaster = Region.lancaster.bounds
        #expect(catalog.region(containing: Coordinate(latitude: lancaster.maxLatitude, longitude: lancaster.minLongitude))?.id == 2)
        #expect(catalog.region(id: 1) == .newYorkCity && catalog.region(id: 2) == .lancaster)
        // #252 PR B: region 3 is the Bay Area; 4 is unknown.
        #expect(catalog.region(id: 3) == .bayArea && catalog.region(id: 4) == nil)
    }

    /// protects=spec item 1: no two regions of the shipped catalog overlap, so a coordinate is in one region at
    /// most; and the overlap check itself tells touching, overlapping and apart boxes apart; fails_when=a new
    /// entry's bounds reach into another's, or the check is vacuous; no_claim=New York City and Lancaster are a
    /// continent apart, so the catalog half is a guard for later regions (the Bay Area, LA County in stage 2).
    @Test func regionBoundsNeverOverlap() {
        let regions = RegionCatalog.shipped.regions
        #expect(regions.count == 3) // #252 PR B: the Bay Area
        for (index, region) in regions.enumerated() {
            for other in regions.dropFirst(index + 1) {
                #expect(!region.bounds.overlaps(other.bounds), "\(region.id) overlaps \(other.id)")
            }
        }
        let unit = RegionBounds(minLatitude: 0, maxLatitude: 1, minLongitude: 0, maxLongitude: 1)
        #expect(unit.overlaps(RegionBounds(minLatitude: 0.5, maxLatitude: 2, minLongitude: 0.5, maxLongitude: 2)))
        #expect(unit.overlaps(RegionBounds(minLatitude: 1, maxLatitude: 2, minLongitude: 0, maxLongitude: 1)))
        #expect(!unit.overlaps(RegionBounds(minLatitude: 1.01, maxLatitude: 2, minLongitude: 0, maxLongitude: 1)))
        #expect(!unit.overlaps(.newYorkCityBounds))
    }

    /// protects=AC 6's bounds half and spec PR 2 item 3, with #251 PR A item 6: region 2's catalog bounds
    /// are its street file's vertex box (the whole county since #251) grown by 0.01 degrees, written as
    /// literals rounded outward by at most 0.0001, so every vertex is inside them; the file is region 2 with
    /// two areas (Lancaster 1, the rest of the county 2) and the bundled loader reads it; fails_when=a literal
    /// drifts from the file or is rounded inward, the margin is missing, or the loader cannot find region 2's
    /// file; no_claim=that 0.01 degrees is the right margin, or that the file's streets are right (the
    /// build script's report).
    @Test func lancasterBoundsAreTheFileBoxGrownByATenthOfADegree() throws {
        let grid = try StreetGridLoader.shared.grid(for: 2)
        let file = grid.vertexBounds
        let bounds = Region.lancaster.bounds
        let tolerance = 0.000_1
        #expect(bounds.minLatitude <= file.minLatitude - 0.01 && bounds.minLatitude >= file.minLatitude - 0.01 - tolerance)
        #expect(bounds.maxLatitude >= file.maxLatitude + 0.01 && bounds.maxLatitude <= file.maxLatitude + 0.01 + tolerance)
        #expect(bounds.minLongitude <= file.minLongitude - 0.01 && bounds.minLongitude >= file.minLongitude - 0.01 - tolerance)
        #expect(bounds.maxLongitude >= file.maxLongitude + 0.01 && bounds.maxLongitude <= file.maxLongitude + 0.01 + tolerance)
        #expect(grid.regionID == 2 && grid.blockCounts == [1: 8_148, 2: 278_616] && grid.datasetStamp == 0x77D7_ECC2)
        // #252 PR B: region 3 is the Bay Area's file; 4 is unknown.
        #expect(throws: StreetGridLoader.LoaderError.unknownRegion(4)) { try StreetGridLoader.bundled(4) }
    }

    /// protects=spec PR 2 item 3 as amended by design DS1 and DS4.1, with #251 PR A item 6 and PR B (eng E1):
    /// region 2 is "Los Angeles County" in the catalog, its short label "AV", Pacific time, miles, two areas in
    /// order, both walking and driving: code 1 "Lancaster" ("AV") and code 2 "Los Angeles County" ("LA"); both
    /// are counted, so on screen the region reads as "Los Angeles County" (its short label still "AV" until PR
    /// C picks the county's); the fallback camera stays at Lancaster's #249 centre (its old bounds' centre)
    /// with NYC's span, and its file is `la-county-streets`; fails_when=a field that day keys, saved rows or
    /// the screens read is wrong, an area lacks a mode, or the launch camera moves off Lancaster;
    /// no_claim=the screens themselves (`RegionScreensTests`, `CountyStreetsTests`, `RegionUITests`).
    @Test func lancasterEntry() {
        let region = Region.lancaster
        // #251 PR C (DS3.3): the county's own label is "LA"; DS1, DS2: its palette and voice.
        #expect(region.id == 2 && region.name == "Los Angeles County" && region.shortName == "LA")
        #expect(region.placeName == "Los Angeles County" && region.placeShortName == "LA")
        #expect(region.palette == .losAngeles && region.voice == .southernCalifornia)
        #expect(region.timeZone.identifier == "America/Los_Angeles" && region.distanceStyle == .miles)
        #expect(region.areas == [
            Area(code: 1, name: "Lancaster", shortName: "AV", modes: [.walking, .driving]),
            Area(code: 2, name: "Los Angeles County", shortName: "LA", modes: [.walking, .driving], isListed: false)
        ])
        #expect(region.countedAreas == [.lancaster, .losAngelesCounty])
        #expect(region.center == Coordinate(latitude: 34.69665, longitude: -118.12965))
        #expect(region.bounds.contains(region.center))
        #expect(region.span == 0.2 && region.streetFile == "la-county-streets")
    }

    // MARK: The Bay Area (#252 PR B)

    /// protects=spec AC 7: region 3's catalog bounds are `bay-area-streets.bin`'s vertex box grown by 0.01
    /// degrees, written as literals rounded outward by at most 0.0001, so every vertex is inside them; the file
    /// is region 3 with three areas (San Francisco 1, Castro Valley 2, the rest 3) and its PR A stamp, and the
    /// bundled loader reads it; and the box overlaps neither New York City's nor Los Angeles County's (the
    /// county ends at latitude 34.8333); fails_when=a literal drifts from the file or is rounded inward, the
    /// margin is missing, the loader cannot find region 3's file, or the boxes meet; no_claim=that the file's
    /// streets are right (PR A's build report and satellite sample).
    @Test func bayAreaBoundsAreTheFileBoxGrownByATenthOfADegree() throws {
        let grid = try StreetGridLoader.shared.grid(for: 3)
        let file = grid.vertexBounds
        let bounds = Region.bayArea.bounds
        let tolerance = 0.000_1
        #expect(bounds.minLatitude <= file.minLatitude - 0.01 && bounds.minLatitude >= file.minLatitude - 0.01 - tolerance)
        #expect(bounds.maxLatitude >= file.maxLatitude + 0.01 && bounds.maxLatitude <= file.maxLatitude + 0.01 + tolerance)
        #expect(bounds.minLongitude <= file.minLongitude - 0.01 && bounds.minLongitude >= file.minLongitude - 0.01 - tolerance)
        #expect(bounds.maxLongitude >= file.maxLongitude + 0.01 && bounds.maxLongitude <= file.maxLongitude + 0.01 + tolerance)
        #expect(grid.regionID == 3 && grid.blockCounts == [1: 15_308, 2: 2_266, 3: 201_668])
        #expect(grid.datasetStamp == 1_922_283_487)
        #expect(!bounds.overlaps(Region.newYorkCity.bounds) && !bounds.overlaps(Region.lancaster.bounds))
    }

    /// protects=the spec's region 3 table as amended by design DS2 and DS3: id 3, "The Bay" and "BAY",
    /// Pacific time, miles, centre San Francisco with NYC's span, the `bay-area-streets` file, the Bay Area
    /// voice and palette, and three areas in order, all walked and driven: San Francisco (1, "SF") and
    /// Castro Valley (2, "CV") listed, the rest (3, "The Bay", "BAY") not; both listed cities have a row and
    /// the region's own place is "The Bay"; fails_when=a field that day keys, saved rows, the screens or the
    /// map button read is wrong, an area lacks a mode, or the rest of the region gets a row;
    /// no_claim=the screens themselves (`BayAreaMatchingTests`, `RegionUITests`).
    @Test func bayAreaEntry() {
        let region = Region.bayArea
        #expect(region.id == 3 && region.name == "The Bay" && region.shortName == "BAY")
        #expect(region.placeName == "The Bay" && region.placeShortName == "BAY")
        #expect(region.palette == .bayArea && region.voice == .bayArea)
        #expect(region.timeZone.identifier == "America/Los_Angeles" && region.distanceStyle == .miles)
        #expect(region.areas == [
            Area(code: 1, name: "San Francisco", shortName: "SF", modes: [.walking, .driving]),
            Area(code: 2, name: "Castro Valley", shortName: "CV", modes: [.walking, .driving]),
            Area(code: 3, name: "The Bay", shortName: "BAY", modes: [.walking, .driving], isListed: false)
        ])
        #expect(region.listedAreas == [.sanFrancisco, .castroValley] && region.hasDriving)
        #expect(region.center == Coordinate(latitude: 37.7749, longitude: -122.4194) && region.span == 0.2)
        #expect(region.bounds.contains(region.center) && region.streetFile == "bay-area-streets")
        let catalog = RegionCatalog.shipped
        #expect(catalog.region(containing: Coordinate(latitude: 37.7749, longitude: -122.4194))?.id == 3)
        #expect(catalog.region(containing: Coordinate(latitude: 37.6941, longitude: -122.0864))?.id == 3)
        #expect(catalog.region(containing: Coordinate(latitude: 37.3382, longitude: -121.8863))?.id == 3)
        // Sacramento, outside every region.
        #expect(catalog.region(containing: Coordinate(latitude: 38.5816, longitude: -121.4944)) == nil)
    }
}

private extension RegionBounds {
    static let newYorkCityBounds = Region.newYorkCity.bounds
}
