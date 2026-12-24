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

    /// Measured on iOS 27.2 for the SE and the 17 Pro; the 13 mini, the 16
    /// and the Pro Max from their screen sizes and the same 78 pt top.
    private static let phones = [
        Phone(name: "SE landscape", safeArea: CGRect(x: 0, y: 78, width: 667, height: 297)),
        Phone(name: "13 mini landscape", safeArea: CGRect(x: 50, y: 78, width: 712, height: 276)),
        Phone(name: "16 landscape", safeArea: CGRect(x: 59, y: 78, width: 734, height: 294)),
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
        var swipesAway = false
        let view: AnyView
    }

    private static func cards() throws -> [Card] {
        let recap = try #require(RecapOffer(month: RecapMonth(year: 2026, month: 10), history: history))
        let empty: [MapBottomCard.EmptyState] = [
            .noneNearby, .noneOnBlock, .noBodegas, .noFilterMatches, .noSearchMatches(query: "Fixture Deli & Grocery"),
            .loadFailed, .noStreets, .zoomInForBlocks
        ]
        let contents = empty.map(MapBottomCard.Content.emptyState)
            + RecorderProblem.allCases.map(MapBottomCard.Content.recorder)
            + [.recapOffer(recap), .firstAdd(MapBottomCard.FirstAdd(hasCat: true))]
        return contents.map { content in
            Card(name: "\(content)", swipesAway: content.swipesAway,
                 view: AnyView(MapBottomCard(content: content, onAction: {}, onDismiss: {})))
        }
    }

    private static func placement() -> Card {
        Card(name: "placement", view: AnyView(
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
        return Card(name: "Rewind, walks only \(walksOnly)", view: AnyView(view.environment(\.showsWalksOnly, walksOnly)))
    }

    /// The card's height as the slot measures it; `scrolls: false` gives it
    /// room without end, so it is never swapped.
    private func height(_ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool = true,
                        omitsSymbol: Bool = false) -> CGFloat {
        host(card, on: phone, size: size, scrolls: scrolls, omitsSymbol: omitsSymbol)
            .sizeThatFits(in: offer(card, on: phone, scrolls: scrolls)).height
    }

    /// Room without end is above the offer for a card that may use the margin there, and in the offer itself for one
    /// that is flicked away, which may not (#313 DS11). Rewind has to be offered the phone's: its reserved lines take
    /// what they are given.
    private func offer(_ card: Card, on phone: Phone, scrolls: Bool) -> CGSize {
        CGSize(width: phone.offer.width, height: card.swipesAway && !scrolls ? 10_000 : phone.offer.height)
    }

    /// Whether the card is laid out in its scrolling form: a scroll view is in the hosted card (none of the cards
    /// has one of its own).
    private func isScrolling(_ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool = true) -> Bool {
        let host = host(card, on: phone, size: size, scrolls: scrolls)
        let window = UIWindow(frame: CGRect(origin: .zero, size: offer(card, on: phone, scrolls: scrolls)))
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        defer { window.isHidden = true }
        func hasScrollView(_ view: UIView) -> Bool { view is UIScrollView || view.subviews.contains(where: hasScrollView) }
        return hasScrollView(host.view)
    }

    private func host(
        _ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool, omitsSymbol: Bool = false
    ) -> UIHostingController<some View> {
        let room = scrolls ? phone.room : BottomCardRoom(topMargin: 10_000)
        let compact = phone.offer.width > phone.offer.height
        // In a stack as in the slot, which proposes the card's own height again when it places it.
        let host = UIHostingController(rootView: VStack(spacing: 0) { card.view }
            .environment(\.dynamicTypeSize, size)
            .environment(\.verticalSizeClass, compact ? .compact : .regular)
            .environment(\.bottomCardRoom, room)
            .environment(\.omitsCardSymbol, omitsSymbol))
        host.safeAreaRegions = []
        return host
    }

    private enum Form: Equatable { case full, noSymbol, scrolls }

    private func form(_ card: Card, on phone: Phone, size: DynamicTypeSize) -> Form {
        if isScrolling(card, on: phone, size: size) { return .scrolls }
        let full = height(card, on: phone, size: size, scrolls: false)
        return height(card, on: phone, size: size) == full ? .full : .noSymbol
    }

    /// protects=the chrome applies its rule at every text size on every phone shape: a card that fits takes exactly
    /// the height it took before #291, one that fits without its decorative symbol takes that height, and any other
    /// scrolls under the top bar. "Fits" is inside the offered room for a card that is flicked away (#313 DS11), and
    /// with the margin above it for any other; fails_when=a card takes a later form than it needs, or grows past the
    /// screen's top; no_claim=that the rule is right (`theLargestSizeInLandscape`), the add tip (`BottomCardUITests`).
    @Test(arguments: DynamicTypeSize.allCases)
    func aCardTakesTheFirstFormThatFits(size: DynamicTypeSize) throws {
        let cards = try Self.cards() + [Self.placement(), Self.rewind(walksOnly: false), Self.rewind(walksOnly: true)]
        for phone in Self.phones {
            for card in cards {
                let full = height(card, on: phone, size: size, scrolls: false)
                let bare = height(card, on: phone, size: size, scrolls: false, omitsSymbol: true)
                let shown = height(card, on: phone, size: size)
                let most = phone.offer.height + phone.room.allowance(topPadding: 16, showsGrabber: card.swipesAway)
                #expect(isScrolling(card, on: phone, size: size) == (bare > most), "\(card.name) on \(phone.name)")
                if full <= most {
                    #expect(shown == full, "\(card.name) on \(phone.name) fits at \(full) pt, is \(shown)")
                } else if bare <= most {
                    #expect(shown == bare, "\(card.name) on \(phone.name) fits at \(bare) pt, is \(shown)")
                } else {
                    #expect(shown <= phone.offer.height, "\(card.name) on \(phone.name) is \(shown) pt")
                }
            }
        }
    }

    /// protects=#291 QA: at the largest text size in landscape, known cards take the form that keeps their controls in
    /// view: "Couldn't reach the map." without its symbol on the SE and the 17 Pro, placement and Rewind whole, the
    /// recorder's paused card scrolling; fails_when=the rule or a card's height
    /// changes so that one takes another form; no_claim=the add tip and what is drawn
    /// (`BottomCardUITests`). The forms and heights are written down here from the
    /// measured cards and the screens' sizes, not computed from the app's rule.
    @Test func theLargestSizeInLandscape() throws {
        let cards = try Self.cards() + [Self.placement(), Self.rewind(walksOnly: true)]
        let failed = "\(MapBottomCard.Content.emptyState(.loadFailed))"
        let paused = "\(MapBottomCard.Content.recorder(.needsAlways))"
        let expected: [(phone: String, card: String, form: Form)] = [
            ("SE landscape", failed, .noSymbol), ("17 Pro landscape", failed, .noSymbol),
            ("SE landscape", "placement", .full), ("17 Pro landscape", "placement", .full),
            ("SE landscape", "Rewind, walks only true", .full), ("17 Pro landscape", "Rewind, walks only true", .full),
            ("SE landscape", paused, .scrolls), ("17 Pro landscape", paused, .scrolls)
        ]
        for row in expected {
            let phone = try #require(Self.phones.first { $0.name == row.phone })
            let card = try #require(cards.first { $0.name == row.card })
            #expect(form(card, on: phone, size: .accessibility5) == row.form, "\(row.card) on \(row.phone)")
        }
        // The SE's window is 375 pt high and the card ends 32 above its bottom, so 317 pt leave it whole, Retry last.
        let se = try #require(Self.phones.first)
        let card = try #require(cards.first { $0.name == failed })
        #expect(abs(height(card, on: se, size: .accessibility5) - 317) < 2)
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
                let most = phone.offer.height + phone.room.allowance(topPadding: 16, showsGrabber: false)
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

    /// protects=#313 DS11: a card that is flicked away shows whole, grabber included, or scrolls and has a close. At the
    /// largest text size in landscape, on an iPhone SE and a 17 Pro, the streets banner fits without its symbol and every
    /// other one scrolls; in portrait only two scroll, on the SE; below the accessibility sizes none scrolls or drops its
    /// symbol, on any phone either way up; fails_when=one rises behind the top bar again, or scrolls at an ordinary text
    /// size; no_claim=the add tip and what is drawn (`BottomCardUITests`), the accessibility sizes in between
    /// (`aCardTakesTheFirstFormThatFits`). The forms are written down from the measured heights (273 and 280 pt of room
    /// in landscape, 569 and 700 in portrait), not computed from the app's rule.
    @Test func aCardThatIsFlickedAwayShowsWhole() throws {
        let cards = try Self.cards().filter(\.swipesAway)
        #expect(cards.count == RecorderProblem.allCases.count + 2)
        let streets = "\(MapBottomCard.Content.emptyState(.noStreets))"
        let tallest = [RecorderProblem.denied, .servicesOff].map { "\(MapBottomCard.Content.recorder($0))" }
        for phone in Self.phones {
            for card in cards {
                let largest = form(card, on: phone, size: .accessibility5)
                switch phone.name {
                case "SE landscape", "17 Pro landscape":
                    #expect(largest == (card.name == streets ? .noSymbol : .scrolls), "\(card.name) on \(phone.name)")
                case "SE portrait":
                    #expect((largest == .scrolls) == tallest.contains(card.name), "\(card.name) on \(phone.name)")
                case "17 Pro portrait":
                    #expect(largest == .full, "\(card.name) on \(phone.name)")
                default: break
                }
                for size in DynamicTypeSize.allCases where !size.isAccessibilitySize {
                    #expect(form(card, on: phone, size: size) == .full, "\(card.name) on \(phone.name) at \(size)")
                }
            }
        }
    }

    /// protects=#313 E3 and DS11: a card that stays may use the margin behind the top bar, and one that is flicked away
    /// none of it; the numbers are the screens' own (16 pt padding, 4 pt the eye does not
    /// see, 78 or 116 pt above the safe area); fails_when=either kind of card gets the other's margin;
    /// no_claim=that the scrolling form's close is clear of the bar (`BottomCardUITests`).
    @Test func aCardMayUseTheMarginBehindTheTopBar() {
        let staying = Self.phones.map { $0.room.allowance(topPadding: 16, showsGrabber: false) }
        #expect(staying == [98, 98, 98, 98, 98, 94, 136])
        #expect(Self.phones.allSatisfy { $0.room.allowance(topPadding: 16, showsGrabber: true) == 0 })
    }
}
