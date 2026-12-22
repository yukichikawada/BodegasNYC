//
//  MilestoneCatalogTests.swift
//  BodegasNYCTests
//
//  The Milestones catalog (#280 spec "Catalog (v1)", eng E8) and each
//  family's threshold (acceptance criteria 1 and 2).
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct MilestoneCatalogTests {
    private typealias M = MilestoneFixtures

    private static func shipped() throws -> [Milestone] {
        try MilestoneCatalog.anywhere + RegionCatalog.shipped.regions.flatMap { region in
            MilestoneCatalog.milestones(in: region, routes: try StreetGridLoader.shared.grid(for: region.id).routes)
        }
    }

    /// protects=eng E8 and the spec's catalog table: from the shipped regions
    /// and their real street files come 77 coverage, 5 blocks, 12 miles, 14
    /// first and 42 whole-freeway milestones, every listed area, region total
    /// and route among them, with unique ids; fails_when=a listed area,
    /// region or route has none, an unlisted remainder gets one, a new
    /// region needs a second edit, or two share an id; no_claim=the tiers'
    /// spacing (the calibration run).
    @Test func everyRegionAreaAndRouteYieldsItsMilestones() throws {
        let all = try Self.shipped()
        let counts = Dictionary(grouping: all, by: \.family).mapValues(\.count)
        #expect(counts == [.coverage: 77, .blocks: 5, .miles: 12, .first: 14, .freeway: 42])
        #expect(Set(all.map(\.id)).count == all.count)

        let subjects = Dictionary(grouping: all, by: \.subject)
        for region in RegionCatalog.shipped.regions {
            #expect(subjects[.region(region.id)] != nil)
            for area in region.areas {
                let tiers = subjects[.area(region: region.id, code: area.code)]?.filter { $0.family == .coverage }
                #expect(tiers?.count == (area.isListed ? MilestoneTiers.coveragePercents.count : nil), "\(area.name)")
            }
            for route in try StreetGridLoader.shared.grid(for: region.id).routes {
                #expect(subjects[.route(region: region.id, id: route.id)]?.count == 1, "\(route.name)")
            }
        }
    }

    /// protects=ids are what the ledger keeps, so these never change, and
    /// each resolves back to its milestone without a street file; an area
    /// code that repeats across regions names two milestones; fails_when=the
    /// id format, a family's prefix or the resolver changes; no_claim=names
    /// on screen (PR 2).
    @Test func idsAreStableAndResolve() throws {
        let pinned: [(MilestoneSubject, MilestoneGoal, String)] = [
            (.area(region: 1, code: 3), .percent(25), "coverage.1.3.25"),
            (.area(region: 2, code: 1), .percent(25), "coverage.2.1.25"),
            (.region(3), .percent(100), "coverage.3.all.100"),
            (.region(1), .blocks(5_000), "blocks.1.5000"),
            (.region(2), .miles(50), "miles.2.50"),
            (.route(region: 2, id: 405), .freeway, "freeway.2.405"),
            (.routeDirection(region: 2, id: 405, direction: "north"), .freeway, "freeway.2.405.north"),
            (.area(region: 3, code: 2), .firstCounted, "first.counted.3.2"),
            (.anywhere, .firstWalked, "first.walked"),
            (.anywhere, .firstDriven, "first.driven"),
            (.anywhere, .firstFreeway, "first.freeway")
        ]
        for (subject, goal, id) in pinned {
            let milestone = Milestone(subject: subject, goal: goal)
            #expect(milestone.id == id)
            #expect(MilestoneCatalog.milestone(id: id) == milestone)
        }
        for milestone in try Self.shipped() {
            #expect(MilestoneCatalog.milestone(id: milestone.id) == milestone, "\(milestone.id)")
        }
    }

    /// protects=eng E3: an id this build does not know resolves to nothing
    /// (a dropped tier, an unlisted area, a region or family not in the
    /// catalog, malformed text); fails_when=one resolves, so it would be
    /// shown; no_claim=that the ledger keeps it (`MilestoneWriteTests`).
    @Test(arguments: [
        "coverage.1.3.33", "coverage.2.2.10", "coverage.9.all.10", "blocks.2.100", "miles.1.10", "freeway.1.405",
        "freeway.2.99999999", "freeway.2.405.north.x", "freeway.2.0405", "streak.1.7", "first.bodega", "", "."
    ])
    func unknownIDsResolveToNothing(_ id: String) {
        #expect(MilestoneCatalog.milestone(id: id) == nil)
    }

    /// protects=design DS2's big milestones: 10 percent, 1,000 blocks and 100
    /// miles and up, every freeway; the tiers below and the firsts are
    /// small; fails_when=a tier changes side; no_claim=what each size shows.
    @Test func sizesFollowTheDesign() throws {
        let sizes = Dictionary(grouping: try Self.shipped(), by: \.size).mapValues { Set($0.map(\.goal)) }
        #expect(sizes[.big] == [
            .percent(10), .percent(25), .percent(50), .percent(75), .percent(100), .blocks(1_000), .blocks(5_000),
            .blocks(10_000), .miles(100), .miles(250), .miles(500), .miles(1_000), .freeway
        ])
        #expect(sizes[.small] == [
            .percent(1), .percent(5), .blocks(100), .blocks(500), .miles(10), .miles(50),
            .firstCounted, .firstWalked, .firstDriven, .firstFreeway
        ])
        #expect(Milestone(subject: .routeDirection(region: 2, id: 5, direction: "north"), goal: .freeway).size == .big)
    }

    /// protects=direction milestones can be switched on later (#280 D5): a route with directions gains
    /// one milestone each and every id that existed without them is still
    /// there; fails_when=direction data renames or drops a milestone;
    /// no_claim=v1, which has none (`MilestoneFreewayTests`).
    @Test func directionsOnlyAddMilestones() {
        let without = MilestoneCatalog.milestones(in: .lancaster, routes: M.county.routes)
        let with = MilestoneCatalog.milestones(in: .lancaster, routes: M.county.routes, directions: M.twoWays)
        #expect(Set(with.map(\.id)).subtracting(without.map(\.id)) == ["freeway.2.405.north", "freeway.2.405.south"])
        #expect(Set(without.map(\.id)).isSubset(of: with.map(\.id)))
    }

    // MARK: Thresholds

    private func isReached(_ subject: MilestoneSubject, _ goal: MilestoneGoal, _ measures: MilestoneMeasures) -> Bool {
        Milestone(subject: subject, goal: goal).isReached(in: measures)
    }

    /// protects=AC 1 and 2 for coverage in New York: each tier of an area and
    /// of the city is earned at the first count of walked blocks whose share
    /// is the tier (`count * 100 >= tier * total`, 130 Manhattan blocks of
    /// 200, so most tiers fall between counts), not one block before, and a
    /// block at 5 of 10 tenths is no block; fails_when=a share rounds up, or
    /// reads another number than the row's; no_claim=which blocks a walk
    /// credits.
    @Test(arguments: MilestoneTiers.coveragePercents)
    func coverageIsEarnedAtTheTierAndNotABlockBefore(_ tier: Int) {
        let grid = StreetGrid(segments: M.blocks(1, 130, area: .manhattan) + M.blocks(501, 70, area: .brooklyn))
        func measures(_ count: Int) -> MilestoneMeasures {
            var masks = M.masks(UInt32(1) ..< UInt32(1 + count), M.justWalked)
            masks[UInt32(1 + count)] = M.notWalked
            return M.measures(walked: masks, grid: grid, region: .newYorkCity)
        }
        let manhattan = (tier * 130 + 99) / 100
        let area = MilestoneSubject.area(region: 1, code: 1)
        #expect(!isReached(area, .percent(tier), measures(manhattan - 1)))
        #expect(isReached(area, .percent(tier), measures(manhattan)))
        if tier < 100 { #expect(isReached(area, .percent(tier), measures(manhattan + 1))) }
        #expect(!isReached(.area(region: 1, code: 3), .percent(1), measures(130)))

        let city = tier * 2 // of 200
        guard city <= 130 else { return }
        #expect(!isReached(.region(1), .percent(tier), measures(city - 1)))
        #expect(isReached(.region(1), .percent(tier), measures(city)))
    }

    /// protects=AC 2 in a region that drives: a place counts blocks walked or
    /// driven, once each, a county street counts in the region's total only,
    /// and freeway blocks in no percentage; fails_when=a block done both ways
    /// counts twice, driving is left out, or a freeway moves a share;
    /// no_claim=New York (the test above).
    @Test func drivingRegionsCountWalkedOrDrivenOnce() {
        let measures = M.measures(
            walked: M.masks([1, 2, 101]),
            driven: M.masks([2, 3, 4]).merging(M.masks(1_000 ..< 1_020)) { $1 },
            grid: M.county, region: .lancaster
        )
        #expect(measures.share(of: .area(region: 2, code: 1)) == .init(count: 4, total: 40))
        #expect(measures.share(of: .region(2)) == .init(count: 5, total: 100))
        #expect(isReached(.region(2), .percent(5), measures))
        #expect(!isReached(.region(2), .percent(10), measures))
    }

    /// protects=AC 1 for blocks and miles: each tier is earned at its number
    /// and not one block or one millimetre before; fails_when=a comparison is
    /// off by one or a mile is not 1,609.344 m; no_claim=how metres are
    /// matched (#192).
    @Test func blocksAndMilesAreExact() {
        for tier in MilestoneTiers.blocks {
            var measures = MilestoneMeasures()
            for (offset, expected) in [(-1, false), (0, true), (1, true)] {
                measures.walkedBlocks = tier + offset
                #expect(isReached(.region(1), .blocks(tier), measures) == expected)
            }
        }
        for tier in MilestoneTiers.miles {
            let exact = Double(tier) * 1_609.344
            for (offset, expected) in [(-0.001, false), (0, true), (0.001, true)] {
                let measures = M.measures(meters: exact + offset, grid: M.county, region: .lancaster)
                #expect(isReached(.region(2), .miles(tier), measures) == expected, "\(tier) \(offset)")
            }
        }
    }

    /// protects=AC 1 for freeways: with no direction data the whole route is
    /// earned at 95 percent of its length by tenths (190 of 200 here) and
    /// not one tenth before; fails_when=whole blocks are counted instead of
    /// tenths, or the comparison is inexact; no_claim=real routes' lengths.
    @Test func aWholeFreewayIsEarnedAtNinetyFivePercentByTenths() {
        let route = MilestoneSubject.route(region: 2, id: 405)
        var driven = M.masks(1_000 ..< 1_019)
        #expect(isReached(route, .freeway, M.measures(driven: driven, grid: M.county, region: .lancaster)))
        driven[1_000] = 0x1FF
        #expect(!isReached(route, .freeway, M.measures(driven: driven, grid: M.county, region: .lancaster)))
        driven[1_019] = 0b1
        #expect(isReached(route, .freeway, M.measures(driven: driven, grid: M.county, region: .lancaster)))
    }

    /// protects=with direction data each direction is earned at 95 percent of
    /// its own length, and the whole freeway only when both are: 95 percent
    /// of the route as one, all missing from one side, is not enough;
    /// fails_when=one direction's drive counts for the other, or the whole
    /// keeps the no-direction rule; no_claim=side roadways and real routes
    /// (`MilestoneFreewayTests`).
    @Test func aFreewayWithDirectionsNeedsEachOfThem() {
        func reached(_ driven: [UInt32: UInt16]) -> [Bool] {
            let measures = M.measures(driven: driven, grid: M.county, region: .lancaster, directions: M.twoWays)
            return [
                isReached(.routeDirection(region: 2, id: 405, direction: "north"), .freeway, measures),
                isReached(.routeDirection(region: 2, id: 405, direction: "south"), .freeway, measures),
                isReached(.route(region: 2, id: 405), .freeway, measures)
            ]
        }
        var driven = M.masks(1_000 ..< 1_010)
        #expect(reached(driven) == [true, false, false])
        driven.merge(M.masks(1_010 ..< 1_019)) { $1 } // south at 90 percent, the route at 95
        #expect(reached(driven) == [true, false, false])
        driven[1_019] = 0b1_1111
        #expect(reached(driven) == [true, true, true])
        driven[1_000] = 0b1_1111 // north at exactly 95
        #expect(reached(driven) == [true, true, true])
        driven[1_000] = 0b1111
        #expect(reached(driven) == [false, true, false])
    }

    /// protects=the firsts: one block at 6 of 10 earns them, 5 of 10 none;
    /// a freeway block is a first drive and a first freeway but counts for
    /// no place; fails_when=a part block or a freeway counts as a place's
    /// first; no_claim=dates.
    @Test func firstsNeedOneBlock() {
        func firsts(_ measures: MilestoneMeasures) -> Set<String> {
            Set((MilestoneCatalog.milestones(in: .lancaster, routes: []) + MilestoneCatalog.anywhere)
                .filter { $0.family == .first && $0.isReached(in: measures) }.map(\.id))
        }
        func of(walked: [UInt32: UInt16] = [:], driven: [UInt32: UInt16] = [:]) -> Set<String> {
            firsts(M.measures(walked: walked, driven: driven, grid: M.county, region: .lancaster))
        }
        #expect(of(walked: [1: M.notWalked], driven: [2: M.notWalked, 1_000: M.notWalked]).isEmpty)
        #expect(of(walked: [1: M.justWalked]) == ["first.walked", "first.counted.2.all", "first.counted.2.1"])
        #expect(of(driven: [101: M.justWalked]) == ["first.driven", "first.counted.2.all"])
        #expect(of(driven: [1_000: M.justWalked]) == ["first.driven", "first.freeway"])
    }

    // MARK: Next up

    /// protects=eng E14's "next up": each place, distance and started freeway
    /// shows its first tier not yet earned with the numbers toward it, a
    /// place even at zero, a freeway only once driven, no first; a kept tier
    /// the count has dropped below is not offered again; fails_when=an earned
    /// tier shows, the target is a block off, or an untouched freeway is
    /// listed; no_claim=how many a screen shows (PR 2).
    @Test func nextUpIsTheFirstTierNotEarned() {
        let milestones = MilestoneCatalog.milestones(in: .lancaster, routes: M.county.routes)
        let fresh = MilestoneStep.next(
            among: milestones, measures: M.measures(grid: M.county, region: .lancaster), earned: []
        )
        #expect(fresh.map(\.id) == ["coverage.2.all.1", "coverage.2.1.1", "miles.2.10"])
        #expect(fresh.map(\.target) == [1, 1, 16_093_440])

        let measures = M.measures(
            walked: M.masks(1 ..< 4), driven: M.masks(1_000 ..< 1_010), meters: 804.672,
            grid: M.county, region: .lancaster
        )
        let steps = MilestoneStep.next(
            among: milestones, measures: measures,
            earned: ["coverage.2.all.1", "coverage.2.1.1", "coverage.2.1.5", "coverage.2.1.10"]
        )
        #expect(steps.map(\.id) == ["coverage.2.all.5", "coverage.2.1.25", "miles.2.10", "freeway.2.405"])
        #expect(steps.map(\.current).prefix(3) == [3, 3, 804_672])
        #expect(steps.map(\.target).prefix(2) == [5, 10])
        #expect(abs(steps[3].fraction - 0.5 / 0.95) < 1e-6)
        #expect(steps.max { $0.fraction < $1.fraction }?.id == "coverage.2.all.5")
    }
}
