//
//  WalkRewindTests.swift
//  BodegasNYCTests
//
//  Rewind's model (#220 PR 1): `WalkedHistory.build`'s `newIDs`, the day
//  range, the day-ordered prefix (eng E1) against `WalkedHistory.build`
//  fixtures, counts (eng E6), the ruler's ticks (design DS4.6, DS4.7) and the
//  card's text (DS3, DS4.3, DS4.11). Pure: the fixture corner grid, no store.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct WalkRewindTests {
    private typealias F = StreetFixtures
    private typealias K = WalkedDayKeyTests

    private static let nov2 = WalkedDayKey(value: 20261102)
    private static let nov3 = WalkedDayKey(value: 20261103)
    private static let nov5 = WalkedDayKey(value: 20261105)
    private static let nov7 = WalkedDayKey(value: 20261107)

    /// Blocks 100, 200, 201, 300 and 400 exist; 999 does not.
    private static let grid = F.cornerGrid()

    private static func build(
        _ masks: [WalkedDayKey: [UInt32: UInt16]],
        meters: [WalkedDayKey: Double] = [:],
        estimatedThroughDay: WalkedDayKey? = nil
    ) -> WalkedHistory {
        WalkedHistory.build(
            dayMasks: masks,
            dayMeters: meters,
            grid: grid,
            estimatedThroughDay: estimatedThroughDay,
            version: 1
        )
    }

    /// Nov 2: block 100 walked, 200 half walked. Nov 3: 200 finished (new),
    /// 100 again (a repeat), 999 (not in the grid). Nov 4: meters only.
    /// Nov 5: 201 and 300 new.
    private static let history = build(
        [
            nov2: [100: 0x3FF, 200: 0b1_1111],
            nov3: [200: 0b11_1110_0000, 100: 0x3FF, 999: 0x3FF],
            nov5: [201: 0x3FF, 300: 0x3FF]
        ],
        meters: [WalkedDayKey(value: 20261104): 300]
    )

    // MARK: newIDs (eng E1)

    /// protects=`newIDs` holds exactly the blocks `newCount` counts: each
    /// block once, on the day its running total first passes, never an id
    /// outside the grid; fails_when=a repeat or a half walk lands in
    /// `newIDs`, a block is new twice, or the count and the set disagree;
    /// no_claim=how masks are matched (the store and matcher tests).
    @Test func newIDsAreTheBlocksNewCountCounts() {
        let days = Self.history.days
        #expect(days.map(\.newIDs) == [[100], [200], [], [201, 300]])
        for summary in days {
            #expect(summary.newIDs.count == summary.newCount)
            #expect(summary.newIDs.isSubset(of: summary.walkedIDs))
        }
        let all = days.flatMap(\.newIDs)
        #expect(all.count == Set(all).count)
        #expect(all.count == Self.history.cumulative.last?.count)
    }

    // MARK: Range

    /// protects=eng E3 and DS4.9: no walked day means no range; a single
    /// day that is today is not available; the range runs from the first
    /// row through today, one position per day, gaps included, with index
    /// and day conversion clamped at the ends; fails_when=a history without
    /// a walked day opens, a today-only history is offered, a gap day is
    /// skipped, or an index outside the range resolves;
    /// no_claim=what the card shows (below).
    @Test func rangeRunsFromTheFirstRowThroughToday() throws {
        #expect(WalkRewind(history: .empty, today: Self.nov7) == nil)
        #expect(WalkRewind(history: Self.build([Self.nov2: [100: 0b111]], meters: [Self.nov2: 50]), today: Self.nov7) == nil)

        let single = try #require(WalkRewind(history: Self.build([Self.nov7: [100: 0x3FF]]), today: Self.nov7))
        #expect(single.count == 1 && !single.isAvailable)
        let twoDays = try #require(WalkRewind(history: Self.build([Self.nov7: [100: 0x3FF]]), today: Self.nov7.advanced(by: 1, in: .newYork)))
        #expect(twoDays.count == 2 && twoDays.isAvailable)

        let range = try #require(WalkRewind(history: Self.history, today: Self.nov7))
        #expect(range.first == Self.nov2 && range.last == Self.nov7 && range.today == Self.nov7)
        #expect(range.count == 6 && range.isAvailable)
        #expect((0 ..< range.count).map { range.day(at: $0).value } == [20261102, 20261103, 20261104, 20261105, 20261106, 20261107])
        #expect(range.index(of: WalkedDayKey(value: 20261104)) == 2)
        #expect(range.index(of: WalkedDayKey(value: 20261101)) == nil)
        #expect(range.index(of: WalkedDayKey(value: 20261108)) == nil)
        #expect(range.day(at: -3) == Self.nov2 && range.day(at: 99) == Self.nov7)
        #expect(range.clamped(WalkedDayKey(value: 20261020)) == Self.nov2)
        #expect(range.clamped(WalkedDayKey(value: 20261220)) == Self.nov7)
    }

    /// protects=the 4 a.m. rollover: at 3:59 a.m. today is still the day
    /// before, at 4:00 the range gains a day; across a month end the
    /// positions stay one per calendar day; fails_when=the range follows
    /// midnight, or a month end skips or repeats a day;
    /// no_claim=the view model following the new today (its own test).
    @Test func rangeRollsOverAtFourInTheMorning() throws {
        let before = WalkedDayKey(date: K.newYork(2026, 11, 8, 3, 59), in: .newYork)
        let after = WalkedDayKey(date: K.newYork(2026, 11, 8, 4, 0), in: .newYork)
        let early = try #require(WalkRewind(history: Self.history, today: before))
        let late = try #require(WalkRewind(history: Self.history, today: after))
        #expect(early.last == Self.nov7 && late.last == WalkedDayKey(value: 20261108))
        #expect(late.count == early.count + 1)

        let monthEnd = try #require(WalkRewind(
            history: Self.build([WalkedDayKey(value: 20261029): [100: 0x3FF]]),
            today: WalkedDayKey(value: 20261102)
        ))
        #expect((0 ..< monthEnd.count).map { monthEnd.day(at: $0).value } == [20261029, 20261030, 20261031, 20261101, 20261102])
    }

    // MARK: Prefix (eng E1) and counts (eng E6)

    /// protects=the day-ordered prefix: before the first row nothing is
    /// walked; a day's own slice is its new blocks and the base is
    /// everything before it; a re-walked block is counted once; a gap day
    /// has no new blocks; the last day's set has the last cumulative count,
    /// and every day's set size is the card's count and the Progress
    /// chart's value (spec AC 2, AC 3); fails_when=a repeat is counted
    /// twice, the base includes the day's new blocks, or a count drifts
    /// from `cumulative`; no_claim=the drawing of those blocks.
    @Test func prefixMatchesTheHistory() throws {
        let prefix = WalkRewindPrefix(history: Self.history)
        let range = try #require(WalkRewind(history: Self.history, today: Self.nov7))
        func slices(_ day: Int) -> (base: Set<UInt32>, new: Set<UInt32>) {
            let slices = prefix.slices(through: WalkedDayKey(value: day))
            return (Set(slices.base), Set(slices.new))
        }
        #expect(slices(20261101) == ([], []))
        #expect(prefix.walkedIDs(through: WalkedDayKey(value: 20261101)).isEmpty)
        #expect(slices(20261102) == ([], [100]))
        #expect(slices(20261103) == ([100], [200]))
        #expect(slices(20261104) == ([100, 200], []))
        #expect(slices(20261105) == ([100, 200], [201, 300]))
        #expect(slices(20261107) == ([100, 200, 201, 300], []))
        #expect(prefix.walkedIDs(through: Self.nov7).count == Self.history.cumulative.last?.count)

        let progress = WalkProgress(history: Self.history, citywideWalked: nil, today: Self.nov7)
        for index in 0 ..< range.count {
            let day = range.day(at: index)
            let count = range.blockCount(through: day, liveTotal: nil)
            #expect(prefix.walkedIDs(through: day).count == count, "\(day)")
            #expect(progress.count(on: day) == count, "\(day)")
            #expect(range.newCount(on: day) == prefix.slices(through: day).new.count, "\(day)")
        }
        #expect(range.blockCount(through: WalkedDayKey(value: 20261101), liveTotal: nil) == 0)
    }

    /// protects=eng E6: today's count is the live citywide total when one
    /// is given (blocks in the totals with no day row included); a past day
    /// ignores it; fails_when=today shows the line's last value over the
    /// live total, or a past day takes the live total;
    /// no_claim=where the live total comes from (the view model test).
    @Test func todayCountsTheLiveTotal() throws {
        let range = try #require(WalkRewind(history: Self.history, today: Self.nov7))
        #expect(range.blockCount(through: Self.nov7, liveTotal: 7) == 7)
        #expect(range.blockCount(through: Self.nov7, liveTotal: nil) == 4)
        #expect(range.blockCount(through: Self.nov5, liveTotal: 7) == 4)
    }

    /// protects=design DS1 on the drawing side: a past day's base is the
    /// blocks before it and `new` its own; with live ids the two split the
    /// live set exactly, a live block with no day row lands in the base,
    /// and a day's new block missing from the live set is not drawn;
    /// fails_when=the base draws the day's new blocks, or today's drawn set
    /// differs from the live set; no_claim=the run chaining itself
    /// (`WalkedOverlayTests`).
    @Test func layerSplitsBaseAndNew() {
        let prefix = WalkRewindPrefix(history: Self.history)
        let past = prefix.layer(through: Self.nov3, liveIDs: nil, grid: Self.grid)
        #expect(past.day == Self.nov3)
        #expect(past.base.runs == WalkedOverlay.runs(walkedIDs: [100], grid: Self.grid))
        #expect(past.new == WalkedOverlay.runs(walkedIDs: [200], grid: Self.grid))

        let today = prefix.layer(through: Self.nov5, liveIDs: [100, 200, 300, 400], grid: Self.grid)
        #expect(today.base.runs == WalkedOverlay.runs(walkedIDs: [100, 200, 400], grid: Self.grid))
        #expect(today.new == WalkedOverlay.runs(walkedIDs: [300], grid: Self.grid))

        let before = prefix.layer(through: WalkedDayKey(value: 20261020), liveIDs: nil, grid: Self.grid)
        #expect(before.base.runs.isEmpty && before.new.isEmpty)
    }

    // MARK: Ticks (DS4.6, DS4.7)

    private static func labels(first: Int, today: Int) throws -> [String: String] {
        let history = build([WalkedDayKey(value: first): [100: 0x3FF]])
        let range = try #require(WalkRewind(history: history, today: WalkedDayKey(value: today)))
        var labels: [String: String] = [:]
        for tick in range.ticks {
            if let text = tick.labelText { labels[tick.day.description] = text }
        }
        return labels
    }

    /// protects=DS4.7's labels: "Today" on the last tick, the month on the
    /// 1st and on the first tick, the year on January 1st, numbers on the
    /// 8th, 15th and 22nd, and a label within two ticks of a higher-ranked
    /// one dropped (a first tick two days before a 1st yields to it);
    /// DS4.6's walked mark on walked days only; fails_when=a label lands on
    /// another day, two crowded labels both stay, or a meters-only day is
    /// marked walked; no_claim=the ruler's layout (PR 2's captures).
    @Test func ticksLabelAndMarkTheDays() throws {
        #expect(try Self.labels(first: 20261103, today: 20261130) == [
            "20261103": "Nov", "20261108": "8", "20261115": "15", "20261122": "22", "20261130": "Today"
        ])
        // The first tick (Oct 30) is two ticks from Nov 1; Nov 22 sits a
        // tick from Today (Nov 23).
        #expect(try Self.labels(first: 20261030, today: 20261123) == [
            "20261101": "Nov", "20261108": "8", "20261115": "15", "20261123": "Today"
        ])
        // The year on January 1st; Dec 22 is two ticks from the first
        // tick's month and Jan 8 one from Today (Jan 9), so both go.
        #expect(try Self.labels(first: 20261220, today: 20270109) == [
            "20261220": "Dec", "20270101": "2027", "20270109": "Today"
        ])

        let range = try #require(WalkRewind(history: Self.history, today: Self.nov7))
        #expect(range.ticks.map(\.isWalked) == [true, true, false, true, false, false])
        #expect(range.ticks.count == range.count)
    }

    // MARK: Text (DS3, DS4.1, DS4.3, DS4.11)

    /// protects=the card's two lines and the ruler's VoiceOver value:
    /// singular and plural, "· N new" left out at zero, " · estimate" on an
    /// estimated day, "Today, Nov 30" and "today" after the spoken date on
    /// today, the year on a day in another year; fails_when=any string
    /// drifts from the design review's wording; no_claim=fit in the card
    /// (PR 2's reserved height and captures).
    @Test func cardTextMatchesTheDesignReview() {
        let nov20 = WalkedDayKey(value: 20261120)
        let today = WalkedDayKey(value: 20261130)
        let lastYear = WalkedDayKey(value: 20251120)
        #expect(AppCopy.rewindDateLine(nov20, today: today).text == "Fri, Nov 20")
        #expect(AppCopy.rewindDateLine(lastYear, today: today).text == "Thu, Nov 20, 2025")
        #expect(AppCopy.rewindDateLine(today, today: today).text == "Today, Nov 30")

        #expect(AppCopy.rewindCountLine(count: 1_204, new: 9, isEstimate: false).text == "1,204 blocks \u{00B7} 9 new")
        #expect(AppCopy.rewindCountLine(count: 1, new: 1, isEstimate: false).text == "1 block \u{00B7} 1 new")
        #expect(AppCopy.rewindCountLine(count: 0, new: 0, isEstimate: false).text == "0 blocks")
        #expect(AppCopy.rewindCountLine(count: 12, new: 0, isEstimate: true).text == "12 blocks \u{00B7} estimate")

        #expect(
            AppCopy.rewindSpokenValue(nov20, today: today, count: 1_204, new: 9, isEstimate: true).text
                == "Friday, November 20, 1,204 blocks, 9 new, estimate."
        )
        #expect(
            AppCopy.rewindSpokenValue(today, today: today, count: 1, new: 0, isEstimate: false).text
                == "Monday, November 30, today, 1 block."
        )
        #expect(
            AppCopy.rewindSpokenValue(lastYear, today: today, count: 3, new: 1, isEstimate: false).text
                == "Thursday, November 20, 2025, 3 blocks, 1 new."
        )
    }

    /// protects=the card reads its counts from the range: a past day's
    /// cumulative count and new count, an estimated day's marking, and
    /// today's live total; fails_when=the card shows another day's numbers
    /// or misses the estimate; no_claim=the wording (above).
    @Test func cardReadsTheRange() throws {
        let history = Self.build(
            [Self.nov2: [100: 0x3FF], Self.nov3: [200: 0x3FF, 300: 0x3FF]],
            estimatedThroughDay: Self.nov2
        )
        let range = try #require(WalkRewind(history: history, today: Self.nov7))
        #expect(range.card(for: Self.nov2, liveTotal: 9) == WalkRewindCard(
            dateLine: "Mon, Nov 2",
            countLine: "1 block \u{00B7} 1 new \u{00B7} estimate",
            spokenValue: "Monday, November 2, 1 block, 1 new, estimate."
        ))
        #expect(range.card(for: Self.nov3, liveTotal: 9).countLine == "3 blocks \u{00B7} 2 new")
        #expect(range.card(for: Self.nov7, liveTotal: 9).countLine == "9 blocks")
        #expect(range.card(for: Self.nov7, liveTotal: 9).dateLine == "Today, Nov 7")
    }

    /// protects=the count line keeps every voice rule though "1,204 blocks
    /// · 9 new · estimate" passes a value's four words (as the Share a Walk
    /// dates do), and stays within seven; fails_when=it gains a period, an
    /// em dash, a lowercase start or more words; no_claim=its fit (PR 2).
    @Test func countLinePassesEveryRuleButLength() {
        for (count, new, estimate) in [(0, 0, false), (1, 1, true), (1_204, 9, true), (12_345, 1_204, false)] {
            let copy = AppCopy.rewindCountLine(count: count, new: new, isEstimate: estimate)
            for rule in VoiceRule.allCases where rule != .valueShape {
                #expect(rule.passes(copy), "\(rule) fails for \"\(copy.text)\"")
            }
            #expect(copy.kind == .value && copy.text.first?.isLowercase == false && copy.text.last != ".")
            #expect(copy.text.split(whereSeparator: \.isWhitespace).count <= 7)
        }
    }
}
