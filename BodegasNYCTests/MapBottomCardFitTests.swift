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
        closable += try milestones().map(MapBottomCard.Content.milestone)
        let contents = empty.map(MapBottomCard.Content.emptyState) + closable
            + [.firstAdd(MapBottomCard.FirstAdd(hasCat: true))]
        return contents.map { content in
            Card(name: "\(content)", keepsCloseClear: closable.contains(content),
                 view: AnyView(MapBottomCard(content: content, onAction: {}, onDismiss: {})))
        }
    }

    /// The milestone card (#280): one with its count, a freeway, several, and the reveal.
    private static func milestones() throws -> [MilestoneOffer] {
        func offer(_ ids: [String], reveal: MilestoneRecord.Reveal = .none) throws -> MilestoneOffer {
            var measures = MilestoneMeasures()
            measures.areas = [1: .init(count: 960, total: 9_300)]
            let earned = try ids.map { id in
                EarnedMilestone(
                    milestone: try #require(MilestoneCatalog.milestone(id: id)),
                    entry: MilestoneEntry(id: id, earnedDay: 20261120, recordedAt: .distantPast)
                )
            }
            return try #require(MilestoneOffer(
                MilestoneSnapshot(earned: earned, regions: [1: .init(measures: measures)], reveal: reveal)
            ))
        }
        return try [
            offer(["coverage.1.1.10"]), offer(["freeway.2.405"]), offer(["coverage.1.1.10", "blocks.1.500"]),
            offer(["coverage.1.1.10"], reveal: .pending)
        ]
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
    private func height(_ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool = true,
                        omitsSymbol: Bool = false) -> CGFloat {
        host(card, on: phone, size: size, scrolls: scrolls, omitsSymbol: omitsSymbol)
            .sizeThatFits(in: phone.offer).height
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
        _ card: Card, on phone: Phone, size: DynamicTypeSize, scrolls: Bool, omitsSymbol: Bool = false
    ) -> UIHostingController<some View> {
        let room = scrolls ? phone.room : BottomCardRoom(topMargin: 10_000, topBarCoversClose: false)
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
    /// scrolls under the top bar; fails_when=a card takes a later form than it needs, or grows past the screen's
    /// top; no_claim=that the rule is right (`theLargestSizeInLandscape`), the add tip (`BottomCardUITests`).
    @Test(arguments: DynamicTypeSize.allCases)
    func aCardTakesTheFirstFormThatFits(size: DynamicTypeSize) throws {
        let cards = try Self.cards() + [Self.placement(), Self.rewind(walksOnly: false), Self.rewind(walksOnly: true)]
        for phone in Self.phones {
            for card in cards {
                let full = height(card, on: phone, size: size, scrolls: false)
                let bare = height(card, on: phone, size: size, scrolls: false, omitsSymbol: true)
                let shown = height(card, on: phone, size: size)
                let most = phone.offer.height + phone.room.allowance(topPadding: 16, keepsCloseClear: card.keepsCloseClear)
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
    /// recorder's paused card and a milestone with its count scrolling; fails_when=the rule or a card's height
    /// changes so that one takes another form; no_claim=the add tip and what is drawn
    /// (`BottomCardUITests`). The forms and heights are written down here from the
    /// measured cards and the screens' sizes, not computed from the app's rule.
    @Test func theLargestSizeInLandscape() throws {
        let cards = try Self.cards() + [Self.placement(), Self.rewind(walksOnly: true)]
        let failed = "\(MapBottomCard.Content.emptyState(.loadFailed))"
        let paused = "\(MapBottomCard.Content.recorder(.needsAlways))"
        let milestone = "\(MapBottomCard.Content.milestone(try #require(try Self.milestones().first)))"
        let expected: [(phone: String, card: String, form: Form)] = [
            ("SE landscape", failed, .noSymbol), ("17 Pro landscape", failed, .noSymbol),
            ("SE landscape", "placement", .full), ("17 Pro landscape", "placement", .full),
            ("SE landscape", "Rewind, walks only true", .full), ("17 Pro landscape", "Rewind, walks only true", .full),
            ("SE landscape", paused, .scrolls), ("17 Pro landscape", paused, .scrolls),
            ("SE landscape", milestone, .scrolls), ("17 Pro landscape", milestone, .scrolls)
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
        #expect(phone.allowance(topPadding: 16, keepsCloseClear: true) == 20)
        #expect(phone.allowance(topPadding: 16, keepsCloseClear: false) == 98)
    }
}
