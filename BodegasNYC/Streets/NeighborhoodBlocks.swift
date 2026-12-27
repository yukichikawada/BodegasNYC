import Foundation

/// A region's neighborhoods over the street grid they were made with: what
/// milestones count walked blocks by (#297).
nonisolated struct NeighborhoodBlocks: Sendable {
    let neighborhoods: Neighborhoods
    private let index: Neighborhoods.SegmentIndex

    /// `nil` without neighborhoods, or when they were made with another
    /// street file than `grid`'s.
    init?(_ neighborhoods: Neighborhoods?, grid: StreetGrid) {
        guard let neighborhoods, let index = neighborhoods.index(for: grid) else { return nil }
        self.neighborhoods = neighborhoods
        self.index = index
    }

    /// The code of the neighborhood that holds the grid's block `segment`.
    func code(ofSegment segment: Int) -> String? {
        index.neighborhood(ofSegment: segment).map { neighborhoods.all[$0].code }
    }

    /// Whether the grid's block `segment` is in the neighborhood at
    /// `position` (`Neighborhoods.position(of:)`).
    func holds(segment: Int, at position: Int) -> Bool { index.neighborhood(ofSegment: segment) == position }

    /// Every neighborhood's share of its blocks, `walked` being the walked
    /// ones' ids.
    func shares(walked: Set<UInt32>, grid: StreetGrid) -> [String: MilestoneMeasures.Share] {
        var counts = [Int](repeating: 0, count: neighborhoods.all.count)
        for id in walked {
            guard let segment = grid.index(ofPhysicalID: id),
                  let position = index.neighborhood(ofSegment: segment) else { continue }
            counts[position] += 1
        }
        return Dictionary(uniqueKeysWithValues: zip(neighborhoods.all, counts).map { neighborhood, count in
            (neighborhood.code, .init(count: count, total: neighborhood.blockCount))
        })
    }
}
