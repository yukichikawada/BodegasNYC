import CoreGraphics
import MapKit

/// A place's outline as its badge draws it (#323 DS1), and where its streets
/// may be. The file has no island under 2 percent of its place's largest piece
/// (`scripts/build-place-outlines.py`: Governors, Liberty, City and Hart
/// Islands, Catalina and others), but their blocks are walked and counted. As
/// `NeighborhoodBadgeOutline.leavesOut` does for a neighborhood's specks,
/// their streets are not drawn: by a clip, since the piece they are on is not
/// here to be compared with, and a region may have 95,000 of them.
nonisolated struct PlaceBadgeOutline: Sendable {
    let whole: ProjectedOutline
    /// `whole` grown by `slackMeters`. An immutable copy, so any thread may
    /// read it.
    nonisolated(unsafe) let reach: CGPath

    /// How far past the outline a street may run. The shoreline is generalised
    /// and simplified to 50 m, so real shore streets lie up to 200 m outside
    /// it; the nearest block of an island that is left out, City Island's, is
    /// 305 m off. Under the outline's own stroke at 80pt.
    static let slackMeters = 200.0

    init(_ rings: [[Coordinate]]) {
        whole = ProjectedOutline(rings: rings)
        let latitude = rings.first?.first?.latitude ?? 0
        let edge = whole.path.copy(
            strokingWithWidth: 2 * Self.slackMeters * MKMapPointsPerMeterAtLatitude(latitude), lineCap: .round,
            lineJoin: .round, miterLimit: 1
        )
        reach = whole.path.union(edge)
    }
}

/// Every place's outline, made once and off the main actor.
nonisolated struct PlaceBadgeOutlines: Sendable {
    private let places: [MilestoneSubject: PlaceBadgeOutline]

    init(_ outlines: PlaceOutlines) {
        places = Dictionary(uniqueKeysWithValues: outlines.subjects.map {
            ($0, PlaceBadgeOutline(outlines.outline(of: $0) ?? []))
        })
    }

    subscript(subject: MilestoneSubject) -> PlaceBadgeOutline? { places[subject] }

    /// The bundled ones. The file is read on the first call and never again.
    @concurrent
    static func load() async -> PlaceBadgeOutlines? { bundled }

    private static let bundled = PlaceOutlines.read().map(PlaceBadgeOutlines.init)
}
