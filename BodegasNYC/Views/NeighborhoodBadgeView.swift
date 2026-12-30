import SwiftUI

/// A neighborhood's badge (#297 DS1, DS2): its shape. Under way, the outline
/// in the walked colour with the walked streets in it, over its four tiers as
/// the trail's dots; the unwalked streets are hairlines, from 120pt up only,
/// or a dense one would turn into a grey wash. Finished, the shape with its
/// streets in the walked colour, on a circle of that colour which fills the
/// frame, and no dots: another shape, never another tint.
///
/// Its text is the caller's; it is hidden from VoiceOver.
struct NeighborhoodBadgeView: View {
    let badge: NeighborhoodsContent.Badge
    let outline: NeighborhoodBadgeOutline
    let streets: NeighborhoodStreets?
    let side: CGFloat
    let color: Color
    /// What the badge sits on.
    let ground: Color
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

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
                if badge.isFinished {
                    NeighborhoodFinishedFace(
                        code: badge.code, outline: outline, streets: streets, side: side, color: color,
                        inside: NeighborhoodFinishedFace.inside(colorScheme, ground: ground)
                    )
                } else {
                    underWay
                }
            }
            .frame(width: side, height: side)
            // Kept free under a finished one, so names stand on one line.
            MilestoneTierDots(tiers: badge.tiers, color: color)
                .opacity(badge.isFinished ? 0 : 1)
        }
        .accessibilityHidden(true)
    }

    private var growth: CGFloat { side / Self.gridSide }

    @ViewBuilder
    private var underWay: some View {
        if side >= Self.hairlineSide {
            lines(walked: false, width: Self.unwalkedWidth, color: Color(.systemGray3))
        }
        lines(walked: true, width: Self.walkedWidth, color: color)
        NeighborhoodShape(outline: outline.kept, style: .badge)
            .stroke(color, style: StrokeStyle(
                lineWidth: (contrast == .increased ? Self.highContrastOutlineWidth : Self.outlineWidth) * growth,
                lineJoin: .round
            ))
    }

    private func lines(walked: Bool, width: CGFloat, color: Color) -> some View {
        NeighborhoodStreetLines(
            codes: [badge.code], outline: outline.kept, leftOut: outline, isWalked: walked, style: .badge,
            size: CGSize(width: side, height: side),
            lineWidth: width * growth, color: color, streets: streets
        )
    }
}

/// A finished neighborhood's circle (#297 DS2, amended 2026-12-26): its
/// streets are in the circle's colour too.
struct NeighborhoodFinishedFace: View {
    let code: String
    let outline: NeighborhoodBadgeOutline
    let streets: NeighborhoodStreets?
    let side: CGFloat
    let color: Color
    let inside: Color

    var body: some View {
        FinishedShapeFace(outline: outline.kept, side: side, color: color, inside: inside) { lineWidth in
            NeighborhoodStreetLines(
                codes: [code], outline: outline.kept, leftOut: outline, isWalked: true, style: .inCircle,
                size: CGSize(width: side, height: side), lineWidth: lineWidth, color: color, streets: streets
            )
        }
    }

    static func inside(_ scheme: ColorScheme, ground: Color) -> Color {
        FinishedShapeFace<EmptyView>.inside(scheme, ground: ground)
    }
}

/// A shape on a solid circle of the walked colour that fills the frame, with
/// `streets` at the width it gives: a finished neighborhood's badge, and a
/// place's with every tier (#323 DS7).
struct FinishedShapeFace<Streets: View>: View {
    let outline: ProjectedOutline
    let side: CGFloat
    let color: Color
    let inside: Color
    @ViewBuilder let streets: (CGFloat) -> Streets

    /// White, but in dark mode, where the walked colour is a pale one, the
    /// surface the badge sits on: the shape is cut out of the circle. So for
    /// every solid badge (#323 DS8).
    static func inside(_ scheme: ColorScheme, ground: Color) -> Color { scheme == .dark ? ground : .white }

    var body: some View {
        let growth = side / NeighborhoodBadgeView.gridSide
        let shape = NeighborhoodShape(outline: outline, style: .inCircle)
        ZStack {
            Circle().fill(color)
            shape.fill(inside)
            shape.stroke(
                inside, style: StrokeStyle(lineWidth: NeighborhoodBadgeView.outlineWidth * growth, lineJoin: .round)
            )
            streets(NeighborhoodBadgeView.finishedWalkedWidth * growth)
        }
        .frame(width: side, height: side)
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
