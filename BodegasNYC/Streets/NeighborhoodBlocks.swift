import Foundation

/// A region's neighborhoods over the street grid they were made with: what
/// milestones count walked blocks by (#297).
nonisolated struct NeighborhoodBlocks: Sendable {
    let neighborhoods: Neighborhoods
    private let index: Neighborhoods.SegmentIndex
    /// The same by block id, which walked blocks are known by: every pass
    /// that adds one counts them all again.
    private let positions: [UInt32: UInt8]

    /// `nil` without neighborhoods, or when they were made with another
    /// street file than `grid`'s.
    init?(_ neighborhoods: Neighborhoods?, grid: StreetGrid) {
        guard let neighborhoods, let index = neighborhoods.index(for: grid) else { return nil }
        self.neighborhoods = neighborhoods
        self.index = index
        var positions: [UInt32: UInt8] = [:]
        positions.reserveCapacity(grid.segmentCount)
        for segment in 0 ..< grid.segmentCount {
            guard let position = index.neighborhood(ofSegment: segment) else { continue }
            positions[grid.physicalIDs[segment]] = UInt8(position) // at most 254: the file has a byte a block
        }
        self.positions = positions
    }

    /// The code of the neighborhood that holds the grid's block `segment`.
    func code(ofSegment segment: Int) -> String? {
        index.neighborhood(ofSegment: segment).map { neighborhoods.all[$0].code }
    }

    /// Whether the grid's block `segment` is in the neighborhood at
    /// `position` (`Neighborhoods.position(of:)`).
    func holds(segment: Int, at position: Int) -> Bool { index.neighborhood(ofSegment: segment) == position }

    /// The position in `neighborhoods.all` of the one that holds block `id`.
    func position(ofBlock id: UInt32) -> Int? { positions[id].map(Int.init) }

    /// The grid's blocks in each neighborhood, by its position in
    /// `neighborhoods.all`: what its badge draws (#297 PR 2).
    func segments(in grid: StreetGrid) -> [[Int32]] {
        var segments = neighborhoods.all.map { neighborhood in
            var blocks: [Int32] = []
            blocks.reserveCapacity(neighborhood.blockCount)
            return blocks
        }
        for segment in 0 ..< grid.segmentCount {
            if let position = index.neighborhood(ofSegment: segment) { segments[position].append(Int32(segment)) }
        }
        return segments
    }

    /// Every neighborhood's share of its blocks, `walked` being the walked
    /// ones' ids.
    func shares(walked: Set<UInt32>) -> [String: MilestoneMeasures.Share] {
        var counts = [Int](repeating: 0, count: neighborhoods.all.count)
        for id in walked {
            if let position = positions[id] { counts[Int(position)] += 1 }
        }
        return Dictionary(uniqueKeysWithValues: zip(neighborhoods.all, counts).map { neighborhood, count in
            (neighborhood.code, .init(count: count, total: neighborhood.blockCount))
        })
    }
}
