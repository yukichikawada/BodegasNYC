import Foundation
#if canImport(CoreLocation)
import CoreLocation
#endif

/// A plain latitude/longitude pair. Not decoded directly from the wire —
/// `Bodega` reads flat `latitude`/`longitude` columns (generated from the
/// `bodegas.location` PostGIS column) and assembles this in its own custom
/// `init(from:)`.
nonisolated struct Coordinate: Codable, Sendable, Hashable {
    var latitude: Double
    var longitude: Double
}

#if canImport(CoreLocation)
// `nonisolated` like the struct: pure value helpers, called from synchronous
// Swift Testing cases, which Xcode 27.2 rejects under default main-actor isolation.
nonisolated extension Coordinate {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var clLocationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    /// Straight-line distance in metres (`CLLocation.distance(from:)`).
    func distance(to other: Coordinate) -> Double {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }

    /// How far this point is from the user's fix (#68), `nil` without a fix.
    /// One helper so a search result row and the detail header compute it the same
    /// way; the fix's accuracy gates "Around the corner" (design D3). The units
    /// are those of the region the fix is in, never the map's (#249 DS4.5):
    /// blocks in New York City, miles in Lancaster and outside every region.
    func blockDistance(from fix: UserFix?, catalog: RegionCatalog = .shipped) -> BlockDistance? {
        guard let fix else { return nil }
        let style = catalog.region(containing: fix.coordinate)?.distanceStyle ?? .miles
        return BlockDistance(
            meters: distance(to: fix.coordinate),
            horizontalAccuracy: fix.horizontalAccuracy,
            style: style
        )
    }
}
#endif
