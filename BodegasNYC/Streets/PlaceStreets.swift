import Foundation

/// What a region's place badges draw their streets from (#323 eng E5, E6):
/// its walked and its driven street blocks by area, over the grid, which is
/// shared and never copied. The matching actor hands it over once per count,
/// as `NeighborhoodStreets`; the pictures are made from it off the main actor.
nonisolated struct PlaceStreets: Sendable {
    let regionID: Int
    /// The count it was made at (`WalkedSummary.runsVersion`).
    let runsVersion: Int
    private let grid: StreetGrid
    /// By area code, segments of the grid.
    private let walked: [UInt8: [Int32]]
    private let driven: [UInt8: [Int32]]

    init(grid: StreetGrid, summary: WalkedSummary) {
        regionID = grid.regionID
        runsVersion = summary.runsVersion
        self.grid = grid
        walked = Self.streets(summary.walkedIDs, in: grid)
        driven = Self.streets(summary.drivenIDs, in: grid)
    }

    var hasDriven: Bool { !driven.isEmpty }

    /// The walked or driven street blocks of `subject`, a region's total or
    /// one of its areas. A freeway is in no place's percent and in none of
    /// these.
    func lines(of subject: MilestoneSubject, _ mode: TravelMode) -> some Sequence<[Coordinate]> {
        let blocks = mode == .walking ? walked : driven
        let segments: [Int32] = switch subject {
        case .region(regionID): blocks.keys.sorted().flatMap { blocks[$0] ?? [] }
        case .area(regionID, let code): blocks[code] ?? []
        default: []
        }
        return segments.lazy.map { [grid] in grid.polyline(for: Int($0)) }
    }

    /// Asks only for the blocks in `ids`: a history has far fewer than its
    /// region.
    private static func streets(_ ids: Set<UInt32>, in grid: StreetGrid) -> [UInt8: [Int32]] {
        var streets: [UInt8: [Int32]] = [:]
        for id in ids {
            guard let segment = grid.index(ofPhysicalID: id),
                  grid.roadClass(for: segment) == StreetGrid.streetClass else { continue }
            streets[grid.areaCode(for: segment), default: []].append(Int32(segment))
        }
        return streets
    }
}

extension BlockMatchingActor {
    /// `regionID`'s place streets as last counted, after any pass already
    /// queued. From what the milestones hold, so nothing is counted or parsed
    /// again: `nil` before the region's milestones were first judged.
    func placeStreets(regionID: Int) async -> PlaceStreets? {
        await enqueue { actor in
            guard let store = actor.stores[regionID], let state = actor.milestoneCache.regions[regionID],
                  let summary = try? store.summary() else { return nil }
            if let made = state.placeStreets, made.runsVersion == summary.runsVersion { return made }
            let streets = PlaceStreets(grid: store.grid, summary: summary)
            actor.milestoneCache.regions[regionID]?.placeStreets = streets
            return streets
        }
    }
}
