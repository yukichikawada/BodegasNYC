//
//  CountyScreensTests.swift
//  BodegasNYCTests
//
//  Region 2's screens on the bundled county file (#251 PR B, PR C): moved
//  from `CountyStreetsTests` to keep that file under SwiftLint's length.
//

import Foundation
import MapKit
import Testing

@testable import BodegasNYC

struct CountyScreensTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// The county grid, parsed once for this process.
    private static func countyGrid() throws -> StreetGrid { try StreetGridLoader.shared.grid(for: Region.lancaster.id) }

    /// protects=#251 PR B's counting with PR C's screens (E1: the county area walks, so it is counted;
    /// DS3.2, DS3.3): region 2's summary has two rows, Lancaster over its 8,112 street blocks and the county
    /// over its 275,723 (no freeway block in either total), Your Blocks lists Lancaster as the one area row
    /// under a region total of both, the region's own label is "LA", the actor's mask finds Lancaster in a
    /// Lancaster camera and reads the region (no area scope) downtown, where it also reports a street;
    /// fails_when=the county gets a row of its own or an area scope, freeways count in a total, or downtown
    /// reads as not covered; no_claim=the rendered screens (`RegionUITests`, `LosAngelesUITests`).
    @MainActor
    @Test func region2ReadsLancasterAndTheCounty() async throws {
        let grid = try Self.countyGrid()
        let summary = WalkedSummary(masks: [141_846_752: 0x3FF], grid: grid, region: .lancaster)
        #expect(summary.progress == [
            AreaProgress(area: .lancaster, walked: 1, total: 8_112),
            AreaProgress(area: .losAngelesCounty, walked: 0, total: 275_723)
        ])
        let section = YourBlocksRegion(region: .lancaster, countState: .ready, hasCounted: true, progress: summary.progress)
        // #251 PR C (DS3.2, DS3.3): Lancaster is the one area row under the county total, and the
        // region's own label is "LA".
        #expect(section.areas.map(\.area) == [.lancaster] && section.citywide.total == 8_112 + 275_723)
        #expect(AppCopy.YourBlocks.shortPlace(nil, in: .lancaster) == "LA")

        let actor = R.shippedActor(try makeInMemoryModelContainer(), loader: StreetGridLoader { id in
            id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id)
        })
        let downtown = Coordinate(latitude: 34.0522, longitude: -118.2437)
        #expect(await actor.isAvailable(at: downtown))
        let mask = try #require(await actor.areaMask(regionID: 2))
        let span = MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        // #251 DS3.3: the county area is the region's own scope ("LA"), not an area scope.
        #expect(mask.scope(for: MKCoordinateRegion(center: downtown.clLocationCoordinate, span: span)) == nil)
        #expect(mask.areas(in: MKCoordinateRegion(center: downtown.clLocationCoordinate, span: span)) == [.losAngelesCounty])
        let lancaster = CLLocationCoordinate2D(latitude: 34.6868, longitude: -118.1542)
        #expect(mask.scope(for: MKCoordinateRegion(center: lancaster, span: span)) == .lancaster)
    }
}
