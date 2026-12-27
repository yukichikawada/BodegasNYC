#if DEBUG
import Foundation

// Neighborhoods for `BodegasNYCUITests` and captures (#297): the walks and the
// ledger of the two seeds of `-UITestMilestoneCard` that have any.
nonisolated extension UITestFixtures {
    /// The others' walks would earn tiers of neighborhoods those suites say
    /// nothing about.
    static var hidesNeighborhoods: Bool {
        isEnabled && milestoneCardSeed != .neighborhood && milestoneCardSeed != .neighborhoods
    }

    private struct SeededNeighborhood {
        let code: String
        /// How many of its blocks are walked.
        let blocks: Int
        /// Its kept tiers and their days, the last one new when `isNew`.
        var tiers: [(id: String, day: Int)] = []
        var isNew = false
    }

    /// In the order they are walked, so the last one's borough comes first.
    private static var seededNeighborhoods: [SeededNeighborhood] {
        guard milestoneCardSeed == .neighborhoods else {
            // Half of Greenwich Village: 120 of 203.
            return [SeededNeighborhood(
                code: "MN0202", blocks: 120, tiers: [("25", 20261114), ("50", 20261121)], isNew: true
            )]
        }
        return [
            // Annadale, the most blocks there are, and no tier yet.
            SeededNeighborhood(code: "SI0304", blocks: 200),
            // Stuyvesant Town, finished: the fewest, and all of them walked.
            SeededNeighborhood(
                code: "MN0601", blocks: 114,
                tiers: [("25", 20261102), ("50", 20261104), ("75", 20261107), ("finished", 20261112)], isNew: true
            ),
            // The Upper East Side, in four parts.
            SeededNeighborhood(code: "MN0801", blocks: 40),
            SeededNeighborhood(code: "MN0202", blocks: 120, tiers: [("25", 20261114), ("50", 20261118)], isNew: true),
            // Sunset Park (East), finished, with fewer blocks walked now.
            SeededNeighborhood(
                code: "BK1201", blocks: 100,
                tiers: [("25", 20261020), ("50", 20261024), ("75", 20261025), ("finished", 20261030)]
            ),
            // Prospect Heights: a quarter, a small one.
            SeededNeighborhood(code: "BK0801", blocks: 40, tiers: [("25", 20261119)])
        ]
    }

    static func neighborhoodBlocks(grid: StreetGrid) -> [Int] {
        guard let neighborhoods = NeighborhoodBlocks(Region.newYorkCity.neighborhoods, grid: grid) else { return [] }
        let segments = neighborhoods.segments(in: grid)
        return seededNeighborhoods.flatMap { seed -> [Int] in
            guard let position = neighborhoods.neighborhoods.position(of: seed.code) else { return [] }
            let all = segments[position].map(Int.init)
            // All of one takes its shortest and longest blocks too.
            let blocks = seed.blocks >= all.count ? all : all.filter { (50 ... 400).contains(grid.length(of: $0)) }
            return Array(blocks.prefix(seed.blocks))
        }
    }

    /// `.neighborhood` over `.neighborhoods`' walks (`-UITestMilestoneCardOnReturn`)
    /// has the same tiers, half of Greenwich Village the one new.
    static func neighborhoodEntries(for seed: MilestoneCardSeed?) -> [MilestoneEntry] {
        guard seed == milestoneCardSeed || milestoneCardSeed == .neighborhoods else { return [] }
        // What the walks on Staten Island earn besides, seen already, so the
        // medal's fan is neighborhoods alone.
        let others = milestoneCardSeed == .neighborhoods ? ["first.counted.1.5", "coverage.1.5.1"].map {
            MilestoneEntry(
                id: $0, earnedDay: 20261001, recordedAt: WalkedDayKey(value: 20261001).noon(in: .gmt), seen: true,
                celebrated: true
            )
        } : []
        return others + seededNeighborhoods.flatMap { neighborhood in
            neighborhood.tiers.enumerated().map { index, tier in
                let isNew = neighborhood.isNew && index == neighborhood.tiers.count - 1
                    && (seed == .neighborhoods || neighborhood.code == "MN0202")
                return MilestoneEntry(
                    id: "neighborhood.1.\(neighborhood.code).\(tier.id)", earnedDay: tier.day,
                    recordedAt: WalkedDayKey(value: tier.day).noon(in: .gmt), seen: !isNew, celebrated: !isNew
                )
            }
        }
    }
}
#endif
