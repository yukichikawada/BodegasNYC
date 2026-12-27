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
    let rings: [[Coordinate]]
    var inset: CGFloat = 0

    nonisolated func inset(by amount: CGFloat) -> NeighborhoodShape {
        NeighborhoodShape(rings: rings, inset: inset + amount)
    }

    nonisolated func path(in rect: CGRect) -> Path {
        let frame = rect.insetBy(dx: inset, dy: inset)
        let points = rings.map { ring in
            ring.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)) }
        }
        let all = points.joined()
        guard frame.width > 0, frame.height > 0, let west = all.map(\.x).min(), let east = all.map(\.x).max(),
              let north = all.map(\.y).min(), let south = all.map(\.y).max(), east > west, south > north
        else { return Path() }
        let scale = min(frame.width / (east - west), frame.height / (south - north))
        var path = Path()
        for ring in points {
            path.addLines(ring.map { point in
                CGPoint(
                    x: frame.midX + (point.x - (west + east) / 2) * scale,
                    y: frame.midY + (point.y - (north + south) / 2) * scale
                )
            })
            path.closeSubpath()
        }
        return path
    }
}
