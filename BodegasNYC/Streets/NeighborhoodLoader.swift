import Foundation
import Synchronization

/// The bundled neighborhoods, each region's sidecar read once per process and
/// shared (#297), as `StreetGridLoader` does the street files. Naming a
/// neighborhood goes through here and needs no street grid (eng E1), so an
/// earned one has its name whichever region is on screen.
///
/// A refused or missing sidecar is kept too: the bundle does not change while
/// the app runs. The first call reads the whole file. The matching actor
/// makes it, off the main actor, before a screen has a neighborhood to name.
nonisolated final class NeighborhoodLoader: Sendable {
    static let shared = NeighborhoodLoader()

    private struct Key: Hashable {
        let region: Int
        let file: String
    }

    private let read: @Sendable (Region) -> Neighborhoods?
    private let state = Mutex<[Key: Neighborhoods?]>([:])

    init(read: @escaping @Sendable (Region) -> Neighborhoods? = { Neighborhoods.read($0) }) {
        self.read = read
    }

    /// `region`'s, or `nil` when it has none or its sidecar is refused.
    func neighborhoods(of region: Region) -> Neighborhoods? {
        guard let file = region.neighborhoodFile else { return nil }
        let key = Key(region: region.id, file: file)
        return state.withLock { cache in
            if let cached = cache[key] { return cached }
            let neighborhoods = read(region)
            cache[key] = .some(neighborhoods)
            return neighborhoods
        }
    }
}

nonisolated extension Region {
    /// Its bundled neighborhoods (`NeighborhoodLoader.shared`).
    var neighborhoods: Neighborhoods? { NeighborhoodLoader.shared.neighborhoods(of: self) }
}

nonisolated extension MilestoneSubject {
    /// False for a neighborhood whose name cannot be read: its earned
    /// milestones stay in the ledger and are not shown (#297 E4).
    func isNamed(in catalog: RegionCatalog) -> Bool {
        guard case .neighborhood(let region, let code) = self else { return true }
        return catalog.region(id: region)?.neighborhoods?.neighborhood(code: code) != nil
    }
}
