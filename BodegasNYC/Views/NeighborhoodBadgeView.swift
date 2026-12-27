import SwiftUI

/// A neighborhood's badge (#297 DS1, DS2): its shape. Under way, the outline
/// in the walked colour with the walked streets in it, over its four tiers as
/// the trail's dots; the unwalked streets are hairlines, from 120pt up only,
/// or a dense one would turn into a grey wash. Finished, the shape in white
/// with its streets in the walked colour, on a circle of that colour which
/// fills the frame, and no dots: another shape, never another tint.
///
/// Its text is the caller's; it is hidden from VoiceOver.
struct NeighborhoodBadgeView: View {
    let badge: NeighborhoodsContent.Badge
    let outline: ProjectedOutline
    let streets: NeighborhoodStreets?
    let side: CGFloat
    let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    static let gridSide: CGFloat = 80
    static let hairlineSide: CGFloat = 120

    /// Its strokes at `gridSide`; they grow with it.
    static let outlineWidth: CGFloat = 1.8
    static let highContrastOutlineWidth: CGFloat = 2.4
    static let walkedWidth: CGFloat = 1.1
    static let finishedWalkedWidth: CGFloat = 0.9
    static let unwalkedWidth: CGFloat = 0.5

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if badge.isFinished { finished } else { underWay }
            }
            .frame(width: side, height: side)
            // Kept free under a finished one, so names stand on one line.
            MilestoneTierDots(tiers: badge.tiers, color: color)
                .opacity(badge.isFinished ? 0 : 1)
        }
        .accessibilityHidden(true)
    }

    private var growth: CGFloat { side / Self.gridSide }
    private var size: CGSize { CGSize(width: side, height: side) }

    @ViewBuilder
    private var underWay: some View {
        if side >= Self.hairlineSide {
            lines(walked: false, style: .badge, width: Self.unwalkedWidth, color: Color(.systemGray3))
        }
        lines(walked: true, style: .badge, width: Self.walkedWidth, color: color)
        NeighborhoodShape(outline: outline, style: .badge)
            .stroke(color, style: StrokeStyle(
                lineWidth: (contrast == .increased ? Self.highContrastOutlineWidth : Self.outlineWidth) * growth,
                lineJoin: .round
            ))
    }

    @ViewBuilder
    private var finished: some View {
        Circle().fill(color)
        let shape = NeighborhoodShape(outline: outline, style: .inCircle)
        shape.fill(.white)
        shape.stroke(.white, style: StrokeStyle(lineWidth: Self.outlineWidth * growth, lineJoin: .round))
        lines(walked: true, style: .inCircle, width: Self.finishedWalkedWidth, color: color)
    }

    private func lines(walked: Bool, style: NeighborhoodFit.Style, width: CGFloat, color: Color) -> some View {
        NeighborhoodStreetLines(
            codes: [badge.code], outline: outline, isWalked: walked, style: style, size: size,
            lineWidth: width * growth, color: color, streets: streets
        )
    }
}

/// A borough's map (#297 DS3): every neighborhood outlined, the walked
/// streets of those under way, and the finished ones solid. One VoiceOver
/// element, which says the header's numbers.
struct BoroughMapView: View {
    let borough: NeighborhoodsContent.Borough
    let outlines: NeighborhoodOutlines?
    let streets: NeighborhoodStreets?
    let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    /// The most it takes; its height or its width fills it.
    static let bounds = CGSize(width: 150, height: 300)
    static let outlineWidth: CGFloat = 0.6
    static let walkedWidth: CGFloat = 0.55

    var body: some View {
        let whole = outlines?[borough: borough.id] ?? ProjectedOutline([])
        let size = Self.size(aspect: whole.aspect)
        let done = Set(borough.badges.filter(\.isFinished).map(\.code))
        let started = borough.badges.filter { !$0.isFinished }.map(\.code).sorted()
        ZStack {
            NeighborhoodStreetLines(
                codes: started, outline: whole, isWalked: true, style: .whole, size: size,
                lineWidth: Self.walkedWidth, color: color, streets: streets
            )
            NeighborhoodShape(outline: part(done, false), within: whole)
                .stroke(Color(.systemGray), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
            let finished = NeighborhoodShape(outline: part(done, true), within: whole)
            finished.fill(color)
            // Two side by side stay two.
            finished.stroke(
                Color(.secondarySystemGroupedBackground), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round)
            )
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(borough.accessibilityLabel)
        .accessibilityAddTraits(.isImage)
    }

    private func part(_ done: Set<String>, _ isDone: Bool) -> ProjectedOutline {
        outlines?.outline(borough: borough.id, in: done, isDone) ?? ProjectedOutline([])
    }

    private var lineWidth: CGFloat { Self.outlineWidth * (contrast == .increased ? 2 : 1) }

    static func size(aspect: CGFloat) -> CGSize {
        let height = min(bounds.height, bounds.width / aspect)
        return CGSize(width: (height * aspect).rounded(), height: height.rounded())
    }
}
