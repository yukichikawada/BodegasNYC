import Foundation

// The few app types the matcher's files name, cut down to what they read, so
// `scripts/measure-matcher.sh` can compile the matcher and the street grid
// alone for macOS (#251 PR B2). Shapes match `BodegasNYC/Models/Coordinate.swift`,
// `BodegasNYC/Models/WalkedPoint.swift` (`RideEvidence`),
// `BodegasNYC/ViewModels/WalkedPathSegmenting.swift` and
// `BodegasNYC/Streets/RegionCatalog.swift`; nothing here is app behaviour.

nonisolated struct Coordinate: Sendable, Hashable {
    var latitude: Double
    var longitude: Double
}

nonisolated enum TravelMode: Int, Sendable, Hashable, CaseIterable {
    case walking = 0
    case driving = 1
}

nonisolated struct Area: Sendable, Hashable {
    let code: UInt8
    let modes: Set<TravelMode>
    var isListed = true
    static let maxCode: UInt8 = 8
}

nonisolated struct RegionBounds: Sendable, Hashable {
    let minLatitude: Double
    let maxLatitude: Double
    let minLongitude: Double
    let maxLongitude: Double

    func contains(_ coordinate: Coordinate) -> Bool {
        (minLatitude ... maxLatitude).contains(coordinate.latitude)
            && (minLongitude ... maxLongitude).contains(coordinate.longitude)
    }
}

nonisolated struct Region: Sendable, Hashable {
    let id: Int
    let streetFile: String
    let timeZone: TimeZone
    let bounds: RegionBounds
    let areas: [Area]
}

nonisolated enum RegionCatalog {
    static let legacyRegionID = 1
}

nonisolated enum RideEvidence: Int, Sendable, CaseIterable {
    case unknown = 0
    case walking = 1
    case ride = 2
    case imported = 3
    case automotive = 4
    case cycling = 5

    var isRide: Bool { self == .ride || self == .automotive || self == .cycling }
}

nonisolated struct WalkedPointSnapshot: Sendable, Equatable {
    var coordinate: Coordinate
    var recordedAt: Date
    var id = UUID()
    var ride: RideEvidence = .unknown

    static func sortsBefore(_ lhs: WalkedPointSnapshot, _ rhs: WalkedPointSnapshot) -> Bool {
        lhs.recordedAt != rhs.recordedAt ? lhs.recordedAt < rhs.recordedAt : lhs.id < rhs.id
    }
}

nonisolated enum StreetsWalkedViewModel {
    static let walkGapSeconds: TimeInterval = 20 * 60
    static let walkGapMeters: Double = 250
}

nonisolated enum CoreMotionActivityProvider {
    static let historyWindow: TimeInterval = 7 * 24 * 60 * 60
}

nonisolated enum WalkedPassKind: Equatable {
    case incremental
    case rebuild
    case backfill
}
