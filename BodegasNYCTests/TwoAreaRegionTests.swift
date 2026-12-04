//
//  TwoAreaRegionTests.swift
//  BodegasNYCTests
//
//  A test-only catalog with one region of two areas (#249 spec PR 1 item 7,
//  AC 4): per-area totals, the region total, the area mask and the
//  region's own zone, proven before a second real region arrives.
//

import Foundation
import MapKit
import SwiftData
import Testing

@testable import BodegasNYC

struct TwoAreaRegionTests {
    private typealias F = StreetFixtures

    /// Area 2 ("West") is listed before area 1 ("East"): display order is
    /// the catalog's, not the codes'. Its zone is Los Angeles.
    static let west = Area(code: 2, name: "West", shortName: "WE", modes: [.walking])
    static let east = Area(code: 1, name: "East", shortName: "EA", modes: [.walking])
    static let region = Region(
        id: 7,
        name: "Test Region",
        shortName: "TR",
        timeZone: TimeZone(identifier: "America/Los_Angeles")!,
        bounds: RegionBounds(minLatitude: 40.7, maxLatitude: 40.8, minLongitude: -74.05, maxLongitude: -73.95),
        center: Coordinate(latitude: 40.75, longitude: -73.99),
        span: 0.2,
        distanceStyle: .miles,
        streetFile: "test-region",
        areas: [west, east]
    )
    static let catalog = RegionCatalog(regions: [region])

    /// Three 100 m blocks of area 1 along y = 0 and two of area 2 along
    /// y = 2,000 m, parsed from a format 2 file built here.
    static func grid() throws -> StreetGrid {
        let segments = [
            StreetGrid.Segment(physicalID: 1, areaCode: 1, coordinates: [F.coordinate(x: 0, y: 0), F.coordinate(x: 100, y: 0)]),
            StreetGrid.Segment(physicalID: 2, areaCode: 1, coordinates: [F.coordinate(x: 100, y: 0), F.coordinate(x: 200, y: 0)]),
            StreetGrid.Segment(physicalID: 3, areaCode: 1, coordinates: [F.coordinate(x: 200, y: 0), F.coordinate(x: 300, y: 0)]),
            StreetGrid.Segment(
                physicalID: 4, areaCode: 2, coordinates: [F.coordinate(x: 0, y: 2_000), F.coordinate(x: 100, y: 2_000)]
            ),
            StreetGrid.Segment(
                physicalID: 5, areaCode: 2, coordinates: [F.coordinate(x: 100, y: 2_000), F.coordinate(x: 200, y: 2_000)]
            )
        ]
        return try StreetGrid(data: F.binaryV2(segments: segments, stamp: 77, regionID: 7))
    }

    /// 03:30 Pacific on 2027-01-15 (06:30 in New York): the walk day before
    /// in Los Angeles, the same day in New York.
    static let earlyMorning = Date(timeIntervalSince1970: 1_800_000_000 + 3.5 * 3_600)

    /// Walks blocks 1 and 2 of East and block 4 of West, in one go each.
    static func walks() -> [WalkedPointSnapshot] {
        let east = F.walk(from: (0, 0), to: (200, 0))
        // Ten minutes later: a separate walk, still before 4 a.m. Pacific.
        let west = F.walk(from: (0, 2_000), to: (100, 2_000), startTime: 600)
        return (east + west).map {
            WalkedPointSnapshot(
                coordinate: $0.coordinate,
                recordedAt: earlyMorning.addingTimeInterval($0.recordedAt.timeIntervalSince(F.baseDate))
            )
        }
    }

    /// protects=AC 4: in a two-area region each area's walked and total counts are its own (East 2 of 3, West 1
    /// of 2), rows follow the catalog's order, and the region total (3 of 5) is their sum; the day rows are
    /// keyed in the region's zone (03:30 Pacific is the previous walk day); fails_when=an area takes another's
    /// blocks or total, the order follows the codes, the total is not the sum, or the store keys days in New
    /// York; no_claim=a real second region's file and matching (PR 2); fixes are on the centreline.
    @MainActor
    @Test func perAreaTotalsAndTheRegionTotal() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(Self.walks(), in: container.mainContext)
        let grid = try Self.grid()
        let actor = BlockMatchingActor(
            container: container,
            catalog: Self.catalog,
            activityProvider: FakeMotionProvider(),
            loadGrid: { region in
                guard region.id == 7 else { throw StreetGrid.LoadError.regionMismatch(region.id) }
                return grid
            },
            onGridLoadFailure: { _ in }
        )
        guard case .updated(let summary, _) = await actor.catchUp() else {
            Issue.record("the pass did not update")
            return
        }
        #expect(summary.walkedIDs == [1, 2, 4])
        #expect(summary.progress == [
            AreaProgress(area: Self.west, walked: 1, total: 2),
            AreaProgress(area: Self.east, walked: 2, total: 3)
        ])
        #expect(summary.citywide == (walked: 3, total: 5))
        let content = YourBlocksContent(
            countState: .ready, hasCounted: true, region: Self.region, progress: summary.progress,
            isRecording: false, motion: .authorized
        )
        #expect(content.areas.map(\.name) == ["West", "East"])
        #expect(content.citywide.name == "Test Region" && content.citywide.walked == 3 && content.citywide.total == 5)
        #expect(content.areas.map(\.accessibilityLabel) == [
            "West, 1 of 2 blocks, 50 percent.", "East, 2 of 3 blocks, 66 percent."
        ])
        let rows = try ModelContext(container).fetch(FetchDescriptor<RegionBlock>())
        #expect(rows.allSatisfy { $0.region == 7 && $0.mode == TravelMode.walking.rawValue })
        let days = try ModelContext(container).fetch(FetchDescriptor<RegionDay>())
        #expect(days.map(\.day) == [20270114] && days.allSatisfy { $0.region == 7 })
        let state = try #require(try ModelContext(container).fetch(FetchDescriptor<RegionMatchState>()).first)
        #expect(state.region == 7 && state.datasetStamp == 77)
    }

    /// protects=the area mask has one bit per area code: a frame over East's blocks finds East alone and
    /// scopes to it, one over West's finds West, one over both finds both and scopes to the region; the
    /// button's labels come from the catalog; fails_when=a bit is set for the wrong code, a frame reads the
    /// other area, or a two-area frame scopes to one; no_claim=MapKit's settled regions (live QA).
    @Test func theAreaMaskTellsTheTwoAreasApart() throws {
        let mask = try Self.grid().areaMask(areas: Self.region.areas)
        func frame(y: Double, meters: Double) -> MKCoordinateRegion {
            let center = F.coordinate(x: 100, y: y)
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
                latitudinalMeters: meters,
                longitudinalMeters: meters
            )
        }
        #expect(mask.areas(in: frame(y: 0, meters: 150)) == [Self.east])
        #expect(mask.scope(for: frame(y: 0, meters: 150)) == Self.east)
        #expect(mask.areas(in: frame(y: 2_000, meters: 150)) == [Self.west])
        #expect(mask.areas(in: frame(y: 1_000, meters: 4_400)) == [Self.east, Self.west])
        #expect(mask.scope(for: frame(y: 1_000, meters: 4_400)) == nil)
        #expect(AppCopy.YourBlocks.shortPlace(nil, in: Self.region) == "TR")
        #expect(AppCopy.YourBlocks.shortPlace(Self.west, in: Self.region) == "WE")
        #expect(AreaCellMask.bit(for: 1) == 0b1 && AreaCellMask.bit(for: 2) == 0b10 && AreaCellMask.bit(for: 8) == 0x80)
        #expect(AreaCellMask.bit(for: 0) == 0 && AreaCellMask.bit(for: 9) == 0)
    }
}
