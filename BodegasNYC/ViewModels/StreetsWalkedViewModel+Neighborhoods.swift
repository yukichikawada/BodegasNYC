import Foundation

/// What the Neighborhoods screen has been handed (#297 PR 2).
struct NeighborhoodsRecord {
    /// Names and outlines, read off the main actor once.
    var all: Neighborhoods?
    var outlines: NeighborhoodOutlines?
    /// The last count's streets, kept while a newer one is made ready.
    var streets: NeighborhoodStreets?
}

// The Neighborhoods screen, its row in Your Blocks and one neighborhood's own
// screen (#297 PR 2). Showing them marks nothing seen, as with the record.
extension StreetsWalkedViewModel {
    /// The region with neighborhoods: New York City, whichever is active.
    var neighborhoodsRegion: Region? {
        guard matcher.milestones?.listsNeighborhoods == true else { return nil }
        return matcher.catalog.regions.first { $0.neighborhoodFile != nil }
    }

    /// `nil` with no such region.
    var neighborhoodsInput: NeighborhoodsInput? {
        guard let region = neighborhoodsRegion else { return nil }
        let count = regionCounts[region.id] ?? RegionCount()
        var phase: YourBlocksContent.Phase? = YourBlocksContent.phase(
            countState: count.state, hasCounted: count.hasCounted, progress: count.progress
        )
        // Not on screen and nothing asked for it: not a count in progress.
        if phase == .counting, region != self.region { phase = nil }
        return NeighborhoodsInput(
            region: region,
            snapshot: milestoneRecord.snapshot,
            phase: phase,
            all: milestoneRecord.neighborhoods.all,
            latest: milestoneRecord.neighborhoods.streets?.latest ?? [:]
        )
    }

    var neighborhoodsRow: NeighborhoodsContent.Row? { neighborhoodsInput.flatMap(NeighborhoodsContent.row) }

    /// Moves when the region is counted again: what is drawn is asked for then.
    var neighborhoodsVersion: Int? { neighborhoodsRegion.flatMap { regionCounts[$0.id]?.runsVersion } }

    /// The names and outlines, then the last count's streets, both made off
    /// the main actor. Asked for when Your Blocks' row comes on screen, so
    /// the screen has them when it opens.
    func loadNeighborhoods() async {
        guard let region = neighborhoodsRegion else { return }
        if milestoneRecord.neighborhoods.all == nil {
            let read = await Self.readNeighborhoods(of: region)
            milestoneRecord.neighborhoods.outlines = read?.outlines
            milestoneRecord.neighborhoods.all = read?.all
        }
        let generation = matcher.generation
        guard let streets = await matcher.neighborhoodStreets(regionID: region.id),
              matcher.generation == generation else { return }
        if milestoneRecord.neighborhoods.streets?.runsVersion != streets.runsVersion {
            milestoneRecord.neighborhoods.streets = streets
        }
    }

    @concurrent
    private nonisolated static func readNeighborhoods(of region: Region) async
        -> (all: Neighborhoods, outlines: NeighborhoodOutlines)? {
        region.neighborhoods.map { ($0, NeighborhoodOutlines($0)) }
    }
}
