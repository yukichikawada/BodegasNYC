import SwiftUI

/// How far a bottom card may rise above the room it is offered, which ends
/// at the safe area's top, before it has to scroll (#291). The slot has no
/// height of its own, so a taller card runs up into the margin behind the
/// top bar, on screen and usable: placement's three stacked buttons at the
/// largest text size in landscape do.
nonisolated struct BottomCardRoom: Equatable, Sendable {
    /// From the window's top to the safe area's.
    var topMargin: CGFloat = 0
    /// Whether the top bar's trailing buttons are over the card's close.
    var topBarCoversClose = true

    /// Your Walks, Settings and Add reach this far in from the safe area's
    /// trailing edge (measured 2026-12-21, iOS 27.2 landscape: 154 pt on the
    /// iPhone 17 Pro, 199 pt from the edge of an iPhone SE, which has no
    /// side inset).
    static let topBarTrailingReach: CGFloat = 150

    init(topMargin: CGFloat = 0, topBarCoversClose: Bool = true) {
        self.topMargin = topMargin
        self.topBarCoversClose = topBarCoversClose
    }

    /// - Parameter safeArea: the map's safe area in the window.
    init(safeArea: CGRect) {
        topMargin = max(0, safeArea.minY)
        let beside = (safeArea.width - MapFloatingButtonsLayout.cardMaxWidth) / 2
        topBarCoversClose = beside + MapFloatingButtonsLayout.cardSideInset < Self.topBarTrailingReach
    }

    /// The height past the offered room a card may use without scrolling.
    /// Its top padding may leave the screen, its content may not; a close
    /// under the top bar's buttons could not be tapped, so there the content
    /// stops at the safe area.
    func allowance(topPadding: CGFloat, keepsCloseClear: Bool) -> CGFloat {
        topPadding + (keepsCloseClear && topBarCoversClose ? 0 : topMargin)
    }
}

extension EnvironmentValues {
    /// Set by `MapScreenView` on the bottom slot.
    @Entry var bottomCardRoom = BottomCardRoom()
}

/// A card as `ViewThatFits` should judge it. That container asks each
/// candidate for its ideal height, with no height offered, and an ideal
/// height is not what a card needs: Rewind's reserved second lines give way
/// when room is short (312 pt ideal, 192 laid out). Asked that, this answers
/// with the least height the card can take, less `allowance`; asked anything
/// else, and when placed, it passes the proposal through, so a card that
/// does not scroll is laid out exactly as without it.
struct BottomCardFitLayout: Layout {
    let allowance: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let card = subviews.first else { return .zero }
        guard proposal.height == nil else { return card.sizeThatFits(proposal) }
        var size = card.sizeThatFits(ProposedViewSize(width: proposal.width, height: 0))
        size.height = max(0, size.height - allowance)
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: proposal)
    }
}
