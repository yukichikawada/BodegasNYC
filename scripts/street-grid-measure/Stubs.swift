import Foundation

// The few app types the street grid's files name, cut down to what they read,
// so `scripts/measure-street-grid.sh` can compile the grid alone for macOS
// (#251 PR A2). Shapes match `BodegasNYC/Models/Coordinate.swift` and
// `BodegasNYC/Streets/RegionCatalog.swift`; nothing here is app behaviour.

nonisolated struct Coordinate: Sendable, Hashable {
    var latitude: Double
    var longitude: Double
}

nonisolated enum TravelMode: Int, Sendable, Hashable {
    case walking = 0
    case driving = 1
}

nonisolated struct Area: Sendable, Hashable {
    let code: UInt8
    let modes: Set<TravelMode>
    /// Since #251 PR C (`AreaCellMask` reads it).
    var isListed = true
    static let maxCode: UInt8 = 8
}

nonisolated struct RegionBounds: Sendable, Hashable {
    let minLatitude: Double
    let maxLatitude: Double
    let minLongitude: Double
    let maxLongitude: Double
}

nonisolated struct Region: Sendable, Hashable {
    let id: Int
    let streetFile: String
    let areas: [Area]
}

nonisolated enum RegionCatalog {
    static let legacyRegionID = 1
}
