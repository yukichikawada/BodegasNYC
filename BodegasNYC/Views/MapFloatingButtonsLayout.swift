import CoreGraphics

/// Where the map's floating buttons sit (#213 PR 2, design DS8), a pure
/// decision over the map's safe-area size and the bottom slot, so the
/// corner rule is unit-tested (`MapFloatingButtonsTests`).
///
/// The rail is 16 pt from the trailing safe area. With no card it sits on
/// the card's own baseline, above the 24 pt attribution clearance. With a
/// card it stays there when the card leaves its column free (the card is at
/// most 480 pt wide and centred, so wide layouts put it beside the rail);
/// otherwise it rises to 12 pt above the card. The Streets Walked button
/// hides when less than 44 pt would remain between it and MapKit's
/// top-trailing controls as they show now (none, the compass, the pitch
/// toggle, or both). Rewind (#220), when offered, sits above Streets Walked
/// and hides first: it shows only when the three-button stack leaves the
/// same 44 pt. Locate Me is the last to go (#299): it hides only when it
/// cannot sit above the card and still clear the top bar and those controls,
/// so no button is ever over the card or under the toolbar.
nonisolated enum MapFloatingButtonsLayout {
    /// Both buttons are 52 pt tall (design DS1).
    static let buttonSide: CGFloat = 52
    static let spacing: CGFloat = 12
    static let trailingInset: CGFloat = 16
    /// Above the card's top edge when the card is under the rail.
    static let cardGap: CGFloat = 12
    /// The least room left under MapKit's controls for the Streets Walked
    /// button to show.
    static let minimumRoomUnderControls: CGFloat = 44
    /// MapKit's top-trailing controls, measured on the iPhone 17 Pro
    /// simulator (iOS 26.5, 2026-11-30, portrait and landscape): the first
    /// 16 pt below the safe area's top, each 44 pt, 10 pt apart.
    static let mapKitControlsTopInset: CGFloat = 16
    static let mapKitControlSide: CGFloat = 44
    static let mapKitControlSpacing: CGFloat = 10

    /// How far below the safe area's top MapKit's controls reach: 0 with
    /// none, 60 pt with one, 114 pt with the pitch toggle over the compass.
    static func mapKitControlsBottom(showsCompass: Bool, showsPitchToggle: Bool) -> CGFloat {
        let count = (showsCompass ? 1 : 0) + (showsPitchToggle ? 1 : 0)
        guard count > 0 else { return 0 }
        return mapKitControlsTopInset + CGFloat(count) * mapKitControlSide
            + CGFloat(count - 1) * mapKitControlSpacing
    }
    /// `MapBottomCardChrome`: 480 pt at most, 16 pt side insets, 8 pt under it.
    static let cardMaxWidth: CGFloat = 480
    static let cardSideInset: CGFloat = 16
    static let cardBottomPadding: CGFloat = 8

    struct Placement: Equatable, Sendable {
        /// From the safe area's bottom edge to the rail's bottom edge.
        var bottomInset: CGFloat
        /// False only with no room at all, and then the others are false too
        /// (#299).
        var showsLocateMe = true
        var showsStreetsWalked: Bool
        /// Rewind's button (#220 spec rule 2); false whenever it is not offered.
        var showsRewind = false
    }

    /// - Parameters:
    ///   - size: the map overlay's safe-area size.
    ///   - slotHeight: the bottom slot's measured height from the safe
    ///     area's bottom (card, its 8 pt padding and the clearance), or
    ///     `nil` with no card.
    ///   - attributionClearance: `MapScreenView.attributionClearance`.
    ///   - controlsBottom: `mapKitControlsBottom` for the controls showing.
    ///   - offersRewind: Rewind is available (a history day before today).
    static func place(
        size: CGSize, slotHeight: CGFloat?, attributionClearance: CGFloat, controlsBottom: CGFloat,
        offersRewind: Bool = false
    ) -> Placement {
        let baseline = attributionClearance + cardBottomPadding
        var bottom = baseline
        if let slotHeight, cardCoversColumn(width: size.width) {
            bottom = max(baseline, slotHeight + cardGap)
        }
        let topOfLocateMe = size.height - bottom - buttonSide
        let topOfStack = topOfLocateMe - spacing - buttonSide
        let topOfThree = topOfStack - spacing - buttonSide
        return Placement(
            bottomInset: bottom,
            // Shown until the map is measured, so it does not fade in at launch.
            showsLocateMe: size.height <= 0 || topOfLocateMe >= highestTop(controlsBottom: controlsBottom),
            showsStreetsWalked: topOfStack - controlsBottom >= minimumRoomUnderControls,
            showsRewind: offersRewind && topOfThree - controlsBottom >= minimumRoomUnderControls
        )
    }

    /// The highest Locate Me's top edge may be, from the safe area's top,
    /// which is the top bar's bottom edge and already 10 pt under its glass
    /// (iPhone SE, iOS 27.2, 2026-12-23); MapKit's controls get the rail's gap.
    static func highestTop(controlsBottom: CGFloat) -> CGFloat {
        controlsBottom > 0 ? controlsBottom + spacing : 0
    }

    /// Whether a centred card reaches into the rail's column (with the 12 pt
    /// gap) at this width.
    static func cardCoversColumn(width: CGFloat) -> Bool {
        let cardWidth = min(cardMaxWidth, width - 2 * cardSideInset)
        let cardMaxX = (width + cardWidth) / 2
        let columnMinX = width - trailingInset - buttonSide
        return cardMaxX + cardGap > columnMinX
    }
}
