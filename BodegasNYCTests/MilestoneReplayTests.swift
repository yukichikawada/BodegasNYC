//
//  MilestoneReplayTests.swift
//  BodegasNYCTests
//
//  The day each milestone was earned, derived from the saved day rows (#280
//  spec "Earned marks", acceptance criterion 3).
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct MilestoneReplayTests {
    private typealias M = MilestoneFixtures

    private static func day(_ number: Int) -> WalkedDayKey { WalkedDayKey(value: 20_270_100 + number) }

    private static func days(
        _ milestones: [Milestone],
        walking: [Int: [UInt32: UInt16]] = [:],
        driving: [Int: [UInt32: UInt16]] = [:],
        meters: [Int: Double] = [:],
        grid: StreetGrid = M.county,
        region: Region = .lancaster,
        directions: FreewayDirections = .none
    ) -> [String: Int] {
        func byDay<Value>(_ values: [Int: Value]) -> [WalkedDayKey: Value] {
            Dictionary(uniqueKeysWithValues: values.map { (day($0.key), $0.value) })
        }
        return MilestoneReplay.days(
            of: milestones,
            rows: [
                .walking: WalkedDayRows(masks: byDay(walking), meters: byDay(meters)),
                .driving: WalkedDayRows(masks: byDay(driving))
            ],
            grid: grid, region: region, freeways: FreewayStretch.all(of: grid, directions: directions)
        ).mapValues { $0.value - 20_270_100 }
    }

    /// protects=AC 3 for coverage and firsts across modes: the day is the
    /// first on which the share held, a block finished over two days counts
    /// on the second, one walked after it was driven adds nothing, and a
    /// tier never reached has no day; fails_when=a repeat counts again, a
    /// day's own half blocks count, or a later day is given; no_claim=rows a
    /// real pass writes (`MilestonePassTests`).
    @Test func coverageDaysCountEachBlockOnceAcrossModes() {
        let lancaster = MilestoneSubject.area(region: 2, code: 1) // 40 blocks: 5 percent is 2, 10 is 4
        let milestones = [
            Milestone(subject: lancaster, goal: .firstCounted),
            Milestone(subject: lancaster, goal: .percent(5)),
            Milestone(subject: lancaster, goal: .percent(10)),
            Milestone(subject: lancaster, goal: .percent(25)),
            Milestone(subject: .region(2), goal: .percent(5)),
            Milestone(subject: .anywhere, goal: .firstWalked),
            Milestone(subject: .anywhere, goal: .firstDriven)
        ]
        let days = Self.days(
            milestones,
            walking: [2: [1: 0b111], 3: [1: 0b11_1000], 6: M.masks([2, 3]), 9: M.masks([4, 101])],
            driving: [5: M.masks([2, 1_000])]
        )
        #expect(days == [
            "first.counted.2.1": 3, "coverage.2.1.5": 5, "coverage.2.1.10": 9, "coverage.2.all.5": 9,
            "first.walked": 3, "first.driven": 5
        ])
    }

    /// protects=AC 3 for blocks: 100 blocks over three days are earned on the
    /// day of the hundredth; fails_when=the count includes repeats;
    /// no_claim=none beyond the rule.
    @Test func blocksAreEarnedOnTheDayOfTheHundredth() {
        let grid = StreetGrid(segments: M.blocks(1, 130, area: .manhattan))
        let days = Self.days(
            [Milestone(subject: .region(1), goal: .blocks(100)), Milestone(subject: .region(1), goal: .blocks(500))],
            walking: [1: M.masks(1 ..< 60), 2: M.masks(1 ..< 100), 4: M.masks(100 ..< 101), 5: M.masks(101 ..< 131)],
            grid: grid, region: .newYorkCity
        )
        #expect(days == ["blocks.1.100": 4])
    }

    /// protects=AC 3 for miles: distance adds up over days, repeats included,
    /// on days with no block row too, and exactly ten miles is ten;
    /// fails_when=a day without blocks is skipped or a rounding loses the
    /// last millimetre; no_claim=driven distance, which earns nothing.
    @Test func milesAddUpOverDays() {
        let miles = [Milestone(subject: .region(2), goal: .miles(10)), Milestone(subject: .region(2), goal: .miles(50))]
        #expect(Self.days(miles, meters: [1: 8_000, 3: 8_093.44, 4: 1]) == ["miles.2.10": 3])
        #expect(Self.days(miles, meters: [1: 8_000, 3: 8_093.439, 4: 1]) == ["miles.2.10": 4])
    }

    /// protects=AC 3 for a freeway and its directions: tenths driven on
    /// different days add up, each direction gets its own day, and the whole
    /// the later one; fails_when=a direction takes the other's day;
    /// no_claim=PR 0's data.
    @Test func freewayDaysFollowEachDirection() {
        let milestones = MilestoneCatalog.milestones(
            in: .lancaster, routes: M.county.routes, directions: M.twoWays
        ).filter { $0.goal == .freeway }
        let days = Self.days(
            milestones,
            driving: [
                1: M.masks(1_000 ..< 1_010, 0b1_1111), 2: M.masks(1_010 ..< 1_020), 7: M.masks(1_000 ..< 1_010, 0x3E0)
            ],
            directions: M.twoWays
        )
        #expect(days == ["freeway.2.405.north": 7, "freeway.2.405.south": 2, "freeway.2.405": 7])
    }

    /// protects=the replay and the saved totals judge the same numbers: over
    /// a seeded history of 40 days in both modes, whatever the summary of
    /// the ORed days earns has a day, and nothing else does; fails_when=the
    /// replay counts a block, an area or a freeway differently from
    /// `WalkedSummary`; no_claim=totals with bits no day has.
    @Test func theLastDayEqualsTheSummary() {
        var rng = SplitMix(state: 280)
        let ids = Array(M.county.physicalIDs)
        var walking: [Int: [UInt32: UInt16]] = [:], driving: [Int: [UInt32: UInt16]] = [:]
        var walked: [UInt32: UInt16] = [:], driven: [UInt32: UInt16] = [:]
        for day in 1 ... 40 {
            for _ in 0 ..< 12 {
                let id = ids.randomElement(using: &rng)!
                let mask = UInt16.random(in: 1 ... 0x3FF, using: &rng)
                if Bool.random(using: &rng), id < 1_000 {
                    walking[day, default: [:]][id, default: 0] |= mask
                    walked[id, default: 0] |= mask
                } else {
                    driving[day, default: [:]][id, default: 0] |= mask
                    driven[id, default: 0] |= mask
                }
            }
        }
        let milestones = MilestoneCatalog.anywhere + MilestoneCatalog.milestones(
            in: .lancaster, routes: M.county.routes, directions: M.twoWays
        )
        let measures = M.measures(
            walked: walked, driven: driven, grid: M.county, region: .lancaster, directions: M.twoWays
        )
        let reached = Set(milestones.filter { $0.isReached(in: measures) }.map(\.id))
        #expect(reached.count > 10)
        #expect(Set(Self.days(milestones, walking: walking, driving: driving, directions: M.twoWays).keys) == reached)
    }
}
