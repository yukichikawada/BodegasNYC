import MapKit
import SwiftUI

/// A neighborhood's boundary (#297), north up in the map's projection, fitted
/// and centred in its frame: filled faintly on black, its edge in `color`.
struct NeighborhoodOutline: View {
    let rings: [[Coordinate]]
    let color: Color

    static let lineWidth: CGFloat = 4

    var body: some View {
        let shape = NeighborhoodShape(rings: rings).inset(by: Self.lineWidth / 2)
        shape
            // Opaque: the rays stay behind it.
            .fill(.black)
            .overlay { shape.fill(color.opacity(0.3)) }
            .overlay { shape.stroke(color, style: StrokeStyle(lineWidth: Self.lineWidth, lineJoin: .round)) }
            .accessibilityHidden(true)
    }
}

/// The boundary alone, as large as fits.
struct NeighborhoodShape: InsettableShape {
    let outline: ProjectedOutline
    var style = NeighborhoodFit.Style.whole
    /// What is fitted to the frame when it is more than what is drawn: a
    /// borough, for some of its neighborhoods.
    var within: ProjectedOutline?
    var inset: CGFloat = 0

    nonisolated func inset(by amount: CGFloat) -> NeighborhoodShape {
        var shape = self
        shape.inset += amount
        return shape
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let fit = NeighborhoodFit(within ?? outline, in: rect.insetBy(dx: inset, dy: inset), style: style)
        guard var transform = fit?.transform, let path = outline.path.copy(using: &transform) else { return Path() }
        return Path(path)
    }
}

extension NeighborhoodShape {
    init(rings: [[Coordinate]], style: NeighborhoodFit.Style = .whole, inset: CGFloat = 0) {
        self.init(outline: ProjectedOutline(rings: rings), style: style, inset: inset)
    }
}

/// A boundary in the map's projection, worked out once: a shape drawn from it
/// is only moved and scaled (#297 criterion 19).
nonisolated struct ProjectedOutline: Sendable {
    /// Not a `Path`, which rounds a number of the projection's size by
    /// several units. An immutable copy, so any thread may read it.
    nonisolated(unsafe) let path: CGPath
    let box: CGRect
    /// The farthest any corner is from the middle of `box`.
    let radius: CGFloat

    init(rings: some Sequence<[Coordinate]>) {
        let path = CGMutablePath()
        for ring in rings where !ring.isEmpty {
            path.addLines(between: ring.map(Self.point))
            path.closeSubpath()
        }
        let box = path.isEmpty ? .zero : path.boundingBoxOfPath
        self.path = path.copy() ?? path
        self.box = box
        radius = rings.joined().map { corner in
            let point = Self.point(corner)
            return hypot(point.x - box.midX, point.y - box.midY)
        }.max() ?? 0
    }

    /// Several as one.
    init(_ outlines: some Sequence<ProjectedOutline>) {
        let path = CGMutablePath()
        var box = CGRect.null
        for outline in outlines where !outline.path.isEmpty {
            path.addPath(outline.path)
            box = box.union(outline.box)
        }
        self.path = path.copy() ?? path
        self.box = box.isNull ? .zero : box
        // Of the box's corners: no closer than the outline's own.
        radius = hypot(self.box.width, self.box.height) / 2
    }

    /// Width over height.
    var aspect: CGFloat { box.width > 0 && box.height > 0 ? box.width / box.height : 1 }

    static func point(_ coordinate: Coordinate) -> CGPoint {
        let point = MKMapPoint(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude))
        return CGPoint(x: point.x, y: point.y)
    }
}

/// Every neighborhood's outline and every borough's, made off the main actor
/// with the names.
nonisolated struct NeighborhoodOutlines: Sendable {
    private let one: [String: ProjectedOutline]
    private let badges: [String: NeighborhoodBadgeOutline]
    private let codes: [UInt8: [String]]
    private let borough: [UInt8: ProjectedOutline]

    init(_ all: Neighborhoods) {
        let one = Dictionary(uniqueKeysWithValues: all.all.map { ($0.code, ProjectedOutline(rings: $0.outline)) })
        codes = Dictionary(grouping: all.all, by: \.areaCode).mapValues { $0.map(\.code) }
        borough = codes.mapValues { ProjectedOutline($0.compactMap { one[$0] }) }
        badges = Dictionary(uniqueKeysWithValues: all.all.map { ($0.code, NeighborhoodBadgeOutline($0.outline)) })
        self.one = one
    }

    subscript(badge code: String) -> NeighborhoodBadgeOutline? { badges[code] }
    subscript(borough id: UInt8) -> ProjectedOutline? { borough[id] }

    /// Those of borough `id` that are in `codes`, or are not.
    func outline(borough id: UInt8, in chosen: Set<String>, _ isIn: Bool) -> ProjectedOutline {
        ProjectedOutline((codes[id] ?? []).filter { chosen.contains($0) == isIn }.compactMap { one[$0] })
    }
}

/// North up in the map's projection, fitted and centred in a frame: one for
/// a neighborhood's outline and the streets drawn in it, so they line up.
nonisolated struct NeighborhoodFit: Sendable {
    /// How a picture's frame is filled.
    nonisolated enum Style: Hashable, Sendable {
        case whole
        /// A badge under way (#297 DS1): room at the edges for a street that
        /// runs past the outline.
        case badge
        /// A finished badge (DS2): the corners stay inside the circle that
        /// fills the frame.
        case inCircle
    }

    let transform: CGAffineTransform

    /// `nil` with nothing to fit or nowhere to fit it.
    init?(_ outline: ProjectedOutline, in frame: CGRect, style: Style = .whole) {
        let box = outline.box
        guard frame.width > 0, frame.height > 0, box.width > 0, box.height > 0 else { return nil }
        let whole = min(frame.width / box.width, frame.height / box.height)
        let scale = switch style {
        case .whole: whole
        case .badge: whole * 0.82
        case .inCircle: min(whole * 0.74, 0.45 * min(frame.width, frame.height) / outline.radius)
        }
        transform = CGAffineTransform(
            a: scale, b: 0, c: 0, d: scale, tx: frame.midX - box.midX * scale, ty: frame.midY - box.midY * scale
        )
    }

    func callAsFunction(_ coordinate: Coordinate) -> CGPoint {
        ProjectedOutline.point(coordinate).applying(transform)
    }
}
