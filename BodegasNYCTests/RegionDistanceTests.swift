//
//  RegionDistanceTests.swift
//  BodegasNYCTests
//
//  The rest of #249 PR 3 (PR 3b): distance in the style of the region the
//  fix is in (AC 14, design DS4.5), the map button's hint and large-content
//  title in every region (DS4.6), and Clear History's wording once two
//  regions have walked blocks (DS4.7).
//

import CoreLocation
import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct RegionDistanceTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// About `meters` north of `point` (one degree of latitude is about
    /// 111.2 km); the tests measure with `Coordinate.distance(to:)` itself.
    private static func north(of point: Coordinate, meters: Double) -> Coordinate {
        Coordinate(latitude: point.latitude + meters / 111_195, longitude: point.longitude)
    }

    private static let inNewYork = Coordinate(latitude: 40.7291, longitude: -73.9965)
    private static let inLancaster = Coordinate(latitude: 34.698, longitude: -118.137)
    /// Kansas: in no region.
    private static let outside = Coordinate(latitude: 39.0, longitude: -95.0)

    private static func fix(_ coordinate: Coordinate, accuracy: Double = 10) -> UserFix {
        UserFix(coordinate: coordinate, horizontalAccuracy: accuracy, timestamp: .now)
    }

    // MARK: AC 14, DS4.5

    /// protects=AC 14: a bodega 400 m from the fix reads "5 blocks" ("5 blocks from you.") with the fix in New
    /// York City, and "0.2 miles" ("0.2 miles from you.") with the fix in Lancaster or outside every region;
    /// fails_when=the style follows anything but the fix's region (a Lancaster fix reading blocks, a fix
    /// outside every region reading blocks, New York reading miles); no_claim=which fix the screens pass
    /// (`BodegaSearchResultsSection` and `BodegaDetailView` both call `blockDistance(from:)`; the UI test
    /// covers one screen).
    @Test func theSame400MetresReadsBlocksInNewYorkAndMilesElsewhere() {
        for (place, style) in [(Self.inNewYork, "blocks"), (Self.inLancaster, "miles"), (Self.outside, "miles")] {
            let pin = Self.north(of: place, meters: 400)
            let distance = pin.blockDistance(from: Self.fix(place))
            let value = distance.map { AppCopy.distanceValue($0).text }
            let sentence = distance.map { AppCopy.distanceFromYou($0).text }
            if style == "blocks" {
                #expect(value == "5 blocks" && sentence == "5 blocks from you.", "\(place)")
            } else {
                #expect(value == "0.2 miles" && sentence == "0.2 miles from you.", "\(place)")
            }
        }
    }

    /// protects=DS4.5's units follow the place the distance is measured from, never the pin or the map: a
    /// Lancaster fix and a pin in New York read miles; a New York fix and a pin just outside the city read
    /// blocks; and the style is the catalog's, so a made-up catalog's `.miles` region reads miles where the
    /// shipped one has no region; fails_when=the pin's region or a fixed style decides; no_claim=none
    /// beyond protects.
    @Test func unitsFollowTheFixNotThePin() {
        let farPin = Self.inNewYork
        guard case .miles(let far) = farPin.blockDistance(from: Self.fix(Self.inLancaster)) else {
            Issue.record("a New York pin from a Lancaster fix is not in miles")
            return
        }
        #expect((2_000 ... 2_600).contains(far), "\(far) miles")
        let edge = Coordinate(latitude: 40.70, longitude: -73.6905) // inside New York's bounds, at its east edge
        let pinOutside = Coordinate(latitude: 40.70, longitude: -73.6800) // east of the bounds
        #expect(RegionCatalog.shipped.region(containing: edge)?.id == 1)
        #expect(RegionCatalog.shipped.region(containing: pinOutside) == nil)
        #expect(pinOutside.blockDistance(from: Self.fix(edge)).map { AppCopy.distanceValue($0).text } == "11 blocks")
        let northFix = F.coordinate(x: 0, y: 100) // in the fixture catalog's north region (`.miles`)
        let pin = F.coordinate(x: 0, y: 500)
        #expect(pin.blockDistance(from: Self.fix(northFix), catalog: R.catalog).map { AppCopy.distanceValue($0).text }
            == "0.2 miles")
        let southFix = F.coordinate(x: 0, y: 0) // the south region (`.blocks`)
        #expect(F.coordinate(x: 0, y: 400).blockDistance(from: Self.fix(southFix), catalog: R.catalog) == .blocks(5))
    }

    /// protects=DS4.5's short end in the miles style: "Around the corner" under today's rule (what rounds to
    /// zero blocks, 40.2 m or less, on a fix accurate to 50 m or better); otherwise a distance under 0.05 miles
    /// (about 80.5 m) is "Under 0.1 miles" ("Under 0.1 miles from you."), from 0.05 miles it is miles in the
    /// existing format; past 20 blocks nothing changes; fails_when=the corner's rule differs from New York's,
    /// a near distance reads "0 miles", "1 block" or "0.1 miles" too early, or the boundary is off;
    /// no_claim=the blocks style (`BlockDistanceTests`, unchanged).
    @Test func milesStyleCornerAndUnderATenth() {
        func miles(_ meters: Double, _ accuracy: Double? = 30) -> BlockDistance? {
            BlockDistance(meters: meters, horizontalAccuracy: accuracy, style: .miles)
        }
        #expect(miles(0) == .aroundTheCorner)
        #expect(miles(40.2) == .aroundTheCorner)
        #expect(miles(40.2, 50) == .aroundTheCorner)
        #expect(miles(40.3) == .underATenthOfAMile)
        #expect(miles(0, 60) == .underATenthOfAMile)
        #expect(miles(10, nil) == .underATenthOfAMile)
        #expect(miles(10, -1) == .underATenthOfAMile)
        #expect(miles(80.4) == .underATenthOfAMile)
        #expect(miles(80.5).map { AppCopy.distanceValue($0).text } == "0.1 miles")
        #expect(miles(400).map { AppCopy.distanceValue($0).text } == "0.2 miles")
        #expect(miles(1_000).map { AppCopy.distanceValue($0).text } == "0.6 miles")
        #expect(miles(1_609.344).map { AppCopy.distanceValue($0).text } == "1 mile")
        #expect(miles(-1) == nil && miles(.nan) == nil)
        #expect(AppCopy.distanceValue(.underATenthOfAMile) == CopyString(kind: .value, text: "Under 0.1 miles"))
        #expect(AppCopy.distanceFromYou(.underATenthOfAMile) == CopyString(kind: .body, text: "Under 0.1 miles from you."))
        for rule in VoiceRule.allCases {
            #expect(rule.passes(AppCopy.distanceValue(.underATenthOfAMile)), "\(rule)")
            #expect(rule.passes(AppCopy.distanceFromYou(.underATenthOfAMile)), "\(rule)")
        }
    }

    /// The #68 rule as it shipped before #249, kept here as the reference New York's output is held to.
    private static func shippedNewYorkText(meters: Double, accuracy: Double?) -> (String, String)? {
        guard meters.isFinite, meters >= 0 else { return nil }
        let block = 1_609.344 / 20
        let rounded = (meters / block).rounded(.toNearestOrAwayFromZero)
        let distance: BlockDistance
        if rounded > 20 {
            distance = .miles(meters / 1_609.344)
        } else if rounded == 0 {
            let corner = accuracy.map { $0 >= 0 && $0 <= 50 } ?? false
            distance = corner ? .aroundTheCorner : .blocks(1)
        } else {
            distance = .blocks(Int(rounded))
        }
        return (AppCopy.distanceValue(distance).text, AppCopy.distanceFromYou(distance).text)
    }

    /// protects=New York's output does not change by a character: for a fix in New York City, every distance
    /// from 0 to 3,000 m in 2.5 m steps, on precise, borderline, coarse and invalid (-1, how CoreLocation
    /// reports unknown) fixes, reads exactly what the #68 rule read (value and sentence); fails_when=New York reads miles under 20 blocks,
    /// "Under 0.1 miles", or any changed word; no_claim=the bearing (pins are due north of the fix).
    @Test func newYorkReadsExactlyAsBefore() {
        for accuracy in [10.0, 50, 60, -1] {
            let fix = UserFix(coordinate: Self.inNewYork, horizontalAccuracy: accuracy, timestamp: .now)
            for step in 0 ... 1_200 {
                let pin = Self.north(of: Self.inNewYork, meters: Double(step) * 2.5)
                let meters = pin.distance(to: Self.inNewYork)
                guard let distance = pin.blockDistance(from: fix) else {
                    Issue.record("no distance at \(meters) m")
                    continue
                }
                let now = (AppCopy.distanceValue(distance).text, AppCopy.distanceFromYou(distance).text)
                let before = Self.shippedNewYorkText(meters: meters, accuracy: accuracy)
                #expect(before.map { $0 == now } == true, "\(meters) m, accuracy \(accuracy)")
            }
        }
    }

    // MARK: DS4.6

    /// protects=DS4.6: the button's VoiceOver hint is "Shows your block counts." in New York City and in
    /// Lancaster; the large-content title is the full place and the state, never the short label: "Brooklyn
    /// 3.2%" (not "BK"), "New York City 0%", "Lancaster 0%" (not "AV"), "Lancaster —" while counting, the
    /// place and ", Recording paused" while paused (where the face shows a symbol), and none on a symbol face;
    /// fails_when=the hint names boroughs or differs by region, or the title shows "NYC", "BK", "AV", or drops
    /// the place while paused; no_claim=the viewer's rendering (owner device check).
    @Test func theHintAndTheLargeContentTitleInEveryRegion() {
        func face(
            _ region: Region, scope: Area? = nil, _ recording: StreetsWalkedViewModel.RecordingState = .off,
            _ count: StreetsWalkedButtonFace.Count = .ready, walked: Int = 0, total: Int = 8_484, history: Bool = true
        ) -> StreetsWalkedButtonFace {
            let progress = region.areas.map { AreaProgress(area: $0, walked: $0 == scope || scope == nil ? walked : 0, total: total) }
            return StreetsWalkedButtonFace(
                hasHistory: history, recordingState: recording, count: count, scope: scope, region: region,
                progress: progress
            )
        }
        let brooklyn = face(.newYorkCity, scope: .brooklyn, walked: 32, total: 1_000)
        #expect(brooklyn.scopeLabel == "BK" && brooklyn.largeContentTitle == "Brooklyn 3.2%")
        #expect(face(.newYorkCity).largeContentTitle == "New York City 0%")
        // #251 PR B: region 2 counts both its areas, so its whole-region place is "Los Angeles County".
        #expect(face(.lancaster).largeContentTitle == "Los Angeles County 0%")
        #expect(face(.lancaster, .off, .counting).largeContentTitle == "Los Angeles County \u{2014}")
        let paused = face(.newYorkCity, .paused(.denied), walked: 32, total: 1_000)
        #expect(paused.scopeLabel == nil)
        #expect(paused.largeContentTitle == "New York City 3.2%, Recording paused")
        #expect(face(.newYorkCity, history: false).largeContentTitle == nil)
        for region in [Region.newYorkCity, .lancaster] {
            #expect(face(region).accessibilityHint == "Shows your block counts.")
        }
        #expect(face(.lancaster, history: false).accessibilityHint == "Explains how recording works.")
        #expect(AppCopy.YourBlocks.buttonHint.copy == CopyString(kind: .body, text: "Shows your block counts."))
    }

    // MARK: DS4.7

    /// protects=DS4.7: Clear History's confirmation reads "Delete your walked history?" with history in one
    /// region and "Delete walks in every region?" once a pass has counted walked blocks in two; after Clear
    /// History it reads as one region again; fails_when=the title changes with one region, stays the same
    /// with two, or keeps the two-region title once nothing is walked; no_claim=the alert's buttons (Export
    /// First is unchanged; FloatingButtons and live QA); the two made-up fixture regions stand in for New
    /// York City and Lancaster.
    @Test func clearHistorysTitleNamesEveryRegionOnceTwoHaveWalks() async throws {
        let container = try makeInMemoryModelContainer()
        let defaults = try #require(UserDefaults(suiteName: "RegionDistanceTests.\(UUID().uuidString)"))
        let motion = FakeMotionProvider()
        let viewModel = StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(),
            modelContainer: container,
            recorder: WalkRecorder(
                modelContainer: container,
                userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access },
                backend: FakeWalkBackend(),
                now: { Date() }
            ),
            userDefaults: defaults,
            motion: motion,
            matcher: R.actor(container, motion: motion),
            firstCountRetryDelay: .zero
        )
        let southWalk = (0 ... 10).map { R.fix(Double($0) * 10, 0, Double($0) * 7) }
        let northWalk = (0 ... 10).map { R.fix(Double($0) * 10, 80, 3_600 + Double($0) * 7) }

        try F.seed(southWalk, in: container.mainContext)
        viewModel.mapDidSettle(center: F.coordinate(x: 50, y: 0), isFallbackCamera: false)
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.regionCounts[1]?.hasWalkedBlocks == true)
        #expect(viewModel.clearHistoryConfirmTitle.copy.text == "Delete your walked history?")

        try F.seed(northWalk, in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.regionCounts[2]?.hasWalkedBlocks == true)
        #expect(viewModel.clearHistoryConfirmTitle.copy == CopyString(kind: .title, text: "Delete walks in every region?"))

        try await viewModel.clearHistory()
        #expect(viewModel.clearHistoryConfirmTitle == .clearHistoryConfirmTitle)
    }
}
