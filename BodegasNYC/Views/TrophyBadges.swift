import SwiftUI

/// A trophy case badge (#323 DS1 to DS8) in a frame of `side` points, drawn
/// from data and never from an image. Its text is the cell's: it is hidden
/// from VoiceOver.
struct TrophyBadgeView: View {
    let cell: TrophyCaseContent.Cell
    let places: PlacesRecord
    var side = NeighborhoodBadgeView.gridSide
    /// What the badge sits on.
    var ground = BadgePanel.ground
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Every solid badge is cut out the same way (DS8).
        let inside = NeighborhoodFinishedFace.inside(colorScheme, ground: ground)
        VStack(spacing: 6) {
            Group {
                switch cell.badge {
                case .place(let subject):
                    PlaceBadgeFace(
                        subject: subject, outline: places.outlines?[subject], streets: streets(of: subject),
                        side: side, palette: cell.palette, inside: isFinished ? inside : nil
                    )
                case .distance(let face):
                    DistanceBadgeFace(face: face, side: side, color: cell.palette.walkedColor, inside: inside)
                case .freeway(let face):
                    FreewayMarkerFace(face: face, side: side, color: cell.palette.drivenColor, inside: inside)
                case .first(let first):
                    FirstBadgeFace(first: first, side: side, color: cell.palette.walkedColor)
                case .neighborhoods:
                    NeighborhoodsTileFace(places: places, side: side, palette: cell.palette)
                }
            }
            .frame(height: side)
            if !cell.tiers.isEmpty || cell.badge == .neighborhoods {
                // Kept free under a place with every tier and the tile, so
                // names stand on one line.
                MilestoneTierDots(
                    tiers: cell.tiers.isEmpty ? [false] : cell.tiers, color: cell.palette.walkedColor, size: .trophy
                )
                .opacity(cell.tiers.isEmpty || isFinished ? 0 : 1)
            }
        }
        .accessibilityHidden(true)
    }

    /// A place with every tier (DS7).
    private var isFinished: Bool {
        guard case .place = cell.badge else { return false }
        return !cell.tiers.isEmpty && cell.tiers.allSatisfy(\.self)
    }

    private func streets(of subject: MilestoneSubject) -> PlaceStreets? {
        subject.regionID.flatMap { places.streets[$0] }
    }
}

/// A place (DS1): its outline with its walked and driven streets inside. With
/// every tier (DS7), cut out of a solid circle as a finished neighborhood is.
struct PlaceBadgeFace: View {
    let subject: MilestoneSubject
    /// `nil` until they are read: the name stands alone.
    let outline: PlaceBadgeOutline?
    let streets: PlaceStreets?
    let side: CGFloat
    let palette: RegionPalette
    /// The colour the shape is cut out in, once it has every tier.
    let inside: Color?
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let growth = side / NeighborhoodBadgeView.gridSide
        ZStack {
            if let outline {
                if let inside {
                    FinishedShapeFace(
                        outline: outline.whole, side: side, color: palette.walkedColor, inside: inside
                    ) { width in
                        lines(outline, style: .inCircle, width: width)
                    }
                } else {
                    lines(outline, style: .badge, width: NeighborhoodBadgeView.walkedWidth * growth)
                    NeighborhoodShape(outline: outline.whole, style: .badge)
                        .stroke(palette.walkedColor, style: StrokeStyle(
                            lineWidth: growth * (contrast == .increased
                                ? NeighborhoodBadgeView.highContrastOutlineWidth : NeighborhoodBadgeView.outlineWidth),
                            lineJoin: .round
                        ))
                }
            }
        }
        .frame(width: side, height: side)
    }

    private func lines(_ outline: PlaceBadgeOutline, style: NeighborhoodFit.Style, width: CGFloat) -> some View {
        PlaceStreetLines(
            subject: subject, outline: outline, style: style, side: side, lineWidth: width, palette: palette,
            streets: streets
        )
    }
}

/// A distance ladder (DS4): a medal struck with its newest tier, solid. With
/// none earned the same face is an outline, with the next one's.
///
/// Sizes in these faces are hundredths of the badge, as the owner's board has
/// them, and do not follow the text size: the cell's text says the same.
struct DistanceBadgeFace: View {
    let face: TrophyCaseContent.DistanceFace
    let side: CGFloat
    let color: Color
    let inside: Color

    var body: some View {
        let unit = side / 100
        let isLong = face.number.count > 3
        ZStack {
            if face.isEarned {
                Circle().fill(color)
                Circle().inset(by: 6.5 * unit).strokeBorder(inside, lineWidth: unit)
            } else {
                Circle().inset(by: 0.375 * unit).strokeBorder(color, lineWidth: 2.25 * unit)
            }
            // "10,000" gives way inside the ring.
            BadgeLettering(face.number, size: isLong ? 26 : 32, center: isLong ? 48.8 : 46.7, side: side)
            BadgeLettering(face.unit, size: 9.5, center: 69.7, side: side)
        }
        .foregroundStyle(face.isEarned ? inside : color)
        .frame(width: side, height: side)
    }
}

/// A freeway (DS3): its number on a marker that fills from the bottom as far
/// as driven. Earned (DS7), the marker is solid.
struct FreewayMarkerFace: View {
    let face: TrophyCaseContent.FreewayFace
    let side: CGFloat
    let color: Color
    let inside: Color

    static let fillOpacity = 0.3

    var body: some View {
        ZStack {
            if face.isEarned {
                FreewayMarker().fill(color)
            } else {
                FreewayMarker()
                    .fill(color.opacity(Self.fillOpacity))
                    .mask { FreewayMarkerLevel(driven: face.driven) }
                FreewayMarker().stroke(color, style: StrokeStyle(lineWidth: 2.4 * side / 100, lineJoin: .round))
            }
            BadgeLettering(face.number, size: 30, center: 49.4, side: side)
                .foregroundStyle(face.isEarned ? inside : .primary)
        }
        .frame(width: side, height: side)
    }
}

/// A first (DS5): a ring and a glyph, lighter than a tier on purpose.
struct FirstBadgeFace: View {
    let first: TrophyCaseContent.First
    let side: CGFloat
    let color: Color

    var body: some View {
        ZStack {
            Circle().inset(by: 7.875 * side / 100).strokeBorder(color, lineWidth: 2.25 * side / 100)
            FirstGlyph(first: first).fill(color)
        }
        .frame(width: side, height: side)
    }
}

/// The Neighborhoods tile: Manhattan and Brooklyn in a rounded frame, so it
/// reads as a door and not as a badge.
private struct NeighborhoodsTileFace: View {
    let places: PlacesRecord
    let side: CGFloat
    let palette: RegionPalette

    /// Manhattan and Brooklyn.
    private static let subjects: [MilestoneSubject] = [1, 3].map { .area(region: Region.newYorkCity.id, code: $0) }

    var body: some View {
        let growth = side / NeighborhoodBadgeView.gridSide
        let shape = 40 * growth
        HStack(spacing: -12 * growth) {
            ForEach(Self.subjects, id: \.self) { subject in
                if let outline = places.outlines?[subject] {
                    ZStack {
                        NeighborhoodShape(outline: outline.whole, style: .badge)
                            .stroke(Color.textMuted, style: StrokeStyle(lineWidth: 0.65 * growth, lineJoin: .round))
                        PlaceStreetLines(
                            subject: subject, outline: outline, style: .badge, side: shape,
                            lineWidth: 0.65 * growth, palette: palette, streets: places.streets[Region.newYorkCity.id]
                        )
                    }
                    .frame(width: shape, height: shape)
                }
            }
        }
        .frame(maxWidth: 104 * growth, minHeight: side, maxHeight: side)
        .background { RoundedRectangle(cornerRadius: 10 * growth).fill(Color(.tertiarySystemGroupedBackground)) }
    }
}

/// A number or a word on a badge, its middle at `center`; everything in
/// hundredths of the badge.
private struct BadgeLettering: View {
    let text: String
    let size: CGFloat
    let center: CGFloat
    let side: CGFloat

    init(_ text: String, size: CGFloat, center: CGFloat, side: CGFloat) {
        self.text = text
        self.size = size
        self.center = center
        self.side = side
    }

    var body: some View {
        Text(text)
            .font(.system(size: size * side / 100, weight: .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: 0.76 * side)
            .position(x: side / 2, y: center * side / 100)
    }
}
