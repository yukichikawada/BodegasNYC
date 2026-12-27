import Foundation

/// What the Neighborhoods screen draws its badges and maps from (#297 PR 2,
/// eng E6): the region's streets, shared and never copied, which of them each
/// neighborhood holds, and which are walked. The matching actor hands it over
/// once per count; the pictures are made from it off the main actor.
nonisolated struct NeighborhoodStreets: Sendable {
    /// The count it was made at (`WalkedSummary.runsVersion`).
    let runsVersion: Int
    /// The last day a block of each neighborhood was walked for the first
    /// time, by its code. Empty when the day rows cannot say.
    let latest: [String: WalkedDayKey]
    private let neighborhoods: Neighborhoods
    private let grid: StreetGrid
    private let segments: [[Int32]]
    private let walked: Set<UInt32>

    /// `earlier` is of the same street file: its blocks are taken over.
    init(
        _ blocks: NeighborhoodBlocks, grid: StreetGrid, summary: WalkedSummary, days: WalkedDayRows?,
        earlier: NeighborhoodStreets? = nil
    ) {
        runsVersion = summary.runsVersion
        neighborhoods = blocks.neighborhoods
        self.grid = grid
        segments = earlier?.segments ?? blocks.segments(in: grid)
        walked = summary.walkedIDs
        latest = days.map { Self.latest($0, blocks: blocks) } ?? [:]
    }

    /// The streets of the neighborhoods with `codes`, walked or not.
    func lines(of codes: some Sequence<String>, walked isWalked: Bool) -> [[Coordinate]] {
        codes.compactMap { neighborhoods.position(of: $0) }.flatMap { position in
            segments[position].lazy.map(Int.init)
                .filter { walked.contains(grid.physicalIDs[$0]) == isWalked }
                .map { grid.polyline(for: $0) }
        }
    }

    private static func latest(_ rows: WalkedDayRows, blocks: NeighborhoodBlocks) -> [String: WalkedDayKey] {
        var masks: [UInt32: UInt16] = [:]
        var latest: [Int: WalkedDayKey] = [:]
        for day in rows.masks.keys.sorted() {
            for (id, mask) in rows.masks[day] ?? [:] {
                let before = masks[id] ?? 0
                guard !BlockMatcher.isWalked(mask: before) else { continue }
                masks[id] = before | mask
                if BlockMatcher.isWalked(mask: before | mask), let position = blocks.position(ofBlock: id) {
                    latest[position] = day
                }
            }
        }
        return Dictionary(uniqueKeysWithValues: latest.map { (blocks.neighborhoods.all[$0].code, $1) })
    }
}

extension BlockMatchingActor {
    /// `regionID`'s neighborhood streets as last counted, after any pass
    /// already queued. From what the milestones hold, so nothing is counted
    /// or parsed again: `nil` before the region's first count, and with no
    /// sidecar for its street file. The day rows are read once per count and
    /// not kept, as for a milestone newly reached.
    func neighborhoodStreets(regionID: Int) async -> NeighborhoodStreets? {
        await enqueue { actor in
            guard let store = actor.stores[regionID], let state = actor.milestoneCache.regions[regionID],
                  let blocks = state.neighborhoods, let summary = try? store.summary() else { return nil }
            if let made = state.streets, made.runsVersion == summary.runsVersion { return made }
            let streets = NeighborhoodStreets(
                blocks, grid: store.grid, summary: summary, days: (try? store.dayRows())?[.walking],
                earlier: state.streets
            )
            actor.milestoneCache.regions[regionID]?.streets = streets
            return streets
        }
    }
}
