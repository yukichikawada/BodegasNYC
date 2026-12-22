//
//  MapBottomCardFitTests.swift
//  BodegasNYCTests
//
//  When a card in the map's bottom slot scrolls (#291), measured through a
//  hosting controller. A scrolling card always fits its offer, so every
//  height is judged against the height the same card takes when it may never
//  scroll, the layout from before #291. The add tip is not here: `TipView`
//  renders nothing in a unit host.
//

import SwiftUI
import Testing

@testable import BodegasNYC

@MainActor
struct MapBottomCardFitTests {
    /// What the slot offers a card on a phone (its safe area less the 24 pt
    /// attribution clearance) and the room above it.
    private struct Phone {
        let name: String
        let safeArea: CGRect
        @MainActor var offer: CGSize {
            CGSize(width: safeArea.width, height: safeArea.height - MapScreenView.attributionClearance)
        }
        var room: BottomCardRoom { BottomCardRoom(safeArea: safeArea) }
    }

    /// Measured on iOS 27.2 for the SE and the 17 Pro; the 13 mini and the
    /// Pro Max from their screen sizes and the same 78 pt top.
    private static let phones = [
        Phone(name: "SE landscape", safeArea: CGRect(x: 0, y: 78, width: 667, height: 297)),
        Phone(name: "13 mini landscape", safeArea: CGRect(x: 50, y: 78, width: 712, height: 276)),
        Phone(name: "17 Pro landscape", safeArea: CGRect(x: 62, y: 78, width: 750, height: 304)),
        Phone(name: "Pro Max landscape", safeArea: CGRect(x: 62, y: 78, width: 832, height: 342)),
        Phone(name: "SE portrait", safeArea: CGRect(x: 0, y: 74, width: 375, height: 593)),
        Phone(name: "17 Pro portrait", safeArea: CGRect(x: 0, y: 116, width: 402, height: 724))
    ]

    /// Two walked days in October 2026, for the recap card and Rewind.
    private static let history = WalkedHistory(days: [
        WalkedDaySummary(day: WalkedDayKey(value: 20261023), walkedIDs: Set(1 ... 312), newCount: 312, meters: 9_000),
        WalkedDaySummary(day: WalkedDayKey(value: 20261024), walkedIDs: [1, 2], newCount: 0, meters: 500)
    ], cumulative: [], estimatedThroughDay: nil, version: 1)

    private struct Card {
        let name: String
        let keepsCloseClear: Bool
        let view: AnyView
    }

    private static func cards() throws -> [Card] {
        let recap = try #require(RecapOffer(month: RecapMonth(year: 2026, month: 10), history: history))
        let empty: [MapBottomCard.EmptyState] = [
            .noneNearby, .noneOnBlock, .noBodegas, .noFilterMatches, .noSearchMatches(query: "Fixture Deli & Grocery"),
            .loadFailed, .noStreets, .zoomInForBlocks
        ]
        var closable = RecorderProblem.allCases.map(MapBottomCard.Content.recorder)
        closable += [.recapOffer(recap), .emptyState(.noStreets)]
        let contents = empty.map(MapBottomCard.Content.emptyState) + closable
            + [.firstAdd(MapBottomCard.FirstAdd(hasCat: true))]
        return contents.map { content in
            Card(name: "\(content)", keepsCloseClear: closable.contains(content),
                 view: AnyView(MapBottomCard(content: content, onAction: {}, onDismiss: {})))
        }
    }

    private static func placement() -> Card {
        Card(name: "placement", keepsCloseClear: false, view: AnyView(
            PlacementBottomBar(onUseThisLocation: {}, onCancel: {}, onNearMe: {})
        ))
    }

    /// `walksOnly` adds the line a region with driving shows, the tallest form.
    private static func rewind(walksOnly: Bool) throws -> Card {
        let range = try #require(WalkRewind(history: history, today: WalkedDayKey(value: 20261102)))
        let view = RewindCard(
            range: range, selection: range.today, card: range.card(for: range.today, liveTotal: 312), isOverCap: false,
            onSelect: { _ in }, onClose: {}
        )
        return Card(name: "Rewind, walks only \(walksOnly)", keepsCloseClear: false,
                    view: AnyView(view.environment(\.showsWalksOnly, walksOnly)))
    }

    /// The card's height as the slot measures it; `scrolls: false` gives it
    /// room without end above the offer, so it is never swapped.
    private func height(_ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool = true) -> CGFloat {
        host(card, on: phone, size: size, scrolls: scrolls).sizeThatFits(in: phone.offer).height
    }

    /// Whether the card is laid out in its scrolling form: a scroll view is in the hosted card (none of the cards
    /// has one of its own).
    private func isScrolling(_ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool = true) -> Bool {
        let host = host(card, on: phone, size: size, scrolls: scrolls)
        let window = UIWindow(frame: CGRect(origin: .zero, size: phone.offer))
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        defer { window.isHidden = true }
        func hasScrollView(_ view: UIView) -> Bool { view is UIScrollView || view.subviews.contains(where: hasScrollView) }
        return hasScrollView(host.view)
    }

    private func host(
        _ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool
    ) -> UIHostingController<some View> {
        let room = scrolls ? phone.room : BottomCardRoom(topMargin: 10_000, topBarCoversClose: false)
        let compact = phone.offer.width > phone.offer.height
        let host = UIHostingController(rootView: card.view
            .environment(\.dynamicTypeSize, size)
            .environment(\.verticalSizeClass, compact ? .compact : .regular)
            .environment(\.bottomCardRoom, room))
        host.safeAreaRegions = []
        return host
    }

    /// protects=#291: at every text size on every phone shape, a card whose content is all on screen (and its close
    /// clear of the top bar) takes exactly the height it took before cards could scroll, and any other card stays
    /// under the top bar; fails_when=a card scrolls though it fits (`ViewThatFits` judging the ideal height), or
    /// grows past the screen's top; no_claim=what a scrolled card shows first (`BottomCardUITests`), the add tip.
    @Test(arguments: DynamicTypeSize.allCases)
    func aCardScrollsOnlyWhenItsContentCannotBeOnScreen(size: DynamicTypeSize) throws {
        let cards = try Self.cards() + [Self.placement(), Self.rewind(walksOnly: false), Self.rewind(walksOnly: true)]
        for phone in Self.phones {
            for card in cards {
                let full = height(card, on: phone, size: size, scrolls: false)
                let shown = height(card, on: phone, size: size)
                let most = phone.offer.height + phone.room.allowance(topPadding: 16, keepsCloseClear: card.keepsCloseClear)
                #expect(isScrolling(card, on: phone, size: size) == (full > most), "\(card.name) on \(phone.name)")
                if full <= most {
                    #expect(shown == full, "\(card.name) on \(phone.name) fits at \(full) pt, is \(shown)")
                } else {
                    #expect(shown <= phone.offer.height, "\(card.name) on \(phone.name) is \(shown) pt")
                }
            }
        }
    }

    /// protects=#291 QA: the placement card and Rewind, whose controls sit at their bottom edge, never take the
    /// scrolling form; fails_when=either scrolls on any phone shape at any text size, hiding Use This Location or
    /// the ruler; no_claim=frames on screen (`BottomCardUITests`).
    @Test(arguments: DynamicTypeSize.allCases)
    func placementAndRewindNeverScroll(size: DynamicTypeSize) throws {
        for phone in Self.phones {
            for card in try [Self.placement(), Self.rewind(walksOnly: false), Self.rewind(walksOnly: true)] {
                let full = height(card, on: phone, size: size, scrolls: false)
                let shown = height(card, on: phone, size: size)
                #expect(shown == full, "\(card.name) on \(phone.name) is \(shown), not \(full) pt")
                #expect(!isScrolling(card, on: phone, size: size), "\(card.name) scrolls on \(phone.name)")
                let most = phone.offer.height + phone.room.allowance(topPadding: 16, keepsCloseClear: card.keepsCloseClear)
                #expect(full <= most, "\(card.name) on \(phone.name) needs \(full) of \(most) pt")
            }
        }
    }

    /// protects=the reference the tests above compare with: given room without end, no card scrolls, so its height is
    /// the one from before #291; fails_when=the chrome ignores its allowance; no_claim=anything on a phone.
    @Test func theReferenceNeverScrolls() throws {
        for card in try Self.cards() + [Self.placement(), Self.rewind(walksOnly: true)] {
            #expect(!isScrolling(card, on: Self.phones[0], size: .accessibility5, scrolls: false), "\(card.name)")
        }
    }

    /// protects=the rule for the margin behind the top bar: a card that keeps its close clear uses it only where the bar's
    /// trailing buttons are clear of the close (the 17 Pro and Pro Max in landscape, not the SE, the mini or portrait), and any
    /// other card always; fails_when=a close can end up under those buttons; no_claim=the bar's live width.
    @Test func theCloseStaysClearOfTheTopBar() {
        let covered = Self.phones.filter(\.room.topBarCoversClose).map(\.name)
        #expect(covered == ["SE landscape", "13 mini landscape", "SE portrait", "17 Pro portrait"])
        let phone = Self.phones[0].room
        #expect(phone.allowance(topPadding: 16, keepsCloseClear: true) == 16)
        #expect(phone.allowance(topPadding: 16, keepsCloseClear: false) == 94)
    }
}
