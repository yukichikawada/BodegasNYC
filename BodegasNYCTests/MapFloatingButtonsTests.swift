//
//  MapFloatingButtonsTests.swift
//  BodegasNYCTests
//
//  The map's floating buttons (#213 PR 2): the per-cell borough mask and
//  `boroughs(in:)` (eng R6, spec 3 and 4, AC 8 and 9), the scope's recompute
//  when the mask arrives, the Streets Walked button's face table (eng R2,
//  design DS2), its VoiceOver strings, and the corner rule (design DS8), all
//  pure, without a view. The rendered buttons are in `FloatingButtonsUITests`.
//

import CoreGraphics
import Foundation
import MapKit
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MapFloatingButtonsTests {
    private typealias F = StreetFixtures

    /// A Manhattan block at the origin, a Brooklyn block 2 km north, and,
    /// 5 km north, a Manhattan block and a Bronx block meeting at one point
    /// (one cell holds both).
    private static func syntheticGrid() -> StreetGrid {
        StreetGrid(segments: [
            F.segment(1, [(0, 0), (100, 0)], borough: .manhattan),
            F.segment(2, [(0, 2_000), (100, 2_000)], borough: .brooklyn),
            F.segment(3, [(0, 5_000), (100, 5_000)], borough: .manhattan),
            F.segment(4, [(100, 5_000), (200, 5_000)], borough: .bronx)
        ])
    }

    /// A region centred `x`, `y` metres from the fixture origin, `meters` across.
    private static func region(x: Double, y: Double, meters: Double) -> MKCoordinateRegion {
        let center = F.coordinate(x: x, y: y)
        let latitudeDelta = meters / StreetGrid.metersPerDegreeLatitude
        let longitudeDelta = meters / (cos(center.latitude * .pi / 180) * StreetGrid.metersPerDegreeLongitudeAtEquator)
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: center.latitude, longitude: center.longitude),
            span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        )
    }

    private static func region(
        latitude: Double, longitude: Double, latitudeDelta: Double, longitudeDelta: Double
    ) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
        )
    }

    // MARK: Mask and boroughs(in:) (eng R6, spec 3 and 4)

    /// protects=a region over one borough's streets finds that borough alone and scopes to it; over two
    /// boroughs' streets it finds both and scopes to the city; fails_when=a borough's bit is missing or set
    /// in the wrong cell, or one borough scopes to NYC; no_claim=the real bundle (the tests below), per-segment
    /// clipping (cell precision is accepted by the spec).
    @Test func oneBoroughAndTwoBoroughs() {
        let mask = Self.syntheticGrid().boroughMask()
        let manhattan = Self.region(x: 50, y: 0, meters: 150)
        #expect(mask.boroughs(in: manhattan) == [.manhattan])
        #expect(mask.scope(for: manhattan) == .manhattan)
        let both = Self.region(x: 50, y: 1_000, meters: 2_300)
        #expect(mask.boroughs(in: both) == [.manhattan, .brooklyn])
        #expect(mask.scope(for: both) == nil)
    }

    /// protects=a region over no streets, inside the grid's cells or past its edge, finds nothing and scopes to
    /// the city; fails_when=empty cells report a borough, or a region off the grid is clamped onto its edge
    /// cells; no_claim=the Hudson or the harbour in the real data (the whole-city test).
    @Test func noBoroughs() {
        let mask = Self.syntheticGrid().boroughMask()
        let between = Self.region(x: 50, y: 1_000, meters: 200)
        #expect(mask.boroughs(in: between).isEmpty)
        #expect(mask.scope(for: between) == nil)
        let offGrid = Self.region(x: 50, y: -20_000, meters: 500)
        #expect(mask.boroughs(in: offGrid).isEmpty)
    }

    /// protects=a cell holding two boroughs' streets reports both, so a tiny region on a border reads NYC;
    /// fails_when=a cell keeps only its first edge's borough; no_claim=where the real borough lines run.
    @Test func aBorderCellHoldsBothBoroughs() {
        let mask = Self.syntheticGrid().boroughMask()
        let border = Self.region(x: 100, y: 5_000, meters: 10)
        #expect(mask.boroughs(in: border) == [.manhattan, .bronx])
        #expect(mask.scope(for: border) == nil)
    }

    /// protects=on the bundled data a frame of Midtown is Manhattan, of Park Slope Brooklyn, and the whole city
    /// holds at least two boroughs (the scan may stop at two) and scopes to NYC; the mask is one byte per cell
    /// and under 200,000 cells (AC 9); fails_when=the bundle's boroughs land in the wrong cells, the city reads
    /// one borough, or the mask grows past 200 KB; no_claim=how MapKit's settled region relates to the screen.
    @Test func bundledCityWholeAndSingleBoroughs() throws {
        let mask = try StreetGrid.loadBundled().boroughMask()
        #expect(mask.cells.count == mask.rows * mask.columns)
        #expect(mask.cells.count < 200_000)
        let midtown = Self.region(latitude: 40.758, longitude: -73.9855, latitudeDelta: 0.006, longitudeDelta: 0.006)
        #expect(mask.boroughs(in: midtown) == [.manhattan])
        let parkSlope = Self.region(latitude: 40.672, longitude: -73.977, latitudeDelta: 0.006, longitudeDelta: 0.006)
        #expect(mask.boroughs(in: parkSlope) == [.brooklyn])
        let city = Self.region(latitude: 40.70, longitude: -73.95, latitudeDelta: 0.5, longitudeDelta: 0.6)
        #expect(mask.boroughs(in: city).count >= 2)
        #expect(mask.scope(for: city) == nil)
    }

    /// protects=AC 9: `boroughs(in:)` over a region covering all of Staten Island, a single-borough frame and
    /// the longest scan (no early stop), has a median under 1 ms over 100 calls on `ContinuousClock`;
    /// fails_when=the lookup is slower (a per-segment scan, a Set built per cell) or the frame finds another
    /// borough; no_claim=device timing (the pinned simulator on this Mac), the mask's one-time build.
    @Test func statenIslandScanIsUnderAMillisecond() throws {
        let grid = try StreetGrid.loadBundled()
        let mask = grid.boroughMask()
        var south = 90.0, north = -90.0, west = 180.0, east = -180.0
        for index in 0 ..< grid.segmentCount where grid.borough(for: index) == .statenIsland {
            for point in grid.polyline(for: index) {
                south = min(south, point.latitude)
                north = max(north, point.latitude)
                west = min(west, point.longitude)
                east = max(east, point.longitude)
            }
        }
        let island = Self.region(
            latitude: (south + north) / 2,
            longitude: (west + east) / 2,
            latitudeDelta: north - south,
            longitudeDelta: east - west
        )
        #expect(mask.boroughs(in: island) == [.statenIsland], "not a single-borough frame, so not the longest scan")
        #expect(mask.cells.count + mask.chunks.count < 200_000)
        let clock = ContinuousClock()
        var samples: [Duration] = []
        for _ in 0 ..< 100 {
            samples.append(clock.measure { _ = mask.boroughs(in: island) })
        }
        let median = samples.sorted()[50]
        print("AC9 Staten Island boroughs(in:) median \(median), cells \(mask.cells.count), found \(mask.boroughs(in: island))")
        #expect(median < .milliseconds(1))
    }

    // MARK: Scope (spec 3, eng R6, AC 8)

    /// protects=the scope is NYC before the first settle and before the mask arrives; a mask that arrives after
    /// the settle recomputes it for the last settled region; one that arrives while the camera moves waits for
    /// the next settle; fails_when=the late mask leaves a stale NYC, or the label changes mid-gesture;
    /// no_claim=SwiftUI's settle callback timing (live QA).
    @Test func scopeRecomputesWhenTheMaskArrives() {
        let mask = Self.syntheticGrid().boroughMask()
        let manhattan = Self.region(x: 50, y: 0, meters: 150)
        var scope = MapButtonScope()
        #expect(scope.borough == nil)
        scope.maskDidArrive(mask, isCameraMoving: false)
        #expect(scope.borough == nil, "no settle yet")
        scope.cameraDidSettle(region: manhattan, mask: nil)
        #expect(scope.borough == nil, "no mask yet")
        scope.maskDidArrive(mask, isCameraMoving: false)
        #expect(scope.borough == .manhattan)

        var moving = MapButtonScope()
        moving.cameraDidSettle(region: manhattan, mask: nil)
        moving.maskDidArrive(mask, isCameraMoving: true)
        #expect(moving.borough == nil, "recomputed mid-gesture")
        moving.cameraDidSettle(region: Self.region(x: 50, y: 2_000, meters: 150), mask: mask)
        #expect(moving.borough == .brooklyn)
    }

    // MARK: Face table (eng R2, design DS2)

    private static let totals: [(Borough, Int)] = [
        (.manhattan, 9_300), (.brooklyn, 23_462), (.queens, 37_882), (.bronx, 13_987), (.statenIsland, 14_729)
    ]

    private static func progress(_ walked: [Borough: Int] = [:]) -> [BoroughProgress] {
        totals.map { BoroughProgress(borough: $0.0, walked: walked[$0.0] ?? 0, total: $0.1) }
    }

    private static func face(
        history: Bool,
        _ recording: StreetsWalkedViewModel.RecordingState,
        _ count: StreetsWalkedButtonFace.Count,
        scope: Borough? = .brooklyn,
        progress: [BoroughProgress] = progress([.brooklyn: 751])
    ) -> StreetsWalkedButtonFace {
        StreetsWalkedButtonFace(
            hasHistory: history, recordingState: recording, count: count, scope: scope, progress: progress
        )
    }

    /// protects=every row of the design review's face table: no history and off shows `figure.walk` and opens
    /// the intro; no history and paused shows the problem's symbol and opens the intro; no history and
    /// recording shows the label over "0%"; history shows the label over the scope's percentage (the problem's
    /// symbol over it while paused) and opens Your Blocks; counting shows "—"; a failed or unavailable count
    /// shows `figure.walk` and still opens Your Blocks; fails_when=any row's face or tap differs, paused
    /// without history opens Your Blocks (eng R2: history decides), or a failed count opens the intro;
    /// no_claim=the rendered glyphs and glass (live QA).
    @Test func everyRowOfTheFaceTable() {
        typealias Face = StreetsWalkedButtonFace
        let paused = StreetsWalkedViewModel.RecordingState.paused(.needsAlways)
        let precise = StreetsWalkedViewModel.RecordingState.paused(.preciseOff)
        // Row 1: none, off, any count.
        for count in [Face.Count.counting, .ready, .failed] {
            let row = Self.face(history: false, .off, count)
            #expect(row.face == .symbol("figure.walk") && row.tap == .intro)
        }
        // Row 2: none, paused, any count: the problem's own symbol.
        for count in [Face.Count.counting, .ready, .failed] {
            let row = Self.face(history: false, paused, count)
            #expect(row.face == .symbol("location.slash") && row.tap == .intro)
        }
        #expect(Self.face(history: false, precise, .ready).face == .symbol("scope"))
        // Row 3: none, recording, ready: label over 0%.
        let fresh = Self.face(history: false, .recording, .ready, progress: Self.progress())
        #expect(fresh.face == .progress(top: .scope(.brooklyn), percent: .zero) && fresh.tap == .yourBlocks)
        #expect(fresh.scopeLabel == "BK" && fresh.percentText == "0%")
        // Row 4: history, off or recording, ready: label over the scope's percentage (751 of 23,462 = 3.2%).
        for recording in [StreetsWalkedViewModel.RecordingState.off, .recording] {
            let row = Self.face(history: true, recording, .ready)
            #expect(row.face == .progress(top: .scope(.brooklyn), percent: .tenths(32)) && row.tap == .yourBlocks)
            #expect(row.scopeLabel == "BK" && row.percentText == "3.2%")
        }
        // Row 5: history, paused, ready: the problem's symbol over the percentage.
        let pausedRow = Self.face(history: true, paused, .ready)
        #expect(pausedRow.face == .progress(top: .problem(.needsAlways), percent: .tenths(32)))
        #expect(pausedRow.tap == .yourBlocks && pausedRow.scopeLabel == nil)
        // Row 6: any history, any recorder, counting: label over "—".
        for recording in [StreetsWalkedViewModel.RecordingState.off, .recording, paused] {
            let row = Self.face(history: true, recording, .counting)
            #expect(row.face == .progress(top: .scope(.brooklyn), percent: nil) && row.tap == .yourBlocks)
            #expect(row.percentText == "\u{2014}")
        }
        #expect(Self.face(history: false, .recording, .counting).percentText == "\u{2014}")
        // Row 7: failed or unavailable: figure.walk, Your Blocks.
        for recording in [StreetsWalkedViewModel.RecordingState.off, .recording, paused] {
            let row = Self.face(history: true, recording, .failed)
            #expect(row.face == .symbol("figure.walk") && row.tap == .yourBlocks)
        }
        #expect(Self.face(history: false, .recording, .failed).tap == .yourBlocks)
    }

    /// protects=the NYC scope reads the citywide percentage and the NYC label, and the count state folds Your
    /// Blocks' phases (unavailable and a failed first count are failed, a first count is counting, zero and
    /// counted are ready); fails_when=NYC averages boroughs, reads one borough, or a recount reads "—";
    /// no_claim=which scope the camera gives (the mask tests).
    @Test func cityScopeAndCountFolding() {
        let city = Self.face(history: true, .off, .ready, scope: nil, progress: Self.progress([.manhattan: 1]))
        #expect(city.scopeLabel == "NYC" && city.percentText == "<0.1%")
        let walked = Self.progress([.manhattan: 3_000, .brooklyn: 3_000])
        // 6,000 of 99,360 = 6.03%.
        #expect(Self.face(history: true, .off, .ready, scope: nil, progress: walked).percentText == "6.0%")
        #expect(StreetsWalkedButtonFace.Count(.unavailable) == .failed)
        #expect(StreetsWalkedButtonFace.Count(.countFailed) == .failed)
        #expect(StreetsWalkedButtonFace.Count(.counting) == .counting)
        #expect(StreetsWalkedButtonFace.Count(.zero) == .ready)
        #expect(StreetsWalkedButtonFace.Count(.counted) == .ready)
        let labels = [nil, Borough.manhattan, .brooklyn, .queens, .bronx, .statenIsland]
            .map { AppCopy.YourBlocks.shortPlace($0).copy.text }
        #expect(labels == ["NYC", "MN", "BK", "QN", "BX", "SI"])
    }

    /// protects=VoiceOver (design review): the progress face reads label "Your Blocks", value "Brooklyn, 3.2
    /// percent" ("counting" for "—", ", Recording paused" while paused), hint "Shows blocks walked in each
    /// borough."; the intro face reads "Streets Walked" with "Explains how recording works."; fails_when=VoiceOver
    /// hears "BK", "3.2%", "—", or a symbol name, or the hint names the wrong destination; no_claim=the order
    /// VoiceOver visits the map in (live QA), that no announcement fires on a scope change (no code posts one).
    @Test func voiceOverStrings() {
        let progress = Self.face(history: true, .recording, .ready)
        #expect(progress.accessibilityLabel == "Your Blocks")
        #expect(progress.accessibilityValue == "Brooklyn, 3.2 percent")
        #expect(progress.accessibilityHint == "Shows blocks walked in each borough.")
        let paused = Self.face(history: true, .paused(.denied), .ready, scope: nil, progress: Self.progress([.queens: 4]))
        #expect(paused.accessibilityValue == "New York City, less than 0.1 percent, Recording paused")
        #expect(Self.face(history: true, .off, .counting).accessibilityValue == "Brooklyn, counting")
        let whole = Self.face(history: true, .off, .ready, scope: .manhattan, progress: Self.progress([.manhattan: 1_000]))
        #expect(whole.accessibilityValue == "Manhattan, 10 percent")
        let intro = Self.face(history: false, .off, .ready)
        #expect(intro.accessibilityLabel == "Streets Walked")
        #expect(intro.accessibilityHint == "Explains how recording works.")
        #expect(intro.accessibilityValue.isEmpty)
        #expect(Self.face(history: false, .paused(.denied), .ready).accessibilityValue == "Recording paused")
    }

    // MARK: Corner rule (design DS8)

    private typealias Layout = MapFloatingButtonsLayout

    /// protects=with no card the rail sits on the card's baseline (24 pt clearance plus the card's 8 pt);
    /// a card under the rail's column lifts it to 12 pt above the card; a card the width leaves beside the
    /// rail does not lift it; a slot shorter than the baseline never pulls it down; fails_when=the rail
    /// overlaps a card, rises with a card that is beside it, or sinks onto the attribution row;
    /// no_claim=the slot height SwiftUI measures, the 0.25 s motion (live QA).
    @Test func railSitsAboveOrBesideTheCard() {
        let phone = CGSize(width: 402, height: 700)
        #expect(Layout.place(size: phone, slotHeight: nil, attributionClearance: 24).bottomInset == 32)
        #expect(Layout.place(size: phone, slotHeight: 150, attributionClearance: 24).bottomInset == 162)
        #expect(Layout.cardCoversColumn(width: 402))
        let wide = CGSize(width: 1_000, height: 700)
        #expect(!Layout.cardCoversColumn(width: 1_000))
        #expect(Layout.place(size: wide, slotHeight: 150, attributionClearance: 24).bottomInset == 32)
        #expect(Layout.place(size: phone, slotHeight: 10, attributionClearance: 24).bottomInset == 32)
    }

    /// protects=the Streets Walked button hides when less than 44 pt would remain between it and MapKit's
    /// top-trailing controls, and shows from 44 pt; Locate Me's place is unchanged; fails_when=the button
    /// shows over MapKit's controls or hides with room to spare; no_claim=MapKit's real control positions
    /// (`mapKitControlsBottom` is a fixed worst case).
    @Test func streetsWalkedHidesWhenThereIsNoRoom() {
        // Room above the stack's top: height - 32 - 116 - 112.
        let fits = CGSize(width: 402, height: 32 + 116 + 112 + 44)
        #expect(Layout.place(size: fits, slotHeight: nil, attributionClearance: 24).showsStreetsWalked)
        let short = CGSize(width: 402, height: 32 + 116 + 112 + 43)
        let placement = Layout.place(size: short, slotHeight: nil, attributionClearance: 24)
        #expect(!placement.showsStreetsWalked)
        #expect(placement.bottomInset == 32)
        let tallCard = Layout.place(size: CGSize(width: 402, height: 500), slotHeight: 300, attributionClearance: 24)
        #expect(!tallCard.showsStreetsWalked)
    }
}
