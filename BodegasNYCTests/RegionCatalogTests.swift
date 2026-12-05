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
        #expect(RegionCatalog.shipped.regions.map(\.id) == [1, 2])
        #expect(RegionCatalog.shipped.firstRun == region, "New York City on a first run (spec PR 3 item 1)")
    }

    /// protects=`region(containing:)` with two regions: a Midtown fix is in New York City, a fix in downtown
    /// Lancaster in region 2, one in the Atlantic or in Los Angeles proper in neither, and an edge counts as
    /// inside; fails_when=lookup ignores the bounds, returns the first region for every coordinate, or treats
    /// an edge as outside; no_claim=whether a fix inside a box has streets near it (A7, `RegionAvailabilityTests`).
    @Test func regionContainingACoordinate() {
        let catalog = RegionCatalog.shipped
        #expect(catalog.region(containing: Coordinate(latitude: 40.7549, longitude: -73.9840))?.id == 1)
        #expect(catalog.region(containing: Coordinate(latitude: 34.6868, longitude: -118.1542))?.id == 2)
        #expect(catalog.region(containing: Coordinate(latitude: 40.3, longitude: -73.5)) == nil)
        #expect(catalog.region(containing: Coordinate(latitude: 34.0522, longitude: -118.2437)) == nil)
        let bounds = Region.newYorkCity.bounds
        #expect(catalog.region(containing: Coordinate(latitude: bounds.minLatitude, longitude: bounds.maxLongitude))?.id == 1)
        let lancaster = Region.lancaster.bounds
        #expect(catalog.region(containing: Coordinate(latitude: lancaster.maxLatitude, longitude: lancaster.minLongitude))?.id == 2)
        #expect(catalog.region(id: 1) == .newYorkCity && catalog.region(id: 2) == .lancaster && catalog.region(id: 3) == nil)
    }

    /// protects=spec item 1: no two regions of the shipped catalog overlap, so a coordinate is in one region at
    /// most; and the overlap check itself tells touching, overlapping and apart boxes apart; fails_when=a new
    /// entry's bounds reach into another's, or the check is vacuous; no_claim=New York City and Lancaster are a
    /// continent apart, so the catalog half is a guard for later regions (the Bay Area, LA County in stage 2).
    @Test func regionBoundsNeverOverlap() {
        let regions = RegionCatalog.shipped.regions
        #expect(regions.count == 2)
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

    /// protects=AC 6's bounds half and spec PR 2 item 3: Lancaster's catalog bounds are its street file's
    /// vertex box grown by 0.01 degrees, written as literals rounded outward by at most 0.0001, so every
    /// vertex is inside them; the file is region 2 with one area (code 1) and the bundled loader reads it;
    /// fails_when=a literal drifts from the file or is rounded inward, the margin is missing, or the loader
    /// cannot find region 2's file; no_claim=that 0.01 degrees is the right margin, or that the file's
    /// streets are right (PR 0's satellite check).
    @Test func lancasterBoundsAreTheFileBoxGrownByATenthOfADegree() throws {
        let grid = try StreetGridLoader.bundled(2)
        let file = grid.vertexBounds
        let bounds = Region.lancaster.bounds
        let tolerance = 0.000_1
        #expect(bounds.minLatitude <= file.minLatitude - 0.01 && bounds.minLatitude >= file.minLatitude - 0.01 - tolerance)
        #expect(bounds.maxLatitude >= file.maxLatitude + 0.01 && bounds.maxLatitude <= file.maxLatitude + 0.01 + tolerance)
        #expect(bounds.minLongitude <= file.minLongitude - 0.01 && bounds.minLongitude >= file.minLongitude - 0.01 - tolerance)
        #expect(bounds.maxLongitude >= file.maxLongitude + 0.01 && bounds.maxLongitude <= file.maxLongitude + 0.01 + tolerance)
        #expect(grid.regionID == 2 && grid.blockCounts == [1: 8_484] && grid.datasetStamp == 0x5434_C371)
        #expect(throws: StreetGridLoader.LoaderError.unknownRegion(3)) { try StreetGridLoader.bundled(3) }
    }

    /// protects=spec PR 2 item 3 as amended by design DS1 and DS4.1: region 2 is "Los Angeles County" in the
    /// catalog, its short label "AV", Pacific time, miles, one walking area (code 1, "Lancaster", "AV"),
    /// the fallback camera at its bounds' centre with NYC's span, and its file is `la-county-streets`; on
    /// screen the region reads as its one area ("Lancaster", "AV"); fails_when=a field that day keys, saved
    /// rows or the screens read is wrong, or "Los Angeles County" reaches a screen; no_claim=the screens
    /// themselves (`RegionScreensTests`, `RegionUITests`).
    @Test func lancasterEntry() {
        let region = Region.lancaster
        #expect(region.id == 2 && region.name == "Los Angeles County" && region.shortName == "AV")
        #expect(region.placeName == "Lancaster" && region.placeShortName == "AV")
        #expect(region.timeZone.identifier == "America/Los_Angeles" && region.distanceStyle == .miles)
        #expect(region.areas == [Area(code: 1, name: "Lancaster", shortName: "AV", modes: [.walking])])
        let bounds = region.bounds
        #expect(abs(region.center.latitude - (bounds.minLatitude + bounds.maxLatitude) / 2) < 1e-9)
        #expect(abs(region.center.longitude - (bounds.minLongitude + bounds.maxLongitude) / 2) < 1e-9)
        #expect(region.span == 0.2 && region.streetFile == "la-county-streets")
    }
}

private extension RegionBounds {
    static let newYorkCityBounds = Region.newYorkCity.bounds
}
