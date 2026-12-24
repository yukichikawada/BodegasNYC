//
//  MapBottomCardTests.swift
//  BodegasNYCTests
//
//  The map's bottom slot precedence (eng review R5, design DD7):
//  placement bar > first-add card > bodega empty state > add tip >
//  streets banner, plus the two pure inputs MapScreenView feeds it.
//
//  protects: at most one card, the right one, and none while placing; the
//  nearby/all banners only on a zero-row load, never when a filter hides
//  pins; the streets banner hidden once closed.
//  fails_when: any row of the precedence table resolves differently.
//  no_claim: rendering, transitions, or that MapScreenView passes the
//  right live values (QA checks that on the simulator).
//

import SwiftUI
import Testing

@testable import BodegasNYC

@MainActor
struct MapBottomCardTests {
    private typealias Card = MapBottomCard

    private static let firstAdd = MapBottomCard.FirstAdd(hasCat: true)

    @Test func placingHidesEveryCard() {
        let content = Card.select(
            isPlacing: true,
            firstAdd: Self.firstAdd,
            emptyState: .noBodegas,
            addTip: true,
            streets: true
        )
        #expect(content == nil)
    }

    @Test func nothingApplicableShowsNoCard() {
        let content = Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false)
        #expect(content == nil)
    }

    @Test func firstAddOutranksEverythingButPlacement() {
        let content = Card.select(
            isPlacing: false,
            firstAdd: Self.firstAdd,
            emptyState: .noneNearby,
            addTip: true,
            streets: true
        )
        #expect(content == .firstAdd(Self.firstAdd))
    }

    @Test(arguments: [MapBottomCard.EmptyState.noneNearby, .noBodegas, .noFilterMatches])
    func bodegaEmptyStateOutranksTheTipAndStreets(_ state: MapBottomCard.EmptyState) {
        let content = Card.select(isPlacing: false, firstAdd: nil, emptyState: state, addTip: true, streets: true)
        #expect(content == .emptyState(state))
    }

    @Test func addTipOutranksStreets() {
        let content = Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: true, streets: true)
        #expect(content == .addTip)
    }

    /// protects=a recorder problem sits under placement and the first-add
    /// card and over every other card (#123 design DS2); fails_when=a bodega
    /// banner, the tip or the streets banner hides why recording stopped,
    /// or the problem covers the placement bar or first-add card;
    /// no_claim=the card's rendering (QA screenshots).
    @Test(arguments: RecorderProblem.allCases)
    func recorderProblemRanksUnderFirstAddAndOverEveryOtherCard(_ problem: RecorderProblem) {
        let overOthers = Card.select(
            isPlacing: false,
            firstAdd: nil,
            recorder: problem,
            emptyState: .noBodegas,
            addTip: true,
            streets: true,
            zoomInForBlocks: true
        )
        #expect(overOthers == .recorder(problem))
        let underFirstAdd = Card.select(
            isPlacing: false,
            firstAdd: Self.firstAdd,
            recorder: problem,
            emptyState: nil,
            addTip: false,
            streets: false
        )
        #expect(underFirstAdd == .firstAdd(Self.firstAdd))
        let whilePlacing = Card.select(
            isPlacing: true,
            firstAdd: nil,
            recorder: problem,
            emptyState: nil,
            addTip: false,
            streets: false
        )
        #expect(whilePlacing == nil)
    }

    @Test func streetsBannerShowsWhenNothingElseDoes() {
        let content = Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: true)
        #expect(content == .emptyState(.noStreets))
    }

    // MARK: bodegaEmptyState

    @Test func zeroRowLoadInNearbyIsNoneNearby() {
        let state = Card.bodegaEmptyState(browseMode: .nearby, isLoadedEmpty: true, isFilteredEmpty: false, isBlockZoom: false)
        #expect(state == .noneNearby)
    }

    /// protects: an empty nearby load at block zoom names the block and the
    /// pinch (#84 design D3); above block zoom it stays `noneNearby`, and
    /// all-mode keeps `noBodegas` at any zoom.
    /// fails_when: block zoom shows "Nothing near you yet.", or the block
    /// card shows above block zoom or in all-mode.
    /// no_claim: that `MapScreenView` passes the live block-zoom verdict, or
    /// the slot transition (live QA).
    @Test func zeroRowLoadInNearbyAtBlockZoomIsNoneOnBlock() {
        #expect(Card.bodegaEmptyState(browseMode: .nearby, isLoadedEmpty: true, isFilteredEmpty: false, isBlockZoom: true)
            == .noneOnBlock)
        #expect(Card.bodegaEmptyState(browseMode: .nearby, isLoadedEmpty: true, isFilteredEmpty: false, isBlockZoom: false)
            == .noneNearby)
        #expect(Card.bodegaEmptyState(browseMode: .all, isLoadedEmpty: true, isFilteredEmpty: false, isBlockZoom: true)
            == .noBodegas)
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: .noneOnBlock, addTip: true, streets: true)
            == .emptyState(.noneOnBlock))
    }

    @Test func zeroRowLoadInAllIsNoBodegas() {
        let state = Card.bodegaEmptyState(browseMode: .all, isLoadedEmpty: true, isFilteredEmpty: false, isBlockZoom: false)
        #expect(state == .noBodegas)
    }

    @Test(arguments: [BrowseMode.all, .nearby])
    func filterHidingEveryPinIsNoFilterMatchesNeverANothingHereBanner(_ mode: BrowseMode) {
        let state = Card.bodegaEmptyState(browseMode: mode, isLoadedEmpty: false, isFilteredEmpty: true, isBlockZoom: false)
        #expect(state == .noFilterMatches)
    }

    @Test(arguments: [BrowseMode.all, .nearby])
    func loadedWithVisiblePinsHasNoBodegaBanner(_ mode: BrowseMode) {
        let state = Card.bodegaEmptyState(browseMode: mode, isLoadedEmpty: false, isFilteredEmpty: false, isBlockZoom: false)
        #expect(state == nil)
    }

    // MARK: Search miss and load failure (#213)

    /// protects=a search alone that hides every loaded pin and matches nothing anywhere is the search-miss card
    /// with the trimmed query, and a Must Have switch, with or without a search, keeps "Nothing with all of
    /// that." (#213 spec 5, AC 3); fails_when=a search-only miss shows Clear Filters, or a switch shows the
    /// search-miss card; no_claim=the live inputs MapScreenView passes (UI test, live QA).
    @Test(arguments: [BrowseMode.all, .nearby])
    func aSearchOnlyMissIsTheSearchMissCardAndMustHaveKeepsNoFilterMatches(_ mode: BrowseMode) {
        let searchOnly = Card.bodegaEmptyState(
            browseMode: mode, isLoadedEmpty: false, isFilteredEmpty: true, isBlockZoom: false,
            filter: BodegaFilter(searchText: " zaragoza "), searchMayHaveMatches: false
        )
        #expect(searchOnly == .noSearchMatches(query: "zaragoza"))

        let withMustHave = Card.bodegaEmptyState(
            browseMode: mode, isLoadedEmpty: false, isFilteredEmpty: true, isBlockZoom: false,
            filter: BodegaFilter(requiredAmenities: [.hasCat], searchText: "zaragoza"), searchMayHaveMatches: false
        )
        #expect(withMustHave == .noFilterMatches)

        let mustHaveOnly = Card.bodegaEmptyState(
            browseMode: mode, isLoadedEmpty: false, isFilteredEmpty: true, isBlockZoom: false,
            filter: BodegaFilter(requiredAmenities: [.hasCat]), searchMayHaveMatches: false
        )
        #expect(mustHaveOnly == .noFilterMatches)
    }

    /// protects=a search that matches a bodega outside the map's loaded rows (or before the search fetch lands)
    /// shows no miss card (#213 design review, "Map cards"); fails_when=a real match elsewhere in the city
    /// produces "Nothing called ..."; no_claim=that the search view model reports it (BodegaSearchViewModelTests).
    @Test func aSearchThatMayMatchElsewhereShowsNoCard() {
        let state = Card.bodegaEmptyState(
            browseMode: .nearby, isLoadedEmpty: false, isFilteredEmpty: true, isBlockZoom: false,
            filter: BodegaFilter(searchText: "zaragoza"), searchMayHaveMatches: true
        )
        #expect(state == nil)
    }

    /// protects=the search-miss card's copy and Clear Search, and that Clear Search drops only the text, which
    /// brings every pin back while no switch is on (#213 AC 3); fails_when=the card reads other copy, offers
    /// Clear Filters or a close, or Clear Search keeps the text or drops a switch; no_claim=the tap wiring (UI
    /// test).
    @Test func theSearchMissCardOffersClearSearchWhichDropsOnlyTheText() throws {
        let content = MapBottomCard.Content.emptyState(.noSearchMatches(query: "Deli"))
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: .noSearchMatches(query: "Deli"),
                            addTip: true, streets: true) == content)
        #expect(AppCopy.clearSearchAction.copy.text == "Clear Search")

        let filter = BodegaFilter(requiredAmenities: [.hasBathroom], searchText: "deli")
        #expect(filter.clearingSearch() == BodegaFilter(requiredAmenities: [.hasBathroom]))
        #expect(BodegaFilter(searchText: "deli").clearingSearch() == .none)
        let bodega = try makeTestBodega(name: "Fixture Deli")
        #expect(BodegaFilter(searchText: "zaragoza").clearingSearch().matches(bodega))
    }

    /// protects=a failed map fetch is the load-failed card, at the bodega empty-state rank: over every other
    /// bodega banner and the tip and streets cards, under placement, the first-add card and a recorder problem
    /// (#213 eng R3); fails_when=a failure shows a bodega banner or nothing, or outranks a higher card;
    /// no_claim=the rendering and Retry's refetch (BodegaMapViewModelRetryTests, UI test).
    @Test func aFailedLoadIsTheLoadFailedCardAtTheEmptyStateRank() {
        let state = Card.bodegaEmptyState(
            browseMode: .nearby, isLoadedEmpty: true, isFilteredEmpty: true, isBlockZoom: true,
            isLoadFailed: true, filter: BodegaFilter(searchText: "zaragoza"), searchMayHaveMatches: false
        )
        #expect(state == .loadFailed)
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: .loadFailed, addTip: true, streets: true,
                            zoomInForBlocks: true) == .emptyState(.loadFailed))
        #expect(Card.select(isPlacing: false, firstAdd: Self.firstAdd, emptyState: .loadFailed, addTip: false,
                            streets: false) == .firstAdd(Self.firstAdd))
        #expect(Card.select(isPlacing: false, firstAdd: nil, recorder: .denied, emptyState: .loadFailed,
                            addTip: false, streets: false) == .recorder(.denied))
        #expect(Card.select(isPlacing: true, firstAdd: nil, emptyState: .loadFailed, addTip: false,
                            streets: false) == nil)
    }

    // MARK: usesStackedLayout (QA bug 1: AX sizes overflowed the grid)

    @Test(arguments: [DynamicTypeSize.xSmall, .large, .xxxLarge])
    func standardSizesUseTheGrid(_ size: DynamicTypeSize) {
        #expect(!Card.usesStackedLayout(for: size))
    }

    @Test(arguments: [DynamicTypeSize.accessibility1, .accessibility3, .accessibility5])
    func accessibilitySizesStack(_ size: DynamicTypeSize) {
        #expect(Card.usesStackedLayout(for: size))
    }

    // MARK: showsStreetsBanner

    /// protects: "No streets yet." keys on walked blocks, not raw fixes
    /// (#108 spec 8), and never shows while the first count runs (design D8).
    /// fails_when: it shows with walked blocks, with recording off, once
    /// closed, or before any count has finished.
    /// no_claim: that the view model reports `hasCounted` at the right time
    /// (StreetsWalkedViewModelTests).
    @Test func streetsBannerNeedsTrackingOnACountedZeroAndNotDismissed() {
        #expect(Card.showsStreetsBanner(isTrackingEnabled: true, hasCounted: true, hasWalkedBlocks: false, isDismissed: false))
        #expect(!Card.showsStreetsBanner(isTrackingEnabled: false, hasCounted: true, hasWalkedBlocks: false, isDismissed: false))
        #expect(!Card.showsStreetsBanner(isTrackingEnabled: true, hasCounted: true, hasWalkedBlocks: true, isDismissed: false))
        #expect(!Card.showsStreetsBanner(isTrackingEnabled: true, hasCounted: true, hasWalkedBlocks: false, isDismissed: true))
        #expect(!Card.showsStreetsBanner(isTrackingEnabled: true, hasCounted: false, hasWalkedBlocks: false, isDismissed: false))
    }

    /// protects: "Zoom in to see your blocks." is the lowest card (#108
    /// design D3): it yields to every other card and shows alone otherwise.
    /// fails_when: it outranks the streets banner or the add tip.
    /// no_claim: when the overlay is over its cap (WalkedOverlayTests).
    @Test func zoomInForBlocksIsTheLowestCard() {
        #expect(
            Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false, zoomInForBlocks: true)
                == .emptyState(.zoomInForBlocks)
        )
        #expect(
            Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: true, zoomInForBlocks: true)
                == .emptyState(.noStreets)
        )
        #expect(
            Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: true, streets: false, zoomInForBlocks: true)
                == .addTip
        )
        #expect(
            Card.select(isPlacing: true, firstAdd: nil, emptyState: nil, addTip: false, streets: false, zoomInForBlocks: true)
                == nil
        )
    }

    @Test func streetsBannerYieldsToABodegaBanner() {
        let streets = Card.showsStreetsBanner(
            isTrackingEnabled: true, hasCounted: true, hasWalkedBlocks: false, isDismissed: false
        )
        let content = Card.select(
            isPlacing: false,
            firstAdd: nil,
            emptyState: Card.bodegaEmptyState(browseMode: .all, isLoadedEmpty: true, isFilteredEmpty: false, isBlockZoom: false),
            addTip: false,
            streets: streets
        )
        #expect(content == .emptyState(.noBodegas))
    }

    // MARK: Sent away (#313)

    /// protects=#313 D1, D2 and D8: the recap card, every recorder problem, the add tip and the streets banner can be
    /// flicked away, and no other card can; fails_when=one of the four keeps to its place, or a card whose only way on is
    /// its button (Retry, Clear Filters, Done) can be thrown off the map; no_claim=the drag itself and what leaving
    /// stores (`BottomCardUITests`, `RecapCardUITests`), Rewind and placement, which are not `Content`, and the medal.
    @Test func onlyTheMessagesAreSentAway() throws {
        let history = WalkedHistory(days: [
            WalkedDaySummary(day: WalkedDayKey(value: 20261024), walkedIDs: [1, 2], newCount: 2, meters: 500)
        ], cumulative: [], estimatedThroughDay: nil, version: 1)
        let recap = try #require(RecapOffer(month: RecapMonth(year: 2026, month: 10), history: history))
        for content in RecorderProblem.allCases.map(Card.Content.recorder)
            + [.recapOffer(recap), .addTip, .emptyState(.noStreets)] {
            #expect(content.swipesAway, "\(content)")
        }
        let staying: [Card.Content] = [
            .emptyState(.noneNearby), .emptyState(.noneOnBlock), .emptyState(.noBodegas), .emptyState(.noFilterMatches),
            .emptyState(.noSearchMatches(query: "Deli")), .emptyState(.loadFailed), .emptyState(.zoomInForBlocks),
            .firstAdd(Self.firstAdd)
        ]
        for content in staying { #expect(!content.swipesAway, "\(content)") }
    }

    /// protects=#313 DS2: the dip plays once per launch, only on a map in front, never under Reduce Motion, with
    /// animations off (the UI tests), or while the card is held; fails_when=any one of these does not stop it, or
    /// nothing plays it; no_claim=when it plays and how it looks (recording).
    @Test func theHintPlaysOnceAndOnlyWhereItIsWanted() {
        func plays(
            hasPlayed: Bool = false, isMapInFront: Bool = true, reduceMotion: Bool = false,
            animationsEnabled: Bool = true, isTouched: Bool = false
        ) -> Bool {
            MapBottomCardHint.plays(
                hasPlayed: hasPlayed, isMapInFront: isMapInFront, reduceMotion: reduceMotion,
                animationsEnabled: animationsEnabled, isTouched: isTouched
            )
        }
        #expect(plays())
        #expect(!plays(hasPlayed: true))
        #expect(!plays(isMapInFront: false))
        #expect(!plays(reduceMotion: true))
        #expect(!plays(animationsEnabled: false))
        #expect(!plays(isTouched: true))
    }
}
