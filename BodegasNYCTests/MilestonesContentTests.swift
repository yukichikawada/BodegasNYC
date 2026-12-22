//
//  MilestonesContentTests.swift
//  BodegasNYCTests
//
//  The milestones record (#280 PR 2, design DS4, DS8, DS9, DS11, DS13): what
//  the Your Blocks section and the full list hold, in what order and in each
//  state, from `MilestonesContent` and the `AppCopy` templates, without a
//  view.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestonesContentTests {
    private typealias M = MilestoneFixtures

    private static func earned(_ id: String, _ day: Int, isDayKnown: Bool = true) throws -> EarnedMilestone {
        EarnedMilestone(
            milestone: try #require(MilestoneCatalog.milestone(id: id)),
            entry: MilestoneEntry(id: id, earnedDay: day, isDayKnown: isDayKnown, recordedAt: Date(timeIntervalSince1970: 0))
        )
    }

    /// The 2026-10 header counts.
    private static let totals: [UInt8: Int] = [1: 9_300, 2: 13_987, 3: 23_462, 4: 37_882, 5: 14_729]

    /// New York's numbers with `walked` blocks per borough code.
    private static func newYork(_ walked: [UInt8: Int] = [:], earned: [EarnedMilestone] = []) -> MilestoneSnapshot.Numbers {
        var measures = MilestoneMeasures()
        for (code, total) in totals {
            measures.areas[code] = .init(count: walked[code] ?? 0, total: total)
            measures.region.count += walked[code] ?? 0
            measures.region.total += total
        }
        measures.walkedBlocks = measures.region.count
        return numbers(measures, .newYorkCity, routes: [], earned: earned)
    }

    private static func numbers(
        _ measures: MilestoneMeasures, _ region: Region, routes: [UInt16], earned: [EarnedMilestone]
    ) -> MilestoneSnapshot.Numbers {
        let grid = routes.map { StreetGrid.Route(id: $0, name: "", physicalIDs: []) }
        return .init(measures: measures, next: MilestoneStep.next(
            among: MilestoneCatalog.milestones(in: region, routes: grid), measures: measures, earned: Set(earned.map(\.id))
        ))
    }

    /// Los Angeles County: 1,217 of Lancaster's blocks, 120 miles walked, the
    /// 405 half driven all one way, and the 47, which has no direction data.
    private static func losAngeles(earned: [EarnedMilestone] = []) -> MilestoneSnapshot.Numbers {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 1_217, total: 8_112)
        measures.region = .init(count: 1_217, total: 283_835)
        measures.walkedMillimeters = 120 * MilestoneTiers.millimetersPerMile
        measures.routes = [405: .init(count: 500, total: 1_000), 47: .init(count: 300, total: 1_000), 10: .init(total: 9)]
        measures.directions = [405: ["north": .init(count: 500, total: 500), "south": .init(count: 0, total: 500)]]
        return numbers(measures, .lancaster, routes: [10, 47, 405], earned: earned)
    }

    /// Your Blocks with `region` active, counted unless told otherwise.
    private static func yourBlocks(
        _ region: Region = .newYorkCity,
        state: StreetsWalkedViewModel.CountState = .ready,
        hasCounted: Bool = true,
        others: [Region] = [],
        isOutside: Bool = false
    ) -> YourBlocksContent {
        func progress(_ region: Region) -> [AreaProgress] {
            region.countedAreas.map { AreaProgress(area: $0, walked: 0, total: 100) }
        }
        return YourBlocksContent(
            countState: state, hasCounted: hasCounted, region: region, progress: hasCounted ? progress(region) : [],
            isRecording: true, motion: .authorized,
            otherRegions: others.map {
                YourBlocksRegion(region: $0, countState: .ready, hasCounted: true, progress: progress($0))
            },
            isOutside: isOutside
        )
    }

    /// protects=DS4's section: the three latest earned newest first, one row
    /// per place titled by its newest milestone, then the others nearest
    /// their next tier; a place shown above, or not started, is not "next";
    /// fails_when=two tiers of one place take two rows, a fourth shows, the
    /// order follows the catalog, or a borough at zero is next;
    /// no_claim=how the rows look.
    @Test func theSectionHasThreeLatestThenThreeNearest() throws {
        let earned = [
            try Self.earned("coverage.1.1.10", 20261101), try Self.earned("coverage.1.1.5", 20261101),
            try Self.earned("blocks.1.1000", 20261020), try Self.earned("coverage.1.1.1", 20260930),
            try Self.earned("first.walked", 20260901), try Self.earned("coverage.1.3.1", 20260831)
        ]
        // Manhattan 12.9%, Brooklyn 1.7%, Queens 0.8%, Bronx 0.6%, Staten Island none; the city 2.1%.
        let walked: [UInt8: Int] = [1: 1_200, 3: 400, 4: 303, 2: 84]
        let snapshot = MilestoneSnapshot(earned: earned, regions: [1: Self.newYork(walked, earned: earned)])
        let content = MilestonesContent(snapshot: snapshot, yourBlocks: Self.yourBlocks())
        #expect(content.state == .earned)
        #expect(content.latest.map(\.title) == [
            "Reached ten percent of Manhattan.", "Walked 1,000 blocks in New York City.", "First block walked."
        ])
        #expect(content.latest.map(\.date?.text) == ["Nov 1, 2026", "Oct 20, 2026", "Sep 1, 2026"])
        // The city is past its first tier here with none recorded, so it is not "next" until a pass records it.
        #expect(content.next.map(\.title) == ["Queens", "Bronx", "Brooklyn"])
        #expect(content.next[2].numbers?.text == "1.7% now \u{00B7} 5% next")
        #expect(content.latest[0].tiers == [true, true, true, false, false, false, false])
        #expect(content.latest[1].tiers == [false, false, true, false, false])
    }

    /// protects=one row per place when a first names it: a new user's first
    /// block shows one first and not the two others of that day, and the place
    /// that first names is not repeated under next, while the rest under way
    /// is; fails_when=Manhattan is both a first and next, or two firsts show;
    /// no_claim=which of one day's firsts the ledger puts newest.
    @Test func aFirstStandsForThePlaceItNames() throws {
        func section(_ ids: [String]) throws -> MilestonesContent {
            let earned = try ids.map { try Self.earned($0, 20261101) }
            let snapshot = MilestoneSnapshot(earned: earned, regions: [1: Self.newYork([1: 1], earned: earned)])
            return MilestonesContent(snapshot: snapshot, yourBlocks: Self.yourBlocks())
        }
        let place = try section(["first.counted.1.1", "first.counted.1.all", "first.walked"])
        #expect(place.latest.map(\.title) == ["First block in Manhattan."])
        #expect(place.next.map(\.title) == ["Blocks walked in New York City", "New York City"])
        let region = try section(["first.counted.1.all", "first.walked", "first.counted.1.1"])
        #expect(region.latest.map(\.title) == ["First block in New York City."])
        #expect(region.next.map(\.title) == ["Manhattan", "Blocks walked in New York City"])
        let walked = try section(["first.walked", "first.counted.1.1", "first.counted.1.all"])
        #expect(walked.latest.map(\.title) == ["First block walked."])
        #expect(walked.next.map(\.title) == ["Manhattan", "Blocks walked in New York City", "New York City"])
        for content in [place, region, walked] { #expect(content.groups.last?.rows.count == 3) }
    }

    /// protects=firsts never crowd the tiers out: with four firsts newer than
    /// every tier, the newest one shows and the two newest tiers follow; a
    /// first whose place has a tier leaves its slot to a tier; the list keeps
    /// every first; fails_when=a second first shows, a tier is missing, or a
    /// place has a first and a tier; no_claim=the rows' look.
    @Test func firstsLeaveRoomForTiers() throws {
        let tiers = [
            try Self.earned("coverage.1.1.5", 20261030), try Self.earned("blocks.1.500", 20261018),
            try Self.earned("coverage.1.3.1", 20261012), try Self.earned("coverage.1.1.1", 20260914)
        ]
        func section(_ firsts: [String]) throws -> MilestonesContent {
            let earned = try firsts.map { try Self.earned($0, 20261124) } + tiers
            return MilestonesContent(snapshot: MilestoneSnapshot(earned: earned), yourBlocks: Self.yourBlocks())
        }
        let four = try section(["first.freeway", "first.driven", "first.counted.2.1", "first.counted.2.all"])
        #expect(four.latest.map(\.title) == [
            "First freeway block driven.", "Reached five percent of Manhattan.", "Walked 500 blocks in New York City."
        ])
        #expect(four.groups.last?.rows.count == 4)
        let repeated = try section(["first.counted.1.3", "first.walked"])
        #expect(repeated.latest.map(\.title) == [
            "Reached five percent of Manhattan.", "Walked 500 blocks in New York City.", "Reached one percent of Brooklyn."
        ])
    }

    /// protects=DS4's list: grouped by region in Your Blocks' order, each
    /// with its total, its areas, its distance, then freeways started or
    /// finished by number, and every first last, newest first; a region
    /// known only from the ledger lists what it earned with no number;
    /// fails_when=a region, an unstarted freeway or an unearned first is
    /// wrongly in or out, or the order moves; no_claim=the headers' look.
    @Test func theListIsGroupedByRegion() throws {
        let earned = [
            try Self.earned("coverage.3.1.1", 20261110), try Self.earned("first.counted.2.1", 20261102),
            try Self.earned("freeway.2.110", 20261101), try Self.earned("first.walked", 20260901)
        ]
        let snapshot = MilestoneSnapshot(
            earned: earned, regions: [1: Self.newYork([1: 5]), 2: Self.losAngeles(earned: earned)]
        )
        let content = MilestonesContent(
            snapshot: snapshot, yourBlocks: Self.yourBlocks(.lancaster, others: [.newYorkCity])
        )
        #expect(content.groups.map(\.title) == ["Los Angeles County", "New York City", "The Bay", "Firsts"])
        #expect(content.groups[0].rows.map(\.title) == [
            "Los Angeles County", "Lancaster", "Miles walked", "the 47", "the 110", "the 405"
        ])
        #expect(content.groups[1].rows.map(\.title) == [
            "New York City", "Manhattan", "Brooklyn", "Queens", "Bronx", "Staten Island", "Blocks walked"
        ])
        let bay = content.groups[2].rows
        #expect(bay.map(\.title) == ["San Francisco"] && bay[0].numbers == nil)
        #expect(bay[0].accessibilityLabel == "San Francisco, 1 of 7 tiers, November 10, 2026.")
        #expect(content.groups[3].rows.map(\.title) == ["First block in Lancaster.", "First block walked."])
        #expect(content.groups.map { $0.rows.first?.palette } == [.losAngeles, .newYork, .bayArea, .losAngeles])
    }

    /// protects=D6 beside the Freeways row: a started freeway says its
    /// percent is of the main lanes and its goal is each way, by both ways
    /// together, so all of one way reads 50 percent and not 0; without
    /// direction data the goal is not "each way"; a finished one keeps the
    /// number after "Earned"; fails_when=a percent stands without what it is
    /// of, or the lesser way's share shows; no_claim=the Freeways row itself
    /// (`DrivingScreensTests`).
    @Test func freewayRowsSayWhatTheyCount() throws {
        let earned = [try Self.earned("freeway.2.405", 20261219)]
        func rows(_ earned: [EarnedMilestone]) throws -> [MilestoneRow] {
            let snapshot = MilestoneSnapshot(earned: earned, regions: [2: Self.losAngeles(earned: earned)])
            let content = MilestonesContent(snapshot: snapshot, yourBlocks: Self.yourBlocks(.lancaster))
            return try #require(content.groups.first).rows.suffix(2)
        }
        let started = try rows([])
        #expect(started.map(\.numbers?.text) == [
            "30% of main lanes \u{00B7} 95% next", "50% of main lanes \u{00B7} 95% each way next"
        ])
        #expect(started[1].accessibilityLabel == "the 405, 50 percent of main lanes, 95 percent each way next.")
        let finished = try rows(earned)
        #expect(finished[1].accessibilityLabel == "the 405, earned, 50 percent of main lanes, December 19, 2026.")
        #expect(finished[1].tiers.isEmpty)
    }

    /// protects=DS9: a first count shows only "—" until something is earned,
    /// then the ledger's rows with "—" for their number; nothing earned is
    /// one line and the nearest three, with every place at no tiers in the
    /// list; failed counts, no engine, and outside every region with nothing
    /// hide it; fails_when=the empty line shows while counting, or a failed
    /// region's milestones stay; no_claim=the rendered states (UI test).
    @Test func states() throws {
        let counting = Self.yourBlocks(state: .counting, hasCounted: false)
        #expect(MilestonesContent(snapshot: nil, yourBlocks: counting).state == .loading)
        #expect(MilestonesContent(snapshot: nil, yourBlocks: Self.yourBlocks()).state == .loading)
        #expect(MilestonesContent(snapshot: MilestoneSnapshot(), yourBlocks: counting).state == .loading)
        let earned = [try Self.earned("coverage.1.1.1", 20261101)]
        let early = MilestonesContent(snapshot: MilestoneSnapshot(earned: earned), yourBlocks: counting)
        #expect(early.state == .earned && early.next.isEmpty)
        #expect(early.latest[0].accessibilityLabel
            == "Reached one percent of Manhattan, 1 of 7 tiers, counting, November 1, 2026.")
        // A recount from nothing (an import) blanks the numbers of the last read too.
        let recount = MilestonesContent(
            snapshot: MilestoneSnapshot(earned: earned, regions: [1: Self.newYork([1: 93], earned: earned)]),
            yourBlocks: counting
        )
        #expect(recount.latest[0].numbers?.text == "\u{2014}" && recount.next.allSatisfy { $0.numbers?.text == "\u{2014}" })

        let empty = MilestonesContent(
            snapshot: MilestoneSnapshot(regions: [1: Self.newYork()]), yourBlocks: Self.yourBlocks()
        )
        #expect(empty.state == .empty(line: "Nothing yet. One percent of Manhattan is 93 blocks."))
        #expect(empty.latest.isEmpty)
        #expect(empty.next.map(\.title) == ["Manhattan", "Blocks walked in New York City", "Bronx"])
        #expect(empty.groups.map(\.title) == ["New York City"])
        #expect(empty.groups[0].rows.allSatisfy { !$0.tiers.contains(true) && $0.date == nil })

        let full = MilestoneSnapshot(earned: earned, regions: [1: Self.newYork([1: 93], earned: earned)])
        let failed = Self.yourBlocks(state: .unavailable)
        #expect(MilestonesContent(snapshot: full, yourBlocks: failed, failedRegions: [1]) == .hidden)
        let other = MilestonesContent(
            snapshot: full, yourBlocks: Self.yourBlocks(.lancaster, state: .unavailable, others: [.newYorkCity]),
            failedRegions: [2]
        )
        #expect(other.state == .earned && other.groups.map(\.title) == ["New York City"])
        #expect(MilestonesContent(
            snapshot: MilestoneSnapshot(regions: [1: Self.newYork()]), yourBlocks: Self.yourBlocks(isOutside: true)
        ) == .hidden)
    }

    /// protects=DS8: a milestone stays an event and the row keeps the number
    /// as it is after a count dropped under a tier, with the next tier the
    /// first not earned; with every tier earned nothing is next;
    /// fails_when=the row hides the drop, claims the tier holds now, or
    /// offers an earned tier; no_claim=how a count drops.
    @Test func aDroppedCountReadsAsItIs() throws {
        let some = [try Self.earned("coverage.1.1.5", 20261101), try Self.earned("coverage.1.1.1", 20261001)]
        func label(_ earned: [EarnedMilestone], _ walked: Int) -> String? {
            let numbers = Self.newYork([1: walked], earned: earned)
            let snapshot = MilestoneSnapshot(earned: earned, regions: [1: numbers])
            return MilestonesContent(snapshot: snapshot, yourBlocks: Self.yourBlocks()).latest.first?.accessibilityLabel
        }
        #expect(label(some, 372)
            == "Reached five percent of Manhattan, 2 of 7 tiers, 4.0 percent now, 10 percent next, November 1, 2026.")
        let all = try MilestoneTiers.coveragePercents.reversed().map { try Self.earned("coverage.1.1.\($0)", 20261101) }
        #expect(label(all, 9_299)
            == "Reached one hundred percent of Manhattan, 7 of 7 tiers, 99 percent now, November 1, 2026.")
    }

    /// protects=DS8's date: month and year alone when no day could be
    /// derived, shown and spoken; fails_when=an undated milestone claims a
    /// day; no_claim=when a day is unknown (`MilestonePassTests`).
    @Test func anUnknownDayShowsItsMonth() {
        let day = WalkedDayKey(value: 20261012)
        let known = AppCopy.milestoneDate(day, isDayKnown: true)
        #expect(known.text == "Oct 12, 2026" && known.spoken == "October 12, 2026")
        let unknown = AppCopy.milestoneDate(day, isDayKnown: false)
        #expect(unknown.text == "October 2026" && unknown.spoken == "October 2026")
    }

    /// protects=DS13: every milestone's event, and every row's data over
    /// zero, one, many and each percent form, passes all the voice rules;
    /// place names read right inside a sentence; fails_when=a tier or a
    /// place makes a string that breaks a rule; no_claim=tone, and the
    /// spoken forms' kind-shape rules past the body's.
    @Test func everyStringKeepsTheVoice() throws {
        var copy: [CopyString] = []
        for region in RegionCatalog.shipped.regions {
            let routes = try StreetGridLoader.shared.grid(for: region.id).routes
            for milestone in MilestoneCatalog.milestones(in: region, routes: routes) + MilestoneCatalog.anywhere {
                copy.append(AppCopy.milestoneEvent(milestone, in: region))
                let step = MilestoneStep(milestone: milestone, current: 0, target: 1)
                copy += [AppCopy.milestonesEmptyLine(step, catalog: .shipped)].compactMap(\.self)
            }
        }
        var lines = [AppCopy.milestoneDate(WalkedDayKey(value: 20261012), isDayKnown: false)]
        for percent in [AreaProgress.Percent.zero, .lessThanTenth, .tenths(32), .whole(100)] {
            lines.append(AppCopy.milestoneShare(percent, next: .percent(5)))
            for hasDirections in [true, false] {
                for isEarned in [true, false] {
                    lines.append(AppCopy.milestoneFreeway(percent, hasDirections: hasDirections, isEarned: isEarned))
                }
            }
        }
        for millimeters in [0, 1, 1_609_344, 2_414_016, 200_000_000, 9_000_000_000] {
            var measures = MilestoneMeasures()
            measures.walkedMillimeters = millimeters
            measures.walkedBlocks = millimeters / 1_609_344
            lines.append(AppCopy.milestoneDistance(measures, style: .miles, next: .miles(1_000)))
            lines.append(AppCopy.milestoneDistance(measures, style: .blocks, next: .blocks(10_000)))
        }
        copy += lines.flatMap { $0.parts.map(\.shown) }
        copy += lines.map {
            AppCopy.milestoneRowLabel(title: "Manhattan", tiers: [true], numbers: $0.spoken, date: nil)
        }
        copy.append(AppCopy.milestonesCountingLabel)
        for string in copy {
            for rule in VoiceRule.allCases { #expect(rule.passes(string), "\(rule): \(string.text)") }
        }
        let texts = Set(copy.map(\.text))
        for text in [
            "First block in the Bronx.", "Reached twenty-five percent of the Bay.", "Walked 50 miles in the Bay.",
            "All of the 405.", "All of 280.", "Under 0.1 miles now", "1 mile now", "1.5 miles now", "1 block now",
            "Nothing yet. One percent of the Bronx is 1 block."
        ] { #expect(texts.contains(text), "\(text)") }
    }
}
