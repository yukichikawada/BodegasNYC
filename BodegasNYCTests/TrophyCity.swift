//
//  TrophyCity.swift
//  BodegasNYCTests
//
//  The three shipped regions with chosen blocks walked and driven, for the
//  trophy case's pictures and timings (#323 PR 1). Made up: no walk of
//  anyone's.
//

import Foundation

@testable import BodegasNYC

@MainActor
struct TrophyCity {
    let outlines: PlaceBadgeOutlines
    let snapshot: MilestoneSnapshot
    let streets: [Int: PlaceStreets]
    let counts: [Int: WalkedSummary]

    /// `walked` and `driven` are how many street blocks of each region, by its
    /// areas' codes, from the file's first on; `earned` the ids kept.
    init?(
        walked: [Int: [UInt8: Int]], driven: [Int: [UInt8: Int]] = [:], routes: [Int: [UInt16: Int]] = [:],
        earned: [String], version: Int = 0
    ) throws {
        guard let read = PlaceOutlines.read() else { return nil }
        outlines = PlaceBadgeOutlines(read)
        var streets: [Int: PlaceStreets] = [:], counts: [Int: WalkedSummary] = [:]
        var snapshot = MilestoneSnapshot(earned: earned.enumerated().compactMap { index, id in
            MilestoneCatalog.milestone(id: id).map {
                EarnedMilestone(milestone: $0, entry: MilestoneEntry(
                    id: id, earnedDay: 20261001 + index % 28, isDayKnown: true, recordedAt: Date(timeIntervalSince1970: 0)
                ))
            }
        })
        for region in RegionCatalog.shipped.regions where walked[region.id] != nil {
            let grid = try StreetGridLoader.shared.grid(for: region.id)
            var summary = WalkedSummary(
                masks: Self.masks(walked[region.id] ?? [:], in: grid), driven: Self.masks(driven[region.id] ?? [:], in: grid),
                grid: grid, region: region
            )
            summary.runsVersion = version
            var measures = MilestoneMeasures(
                summary: summary, walkedMillimeters: 112 * MilestoneTiers.millimetersPerMile, driven: [:], freeways: [],
                grid: grid, region: region
            )
            measures.routes = (routes[region.id] ?? [:]).mapValues { .init(count: $0, total: 100) }
            snapshot.regions[region.id] = .init(measures: measures)
            streets[region.id] = PlaceStreets(grid: grid, summary: summary)
            counts[region.id] = summary
        }
        self.snapshot = snapshot
        self.streets = streets
        self.counts = counts
    }

    private static func masks(_ blocks: [UInt8: Int], in grid: StreetGrid) -> [UInt32: UInt16] {
        var left = blocks
        var masks: [UInt32: UInt16] = [:]
        for index in grid.physicalIDs.indices where grid.roadClass(for: index) == StreetGrid.streetClass {
            let code = grid.areaCode(for: index)
            guard let more = left[code], more > 0 else { continue }
            left[code] = more - 1
            masks[grid.physicalIDs[index]] = 1_023
        }
        return masks
    }

    /// One whose counts are in, with nothing left to load.
    func viewModel() throws -> StreetsWalkedViewModel {
        let viewModel = try MilestoneFixtures.viewModel(
            try makeInMemoryModelContainer(), MilestoneBench(now: Date()).engine()
        )
        viewModel.milestoneRecord.snapshot = snapshot
        viewModel.milestoneRecord.places = PlacesRecord(outlines: outlines, streets: streets)
        for (id, summary) in counts {
            var count = RegionCount()
            count.apply(summary)
            count.hasCounted = true
            count.state = .ready
            viewModel.regionCounts[id] = count
        }
        return viewModel
    }

    /// Every badge there is: places dense and sparse, two finished, medals
    /// earned and not, freeways under way and earned, and the four firsts.
    static func everyBadge(version: Int = 0) throws -> TrophyCity? {
        func tiers(_ place: String, _ count: Int) -> [String] {
            MilestoneTiers.coveragePercents.prefix(count).map { "coverage.\(place).\($0)" }
        }
        return try TrophyCity(
            walked: [
                1: [1: 474, 2: 13_987, 3: 6_000, 4: 30_000, 5: 120], 2: [1: 1_800, 2: 300],
                3: [1: 2_400, 2: 900, 3: 3_000]
            ],
            driven: [2: [1: 700, 2: 9_000], 3: [1: 400, 3: 2_000]],
            routes: [2: [5: 12, 14: 97, 101: 3, 405: 48], 3: [80: 30, 280: 96]],
            earned: ["freeway.2.14", "freeway.3.280", "first.freeway", "first.driven", "first.counted.2.1", "first.walked"]
                + tiers("1.1", 2) + tiers("1.2", 7) + tiers("1.3", 4) + tiers("1.4", 5) + tiers("1.all", 4)
                + tiers("2.1", 3) + tiers("3.2", 7) + tiers("3.1", 3)
                + ["miles.2.10", "miles.2.50", "miles.2.100", "blocks.1.100", "blocks.1.500", "blocks.1.1000",
                   "blocks.1.5000", "blocks.1.10000"],
            version: version
        )
    }
}
