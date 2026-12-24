import SwiftUI

/// Where the medal, its fan and its label go on the map (#307 S1, S4, S5,
/// eng O3, design DS5, DS8, DS12).
nonisolated enum MilestoneMapMedalLayout {
    static let leadingInset: CGFloat = 16
    static let maxWidth: CGFloat = 360
    /// Between the medal, or its rays, and the floating buttons.
    static let railGap: CGFloat = 12
    /// How far the label's leading end sits under the last medal.
    static let labelTuck: CGFloat = 14
    /// Between a stacked label and the medal under it.
    static let stackSpacing: CGFloat = 8
    static let raysScale: CGFloat = 2.3
    /// Over this much before each edge that cuts them, the rays fade out.
    static let raysFade: CGFloat = 16

    /// The cards' own baseline: 8 pt above the attribution clearance.
    @MainActor static var baseline: CGFloat {
        MapScreenView.attributionClearance + MapFloatingButtonsLayout.cardBottomPadding
    }

    /// The rays' trailing edge and the object's limit: 12 pt short of the
    /// floating buttons as they are now, since the Streets Walked button can
    /// be wider than 52 pt. With none showing, short of where they would be.
    static func trailingLimit(safeAreaWidth: CGFloat, railMinX: CGFloat?) -> CGFloat {
        let column = safeAreaWidth - MapFloatingButtonsLayout.trailingInset - MapFloatingButtonsLayout.buttonSide
        return max(0, min(column, railMinX ?? column) - railGap)
    }

    static func maxWidth(safeAreaWidth: CGFloat, railMinX: CGFloat?) -> CGFloat {
        min(maxWidth, max(0, trailingLimit(safeAreaWidth: safeAreaWidth, railMinX: railMinX) - leadingInset))
    }

    // MARK: The fan (DS12)

    /// Of the medal at `index`, the front one first.
    static func fanOffset(_ index: Int) -> CGFloat { 0.45 * CGFloat(index) }
    static func fanScale(_ index: Int) -> CGFloat { 1 - 0.1 * CGFloat(index) }
    static func fanDegrees(_ index: Int) -> Double { 8 * Double(index) }

    /// From the front medal's leading edge to the last one's trailing edge.
    static func fanWidth(count: Int, diameter: CGFloat) -> CGFloat {
        let last = max(0, count - 1)
        return diameter * (0.5 + fanOffset(last) + fanScale(last) / 2)
    }

    // MARK: The label (DS5, DS6)

    /// `beside` the medal's middle, tucked under its edge; `above` it from
    /// the accessibility sizes, and where a word would not fit beside it.
    struct Label: Equatable {
        var isAbove: Bool
        /// Under 1 only when the longest word is wider than the whole line,
        /// so no word is ever broken.
        var fontScale: CGFloat
        var lineLimit: Int
        var insets: EdgeInsets {
            EdgeInsets(top: 8, leading: isAbove ? 12 : MilestoneMapMedalLayout.labelTuck + 8, bottom: 8, trailing: 12)
        }
    }

    /// `widestWord` is its width at the full text size.
    static func label(
        maxWidth: CGFloat, fanWidth: CGFloat, widestWord: CGFloat, isAccessibilitySize: Bool
    ) -> Label {
        func room(_ label: Label, _ width: CGFloat) -> CGFloat { width - label.insets.leading - label.insets.trailing }
        let beside = Label(isAbove: false, fontScale: 1, lineLimit: 3)
        if !isAccessibilitySize, widestWord <= room(beside, maxWidth - fanWidth + labelTuck) { return beside }
        var above = Label(isAbove: true, fontScale: 1, lineLimit: 4)
        above.fontScale = min(1, max(0.3, room(above, maxWidth) / max(1, widestWord)))
        return above
    }
}

/// The medal's and its label's own area, for taps and drags (eng E3): with
/// the label above, the map beside the medal stays the map's.
nonisolated struct MilestoneMapMedalShape: Shape {
    let isLabelAbove: Bool
    let medals: CGSize

    func path(in rect: CGRect) -> Path {
        guard isLabelAbove else { return Path(rect) }
        let row = medals.height + MilestoneMapMedalLayout.stackSpacing
        var path = Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(0, rect.height - row)))
        path.addRect(CGRect(x: rect.minX, y: rect.maxY - row, width: medals.width, height: row))
        return path
    }
}
