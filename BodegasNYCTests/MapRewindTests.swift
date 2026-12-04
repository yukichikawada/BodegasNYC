//
//  MapRewindTests.swift
//  BodegasNYCTests
//
//  Rewind on the map (#220 PR 2), pure parts and the view-model path the
//  map uses: the three-button rail rule and the rail rising over the Rewind
//  card (eng E2), bottom-slot precedence, the layer source switch and its
//  settle case (eng E4), the combined run cap (spec rule 11), the new-block
//  strokes (design DS1), today's drawn set against the live layer (AC 4 as
//  DS1 rewords it), the commands' reach (eng E5) and the new strings. The
//  rendered card, ruler and pins are in `RewindUITests` and the captures.
//

import CoreGraphics
import CoreLocation
import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MapRewindTests {
    private typealias Layout = MapFloatingButtonsLayout
    private typealias Slot = BrowseMotion.BottomSlot
    private typealias F = StreetFixtures
    private typealias K = WalkedDayKeyTests

    // MARK: Rail (spec rule 2, eng E2)

    /// protects=spec rule 2 and AC 11: on a 402 x 750 pt map with no card and no MapKit control, Rewind shows
    /// above both buttons; where the three-button stack leaves under 44 pt but two leave 44 pt or more, Rewind
    /// hides and Streets Walked stays; where two leave under 44 pt both hide; fails_when=Rewind shows without
    /// room, hides Streets Walked first, or changes Locate Me's inset; no_claim=MapKit's measured control
    /// geometry (`MapFloatingButtonsTests`), the rendered rail (`RewindUITests`, captures).
    @Test func rewindHidesFirstForRoom() {
        let size = CGSize(width: 402, height: 750)
        let roomy = Layout.place(size: size, slotHeight: nil, attributionClearance: 24, controlsBottom: 0,
                                 offersRewind: true)
        #expect(roomy.showsRewind && roomy.showsStreetsWalked)
        // Stack tops: two buttons at 750 - 32 - 116 = 602, three at 538.
        // Controls ending at 520 leave 18 pt over three and 82 pt over two.
        let tight = Layout.place(size: size, slotHeight: nil, attributionClearance: 24, controlsBottom: 520,
                                 offersRewind: true)
        #expect(!tight.showsRewind && tight.showsStreetsWalked)
        #expect(tight.bottomInset == roomy.bottomInset)
        let none = Layout.place(size: size, slotHeight: nil, attributionClearance: 24, controlsBottom: 570,
                                offersRewind: true)
        #expect(!none.showsRewind && !none.showsStreetsWalked)
        // Exactly 44 pt over the three-button stack shows it.
        let edge = Layout.place(size: size, slotHeight: nil, attributionClearance: 24, controlsBottom: 494,
                                offersRewind: true)
        #expect(edge.showsRewind)
    }

    /// protects=eng's regression contract: without Rewind offered, `place` returns exactly the two-button
    /// placement it returned before (showsRewind false, same inset and Streets Walked rule) at every room;
    /// fails_when=the new parameter changes the existing rule or shows Rewind unoffered; no_claim=the view's
    /// availability input (`isRewindAvailable`, PR 1's tests).
    @Test func notOfferedKeepsTheTwoButtonRule() {
        for controls in stride(from: CGFloat(0), through: 700, by: 10) {
            let size = CGSize(width: 402, height: 750)
            let before = Layout.place(
                size: size, slotHeight: 180, attributionClearance: 24, controlsBottom: controls
            )
            let after = Layout.place(size: size, slotHeight: 180, attributionClearance: 24, controlsBottom: controls,
                                     offersRewind: false)
            #expect(before == after)
            #expect(!after.showsRewind)
        }
    }

    /// protects=eng E2: the Rewind slot counts as a card for the rail, so with the card under the rail's column
    /// (portrait, 402 pt) the rail rises 12 pt above it and Rewind's room is judged from there; placement and an
    /// empty slot do not lift it; fails_when=the Rewind card leaves the rail under it or a non-card lifts it;
    /// no_claim=the card's measured height (the view measures it), landscape beside-the-card (`MapFloatingButtonsTests`).
    @Test func theRailRisesAboveTheRewindCard() {
        #expect(MapScreenView.slotHasCard(.rewind))
        #expect(MapScreenView.slotHasCard(.card(.addTip)))
        #expect(!MapScreenView.slotHasCard(.placing))
        #expect(!MapScreenView.slotHasCard(.empty))
        let size = CGSize(width: 402, height: 750)
        let slot: CGFloat = 32 + 150 // card plus its 8 pt and the 24 pt clearance
        let raised = Layout.place(size: size, slotHeight: slot, attributionClearance: 24, controlsBottom: 0,
                                  offersRewind: true)
        #expect(raised.bottomInset == slot + Layout.cardGap)
        // Three buttons from 194 pt up end at 750 - 194 - 180 = 376 pt; 333 pt of controls leaves 43.
        let crowded = Layout.place(size: size, slotHeight: slot, attributionClearance: 24, controlsBottom: 333,
                                   offersRewind: true)
        #expect(!crowded.showsRewind && crowded.showsStreetsWalked)
    }

    // MARK: Bottom slot (spec rule 3)

    /// protects=spec rule 3: placement > Rewind card > every `MapBottomCard` content, and with Rewind closed the
    /// slot is unchanged; fails_when=a card (first add included) shows over Rewind, Rewind shows over the
    /// placement card, or closing Rewind loses the card; no_claim=`MapBottomCard.select`'s own order (its tests).
    @Test func rewindSitsUnderPlacementOverEveryCard() {
        let firstAdd = MapBottomCard.Content.firstAdd(MapBottomCard.FirstAdd(hasCat: false))
        #expect(Slot.select(isPlacing: true, isRewindOpen: true, card: firstAdd) == .placing)
        #expect(Slot.select(isPlacing: false, isRewindOpen: true, card: firstAdd) == .rewind)
        #expect(Slot.select(isPlacing: false, isRewindOpen: true, card: .emptyState(.loadFailed)) == .rewind)
        #expect(Slot.select(isPlacing: false, isRewindOpen: true, card: nil) == .rewind)
        #expect(Slot.select(isPlacing: false, isRewindOpen: false, card: .addTip) == .card(.addTip))
        #expect(Slot.select(isPlacing: false, isRewindOpen: false, card: nil) == .empty)
    }

    // MARK: Layer source and settle (eng E4)

    private static func run(_ id: UInt32, latitude: Double) -> WalkedRun {
        WalkedRun(id: id, coordinates: [
            Coordinate(latitude: latitude, longitude: -74.000),
            Coordinate(latitude: latitude, longitude: -73.999)
        ])
    }

    private static let region = WalkedRegion(
        centerLatitude: 40.70, centerLongitude: -74.0, latitudeDelta: 0.05, longitudeDelta: 0.05
    )

    /// protects=the regression contract and spec rule 13: closed, the source is the live index itself with no new
    /// runs and the live Show Blocks flag; open, it is Rewind's base and new runs and draws even with Show Blocks
    /// off; open before the first layer lands, the live index stands in; fails_when=closed Rewind changes what
    /// the live layer draws, Show Blocks off hides Rewind, or an empty pending layer blanks the map;
    /// no_claim=the matcher's layer itself (PR 1's tests).
    @Test func sourceSwitchesBetweenLiveAndRewind() {
        let live = WalkedRunIndex(runs: [Self.run(1, latitude: 40.70)])
        let layer = WalkRewindLayer(
            day: WalkedDayKey(value: 20261120),
            base: WalkedRunIndex(runs: [Self.run(2, latitude: 40.69)]),
            new: [Self.run(3, latitude: 40.71)]
        )
        let closed = WalkedLayerSource.select(liveIndex: live, showsLiveOverlay: false, isRewindOpen: false,
                                              rewindLayer: layer)
        #expect(closed == WalkedLayerSource(index: live, newRuns: [], showsOverlay: false))
        let open = WalkedLayerSource.select(liveIndex: live, showsLiveOverlay: false, isRewindOpen: true,
                                            rewindLayer: layer)
        #expect(open == WalkedLayerSource(index: layer.base, newRuns: layer.new, showsOverlay: true))
        let pending = WalkedLayerSource.select(liveIndex: live, showsLiveOverlay: true, isRewindOpen: true,
                                               rewindLayer: nil)
        #expect(pending == WalkedLayerSource(index: live, newRuns: [], showsOverlay: true))
    }

    /// protects=eng E4: day changes that land while the camera moves change nothing drawn, and the settle's
    /// refresh, reading the source again, draws the latest day's base and new runs; fails_when=a mid-glide
    /// change writes the display, or the settle draws an older day; no_claim=MapKit's own settle callback
    /// timing, that the view calls refresh at settle (it does: `cameraDidSettle`).
    @Test func aDayChosenMidGlideLandsAtTheSettle() {
        func source(_ base: UInt32, _ new: UInt32) -> WalkedLayerSource {
            WalkedLayerSource.select(
                liveIndex: .empty, showsLiveOverlay: true, isRewindOpen: true,
                rewindLayer: WalkRewindLayer(
                    day: WalkedDayKey(value: 20261100 + Int(base)),
                    base: WalkedRunIndex(runs: [Self.run(base, latitude: 40.70)]),
                    new: [Self.run(new, latitude: 40.71)]
                )
            )
        }
        var display = WalkedOverlayDisplay()
        let first = source(1, 2)
        display.refresh(index: first.index, showsOverlay: true, region: Self.region, visibleHeightMeters: 1_000,
                        isCameraMoving: false, newRuns: first.newRuns)
        #expect(display.visible == .runs(first.index.runs) && display.newRuns == first.newRuns)
        let shown = display
        for day in [(3, 4), (5, 6)] as [(UInt32, UInt32)] {
            let next = source(day.0, day.1)
            let changed = display.refresh(index: next.index, showsOverlay: true, region: Self.region,
                                          visibleHeightMeters: 1_000, isCameraMoving: true, newRuns: next.newRuns)
            #expect(!changed)
        }
        #expect(display == shown)
        let latest = source(5, 6)
        let settled = display.refresh(index: latest.index, showsOverlay: true, region: Self.region,
                                      visibleHeightMeters: 1_000, isCameraMoving: false, newRuns: latest.newRuns)
        #expect(settled)
        #expect(display.visible == .runs(latest.index.runs) && display.newRuns == latest.newRuns)
    }

    /// protects=spec rule 11 and AC 10: the cap counts base and new runs together; at the 2 pt line band (cap
    /// 1,000) 999 base runs and 2 new ones in view hide everything (no new runs left drawn), while 998 and 2
    /// draw all; fails_when=new runs slip past the cap or stay drawn over it; no_claim=the card's zoom-in line
    /// (the view reads `visible == .overCap`), MapKit's cost at the cap.
    @Test func theCapCountsNewRunsWithTheRest() {
        let base = (0 ..< 999).map { Self.run(UInt32($0), latitude: 40.69 + Double($0) * 0.00002) }
        let new = [Self.run(5_000, latitude: 40.70), Self.run(5_001, latitude: 40.701)]
        var over = WalkedOverlayDisplay()
        over.refresh(index: WalkedRunIndex(runs: base), showsOverlay: true, region: Self.region,
                     visibleHeightMeters: 20_000, isCameraMoving: false, newRuns: new)
        #expect(over.lineWidth == 2)
        #expect(over.visible == .overCap)
        #expect(over.newRuns.isEmpty)
        var under = WalkedOverlayDisplay()
        under.refresh(index: WalkedRunIndex(runs: Array(base.dropLast())), showsOverlay: true, region: Self.region,
                      visibleHeightMeters: 20_000, isCameraMoving: false, newRuns: new)
        #expect(under.visible == .runs(Array(base.dropLast())))
        #expect(under.newRuns == new)
    }

    // MARK: New-block strokes (design DS1)

    /// protects=DS1's widths: a solid line at the dot width over the 35% track's width at the breadcrumb bands
    /// (8 over 16, 6.5 over 14) and double the width at the line bands (6, 4), no track under Increase Contrast;
    /// fails_when=any width or the track rule differs; no_claim=the rendered colour and order (captures).
    @Test func newBlockStrokesFollowTheBands() {
        let normal = [8.0, 5, 3, 2].map { WalkedNewBlocksTrail.stroke(width: $0, isContrastIncreased: false) }
        #expect(normal.map(\.line) == [8, 6.5, 6, 4])
        #expect(normal.map(\.track) == [16, 14, nil, nil])
        let contrast = [8.0, 5, 3, 2].map { WalkedNewBlocksTrail.stroke(width: $0, isContrastIncreased: true) }
        #expect(contrast.map(\.line) == [8, 6.5, 6, 4])
        #expect(contrast.allSatisfy { $0.track == nil })
    }

    // MARK: Today against the live layer (AC 4 as DS1 rewords it)

    /// Monday: blocks 100 and 201. Tuesday: 100 again and 300 (new).
    /// Thursday: 400 (as `StreetsWalkedViewModelRewindTests`).
    private static let history =
        K.walk((0, 12), (100, 12), at: K.newYork(2027, 1, 18, 12))
        + K.walk((88, 12), (88, 80), at: K.newYork(2027, 1, 18, 12, 30))
        + K.walk((0, 12), (100, 12), at: K.newYork(2027, 1, 19, 12))
        + K.walk((0, 68), (100, 68), at: K.newYork(2027, 1, 19, 12, 30))
        + K.walk((100, 12), (200, 12), at: K.newYork(2027, 1, 21, 12))

    /// The real view model over an in-memory store and the corner grid, with
    /// `history` counted and Rewind's clock at `now`.
    private func makeViewModel(now: Date) async throws -> (StreetsWalkedViewModel, ModelContainer) {
        let container = try makeInMemoryModelContainer()
        let defaults = try #require(UserDefaults(suiteName: "MapRewindTests.\(UUID().uuidString)"))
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
            matcher: BlockMatchingActor(
                container: container,
                activityProvider: motion,
                loadGrid: { _ in F.cornerGrid() },
                onGridLoadFailure: { _ in }
            ),
            firstCountRetryDelay: .zero
        )
        viewModel.rewind.clock = { now }
        try F.seed(Self.history, in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        return (viewModel, container)
    }

    /// protects=AC 4 as DS1 rewords it: with today selected (Thursday, which has a new block), the map's source
    /// and the display it refreshes draw exactly the live layer's blocks, the base runs being the live set
    /// without today's new blocks and the new runs those blocks; fails_when=today draws a block the live layer
    /// does not, drops one it does, or leaves today's new blocks in the base; no_claim=the corner grid stands in
    /// for the city's; how MapKit renders the two lists (captures).
    @Test func todayDrawsTheLiveSetWithTodaysNewBlocksSplitOut() async throws {
        let (viewModel, container) = try await makeViewModel(now: K.newYork(2027, 1, 21, 18))
        _ = container
        await viewModel.readWalksHistoryAfterPass()
        viewModel.openRewind()
        await viewModel.waitForRewindLayer()
        let today = WalkedDayKey(value: 20270121)
        #expect(viewModel.rewindSelection == today)
        let live = viewModel.walkedBlockIDs
        let new = try #require(viewModel.walksHistory?.summary(for: today)?.newIDs)
        #expect(!new.isEmpty && new.isSubset(of: live))
        let source = WalkedLayerSource.select(
            liveIndex: viewModel.walkedRunIndex, showsLiveOverlay: viewModel.showsWalkedOverlay,
            isRewindOpen: viewModel.isRewindOpen, rewindLayer: viewModel.rewindLayer
        )
        let grid = F.cornerGrid()
        #expect(source.index.runs == WalkedOverlay.runs(walkedIDs: live.subtracting(new), grid: grid))
        #expect(source.newRuns == WalkedOverlay.runs(walkedIDs: new, grid: grid))
        var display = WalkedOverlayDisplay()
        display.refresh(index: source.index, showsOverlay: source.showsOverlay, region: Self.region,
                        visibleHeightMeters: 300, isCameraMoving: false, newRuns: source.newRuns)
        #expect(display.visible == .runs(source.index.runs))
        #expect(display.newRuns == source.newRuns)
    }

    // MARK: Camera (eng E5)

    /// protects=eng E5: every Rewind path the map takes (open, step, select, close) goes through
    /// `RewindCommands`, which holds the Streets Walked view model and nothing else, so it cannot reach the
    /// map's camera binding or the map view model; after open, a step back, a select and close, Rewind is
    /// closed with nothing left selected; fails_when=the commands gain any other stored value (a camera
    /// binding, a region, the map view model) or a path leaves Rewind open; no_claim=MapKit moving the camera
    /// on its own, the view's other camera writers (Locate Me, cluster taps), which Rewind does not call.
    @Test func rewindCommandsHoldNoCamera() async throws {
        let (viewModel, container) = try await makeViewModel(now: K.newYork(2027, 1, 22, 12))
        _ = container
        await viewModel.readWalksHistoryAfterPass()
        let commands = RewindCommands(streets: viewModel)
        let stored = Mirror(reflecting: commands).children.map { "\(type(of: $0.value))" }
        #expect(stored == ["StreetsWalkedViewModel"])
        commands.toggle()
        #expect(viewModel.isRewindOpen)
        commands.step(by: -1)
        #expect(viewModel.rewindSelection == WalkedDayKey(value: 20270121))
        commands.select(WalkedDayKey(value: 20270118))
        #expect(viewModel.rewindSelection == WalkedDayKey(value: 20270118))
        commands.step(by: -5) // clamps at the first day
        #expect(viewModel.rewindSelection == WalkedDayKey(value: 20270118))
        commands.toggle()
        #expect(!viewModel.isRewindOpen && viewModel.rewindSelection == nil)
    }

    // MARK: Copy (design DS4.5, DS4.8, DS4.10, DS4.11)

    /// protects=the strings the design review fixes: "Rewind", its hint, "Close Rewind", "Previous Day",
    /// "Next Day" and the "Day" element; fails_when=any wording drifts; no_claim=the voice rules
    /// (`AppCopyVoiceTests` runs every `AppCopy.Rewind` case).
    @Test func rewindStrings() {
        #expect(AppCopy.Rewind.button.copy.text == "Rewind")
        #expect(AppCopy.Rewind.buttonHint.copy.text == "Shows your blocks as of a past day.")
        #expect(AppCopy.Rewind.close.copy.text == "Close Rewind")
        #expect(AppCopy.Rewind.previousDay.copy.text == "Previous Day")
        #expect(AppCopy.Rewind.nextDay.copy.text == "Next Day")
        #expect(AppCopy.Rewind.day.copy.text == "Day")
    }
}
