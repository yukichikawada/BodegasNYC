//
//  BayAreaMatchingTests.swift
//  BodegasNYCTests
//
//  The Bay Area as region 3 (#252 PR B, spec AC 9 and 10) on the real
//  `bay-area-streets.bin`: a made-up walk and a made-up drive in San
//  Francisco, in Castro Valley and in Oakland credit their blocks in their
//  area and mode, a drive on I-880 credits one carriageway, and fixes saved
//  before the region existed are credited by the first pass after it does.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct BayAreaMatchingTests {
    private typealias B = BayAreaFixtures
    private typealias D = DrivingFixtures
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    private static let walking = SegmentFilter.walking(in: .bayArea)
    private static let driving = BlockMatcher.DrivingFilters(region: .bayArea)!

    private static func match(_ fixes: [WalkedPointSnapshot], _ grid: StreetGrid) -> BlockMatcher.MatchResult {
        BlockMatcher.matchByDay(fixes, grid: grid, timeZone: Region.bayArea.timeZone, filter: walking, driving: driving)
    }

    private static func credited(_ masks: [UInt32: UInt16]) -> Set<UInt32> {
        Set(masks.filter { BlockMatcher.isWalked(mask: $0.value) }.keys)
    }

    /// The three cities' streets, with the area each is in.
    enum City: String, CaseIterable {
        case sanFrancisco, castroValley, oakland

        var blocks: [UInt32] {
            switch self {
            case .sanFrancisco: B.sanFranciscoStreet
            case .castroValley: B.castroValleyStreet
            case .oakland: B.oaklandStreet
            }
        }

        var area: Area {
            switch self {
            case .sanFrancisco: .sanFrancisco
            case .castroValley: .castroValley
            case .oakland: .bayAreaRest
            }
        }
    }

    /// A walk at 1.4 m/s (a fix every 5 s, marked walking) or a drive at 15 m/s (every 2 s, automotive).
    private static func trip(_ blocks: [UInt32], _ grid: StreetGrid, mode: TravelMode, start: Date = F.baseDate) -> [WalkedPointSnapshot] {
        switch mode {
        case .walking: D.marked(R.centrelineWalk(blocks, grid: grid, start: start), .walking)
        case .driving: D.marked(R.centrelineWalk(blocks, grid: grid, start: start, speed: 15, interval: 2), .automotive)
        }
    }

    /// protects=spec AC 9 for streets: a made-up walk and a made-up drive along a straight street in San
    /// Francisco (10 blocks), Castro Valley (6) and Oakland (8) each credit exactly that street's blocks, in
    /// the mode travelled and none in the other, and every credited block is in the city's area (1, 2, and
    /// 3 for Oakland, which is in neither listed city); fails_when=a block of the street is missed, a cross
    /// or parallel street is credited, a walk is credited as driven or a drive as walked, or a block of the
    /// street carries another area's code; no_claim=fixes are generated on the centreline at even spacing, so
    /// nothing is proven about real GPS drift on hills or in the Financial District's canyons.
    @Test(arguments: City.allCases, TravelMode.allCases)
    func aTripInEachCityCreditsItsStreetInItsAreaAndMode(_ city: City, _ mode: TravelMode) throws {
        let grid = try B.grid()
        let result = Self.match(Self.trip(city.blocks, grid, mode: mode), grid)
        let (travelled, other) = mode == .walking ? (result.walked, result.driven) : (result.driven, result.walked)
        #expect(Self.credited(travelled.masks) == Set(city.blocks), "\(city) \(mode)")
        #expect(other.masks.isEmpty, "\(city) \(mode) credited the other mode")
        let areas = Set(city.blocks.map { grid.areaCode(for: grid.index(ofPhysicalID: $0)!) })
        #expect(areas == [city.area.code], "\(city): areas \(areas)")
        #expect(city.blocks.allSatisfy { grid.roadClass(for: grid.index(ofPhysicalID: $0)!) == StreetGrid.streetClass })
    }

    /// protects=spec AC 9 for freeways, with #251 eng A9: a made-up drive along 3.3 km of one I-880
    /// carriageway in Oakland (5 blocks of route 880) at 29 m/s, a fix every 45 m, credits those five
    /// blocks as driven, touches no block of the other direction's carriageway (seven route-880 blocks within
    /// 120 m) at all, and credits nothing as walked; fails_when=a block of the carriageway is missed, the
    /// opposite carriageway gets any tenth, or the drive is credited as walking; no_claim=centreline fixes;
    /// whether real GPS keeps the two carriageways apart is the owner's drive, as in Los Angeles.
    @Test func aDriveOnI880CreditsOneDirectionOnly() throws {
        let grid = try B.grid()
        let route = try #require(grid.routes.first { $0.id == 880 })
        #expect(B.freewayCarriageway.allSatisfy(route.physicalIDs.contains))
        #expect(B.oppositeCarriageway.allSatisfy(route.physicalIDs.contains))
        let fixes = D.marked(
            R.centrelineWalk(B.freewayCarriageway, grid: grid, start: F.baseDate, speed: 29, interval: 45.0 / 29),
            .automotive
        )
        let result = Self.match(fixes, grid)
        #expect(Self.credited(result.driven.masks) == Set(B.freewayCarriageway))
        #expect(B.oppositeCarriageway.allSatisfy { result.driven.masks[$0] == nil })
        #expect(result.walked.masks.isEmpty)
        let length = B.freewayCarriageway.reduce(0.0) { $0 + grid.length(of: grid.index(ofPhysicalID: $1)!) }
        #expect(length > 3_000, "\(length) m")
    }

    // MARK: Through the store

    /// Walks in the three cities, drives in Oakland and on I-880, a day apart each, and a New York walk.
    private static func history(_ grid: StreetGrid) -> [WalkedPointSnapshot] {
        let day: TimeInterval = 86_400
        return F.walk(from: (0, 12), to: (200, 12))
            + Self.trip(B.sanFranciscoStreet, grid, mode: .walking, start: F.baseDate.addingTimeInterval(day))
            + Self.trip(B.castroValleyStreet, grid, mode: .walking, start: F.baseDate.addingTimeInterval(2 * day))
            + Self.trip(B.oaklandStreet, grid, mode: .walking, start: F.baseDate.addingTimeInterval(3 * day))
            + Self.trip(B.oaklandStreet, grid, mode: .driving, start: F.baseDate.addingTimeInterval(4 * day))
            + D.marked(R.centrelineWalk(
                B.freewayCarriageway, grid: grid, start: F.baseDate.addingTimeInterval(5 * day), speed: 29,
                interval: 45.0 / 29
            ), .automotive)
    }

    /// The shipped catalog's actor, New York as the corner fixture grid and the other regions bundled.
    private static func shippedActor(_ container: ModelContainer) -> BlockMatchingActor {
        R.shippedActor(container, loader: StreetGridLoader { id in
            id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id)
        })
    }

    /// protects=spec AC 10 / spec App item 2: a store whose Bay Area fixes were saved and flipped to matched by
    /// a build without region 3 (simulated by a catalog of New York City and Los Angeles County) has no region
    /// 3 match state, so the first pass on the shipped catalog finds a fix in the Bay Area's bounds in its
    /// once-per-launch history scan (`WalkedBlockStore.hasWork(scanningHistory: true)`) and rebuilds region 3
    /// from every fix there: the three walks and both drives are credited in their modes, New York's rows are
    /// row-for-row unchanged and it does not rebuild, and a second pass rebuilds nothing; fails_when=region 3
    /// stays empty (fixes chosen by `isMatched`), a mode is lost, New York changes or rebuilds, or the rebuild
    /// repeats; no_claim=the older build is this code with a two-region catalog, not 1.4.0's binary.
    @Test func bayAreaFixesSavedBeforeRegion3AreCreditedOnce() async throws {
        let grid = try B.grid()
        let container = try makeInMemoryModelContainer()
        try D.seed(Self.history(grid), in: container.mainContext)
        let before = BlockMatchingActor(
            container: container,
            catalog: RegionCatalog(regions: [.newYorkCity, .lancaster]),
            activityProvider: FakeMotionProvider(),
            loadGrid: { $0.id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: $0.id) },
            onGridLoadFailure: { _ in }
        )
        _ = await before.catchUp()
        let newYork = try R.rows(container, region: 1)
        #expect(!newYork.blocks.isEmpty)
        #expect(try D.rows(container, region: 3) == D.ModeRows())
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>(predicate: #Predicate { !$0.isMatched })) == 0)

        let updated = Self.shippedActor(container)
        _ = await updated.catchUp()
        let bay = try D.rows(container, region: 3)
        let walked = Set((B.sanFranciscoStreet + B.castroValleyStreet + B.oaklandStreet).map(Int.init))
        #expect(bay.walked(.walking) == walked)
        #expect(bay.walked(.driving) == Set((B.oaklandStreet + B.freewayCarriageway).map(Int.init)))
        #expect(bay.state != nil)
        #expect(try R.rows(container, region: 1) == newYork)
        #expect(await updated.rebuildCount(regionID: 1) == 0)
        #expect(await updated.rebuildCount(regionID: 3) == 1)
        _ = await updated.catchUp()
        #expect(await updated.rebuildCount(regionID: 3) == 1)
        #expect(try D.rows(container, region: 3) == bay)
    }

    /// protects=spec AC 12 and 13 (design DS3.1, DS2): from the store's own summary of that history, Your
    /// Blocks in the Bay Area has one total, "The Bay", over every street block of the file (216,837), and
    /// exactly two city rows, San Francisco then Castro Valley, each with its own walked and driven counts in
    /// Los Angeles's form; Oakland counts in the total only; the Freeways section names I-880 "880" in its
    /// row and its VoiceOver label, where Los Angeles says "the 880"; fails_when=the rest of the Bay Area gets
    /// a row, the cities swap, a freeway block counts in a total, or a route reads "the 880" here;
    /// no_claim=the drawn sheet (`RegionUITests.testBayAreaReadsOnTheButtonAndInTwoCityRows`).
    @Test func yourBlocksListsTheBayThenTwoCitiesAndFreewaysByNumber() async throws {
        let grid = try B.grid()
        let container = try makeInMemoryModelContainer()
        try D.seed(Self.history(grid), in: container.mainContext)
        let actor = Self.shippedActor(container)
        _ = await actor.catchUp()
        let summary = try #require(R.summary(await actor.summary(regionID: 3)))
        let section = YourBlocksRegion(
            region: .bayArea, countState: .ready, hasCounted: true,
            progress: summary.progress, modeCounts: summary.modeCounts, routes: summary.routes
        )
        #expect(section.areas.map(\.area) == [.sanFrancisco, .castroValley])
        #expect(section.citywide.total == B.streetBlocks.values.reduce(0, +))
        #expect(section.citywide.accessibilityLabel
            == "The Bay, 24 of 216,837 blocks, less than 0.1 percent, 24 walked, 8 driven.")
        #expect(section.areas.map(\.accessibilityLabel) == [
            "San Francisco, 10 of 15,201 blocks, less than 0.1 percent, 10 walked, 0 driven.",
            "Castro Valley, 6 of 2,238 blocks, 0.2 percent, 6 walked, 0 driven."
        ])
        let freeway = try #require(section.freeways.first)
        #expect(freeway.routeID == 880 && freeway.name == "880")
        #expect(freeway.accessibilityLabel.hasPrefix("880, "), "\(freeway.accessibilityLabel)")
        #expect(section.freeways.dropFirst().allSatisfy { !$0.name.hasPrefix("the ") })
        #expect(YourBlocksFreeway(routeID: 880, drivenMeters: 0, totalMeters: 1, voice: .southernCalifornia).name == "the 880")
    }
}
