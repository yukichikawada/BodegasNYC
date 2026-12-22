//
//  MapBottomCardFitTests.swift
//  BodegasNYCTests
//
//  Every card in the map's bottom slot keeps to the height it is offered
//  (#291), measured through a hosting controller.
//

import SwiftUI
import Testing

@testable import BodegasNYC

@MainActor
struct MapBottomCardFitTests {
    /// The room the bottom slot has, a little under the measured safe areas:
    /// the shortest landscape phone, the tallest, and the narrowest portrait.
    private static let rooms = [
        CGSize(width: 667, height: 270), CGSize(width: 832, height: 320), CGSize(width: 375, height: 540)
    ]

    /// Two walked days in October 2026, for the recap card and Rewind.
    private static let history = WalkedHistory(days: [
        WalkedDaySummary(day: WalkedDayKey(value: 20261023), walkedIDs: Set(1 ... 312), newCount: 312, meters: 9_000),
        WalkedDaySummary(day: WalkedDayKey(value: 20261024), walkedIDs: [1, 2], newCount: 0, meters: 500)
    ], cumulative: [], estimatedThroughDay: nil, version: 1)

    private static func contents() throws -> [MapBottomCard.Content] {
        let recap = try #require(RecapOffer(month: RecapMonth(year: 2026, month: 10), history: history))
        let empty: [MapBottomCard.EmptyState] = [
            .noneNearby, .noneOnBlock, .noBodegas, .noFilterMatches, .noSearchMatches(query: "Fixture Deli & Grocery"),
            .loadFailed, .noStreets, .zoomInForBlocks
        ]
        return empty.map(MapBottomCard.Content.emptyState)
            + RecorderProblem.allCases.map(MapBottomCard.Content.recorder)
            + [.firstAdd(MapBottomCard.FirstAdd(hasCat: true)), .addTip, .recapOffer(recap)]
    }

    private func height(_ card: some View, in room: CGSize, size: DynamicTypeSize) -> CGFloat {
        let host = UIHostingController(rootView: card.environment(\.dynamicTypeSize, size))
        host.safeAreaRegions = []
        return host.sizeThatFits(in: room).height
    }

    /// protects=#291: every bottom card, at every text size, is no taller than the room it is offered on the
    /// shortest landscape phone, the tallest and the narrowest portrait one, so no title or action is pushed off
    /// screen; fails_when=a card (or the shared chrome) grows past the height it is offered; no_claim=that the
    /// scrolled content can be reached or what shows first (`BottomCardUITests`), the live safe areas, truncation.
    @Test(arguments: DynamicTypeSize.allCases)
    func everyCardKeepsToItsRoom(size: DynamicTypeSize) throws {
        let contents = try Self.contents()
        let rewind = try #require(WalkRewind(history: Self.history, today: WalkedDayKey(value: 20261102)))
        let day = rewind.today
        for room in Self.rooms {
            for content in contents {
                let card = MapBottomCard(content: content, onAction: {}, onDismiss: {})
                let height = height(card, in: room, size: size)
                #expect(height <= room.height, "\(content) is \(height) pt in \(room)")
            }
            let placement = PlacementBottomBar(onUseThisLocation: {}, onCancel: {}, onNearMe: {})
            #expect(height(placement, in: room, size: size) <= room.height, "placement in \(room)")
            let rewindCard = RewindCard(
                range: rewind, selection: day, card: rewind.card(for: day, liveTotal: 312), isOverCap: false,
                onSelect: { _ in }, onClose: {}
            )
            #expect(height(rewindCard, in: room, size: size) <= room.height, "Rewind in \(room)")
        }
    }

    /// protects=a card with room keeps its own height and does not stretch to fill the slot (the floating buttons
    /// and the pin labels read that height); fails_when=the scrolling form is used, or the card fills its offer,
    /// where the card fits; no_claim=the exact height.
    @Test func aCardThatFitsKeepsItsOwnHeight() {
        let card = MapBottomCard(content: .recorder(.needsAlways), onAction: {}, onDismiss: {})
        let short = height(card, in: CGSize(width: 402, height: 400), size: .large)
        let tall = height(card, in: CGSize(width: 402, height: 700), size: .large)
        #expect(short == tall)
        #expect(short < 250)
    }
}
