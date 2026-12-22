import SwiftUI

/// How far a bottom card may rise above the room it is offered, which ends
/// at the safe area's top, before it has to scroll (#291). The slot has no
/// height of its own, so a taller card runs up into the margin behind the
/// top bar, on screen and usable: placement's three stacked buttons at the
/// largest text size in landscape do.
nonisolated struct BottomCardRoom: Equatable, Sendable {
    /// The height the slot offers a card, up to the safe area's top; no limit
    /// until the map is measured, and in previews.
    var height: CGFloat = .infinity
    /// From the window's top to the safe area's.
    var topMargin: CGFloat = 0
    /// Whether the top bar's trailing buttons are over the card's close.
    var topBarCoversClose = true

    /// Your Walks, Settings and Add reach this far in from the safe area's
    /// trailing edge (measured 2026-12-21 on the iPhone 17 Pro in landscape,
    /// iOS 27.2). On a phone with no side inset they reach further, 199 pt on
    /// the iPhone SE, where the card's close is under them either way.
    static let topBarTrailingReach: CGFloat = 154
    /// How much of the close the bar may overlap: under half its least width
    /// of 44 pt, so its centre stays clear, and at the largest text size,
    /// where it is 62 pt wide, 44 pt do. The 17 Pro's overlap is 3 pt.
    static let closeOverlap: CGFloat = 18
    /// A card's frame starts a little above what the eye sees of it: a line
    /// of text has its ascender gap, the close and the symbols their own
    /// margins. The add tip at the largest size on a 17 Pro starts 1 pt above
    /// the window with its title and close whole.
    static let invisibleEdge: CGFloat = 4

    init(topMargin: CGFloat = 0, topBarCoversClose: Bool = true) {
        self.topMargin = topMargin
        self.topBarCoversClose = topBarCoversClose
    }

    /// - Parameter safeArea: the map's safe area in the window.
    init(safeArea: CGRect) {
        height = safeArea.height > 0 ? safeArea.height - MapScreenView.attributionClearance : .infinity
        topMargin = max(0, safeArea.minY)
        let beside = (safeArea.width - MapFloatingButtonsLayout.cardMaxWidth) / 2
        let closeTrailing = beside + MapFloatingButtonsLayout.cardSideInset
        topBarCoversClose = Self.topBarTrailingReach - closeTrailing > Self.closeOverlap
    }

    /// The height past the offered room a card may use without scrolling.
    /// Its top padding may leave the screen, what shows inside it may not; a
    /// close under the top bar's buttons could not be tapped, so there the
    /// content stops at the safe area.
    func allowance(topPadding: CGFloat, keepsCloseClear: Bool) -> CGFloat {
        topPadding + Self.invisibleEdge + (keepsCloseClear && topBarCoversClose ? 0 : topMargin)
    }
}

extension EnvironmentValues {
    /// Set by `MapScreenView` on the bottom slot.
    @Entry var bottomCardRoom = BottomCardRoom()
    /// The card is in a form that leaves its decorative symbol out.
    @Entry var omitsCardSymbol = false
}

/// A stacked card's decorative symbol on a row of its own, left out before
/// anything has to scroll (#291): decoration never pushes a control below
/// the fold. A symbol beside the close stays, since its row is the close's.
struct SpareCardSymbol<Symbol: View>: View {
    @ViewBuilder let symbol: Symbol
    @Environment(\.omitsCardSymbol) private var isOmitted

    var body: some View {
        if !isOmitted { symbol }
    }
}

/// A card as `ViewThatFits` should judge it. That container asks each
/// candidate for its ideal height, with no height offered, and an ideal
/// height is not what a card needs: Rewind's reserved second lines give way
/// when room is short (312 pt ideal, 192 laid out). Asked that, this answers
/// with the least height the card can take, less `allowance`, or more than
/// any screen when that is over `room`; asked anything else, and when placed,
/// it passes the proposal through, so a card that does not scroll is laid out
/// exactly as without it.
///
/// `room` and not the proposal decides, because the slot's stack proposes the
/// card's chosen height again to place it: a card 317 pt high without its
/// symbol was then drawn with it, since 389 less the allowance is under 317.
struct BottomCardFitLayout: Layout {
    let room: CGFloat
    let allowance: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let card = subviews.first else { return .zero }
        guard proposal.height == nil else { return card.sizeThatFits(proposal) }
        var size = card.sizeThatFits(ProposedViewSize(width: proposal.width, height: 0))
        size.height = size.height - allowance <= room ? max(0, size.height - allowance) : 100_000
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: proposal)
    }
}
