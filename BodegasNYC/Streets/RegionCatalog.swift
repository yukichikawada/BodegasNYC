import Foundation

/// How a region travels (#249 E2): the `mode` column of the region-keyed
/// tables. From #251 PR B a region with a driving area writes both; every
/// screen reads `.walking` only until PR C.
nonisolated enum TravelMode: Int, Sendable, Hashable, CaseIterable {
    case walking = 0
    case driving = 1
}

/// Whose words a region's screens use (#251 design DS2): New York City
/// keeps its voice and the word "walks"; Los Angeles County says "Your
/// Streets", "Walks and Drives" and "the 405". The Bay Area (#252 design
/// DS2) says Los Angeles's words but for its own: freeways as bare numbers
/// ("280") and "Hella blocks to go." The strings are `AppCopy`'s
/// (`AppCopy.SoCal`, its Bay Area table `bayArea`); New York's and
/// Southern California's never change by a character.
nonisolated enum RegionVoice: Sendable, Hashable {
    case newYork
    case southernCalifornia
    case bayArea
}

/// Whose colours a region's marks take (#251 design DS1): New York City's
/// `walked` cyan; Los Angeles County's `walkedPacific` blue for walks and
/// `driven` gold for drives; the Bay Area's `walkedBay` for walks (Pacific
/// blue in light, pale iron in dark) and the same gold for drives (#252
/// design DS1, amended by the owner 2026-12-06)
/// (`RegionPalette+Colors.swift`).
nonisolated enum RegionPalette: Sendable, Hashable {
    case newYork
    case losAngeles
    case bayArea
}

/// How a region reads a short distance (#249 spec PR 1 item 1, design
/// DS4.5): `BlockDistance` reads the style of the region the fix is in.
nonisolated enum DistanceStyle: Sendable, Hashable {
    case blocks
    case miles
}

/// One area of a region (#249): a borough in New York City. `code` is the
/// area code its street file writes on every segment (one bit of
/// `AreaCellMask` each, so 1 to 8). Names are `AppCopy` strings.
nonisolated struct Area: Sendable, Hashable, Identifiable {
    let code: UInt8
    let name: String
    /// The map button's scope label (MN, BK, ...).
    let shortName: String
    let modes: Set<TravelMode>
    /// Whether the area has its own row in Your Blocks and its own scope on
    /// the map button (#251 design DS3.2, DS3.3). Los Angeles County's
    /// second area, the county outside Lancaster, is not listed: its count
    /// is the region's total row, and the button reads the county there.
    var isListed = true

    var id: UInt8 { code }

    /// Area codes run 1 to 8: one bit each in a `UInt8` cell mask.
    static let maxCode: UInt8 = 8
}

/// A region's bounds (#249 spec item 1): the street file's bounding box
/// grown by 0.01 degrees, written into the catalog as literals and checked
/// against the file by `RegionCatalogTests`. Edges count as inside.
nonisolated struct RegionBounds: Sendable, Hashable {
    let minLatitude: Double
    let maxLatitude: Double
    let minLongitude: Double
    let maxLongitude: Double

    func contains(_ coordinate: Coordinate) -> Bool {
        (minLatitude ... maxLatitude).contains(coordinate.latitude)
            && (minLongitude ... maxLongitude).contains(coordinate.longitude)
    }

    func overlaps(_ other: RegionBounds) -> Bool {
        minLatitude <= other.maxLatitude && other.minLatitude <= maxLatitude
            && minLongitude <= other.maxLongitude && other.minLongitude <= maxLongitude
    }
}

/// One region of the catalog (#249 spec PR 1 item 1). `id` is stored in
/// every region-keyed row and written in a format 2 street file's header.
nonisolated struct Region: Sendable, Hashable, Identifiable {
    let id: Int
    let name: String
    let shortName: String
    /// Walk days start at 4 a.m. in this zone (`WalkedDayKey`).
    let timeZone: TimeZone
    let bounds: RegionBounds
    /// The fallback camera's centre and span, in degrees.
    let center: Coordinate
    let span: Double
    let distanceStyle: DistanceStyle
    /// The bundled street file's resource name (extension `bin`).
    let streetFile: String
    /// The bundled neighborhood sidecar's resource name (extension `bin`,
    /// `Neighborhoods`), or `nil` for a region without one (#297).
    var neighborhoodFile: String?
    /// In display order (Your Blocks' rows).
    let areas: [Area]
    /// Whose words the region's screens use (#251 design DS2).
    var voice: RegionVoice = .newYork
    /// Whose colours its marks take (#251 design DS1).
    var palette: RegionPalette = .newYork

    func area(code: UInt8) -> Area? {
        areas.first { $0.code == code }
    }

    /// The areas with at least one mode (#251 PR A), in display order:
    /// what the screens count and list. An area with no mode is in the
    /// street file but credits nothing yet (Los Angeles County outside
    /// Lancaster until driving and county walking turn on), so it has no
    /// row, no total and no share of the region's.
    var countedAreas: [Area] {
        areas.filter { !$0.modes.isEmpty }
    }

    /// Whether any area drives (#251): the region's screens show driving.
    var hasDriving: Bool {
        areas.contains { $0.modes.contains(.driving) }
    }

    /// The areas with a row of their own in Your Blocks under the region's
    /// total (#251 design DS3.2): none for a region with one counted area,
    /// else the listed ones (New York City's five boroughs; Lancaster alone
    /// in Los Angeles County).
    var listedAreas: [Area] {
        let counted = countedAreas
        return counted.count < 2 ? [] : counted.filter(\.isListed)
    }

    /// The region's name on screen (#249 design DS4.1): a region with one
    /// counted area is that area ("Lancaster"), else its own ("New York
    /// City").
    var placeName: String {
        let counted = countedAreas
        return counted.count == 1 ? counted[0].name : name
    }

    /// The map button's label for the whole region (DS1): the one counted
    /// area's ("AV"), else the region's own ("NYC").
    var placeShortName: String {
        let counted = countedAreas
        return counted.count == 1 ? counted[0].shortName : shortName
    }
}

/// The regions the app knows (#249): a static catalog, no file and no
/// download in this stage. Bounds never overlap, so a coordinate is in at
/// most one region (`RegionCatalogTests`).
nonisolated struct RegionCatalog: Sendable {
    let regions: [Region]

    /// The catalog this build ships: New York City, Los Angeles County
    /// (`lancaster`, #249, #251) and the Bay Area (#252).
    static let shipped = RegionCatalog(regions: [.newYorkCity, .lancaster, .bayArea])

    /// The catalog's first region: the active region on a first run (#249
    /// spec PR 3 item 1, "else New York City"), and the one
    /// `BlockMatchingActor` matches on every pass.
    var firstRun: Region { regions[0] }

    /// Rows written before regions existed (the four old Streets Walked
    /// models) are all New York City's (#249 E1).
    static let legacyRegionID = 1

    func region(id: Int) -> Region? {
        regions.first { $0.id == id }
    }

    /// The region whose bounds hold `coordinate`, or `nil` outside every one.
    func region(containing coordinate: Coordinate) -> Region? {
        regions.first { $0.bounds.contains(coordinate) }
    }
}

// MARK: - New York City

nonisolated extension Area {
    // Codes are the CSCL `boroughcode`s `nyc-streets.bin` writes on every
    // segment (#249 A3): Manhattan 1, Bronx 2, Brooklyn 3, Queens 4,
    // Staten Island 5.
    static let manhattan = nyc(1, .manhattan, .manhattanShort)
    static let bronx = nyc(2, .bronx, .bronxShort)
    static let brooklyn = nyc(3, .brooklyn, .brooklynShort)
    static let queens = nyc(4, .queens, .queensShort)
    static let statenIsland = nyc(5, .statenIsland, .statenIslandShort)

    private static func nyc(_ code: UInt8, _ name: AppCopy.YourBlocks, _ short: AppCopy.YourBlocks) -> Area {
        Area(code: code, name: name.copy.text, shortName: short.copy.text, modes: [.walking])
    }
}

nonisolated extension Region {
    /// Region 1. Bounds: `nyc-streets.bin`'s vertices span longitude
    /// -74.254959 to -73.700020 and latitude 40.498322 to 40.915112; grown
    /// by 0.01 degrees and rounded outward to 4 places.
    static let newYorkCity = Region(
        id: 1,
        name: AppCopy.YourBlocks.newYorkCity.copy.text,
        shortName: AppCopy.YourBlocks.newYorkCityShort.copy.text,
        timeZone: TimeZone(identifier: "America/New_York")!,
        bounds: RegionBounds(
            minLatitude: 40.4883, maxLatitude: 40.9252, minLongitude: -74.2650, maxLongitude: -73.6900
        ),
        center: Coordinate(latitude: 40.7128, longitude: -74.0060),
        span: 0.2,
        distanceStyle: .blocks,
        streetFile: "nyc-streets",
        neighborhoodFile: "nyc-neighborhoods",
        // Today's display order (#249 A3), not code order.
        areas: [.manhattan, .brooklyn, .queens, .bronx, .statenIsland]
    )
}

// MARK: - Lancaster

nonisolated extension Area {
    /// Lancaster's one area: code 1 in `la-county-streets.bin`. The map
    /// button says "AV" (Antelope Valley, design DS1); VoiceOver, the
    /// large-content viewer and Your Blocks say "Lancaster".
    static let lancaster = Area(
        code: 1,
        name: AppCopy.YourBlocks.lancaster.copy.text,
        shortName: AppCopy.YourBlocks.lancasterShort.copy.text,
        modes: [.walking, .driving]
    )

    /// Region 2's second area (#251 PR A): every block of
    /// `la-county-streets.bin` whose midpoint is outside Lancaster, code 2.
    /// Walking and driving from #251 PR B (eng E1: walking counts
    /// county-wide; freeways are driving's only).
    static let losAngelesCounty = Area(
        code: 2,
        name: AppCopy.YourBlocks.losAngelesCounty.copy.text,
        shortName: AppCopy.YourBlocks.losAngelesCountyShort.copy.text,
        modes: [.walking, .driving],
        // #251 DS3.2, DS3.3: the county's number is the region's total row
        // and the button's "LA"; only Lancaster has a row and a scope.
        isListed: false
    )
}

nonisolated extension Region {
    /// Region 2 (#249, #251): Los Angeles County, both areas walked and
    /// driven since #251 PR B, shown with both since PR C: the map button
    /// says "LA" for the county and "AV" with Lancaster in view (design
    /// DS3.3), in the Southern California voice and the Pacific blue and
    /// gold palette (DS1, DS2). Bounds: `la-county-streets.bin`'s vertices span
    /// longitude -118.944504 to -117.649666 and latitude 32.806278 (San
    /// Clemente Island) to 34.823277; grown by 0.01 degrees and rounded
    /// outward to 4 places. The rectangle also takes in most of Orange
    /// County and the ocean between (eng A12). The centre stays Lancaster's
    /// (its #249 bounds' centre): it is the launch camera for someone last
    /// in this region, and Lancaster is the one place counted.
    static let lancaster = Region(
        id: 2,
        name: AppCopy.YourBlocks.losAngelesCounty.copy.text,
        shortName: AppCopy.YourBlocks.losAngelesCountyShort.copy.text,
        timeZone: TimeZone(identifier: "America/Los_Angeles")!,
        bounds: RegionBounds(
            minLatitude: 32.7962, maxLatitude: 34.8333, minLongitude: -118.9546, maxLongitude: -117.6396
        ),
        center: Coordinate(latitude: 34.69665, longitude: -118.12965),
        span: 0.2,
        distanceStyle: .miles,
        streetFile: "la-county-streets",
        areas: [.lancaster, .losAngelesCounty],
        voice: .southernCalifornia,
        palette: .losAngeles
    )
}

// MARK: - The Bay Area

nonisolated extension Area {
    /// The Bay Area's listed areas (#252 spec O3, design DS3): codes 1 and 2
    /// in `bay-area-streets.bin`, by the block-midpoint rule against the
    /// Census places. The map button says "SF" and "CV"; VoiceOver, the
    /// large-content viewer and Your Blocks say the full names.
    static let sanFrancisco = Area(
        code: 1,
        name: AppCopy.YourBlocks.sanFrancisco.copy.text,
        shortName: AppCopy.YourBlocks.sanFranciscoShort.copy.text,
        modes: [.walking, .driving]
    )

    static let castroValley = Area(
        code: 2,
        name: AppCopy.YourBlocks.castroValley.copy.text,
        shortName: AppCopy.YourBlocks.castroValleyShort.copy.text,
        modes: [.walking, .driving]
    )

    /// Every other block of the five counties, code 3: walked and driven,
    /// counted in the region's total ("The Bay", "BAY"), with no row and no
    /// button scope of its own, as Los Angeles County outside Lancaster.
    static let bayAreaRest = Area(
        code: 3,
        name: AppCopy.YourBlocks.theBay.copy.text,
        shortName: AppCopy.YourBlocks.theBayShort.copy.text,
        modes: [.walking, .driving],
        isListed: false
    )
}

nonisolated extension Region {
    /// Region 3 (#252): San Francisco, San Mateo, Santa Clara, Alameda and
    /// Contra Costa counties, walked and driven, freeways by route, in the
    /// Bay Area voice and its palette (design DS1 as amended, DS2). The
    /// map button says "BAY", or "SF" / "CV" with that city in view (DS3).
    /// Bounds: `bay-area-streets.bin`'s vertices span longitude -122.519135
    /// to -121.209610 and latitude 36.917393 to 38.099651; grown by 0.01
    /// degrees and rounded outward to 4 places. The rectangle also takes in
    /// southern Marin, Vallejo and Benicia, northern Santa Cruz County and
    /// the west edge of San Joaquin County, where the file has no streets
    /// and nothing is credited (spec, accepted limit). Fixes saved inside it
    /// before this region existed are matched by the retroactive pass
    /// (`WalkedBlockStore.hasWork(scanningHistory:)`): the region has no
    /// match state, so its first pass rebuilds it from every fix in bounds.
    static let bayArea = Region(
        id: 3,
        name: AppCopy.YourBlocks.theBay.copy.text,
        shortName: AppCopy.YourBlocks.theBayShort.copy.text,
        timeZone: TimeZone(identifier: "America/Los_Angeles")!,
        bounds: RegionBounds(
            minLatitude: 36.9073, maxLatitude: 38.1097, minLongitude: -122.5292, maxLongitude: -121.1996
        ),
        center: Coordinate(latitude: 37.7749, longitude: -122.4194),
        span: 0.2,
        distanceStyle: .miles,
        streetFile: "bay-area-streets",
        areas: [.sanFrancisco, .castroValley, .bayAreaRest],
        voice: .bayArea,
        palette: .bayArea
    )
}
