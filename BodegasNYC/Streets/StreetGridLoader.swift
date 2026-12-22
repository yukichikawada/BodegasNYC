import Foundation
import Synchronization

/// The bundled street grids, each parsed once per process and shared (#177
/// PR 2, eng Architecture 3; one per region since #249). `BlockMatchingActor`
/// and the Shared Walk sheet both load through `shared`, so a file is parsed
/// once, and neither needs the Streets Walked store: a shared walk opens
/// even when the store's container failed and `AppDelegate` has no view
/// model.
///
/// A success is kept for the life of the process; a failure is not, so the
/// sheet's Retry loads again. Call it off the main actor: the first load
/// parses the whole file.
nonisolated final class StreetGridLoader: Sendable {
    static let shared = StreetGridLoader()

    /// A region id the catalog does not hold.
    nonisolated enum LoaderError: Error, Equatable {
        case unknownRegion(Int)
    }

    private let load: @Sendable (Int) throws -> StreetGrid
    private let state = Mutex<[Int: StreetGrid]>([:])
    private let loadCounts = Mutex<[Int: Int]>([:])

    /// - Parameter load: parses one region's grid by its id; by default the
    ///   shipped catalog's file for it.
    init(load: @escaping @Sendable (Int) throws -> StreetGrid = StreetGridLoader.bundled) {
        self.load = load
    }

    /// The shipped catalog's street file for `regionID`.
    @Sendable static func bundled(_ regionID: Int) throws -> StreetGrid {
        guard let region = RegionCatalog.shipped.region(id: regionID) else {
            throw LoaderError.unknownRegion(regionID)
        }
        return try StreetGrid.load(region)
    }

    /// `regionID`'s grid, parsing it on the first call (callers wait on one
    /// parse).
    func grid(for regionID: Int) throws -> StreetGrid {
        try state.withLock { cache in
            if let cached = cache[regionID] { return cached }
            loadCounts.withLock { $0[regionID, default: 0] += 1 }
            let grid = try load(regionID)
            cache[regionID] = grid
            return grid
        }
    }

    /// `regionID`'s grid if it is already parsed, never parsing it: safe on
    /// the main actor (#251 PR C, the share form's place name).
    func loadedGrid(for regionID: Int) -> StreetGrid? {
        state.withLock { $0[regionID] }
    }

    /// Lets go of `regionID`'s grid; the next `grid(for:)` parses it again.
    func forget(_ regionID: Int) {
        state.withLock { $0[regionID] = nil }
    }

    /// Parses attempted so far for `regionID` (tests).
    func loads(for regionID: Int) -> Int { loadCounts.withLock { $0[regionID] ?? 0 } }

    /// Parses attempted so far, every region (tests).
    var loads: Int { loadCounts.withLock { $0.values.reduce(0, +) } }
}
