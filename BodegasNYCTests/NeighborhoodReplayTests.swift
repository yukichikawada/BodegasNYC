//
//  NeighborhoodReplayTests.swift
//  BodegasNYCTests
//
//  The day each neighborhood tier was earned (#297 E3).
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct NeighborhoodReplayTests {
    private typealias M = MilestoneFixtures
    private typealias N = NeighborhoodFixtures

    /// 40 blocks of Greenwich Village, 40 of the West Village and 20 of none, in Los Angeles County's shape: driving
    /// counts there, so a driven block could be miscounted.
    private static let grid = StreetGrid(regionID: 2, segments: M.blocks(1, 100, area: .lancaster))
    private static let region: Region = {
        var region = Region.lancaster
        region.neighborhoodFile = "fixture"
        return region
    }()
    private static let blocks: NeighborhoodBlocks = {
        let sidecar = N.neighborhoods(
            [N.village: 1 ... 40, N.westVillage: 41 ... 80], grid: grid, region: .lancaster
        )
        guard let blocks = NeighborhoodBlocks(sidecar, grid: grid) else { fatalError("the fixture is refused") }
        return blocks
    }()
    private static let milestones = [N.village, N.westVillage].flatMap {
        MilestoneCatalog.neighborhood(N.subject($0, region: 2))
    }

    private static func day(_ number: Int) -> WalkedDayKey { WalkedDayKey(value: 20_270_100 + number) }

    private static func days(
        walking: [Int: [UInt32: UInt16]], driving: [Int: [UInt32: UInt16]] = [:]
    ) -> [String: Int] {
        func rows(_ days: [Int: [UInt32: UInt16]]) -> WalkedDayRows {
            WalkedDayRows(masks: Dictionary(uniqueKeysWithValues: days.map { (day($0.key), $0.value) }), meters: [:])
        }
        return MilestoneReplay.days(
            of: milestones, rows: [.walking: rows(walking), .driving: rows(driving)], grid: grid, region: region,
            neighborhoods: blocks
        ).mapValues { $0.value - 20_270_100 }
    }

    /// protects=E3: a tier crossed on day 3 of 5 is dated day 3, a block finished over two days counts on the second,
    /// a repeat and another neighborhood's blocks add nothing; fails_when=totals are not seeded, so no tier has a day,
    /// or a later day is given; no_claim=stores whose masks are not the OR of their days.
    @Test func aTierHasTheDayItWasCrossed() {
        // 40 blocks: a quarter is 10, half 20.
        let days = Self.days(walking: [
            1: M.masks(1 ... 6), 2: M.masks(1 ... 8).merging(M.masks(41 ... 49)) { $1 },
            3: M.masks(9 ... 9).merging([10: 0b1_1111]) { $1 }.merging(M.masks(81 ... 100)) { $1 },
            4: [10: 0b11_1110_0000], 5: M.masks(11 ... 19)
        ])
        #expect(days == ["neighborhood.2.MN0202.25": 4])
        let third = Self.days(walking: [
            1: M.masks(1 ... 4), 2: M.masks(5 ... 8), 3: M.masks(9 ... 12), 4: M.masks(13 ... 14), 5: M.masks(1 ... 4)
        ])
        #expect(third == ["neighborhood.2.MN0202.25": 3])
    }

    /// protects=O2's walked only: driven blocks earn no tier, and one driven first and walked later counts on the day
    /// it was walked; fails_when=a drive counts, or an earlier drive hides the walk; no_claim=New York, where nothing
    /// driven counts at all.
    @Test func drivenBlocksCountForNothing() {
        #expect(Self.days(walking: [:], driving: [1: M.masks(1 ... 80)]).isEmpty)
        let both = Self.days(walking: [4: M.masks(1 ... 10)], driving: [1: M.masks(1 ... 80), 5: M.masks(1 ... 80)])
        #expect(both == ["neighborhood.2.MN0202.25": 4])
    }

    /// protects=the replay and the totals judge the same numbers: over a seeded history in both modes, exactly the
    /// tiers the summary of all its days reaches have a day; fails_when=the two count a neighborhood differently;
    /// no_claim=totals with bits no day has.
    @Test func theLastDayEqualsTheSummary() {
        var rng = SplitMix(state: 297)
        var walking: [Int: [UInt32: UInt16]] = [:], driving: [Int: [UInt32: UInt16]] = [:]
        var walked: [UInt32: UInt16] = [:], driven: [UInt32: UInt16] = [:]
        for day in 1 ... 40 {
            for _ in 0 ..< 5 {
                let id = UInt32.random(in: 1 ... 100, using: &rng), mask = UInt16.random(in: 1 ... 0x3FF, using: &rng)
                if Int.random(in: 0 ..< 4, using: &rng) > 0 {
                    walking[day, default: [:]][id, default: 0] |= mask
                    walked[id, default: 0] |= mask
                } else {
                    driving[day, default: [:]][id, default: 0] |= mask
                    driven[id, default: 0] |= mask
                }
            }
        }
        let measures = MilestoneMeasures(
            summary: WalkedSummary(masks: walked, driven: driven, grid: Self.grid, region: Self.region),
            driven: driven, neighborhoods: Self.blocks, grid: Self.grid, region: Self.region
        )
        let reached = Set(Self.milestones.filter { $0.isReached(in: measures) }.map(\.id))
        #expect(!reached.isEmpty && reached.count < Self.milestones.count, "the history decides nothing")
        #expect(Set(Self.days(walking: walking, driving: driving).keys) == reached)
    }
}
