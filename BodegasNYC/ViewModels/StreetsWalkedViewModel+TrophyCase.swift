import Foundation

/// What the trophy case's place badges are drawn from (#323).
struct PlacesRecord {
    /// Every place's; `nil` until they are read, and when the file is refused.
    var outlines: PlaceBadgeOutlines?
    /// By region, the last count's, kept while a newer one is made ready.
    var streets: [Int: PlaceStreets] = [:]
}

// The trophy case (#323 PR 1), which See All in Your Blocks opens. Showing it
// marks nothing seen, as with the record.
extension StreetsWalkedViewModel {
    var trophyCase: TrophyCaseContent {
        TrophyCaseContent(
            milestones, snapshot: milestoneRecord.snapshot,
            neighborhoods: neighborhoodsRegion.flatMap { region in
                neighborhoodsRow.map { TrophyCaseContent.Neighborhoods(region: region.id, row: $0) }
            },
            phase: yourBlocks.phase, lastActive: region, catalog: matcher.catalog
        )
    }

    /// One milestone's own screen (#323 PR 2).
    func milestoneDetail(_ ladder: MilestoneLadder) -> MilestoneDetailContent? {
        MilestoneDetailContent(ladder, in: milestones, snapshot: milestoneRecord.snapshot, catalog: matcher.catalog)
    }

    /// When this changes, the streets are asked for again
    /// (`loadTrophyCase`): a region was counted again, or judged for the first
    /// time (`NeighborhoodsLoad`).
    struct TrophyCaseLoad: Hashable {
        let versions: [Int: Int]
        let judged: Set<Int>
    }

    var trophyCaseLoad: TrophyCaseLoad {
        TrophyCaseLoad(
            versions: regionCounts.compactMapValues(\.runsVersion),
            judged: Set(milestoneRecord.snapshot?.regions.keys.map(\.self) ?? [])
        )
    }

    /// The outlines, then each judged region's streets, all made off the main
    /// actor. Asked for when See All comes on screen, so the trophy case has
    /// them when it opens.
    func loadTrophyCase() async {
        if milestoneRecord.places.outlines == nil {
            milestoneRecord.places.outlines = await PlaceBadgeOutlines.load()
        }
        let generation = matcher.generation
        for id in trophyCaseLoad.judged.sorted() {
            let streets = await matcher.placeStreets(regionID: id)
            guard matcher.generation == generation, !Task.isCancelled else { return }
            if let streets, milestoneRecord.places.streets[id]?.runsVersion != streets.runsVersion {
                milestoneRecord.places.streets[id] = streets
            }
        }
    }
}
