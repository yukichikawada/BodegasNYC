//
//  PlaceBadgeTests.swift
//  BodegasNYCTests
//
//  What a place's badge draws (#323 PR 1): the matching actor's hand-over,
//  the picture made from it, the islands its outline has not, and when a
//  picture is drawn again.
//

import CoreGraphics
import Foundation
import SwiftData
import SwiftUI
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct PlaceBadgeTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures

    private static let manhattan = MilestoneSubject.area(region: 1, code: 1)

    private static func outlines() throws -> PlaceBadgeOutlines {
        PlaceBadgeOutlines(try #require(PlaceOutlines.read()))
    }

    private static func holds(_ outline: PlaceBadgeOutline, _ latitude: Double, _ longitude: Double) -> Bool {
        outline.reach.contains(ProjectedOutline.point(Coordinate(latitude: latitude, longitude: longitude)))
    }

    private static func key(
        _ subject: MilestoneSubject, _ version: Int, _ mode: TravelMode = .walking
    ) -> PlacePicture.Key {
        PlacePicture.Key(
            subject: subject, runsVersion: version, mode: mode, style: .badge, side: 80, lineWidth: 1.1, scale: 2
        )
    }

    /// How much of the picture has ink, 0 to 1, row by row from the top.
    private static func ink(_ image: CGImage) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
    }

    // MARK: Islands the outline has not

    /// protects=the island rule on the shipped outlines: each island that PR 0 leaves out is outside what its place's
    /// badge draws in, Treasure Island is in San Francisco's, which has it, and not in The Bay's, and the mainland
    /// shore is in; fails_when=the slack reaches City Island, or cuts a waterfront street; no_claim=every island (the
    /// next test has every block).
    @Test func islandsLeftOutAreOutOfReach() throws {
        let outlines = try Self.outlines()
        let county = MilestoneSubject.region(2), bay = MilestoneSubject.region(3)
        let city = MilestoneSubject.region(1), sanFrancisco = MilestoneSubject.area(region: 3, code: 1)
        for (name, subject, latitude, longitude, isIn) in [
            ("Governors Island", Self.manhattan, 40.6895, -74.0168, false),
            ("Governors Island", city, 40.6895, -74.0168, false),
            ("City Island", .area(region: 1, code: 2), 40.8468, -73.7869, false),
            ("Avalon", county, 33.3428, -118.3282, false),
            ("Treasure Island", bay, 37.8235, -122.3706, false),
            ("Treasure Island", sanFrancisco, 37.8235, -122.3706, true),
            ("Battery Park", Self.manhattan, 40.7033, -74.0170, true),
            ("Times Square", Self.manhattan, 40.7580, -73.9855, true),
            ("The Embarcadero", sanFrancisco, 37.7955, -122.3937, true)
        ] {
            #expect(Self.holds(try #require(outlines[subject]), latitude, longitude) == isIn, "\(name)")
        }
    }

    /// protects=the same on New York's own streets: with only Governors Island walked, which is Manhattan's by its
    /// area, Manhattan's badge has not a pixel of ink, and with one block of the mainland it has; fails_when=a street
    /// hangs in the harbour; no_claim=the hue.
    @Test func aWalkOnAnIslandDrawsNothing() throws {
        let grid = try StreetGridLoader.shared.grid(for: 1)
        let outline = try #require(try Self.outlines()[Self.manhattan])
        let island = (0 ..< grid.physicalIDs.count).filter { index in
            guard grid.areaCode(for: index) == 1, let point = grid.polyline(for: index).first else { return false }
            return (40.683 ... 40.694).contains(point.latitude) && (-74.027 ... -74.008).contains(point.longitude)
        }.map { grid.physicalIDs[$0] }
        #expect(island.count > 5)
        let mainland = try #require((0 ..< grid.physicalIDs.count).first { index in
            grid.areaCode(for: index) == 1 && grid.roadClass(for: index) == StreetGrid.streetClass
                && grid.polyline(for: index).allSatisfy { (40.755 ... 40.76).contains($0.latitude) }
        })
        for (ids, isDrawn) in [(Set(island), false), (Set(island + [grid.physicalIDs[mainland]]), true)] {
            let streets = PlaceStreets(grid: grid, summary: WalkedSummary(walkedIDs: ids, progress: [], runs: []))
            #expect(streets.lines(of: Self.manhattan, .walking).map(\.self).count == ids.count)
            let image = try #require(PlacePicture.draw(Self.key(Self.manhattan, 0), outline: outline, streets: streets))
            #expect(try Self.ink(image).contains { $0 > 0 } == isDrawn)
        }
    }

    // MARK: The hand-over

    /// protects=E6 and DS1: a total has every street block, a listed area its own, walked and driven apart, and no
    /// freeway block in either; fails_when=a freeway, another area's block or the other mode's is drawn;
    /// no_claim=which blocks count as walked.
    @Test func aPlaceHasItsOwnStreets() {
        let streets = PlaceStreets(grid: M.county, summary: WalkedSummary(
            masks: M.masks([1, 2, 101]), driven: M.masks([3, 102, 103, 1_000, 1_001]), grid: M.county, region: .lancaster
        ))
        func count(_ subject: MilestoneSubject, _ mode: TravelMode) -> Int {
            streets.lines(of: subject, mode).map(\.self).count
        }
        #expect(count(.region(2), .walking) == 3 && count(.region(2), .driving) == 3)
        let lancaster = MilestoneSubject.area(region: 2, code: 1)
        #expect(count(lancaster, .walking) == 2 && count(lancaster, .driving) == 1)
        #expect(count(.region(1), .walking) == 0 && count(.area(region: 1, code: 1), .walking) == 0)
        #expect(streets.hasDriven)
    }

    /// protects=E5: nothing before a count, the same version until the walked set changes, then a newer one with the
    /// new block, through the view model as the screen asks; and none left after Clear History; fails_when=a new walk
    /// is not in the next hand-over, or a cleared one stays; no_claim=its time (`TrophyCasePerformanceTests`).
    @Test func theHandOverFollowsTheCount() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(0), in: container.mainContext)
        let viewModel = try M.viewModel(container, MilestoneBench(now: M.noon(9)).engine())
        await viewModel.loadTrophyCase()
        #expect(viewModel.milestoneRecord.places.streets.isEmpty && viewModel.milestoneRecord.places.outlines != nil)

        viewModel.yourBlocksDidOpen()
        let before = viewModel.trophyCaseLoad
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.trophyCaseLoad != before)
        await viewModel.loadTrophyCase()
        let first = try #require(viewModel.milestoneRecord.places.streets[1])
        #expect(first.lines(of: Self.manhattan, .walking).map(\.self).count == 1)
        await viewModel.refreshWalkedBlocks()
        await viewModel.loadTrophyCase()
        #expect(viewModel.milestoneRecord.places.streets[1]?.runsVersion == first.runsVersion)

        try F.seed(M.walk300(2), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        await viewModel.loadTrophyCase()
        let next = try #require(viewModel.milestoneRecord.places.streets[1])
        #expect(next.runsVersion != first.runsVersion)
        #expect(next.lines(of: Self.manhattan, .walking).map(\.self).count == 2)

        try await viewModel.clearHistory(at: Date(timeIntervalSince1970: 4_000_000_000))
        #expect(viewModel.milestoneRecord.places.streets.isEmpty)
    }

    // MARK: When a picture is drawn

    /// protects=criterion 18: after Clear History and a walk on another block, to the same count, a place's picture is
    /// of the new walk; fails_when=the version repeats and the cache gives the earlier walk's picture;
    /// no_claim=two processes, which share no cache.
    @Test func clearedStreetsDoNotComeBack() async throws {
        let container = try makeInMemoryModelContainer()
        let viewModel = try M.viewModel(container, MilestoneBench(now: M.noon(9)).engine())
        viewModel.yourBlocksDidOpen()
        // The fixture's blocks fill it, or a block is a pixel.
        let corner = PlaceBadgeOutline([[(-20, -20), (120, -20), (120, 120), (-20, 120)].map {
            F.coordinate(x: $0.0, y: $0.1)
        }])
        func picture(_ walk: [WalkedPointSnapshot]) async throws -> (version: Int, ink: [UInt8]) {
            try F.seed(walk, in: container.mainContext)
            await viewModel.refreshWalkedBlocks()
            await viewModel.loadTrophyCase()
            let streets = try #require(viewModel.milestoneRecord.places.streets[1])
            #expect(streets.lines(of: .region(1), .walking).map(\.self).count == 1)
            let key = Self.key(.region(1), streets.runsVersion)
            let image = try #require(await PlacePicture.make(key, outline: corner, streets: streets))
            return (streets.runsVersion, try Self.ink(image))
        }
        let first = try await picture(M.walk100(0))
        try await viewModel.clearHistory(at: M.noon(1))
        let second = try await picture(M.walk300(2))
        #expect(first.version != second.version)
        #expect(first.ink != second.ink && second.ink.contains { $0 > 0 })
    }

    /// protects=criterion 7's second open: the same picture asked for again is not drawn again, and another version,
    /// mode, style, size, width or scale is; fails_when=a key changes between opens, or two pictures share one;
    /// no_claim=memory pressure, which empties the cache.
    @Test func aPictureIsDrawnOnce() async throws {
        // A version no other test has: the cache is the app's.
        let version = 323_000
        let streets = PlaceStreets(grid: F.cornerGrid(), summary: WalkedSummary(
            walkedIDs: [100], progress: [], runs: [], runsVersion: version
        ))
        let outline = try #require(try Self.outlines()[Self.manhattan])
        func draws(_ key: PlacePicture.Key) async -> Int {
            let before = PlacePicture.draws
            _ = await PlacePicture.make(key, outline: outline, streets: streets)
            return PlacePicture.draws - before
        }
        let key = Self.key(Self.manhattan, version)
        #expect(await draws(key) == 1)
        #expect(await draws(key) == 0 && PlacePicture.cached(key) != nil)
        for other in [
            Self.key(.region(1), version), Self.key(Self.manhattan, version + 1),
            Self.key(Self.manhattan, version, .driving),
            PlacePicture.Key(
                subject: Self.manhattan, runsVersion: version, mode: .walking, style: .inCircle, side: 80,
                lineWidth: 1.1, scale: 2
            ),
            PlacePicture.Key(
                subject: Self.manhattan, runsVersion: version, mode: .walking, style: .badge, side: 40, lineWidth: 1.1,
                scale: 2
            ),
            PlacePicture.Key(
                subject: Self.manhattan, runsVersion: version, mode: .walking, style: .badge, side: 80, lineWidth: 0.9,
                scale: 2
            ),
            PlacePicture.Key(
                subject: Self.manhattan, runsVersion: version, mode: .walking, style: .badge, side: 80, lineWidth: 1.1,
                scale: 3
            )
        ] {
            #expect(await draws(other) == 1, "\(other)")
        }
    }
}
