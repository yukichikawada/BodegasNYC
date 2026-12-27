import CoreGraphics
import MapKit

/// A neighborhood's outline as its badge draws it (#297): without the specks
/// of land beside it, which would shrink the rest and look like stray dots.
/// Drawing only: their blocks count as before, and the borough's map has them.
nonisolated struct NeighborhoodBadgeOutline: Sendable {
    /// The pieces that are drawn, and what the badge is fitted to.
    let kept: ProjectedOutline
    private let keptRings: [[CGPoint]]
    private let leftRings: [[CGPoint]]
    /// `leftRings`' boxes, with room for a block just past the edge.
    private let leftBoxes: [CGRect]

    /// A piece under this share of the largest one's area is left out.
    static let leastShare = 0.02
    /// The outlines are simplified to 10 m, so a block may run past its own.
    private static let slackMeters = 20.0

    var piecesLeftOut: Int { leftRings.count }

    init(_ rings: [[Coordinate]]) {
        let projected = rings.map { $0.map(ProjectedOutline.point) }
        let areas = projected.map(Self.area)
        let least = (areas.max() ?? 0) * Self.leastShare
        let isKept = areas.map { $0 >= least }
        kept = ProjectedOutline(rings: zip(rings, isKept).filter(\.1).map(\.0))
        keptRings = zip(projected, isKept).filter(\.1).map(\.0)
        leftRings = zip(projected, isKept).filter { !$0.1 }.map(\.0)
        let slack = (rings.first?.first).map { Self.slackMeters * MKMapPointsPerMeterAtLatitude($0.latitude) } ?? 0
        leftBoxes = leftRings.map { ring in
            ring.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }.insetBy(dx: -slack, dy: -slack)
        }
    }

    /// Whether `line`, a block of this neighborhood, is on a piece that is
    /// left out: the piece nearest its middle is one.
    func leavesOut(_ line: [Coordinate]) -> Bool {
        guard !leftRings.isEmpty, let middle = Self.middle(line.map(ProjectedOutline.point)),
              leftBoxes.contains(where: { $0.contains(middle) }) else { return false }
        let left = leftRings.map { Self.distance(middle, to: $0) }.min() ?? .infinity
        let kept = keptRings.map { Self.distance(middle, to: $0) }.min() ?? .infinity
        return left < kept
    }

    private static func edges(_ ring: [CGPoint]) -> Zip2Sequence<[CGPoint], [CGPoint]> {
        zip(ring, Array(ring.dropFirst()) + ring.prefix(1))
    }

    private static func area(_ ring: [CGPoint]) -> Double {
        guard let origin = ring.first else { return 0 }
        return abs(edges(ring).reduce(0) { sum, edge in
            sum + (edge.0.x - origin.x) * (edge.1.y - origin.y) - (edge.1.x - origin.x) * (edge.0.y - origin.y)
        }) / 2
    }

    /// Halfway along `line`.
    private static func middle(_ line: [CGPoint]) -> CGPoint? {
        let lengths = zip(line, line.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var left = lengths.reduce(0, +) / 2
        for (index, length) in lengths.enumerated() where length > 0 {
            if left <= length {
                let (start, end) = (line[index], line[index + 1])
                return CGPoint(
                    x: start.x + (end.x - start.x) * left / length, y: start.y + (end.y - start.y) * left / length
                )
            }
            left -= length
        }
        return line.first
    }

    /// 0 inside `ring`, else how far its nearest edge is.
    private static func distance(_ point: CGPoint, to ring: [CGPoint]) -> Double {
        var isInside = false
        var nearest = Double.infinity
        for (start, end) in edges(ring) {
            let (run, rise) = (end.x - start.x, end.y - start.y)
            if (start.y > point.y) != (end.y > point.y),
               point.x < start.x + run * (point.y - start.y) / rise { isInside.toggle() }
            let square = run * run + rise * rise
            let along = square > 0
                ? min(1, max(0, ((point.x - start.x) * run + (point.y - start.y) * rise) / square)) : 0
            nearest = min(nearest, hypot(start.x + run * along - point.x, start.y + rise * along - point.y))
        }
        return isInside ? 0 : nearest
    }
}
