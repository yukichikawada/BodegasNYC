//
//  NeighborhoodMilestoneCatalogTests.swift
//  BodegasNYCTests
//
//  Neighborhood milestones in the catalog (#297 PR 1): their ids, sizes and
//  thresholds, that no other milestone's id moved, and what is next.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct NeighborhoodMilestoneCatalogTests {
    private typealias M = MilestoneFixtures
    private typealias N = NeighborhoodFixtures

    /// 204 blocks of Manhattan, ids from 1, and 20 more outside the neighborhood.
    private static let grid = StreetGrid(segments: M.blocks(1, 224, area: .manhattan))
    private static let neighborhoods = N.neighborhoods([N.village: 1 ... 204], grid: grid)

    private static func measures(walked: Int, driven: [UInt32: UInt16] = [:]) -> MilestoneMeasures {
        let masks = M.masks(UInt32(1) ..< UInt32(1 + walked), M.justWalked)
        return MilestoneMeasures(
            summary: WalkedSummary(masks: masks, driven: driven, grid: grid, region: .newYorkCity),
            driven: driven, neighborhoods: NeighborhoodBlocks(neighborhoods, grid: grid), grid: grid,
            region: .newYorkCity
        )
    }

    /// protects=the ids the ledger keeps, built from the city's code, each resolving with no file; the family and
    /// criterion 4's sizes, with 25 and 75 small though a borough's are big; fails_when=an id's form, the family or
    /// a size changes, or a tier the app has not got resolves; no_claim=that the code is one the city has.
    @Test func idsAndSizes() throws {
        let four = MilestoneCatalog.neighborhood(N.subject("MN0201"))
        #expect(four.map(\.id) == [
            "neighborhood.1.MN0201.25", "neighborhood.1.MN0201.50", "neighborhood.1.MN0201.75",
            "neighborhood.1.MN0201.finished"
        ])
        #expect(four.map(\.size) == [.small, .big, .small, .big])
        #expect(four.allSatisfy { $0.family == .neighborhood && $0.family.rawValue == "neighborhood" })
        for milestone in four { #expect(MilestoneCatalog.milestone(id: milestone.id) == milestone) }
        for id in [
            "neighborhood.1.MN0201.95", "neighborhood.1.MN0201.100", "neighborhood.1.MN0201", "neighborhood.2.MN0201.25",
            "neighborhood.1.MN0201.25.x", "neighborhood.1.MN0201.025", "neighborhood.9.MN0201.25"
        ] { #expect(MilestoneCatalog.milestone(id: id) == nil, "\(id)") }
    }

    /// protects=criterion 3 to the block: of 204, 25 at 51 walked, 50 at 102, 75 at 153, finished at 194, and none a
    /// block before; blocks driven or outside it count for nothing; fails_when=a share rounds up, finished asks for
    /// every block, or another block counts; no_claim=which blocks a walk credits.
    @Test func thresholdsAreExact() {
        let four = MilestoneCatalog.neighborhood(N.subject())
        let driven = M.masks(UInt32(1) ... 224)
        for (index, count) in [51, 102, 153, 194].enumerated() {
            for (walked, reached) in [(count - 1, index), (count, index + 1)] {
                let measures = Self.measures(walked: walked, driven: driven)
                #expect(measures.share(of: N.subject()) == .init(count: walked, total: 204))
                #expect(four.filter { $0.isReached(in: measures) }.count == reached, "\(walked) walked")
            }
        }
        #expect(Self.measures(walked: 224).share(of: N.subject()) == .init(count: 204, total: 204))
        #expect(Self.measures(walked: 224).share(of: N.subject(N.westVillage)).total == 0)
    }

    /// protects=DS11 for every shipped neighborhood: one block short of a tier, the percent on screen is still under
    /// that tier's number; fails_when=a percent is rounded to the nearest; no_claim=the borough rows.
    @Test func thePercentNeverRunsAheadOfTheTier() throws {
        let neighborhoods = try #require(Region.newYorkCity.neighborhoods)
        for total in Set(neighborhoods.all.map(\.blockCount)) {
            for tier in MilestoneTiers.neighborhoodPercents + [MilestoneTiers.neighborhoodFinishPercent] {
                let target = MilestoneMeasures.Share(total: total).target(percent: tier)
                #expect(AreaProgress.percent(walked: target - 1, total: total) == .whole(tier - 1), "\(tier) of \(total)")
                guard case .whole(let shown) = AreaProgress.percent(walked: target, total: total) else {
                    Issue.record("\(tier) of \(total) shows no whole percent")
                    continue
                }
                #expect(shown >= tier, "\(tier) of \(total)")
            }
        }
    }

    /// protects=criterion 10: with the shipped neighborhoods, the shipped catalog is exactly the 150 ids it had
    /// before them, frozen here as text, plus 788 of the `neighborhood` family, all unique; fails_when=an id's form
    /// changes, one is lost, or another family gains one; no_claim=ids of regions added later.
    @Test func noOtherIDMoved() throws {
        var ids = MilestoneCatalog.anywhere.map(\.id)
        for region in RegionCatalog.shipped.regions {
            let routes = try StreetGridLoader.shared.grid(for: region.id).routes
            ids += MilestoneCatalog.milestones(in: region, routes: routes, neighborhoods: region.neighborhoods).map(\.id)
        }
        let before = Set(Self.idsBefore.split(whereSeparator: \.isWhitespace).map(String.init))
        #expect(before.count == 150 && Set(ids).count == ids.count)
        let added = ids.filter { !before.contains($0) }
        #expect(before.subtracting(ids).isEmpty, "\(before.subtracting(ids).sorted())")
        #expect(added.count == 788 && added.allSatisfy { $0.hasPrefix("neighborhood.1.") })
    }

    private static let idsBefore = """
        first.walked first.driven first.freeway
        first.counted.1.all coverage.1.all.1 coverage.1.all.5 coverage.1.all.10 coverage.1.all.25
        coverage.1.all.50 coverage.1.all.75 coverage.1.all.100
        first.counted.1.1 coverage.1.1.1 coverage.1.1.5 coverage.1.1.10 coverage.1.1.25 coverage.1.1.50
        coverage.1.1.75 coverage.1.1.100
        first.counted.1.2 coverage.1.2.1 coverage.1.2.5 coverage.1.2.10 coverage.1.2.25 coverage.1.2.50
        coverage.1.2.75 coverage.1.2.100
        first.counted.1.3 coverage.1.3.1 coverage.1.3.5 coverage.1.3.10 coverage.1.3.25 coverage.1.3.50
        coverage.1.3.75 coverage.1.3.100
        first.counted.1.4 coverage.1.4.1 coverage.1.4.5 coverage.1.4.10 coverage.1.4.25 coverage.1.4.50
        coverage.1.4.75 coverage.1.4.100
        first.counted.1.5 coverage.1.5.1 coverage.1.5.5 coverage.1.5.10 coverage.1.5.25 coverage.1.5.50
        coverage.1.5.75 coverage.1.5.100
        blocks.1.100 blocks.1.500 blocks.1.1000 blocks.1.5000 blocks.1.10000
        first.counted.2.all coverage.2.all.1 coverage.2.all.5 coverage.2.all.10 coverage.2.all.25
        coverage.2.all.50 coverage.2.all.75 coverage.2.all.100
        first.counted.2.1 coverage.2.1.1 coverage.2.1.5 coverage.2.1.10 coverage.2.1.25 coverage.2.1.50
        coverage.2.1.75 coverage.2.1.100
        miles.2.10 miles.2.50 miles.2.100 miles.2.250 miles.2.500 miles.2.1000
        freeway.2.2 freeway.2.5 freeway.2.10 freeway.2.14 freeway.2.47 freeway.2.57 freeway.2.60
        freeway.2.71 freeway.2.91 freeway.2.101 freeway.2.103 freeway.2.105 freeway.2.110 freeway.2.118
        freeway.2.134 freeway.2.170 freeway.2.210 freeway.2.405 freeway.2.605 freeway.2.710
        first.counted.3.all coverage.3.all.1 coverage.3.all.5 coverage.3.all.10 coverage.3.all.25
        coverage.3.all.50 coverage.3.all.75 coverage.3.all.100
        first.counted.3.1 coverage.3.1.1 coverage.3.1.5 coverage.3.1.10 coverage.3.1.25 coverage.3.1.50
        coverage.3.1.75 coverage.3.1.100
        first.counted.3.2 coverage.3.2.1 coverage.3.2.5 coverage.3.2.10 coverage.3.2.25 coverage.3.2.50
        coverage.3.2.75 coverage.3.2.100
        miles.3.10 miles.3.50 miles.3.100 miles.3.250 miles.3.500 miles.3.1000
        freeway.3.1 freeway.3.4 freeway.3.13 freeway.3.17 freeway.3.24 freeway.3.80 freeway.3.84
        freeway.3.85 freeway.3.87 freeway.3.92 freeway.3.101 freeway.3.160 freeway.3.205 freeway.3.237
        freeway.3.238 freeway.3.242 freeway.3.280 freeway.3.380 freeway.3.580 freeway.3.680 freeway.3.880
        freeway.3.980
        """

    /// protects=criterion 12: a neighborhood is under way from its first walked block and not at none, always toward
    /// its first tier not earned, finished being 95 percent of it; fails_when=all 197 are listed at zero, or the step
    /// after 75 asks for every block; no_claim=how many a screen shows.
    @Test func nextUpStartsWithTheFirstBlock() throws {
        let milestones = MilestoneCatalog.milestones(in: .newYorkCity, routes: [], neighborhoods: Self.neighborhoods)
        func step(_ walked: Int, _ earned: Set<String> = []) -> MilestoneStep? {
            MilestoneStep.next(among: milestones, measures: Self.measures(walked: walked), earned: earned)
                .first { $0.milestone.family == .neighborhood }
        }
        #expect(step(0) == nil)
        let first = try #require(step(1))
        #expect(first.id == N.id("25") && first.current == 1 && first.target == 51)
        let last = try #require(step(160, [N.id("25"), N.id("50"), N.id("75")]))
        #expect(last.id == N.id("finished") && last.target == 194)
        #expect(step(204, Set(MilestoneCatalog.neighborhood(N.subject()).map(\.id))) == nil)
    }
}
