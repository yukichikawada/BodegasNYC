//
//  CountyStreetsTests.swift
//  BodegasNYCTests
//
//  Region 2's county street file (#251 PR A): the bundled file's facts,
//  format 3's route section and its failures, walking's eligible blocks
//  (eng A1) on made-up and real streets, and Lancaster read against the
//  Lancaster-only file `main` shipped (`lancaster-format-2.bin`).
//

import CryptoKit
import Foundation
import MapKit
import SwiftData
import Testing

@testable import BodegasNYC

struct CountyStreetsTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// `main`'s Lancaster-only file at 2d785af (format 2, 8,484 blocks): Lancaster "as on `main`".
    private static func mainLancasterGrid() throws -> StreetGrid {
        guard let url = Bundle(for: FakeMotionProvider.self).url(forResource: "lancaster-format-2", withExtension: "bin") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try StreetGrid(data: Data(contentsOf: url))
    }

    /// The county grid, parsed once for this process.
    private static func countyGrid() throws -> StreetGrid { try StreetGridLoader.shared.grid(for: Region.lancaster.id) }

    private static let walking = SegmentFilter.walking(in: .lancaster)

    // MARK: The bundled file

    /// protects=#251 AC 2 on the bundled file: region 2, two areas with the build's counts (Lancaster 8,112
    /// streets and 36 freeway blocks, the rest of the county 275,723 and 2,893), road classes 0 and 1 only, every
    /// freeway block in exactly one route and every route block a freeway, the 20 routes the build reported,
    /// no street block under 20 m by the app's own length, freeway blocks cut at 800 m (218 longer, each a
    /// single TIGER edge), the stamp equal to SHA-256 over every byte after
    /// the header, and the file's size; fails_when=a ramp or other class is written, a freeway block is in no
    /// route or two, a short connector survives, the parser and the script disagree on a count, or the file
    /// and its stamp drift apart; no_claim=that the blocks exist on the ground or that the route table names
    /// the right roads (the build's report lists every route and every two-route block for review).
    @Test func theCountyFileIsRegionTwoWithTwoAreasRoutedFreewaysAndNoShortStreet() throws {
        let url = try #require(Bundle(for: StreetGrid.self).url(forResource: "la-county-streets", withExtension: "bin"))
        let data = try Data(contentsOf: url)
        #expect(data.count == 14_077_306)
        let grid = try StreetGrid(data: data)
        #expect(grid.regionID == 2 && grid.blockCounts == [1: 8_148, 2: 278_616])
        #expect(grid.streetBlockCounts == [1: 8_112, 2: 275_723])
        #expect(Set(grid.roadClasses) == [StreetGrid.streetClass, StreetGrid.freewayClass])

        let headerSize = 17 + 2 * 5
        let digest = Array(SHA256.hash(data: data.dropFirst(headerSize)))
        let stamp = digest[0 ..< 4].enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) }
        #expect(grid.datasetStamp == stamp && grid.datasetStamp == 0x77D7_ECC2)

        let freeways = Set((0 ..< grid.segmentCount).filter { grid.roadClass(for: $0) == StreetGrid.freewayClass }.map {
            grid.physicalIDs[$0]
        })
        let routed = grid.routes.flatMap(\.physicalIDs)
        #expect(freeways.count == 2_929 && routed.count == 2_929)
        #expect(Set(routed) == freeways, "every freeway block in a route, every route block a freeway")
        #expect(grid.routes.map(\.id) == [2, 5, 10, 14, 47, 57, 60, 71, 91, 101, 103, 105, 110, 118, 134, 170, 210, 405, 605, 710])
        #expect(grid.routes.first { $0.id == 405 }?.name == "I-405")
        #expect(grid.routes.allSatisfy { $0.physicalIDs == $0.physicalIDs.sorted() && !$0.physicalIDs.isEmpty })

        let short = (0 ..< grid.segmentCount).filter {
            grid.roadClass(for: $0) == StreetGrid.streetClass && grid.length(of: $0) < 20
        }
        #expect(short.isEmpty, "\(short.count) street blocks under 20 m, first \(short.prefix(5).map { grid.physicalIDs[$0] })")

        // The 800 m freeway cap: 218 blocks are longer, each one TIGER edge (the script's report checks that).
        let longFreeways = (0 ..< grid.segmentCount).filter {
            grid.roadClass(for: $0) == StreetGrid.freewayClass && grid.length(of: $0) > 800
        }
        #expect(longFreeways.count == 218)
    }

    // MARK: Format 3

    private static let segments = [
        StreetGrid.Segment(physicalID: 21, areaCode: 2, coordinates: [F.coordinate(x: 0, y: 0), F.coordinate(x: 100, y: 0)]),
        StreetGrid.Segment(
            physicalID: 22, areaCode: 1, roadClass: StreetGrid.freewayClass,
            coordinates: [F.coordinate(x: 0, y: 30), F.coordinate(x: 100, y: 30)]
        ),
        StreetGrid.Segment(
            physicalID: 23, areaCode: 2, roadClass: StreetGrid.freewayClass,
            coordinates: [F.coordinate(x: 0, y: 60), F.coordinate(x: 100, y: 60)]
        )
    ]

    /// Format 2's bytes with version 3 and a route section after the segments, cut short by `truncateBy`.
    private static func binaryV3(
        routes: [(id: UInt16, name: String, blocks: [UInt32])],
        segments: [StreetGrid.Segment] = segments,
        truncateBy: Int = 0
    ) -> Data {
        var data = F.binaryV2(segments: segments, version: 3)
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(UInt16(routes.count))
        for route in routes {
            append(route.id)
            append(UInt8(route.name.utf8.count))
            data.append(contentsOf: Array(route.name.utf8))
            append(UInt32(route.blocks.count))
            for block in route.blocks { append(block) }
        }
        return truncateBy > 0 ? data.dropLast(truncateBy) : data
    }

    private static func error(_ data: Data) -> StreetGrid.LoadError? {
        do {
            _ = try StreetGrid(data: data)
            return nil
        } catch {
            return error as? StreetGrid.LoadError
        }
    }

    /// protects=#251 PR A item 4: format 3 is format 2 plus a route section, read into `StreetGrid.routes`
    /// with each route's id, UTF-8 name and block ids in file order, the segments read as in format 2, and a
    /// file with no route has an empty list; fails_when=the route section is skipped, misread at an offset, a
    /// name loses a byte, or the segments shift; no_claim=the script's writer (its own tests decode the same
    /// layout; the bundled file is checked above).
    @Test func formatThreeReadsItsRoutes() throws {
        let grid = try StreetGrid(data: Self.binaryV3(routes: [(5, "I-5", [22]), (405, "Ünï 405", [23])]))
        #expect(grid.physicalIDs == [21, 22, 23] && grid.roadClasses == [0, 1, 1] && grid.areaCodes == [2, 1, 2])
        #expect(grid.routes == [
            StreetGrid.Route(id: 5, name: "I-5", physicalIDs: [22]),
            StreetGrid.Route(id: 405, name: "Ünï 405", physicalIDs: [23])
        ])
        #expect(grid.streetBlockCounts == [1: 0, 2: 1] && grid.blockCounts == [1: 1, 2: 2])
        #expect(try StreetGrid(data: Self.binaryV3(routes: [], segments: [Self.segments[0]])).routes.isEmpty)
    }

    /// protects=#251 PR A item 4: a route naming a block the file does not hold fails with
    /// `unknownRouteBlock`, a route section cut anywhere (no count at all, inside a name, inside the block
    /// ids) fails with `truncatedRoutes`, and a byte past the section with `countMismatch`, each distinct from
    /// format 2's errors; format 2 files still load with no routes; fails_when=a bad route section loads, two
    /// of these failures share an error, or a format 2 file is asked for a route section; no_claim=what the
    /// app shows for each (the existing unavailable path, unchanged).
    @Test func formatThreeFailuresAreDistinct() {
        let good = Self.binaryV3(routes: [(5, "I-5", [22, 23])])
        #expect(Self.error(good) == nil)
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [22, 99])])) == .unknownRouteBlock(route: 5, block: 99))
        // Cut inside the block ids, inside the name, and the whole section (count included).
        let routeBytes = 2 + 2 + 1 + 3 + 4 + 2 * 4
        for cut in [1, 4, 4 * 2 + 4 + 1, routeBytes - 1, routeBytes] {
            #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [22, 23])], truncateBy: cut)) == .truncatedRoutes, "cut \(cut)")
        }
        #expect(Self.error(good + Data([0])) == .countMismatch)
        let formatTwo = F.binaryV2(segments: Self.segments)
        #expect(Self.error(formatTwo) == nil)
        #expect((try? StreetGrid(data: formatTwo))?.routes == [])
        let errors: [StreetGrid.LoadError] = [
            .unknownRouteBlock(route: 5, block: 99), .truncatedRoutes, .countMismatch, .truncated,
            .duplicateRouteID(5), .blockInTwoRoutes(block: 22), .emptyRoute(5),
            .routeBlockNotFreeway(route: 5, block: 21), .badRouteName(5), .unroutedFreewayBlock(23)
        ]
        #expect(Set(errors.map { "\($0)" }).count == errors.count)
    }

    /// protects=QA's finding on #251 PR A: a route section the build could never write fails to load, each with
    /// its own error: two routes with one id (`duplicateRouteID`), a block twice in one route or once in each of
    /// two (`blockInTwoRoutes`), a route of 0 blocks (`emptyRoute`), a route naming a street block
    /// (`routeBlockNotFreeway`), a name that is not UTF-8 (`badRouteName`, where it used to read as ""), and a
    /// freeway block in no route (`unroutedFreewayBlock`, the build's own guarantee read back); a well-formed
    /// section still loads (and the shipped file does: `theCountyFileIsRegionTwo…`); fails_when=any of these
    /// loads, or two of them share an error; no_claim=hand-written bytes, one fault at a time.
    @Test func malformedRouteSectionsFailToLoad() {
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [22]), (5, "I-5 again", [23])])) == .duplicateRouteID(5))
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [22, 22, 23])])) == .blockInTwoRoutes(block: 22))
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [22, 23]), (10, "I-10", [22])])) == .blockInTwoRoutes(block: 22))
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", []), (10, "I-10", [22, 23])])) == .emptyRoute(5))
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [21, 22, 23])])) == .routeBlockNotFreeway(route: 5, block: 21))
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [22])])) == .unroutedFreewayBlock(23))
        #expect(Self.error(Self.binaryV3(routes: [])) == .unroutedFreewayBlock(22))

        // The name "I-5" starts 5 bytes into the section (count, id, length); 0xFF is never UTF-8.
        var badName = Self.binaryV3(routes: [(5, "I-5", [22, 23])])
        let sectionStart = badName.count - (2 + 2 + 1 + 3 + 4 + 2 * 4)
        badName[badName.startIndex + sectionStart + 5] = 0xFF
        #expect(Self.error(badName) == .badRouteName(5))
        #expect(Self.error(Self.binaryV3(routes: [(5, "I-5", [22, 23])])) == nil, "control: the same section, well formed")
    }

    // MARK: Eligible blocks (eng A1), made-up streets

    /// Lancaster street 10 along y = 0; a county street 20 (area 2) along y = 10, nearer a walk at y = 7;
    /// freeway 30 (Lancaster, class 1) along y = -80; county street 40 alone along y = 200. x 0 to 100 m.
    private static let eligibilityGrid = StreetGrid(datasetStamp: 1, regionID: 2, segments: [
        F.segment(10, [(0, 0), (100, 0)], area: .lancaster),
        F.segment(20, [(0, 10), (100, 10)], area: .losAngelesCounty),
        StreetGrid.Segment(
            physicalID: 30, areaCode: Area.lancaster.code, roadClass: StreetGrid.freewayClass,
            coordinates: [F.coordinate(x: 0, y: -80), F.coordinate(x: 100, y: -80)]
        ),
        F.segment(40, [(0, 200), (100, 200)], area: .losAngelesCounty)
    ])

    private static func walkedIDs(_ masks: [UInt32: UInt16]) -> Set<UInt32> {
        Set(masks.filter { BlockMatcher.isWalked(mask: $0.value) }.keys)
    }

    /// protects=eng A1: walking's filter is applied to the candidates before the nearest is chosen, so a walk
    /// 3 m from a county block and 7 m from a Lancaster block credits the Lancaster block whole and the
    /// county block not at all; the same walk with every block eligible credits the county block (the control
    /// that shows the county block is the nearer one); fails_when=the filter runs after "nearest" (the walk
    /// would credit nothing), or not at all (the county block steals the walk); no_claim=a straight made-up
    /// street pair; the real city line is covered by `everyLancasterBlockReadsAsOnMain`.
    @Test func aNearerCountyBlockNeverStealsALancasterWalk() {
        let walk = F.walk(from: (0, 7), to: (100, 7))
        let grid = Self.eligibilityGrid
        let filtered = BlockMatcher.match(walk, grid: grid, filter: Self.walking)
        #expect(Self.walkedIDs(filtered) == [10] && filtered[20] == nil && filtered[10] == 0x3FF)
        #expect(Self.walkedIDs(BlockMatcher.match(walk, grid: grid)) == [20], "control: the county block is nearer")
    }

    /// protects=eng A1 and #251 PR A item 7: a walk on a county street (area 2, no mode) or along a freeway
    /// (road class 1, even in Lancaster) credits no block and no street metres, while the same walks with
    /// every block eligible credit them (so the walks are on the blocks); New York's walking filter admits all
    /// five boroughs' streets and no freeway; fails_when=a mode-less area or a freeway is credited, or
    /// metres are counted by snapping to an ineligible block; no_claim=made-up streets; the real county
    /// street and freeway are below.
    @Test func countyStreetsAndFreewaysCreditNoWalk() {
        let grid = Self.eligibilityGrid
        for (y, block) in [(200.0, UInt32(40)), (-80, 30)] {
            let walk = F.walk(from: (0, y), to: (100, y))
            let result = BlockMatcher.matchByDay(walk, grid: grid, timeZone: Region.lancaster.timeZone, filter: Self.walking)
            #expect(result.masks.isEmpty, "block \(block)")
            #expect(result.days.values.allSatisfy { $0.meters == 0 && $0.masks.isEmpty }, "block \(block)")
            let all = BlockMatcher.matchByDay(walk, grid: grid, timeZone: Region.lancaster.timeZone)
            #expect(Self.walkedIDs(all.masks) == [block], "control: the walk is on block \(block)")
            #expect(all.days.values.reduce(0) { $0 + $1.meters } > 90, "control: metres on block \(block)")
        }
        let newYork = SegmentFilter.walking(in: .newYorkCity)
        #expect((UInt8(1) ... 5).allSatisfy { newYork.admits(areaCode: $0, roadClass: StreetGrid.streetClass) })
        #expect(!newYork.admits(areaCode: 1, roadClass: StreetGrid.freewayClass) && !newYork.admits(areaCode: 6, roadClass: 0))
        #expect(!Self.walking.admits(areaCode: 2, roadClass: 0) && Self.walking.admits(areaCode: 1, roadClass: 0))
    }

    // MARK: Real county streets

    /// S Figueroa St between 4th and 5th, downtown Los Angeles (TLID chain 141617169, 201 m, area 2).
    private static let countyStreet: UInt32 = 141_617_169
    /// A 797 m SR 14 block in Lancaster (area 1, route 14; one piece of the carriageway under the 800 m cap).
    private static let lancasterFreeway: UInt32 = 142_703_701

    /// protects=#251 PR A acceptance: through the shipped actor and store on the real county file, a made-up
    /// walk along a county street outside Lancaster leaves region 2 with no block row and no street metres,
    /// and region 1 untouched, while the same walk matched with every block eligible walks that street (it is
    /// on it); fails_when=the store matches without walking's filter, or credits the county area before it has
    /// a mode; no_claim=a centreline walk; real GPS is not modelled.
    @MainActor
    @Test func aWalkOnACountyStreetCreditsNothing() async throws {
        let grid = try Self.countyGrid()
        let walk = R.centrelineWalk([Self.countyStreet], grid: grid, start: F.baseDate)
        #expect(Self.walkedIDs(BlockMatcher.match(walk, grid: grid)).contains(Self.countyStreet), "control")
        let container = try makeInMemoryModelContainer()
        try F.seed(walk, in: container.mainContext)
        let actor = R.shippedActor(container, loader: StreetGridLoader { id in
            id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id)
        })
        _ = await actor.catchUp()
        _ = await actor.summary(regionID: 2)
        let rows = try R.rows(container, region: 2)
        #expect(rows.blocks.isEmpty && rows.dayBlocks.isEmpty)
        #expect(rows.days.values.allSatisfy { $0 == 0 }, "\(rows.days)")
        #expect(try R.rows(container, region: 1).blocks.isEmpty)
    }

    /// protects=#251 PR A acceptance: a made-up walk along a whole SR 14 freeway block in Lancaster
    /// (walking area, freeway class) never credits the freeway, and credits exactly what the same walk credits
    /// on `main`'s Lancaster-only file (which had no freeways); with every block eligible the freeway is
    /// touched (the walk is on it); fails_when=walking credits a freeway, or the freeway's presence changes
    /// which streets beside it are credited; no_claim=a centreline walk at walking speed along a freeway, which
    /// nobody does; it stands in for a walk beside one.
    @Test func aWalkAlongAFreewayCreditsNoFreeway() throws {
        let county = try Self.countyGrid()
        let old = try Self.mainLancasterGrid()
        let walk = R.centrelineWalk([Self.lancasterFreeway], grid: county, start: F.baseDate)
        let filtered = BlockMatcher.match(walk, grid: county, filter: Self.walking)
        #expect(filtered[Self.lancasterFreeway] == nil)
        #expect(filtered.keys.allSatisfy { county.roadClass(for: county.index(ofPhysicalID: $0)!) == StreetGrid.streetClass })
        #expect(filtered == BlockMatcher.match(walk, grid: old), "the freeway walk credits as on main")
        #expect(BlockMatcher.match(walk, grid: county)[Self.lancasterFreeway] != nil, "control")
    }

    /// protects=#251 PR A acceptance (Lancaster reads as on `main` apart from folded blocks, and a Lancaster
    /// street by the city line is never taken by a county block): each of `main`'s 8,484 Lancaster blocks is
    /// walked along its centreline and matched on `main`'s file and on the county file with walking's filter.
    /// On the county file only Lancaster streets are credited; every block untouched by #257 (not dropped, not
    /// joined, not a neighbour of a dropped or joined block) has exactly `main`'s mask; and every block walked
    /// on `main` that is still in the file unchanged is walked; fails_when=a county block or freeway steals
    /// tenths from a Lancaster walk anywhere (the city line included), the filter or the grid changes a
    /// result away from the folds, or a fold reaches beyond its neighbours; no_claim=centreline walks, one
    /// block at a time, so legs never cross a junction diagonally; the folded blocks themselves are counted and
    /// printed, not pinned.
    @Test func everyLancasterBlockReadsAsOnMain() throws {
        let old = try Self.mainLancasterGrid()
        let county = try Self.countyGrid()
        var oldMasks: [UInt32: UInt16] = [:]
        var newMasks: [UInt32: UInt16] = [:]
        for index in 0 ..< old.segmentCount {
            let walk = R.centrelineWalk([old.physicalIDs[index]], grid: old, start: F.baseDate)
            oldMasks.merge(BlockMatcher.match(walk, grid: old)) { $0 | $1 }
            newMasks.merge(BlockMatcher.match(walk, grid: county, filter: Self.walking)) { $0 | $1 }
        }
        let removed = Set(old.physicalIDs.filter { county.index(ofPhysicalID: $0) == nil })
        let reshaped = Set(old.physicalIDs.filter { id in
            guard let index = county.index(ofPhysicalID: id) else { return false }
            return county.polyline(for: index).count != old.polyline(for: old.index(ofPhysicalID: id)!).count
        })
        let removedEnds = removed.flatMap { id -> [Coordinate] in
            let line = old.polyline(for: old.index(ofPhysicalID: id)!)
            return [line[0], line[line.count - 1]]
        }
        let neighbours = Set(old.physicalIDs.filter { id in
            let line = old.polyline(for: old.index(ofPhysicalID: id)!)
            return [line[0], line[line.count - 1]].contains { end in removedEnds.contains { BlockMatcher.distance($0, end) < 1 } }
        })
        let affected = removed.union(reshaped).union(neighbours)
        print("Lancaster vs main: \(removed.count) removed, \(reshaped.count) joined into, \(neighbours.count) neighbours")

        #expect(removed.count == 372 && reshaped.count > 0)
        #expect(newMasks.keys.allSatisfy { id in
            county.index(ofPhysicalID: id).map {
                county.areaCode(for: $0) == Area.lancaster.code && county.roadClass(for: $0) == StreetGrid.streetClass
            } == true
        }, "only Lancaster streets are credited")
        let changed = oldMasks.keys.filter { !affected.contains($0) && newMasks[$0] != oldMasks[$0] }
        #expect(changed.isEmpty, "\(changed.count) unaffected blocks changed, first \(changed.prefix(5))")
        let oldWalked = Self.walkedIDs(oldMasks)
        let newWalked = Self.walkedIDs(newMasks)
        let lost = oldWalked.subtracting(removed).subtracting(reshaped).subtracting(newWalked)
        #expect(lost.isEmpty, "\(lost.count) blocks walked on main are not walked now: \(lost.prefix(5))")
        print("walked: \(oldWalked.count) on main, \(newWalked.count) now; gained \(newWalked.subtracting(oldWalked).count)")
        #expect(newWalked.subtracting(oldWalked).isSubset(of: affected))
        // #257's point, observed 2026-12-05: on main 8,466 of 8,484 were walked; now every street is.
        #expect(newWalked.count == county.streetBlockCounts[Area.lancaster.code])
    }

    // MARK: Screens read Lancaster alone

    /// protects=#251 PR A item 6 and acceptance (the map button, Your Blocks and the area mask read Lancaster
    /// alone): region 2 counts one area, so its summary has one row over Lancaster's 8,112 street blocks (no
    /// county or freeway block in the total), Your Blocks lists no area row, the actor's mask finds Lancaster
    /// in a Lancaster camera and no area (the whole region, "AV") in a downtown Los Angeles camera, where it
    /// also reports no street; fails_when=the county area gets a row, a total or the button's scope, freeways
    /// count in the total, or county streets make downtown read as covered; no_claim=the rendered screens
    /// (`RegionUITests` runs them with the fixture walk).
    @MainActor
    @Test func region2StillReadsAsLancaster() async throws {
        let grid = try Self.countyGrid()
        let summary = WalkedSummary(masks: [141_846_752: 0x3FF], grid: grid, region: .lancaster)
        #expect(summary.progress == [AreaProgress(area: .lancaster, walked: 1, total: 8_112)])
        let section = YourBlocksRegion(region: .lancaster, countState: .ready, hasCounted: true, progress: summary.progress)
        #expect(section.areas.isEmpty && section.citywide.total == 8_112)
        #expect(AppCopy.YourBlocks.shortPlace(nil, in: .lancaster) == "AV")

        let actor = R.shippedActor(try makeInMemoryModelContainer(), loader: StreetGridLoader { id in
            id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id)
        })
        let downtown = Coordinate(latitude: 34.0522, longitude: -118.2437)
        #expect(await !actor.isAvailable(at: downtown))
        let mask = try #require(await actor.areaMask(regionID: 2))
        let span = MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        #expect(mask.scope(for: MKCoordinateRegion(center: downtown.clLocationCoordinate, span: span)) == nil)
        #expect(mask.areas(in: MKCoordinateRegion(center: downtown.clLocationCoordinate, span: span)).isEmpty)
        let lancaster = CLLocationCoordinate2D(latitude: 34.6868, longitude: -118.1542)
        #expect(mask.scope(for: MKCoordinateRegion(center: lancaster, span: span)) == .lancaster)
    }
}
