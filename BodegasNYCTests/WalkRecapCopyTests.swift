//
//  WalkRecapCopyTests.swift
//  BodegasNYCTests
//
//  The Recap tab's words (#221 design DS1, DS3, DS7, DS8, D7): the tab's
//  labels, the frame's band lines and the Day element's value for the
//  start, a day and the totals, and the voice rules over every string.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct WalkRecapCopyTests {
    private typealias R = WalkRecapTests

    private static func october(estimate: Bool = false) -> WalkRecapMonth {
        let history = R.history(estimatedThroughDay: estimate ? R.oct3 : nil)
        return WalkRecapMonth(month: R.october, history: history, today: R.nov5)
    }

    private static var november: WalkRecapMonth {
        WalkRecapMonth(month: R.november, history: R.history(), today: R.nov5)
    }

    /// protects=DS3's labels and DS1's band lines for the start, a day with
    /// new blocks, a day without, the last day and the totals, D7's "that
    /// day", the bodega part left out at zero and pluralised, and "estimate"
    /// at the end of the Day value; fails_when=a line reads "today", the
    /// start has no "Before October", a zero "· 0 that day" shows, the
    /// totals show a step's day, or a count is the citywide total;
    /// no_claim=layout and Dynamic Type (simulator captures).
    @Test func labelsBandAndSpokenValues() {
        let month = Self.october()
        let start = month.text(.stop(0), bodegasAdded: 1)
        #expect(start.title == "Before October" && start.detail == "0 new blocks")
        #expect(start.bandCount == "0 new blocks" && start.bandSecondLine == "Before October")
        #expect(start.spokenValue == "Before October, 0 new blocks")

        let day = month.text(.stop(14), bodegasAdded: 1)
        #expect(day.title == "Oct 14" && day.detail == "3 new blocks \u{00B7} 2 that day")
        #expect(day.bandCount == "3 new blocks" && day.bandSecondLine == "Oct 14 \u{00B7} 2 that day")
        #expect(day.spokenValue == "October 14, 3 new blocks, 2 that day")

        let quiet = month.text(.stop(20), bodegasAdded: 0)
        #expect(quiet.title == "Oct 20" && quiet.detail == "3 new blocks")
        #expect(quiet.bandSecondLine == "Oct 20" && quiet.spokenValue == "October 20, 3 new blocks")

        let first = month.text(.stop(3), bodegasAdded: 0)
        #expect(first.detail == "1 new block \u{00B7} 1 that day")

        let totals = month.text(.totals, bodegasAdded: 1)
        #expect(totals.title == "3 new blocks" && totals.detail == "3 days walked \u{00B7} 1 bodega added")
        #expect(totals.bandCount == "3 new blocks" && totals.bandSecondLine == totals.detail)
        #expect(totals.spokenValue == "October 2026, 3 new blocks, 3 days walked, 1 bodega added")
        #expect(month.text(.totals, bodegasAdded: 0).detail == "3 days walked")
        #expect(month.text(.totals, bodegasAdded: 2).detail == "3 days walked \u{00B7} 2 bodegas added")
        #expect(totals.bandMonth == "October 2026")

        let estimated = Self.october(estimate: true)
        #expect(estimated.text(.stop(0), bodegasAdded: 0).spokenValue == "Before October, 0 new blocks, estimate")
    }

    /// protects=DS3 and DS1: the month row reads "November so far" for the
    /// current month, while the frame's month line reads its dates ("Nov
    /// 1–5, 2026", never "so far"); a day count of one reads "1 day
    /// walked"; fails_when=the video says "so far" or the row says the
    /// dates; no_claim=none beyond protects.
    @Test func theCurrentMonthReadsSoFarInTheTabAndDatesInTheFrame() {
        let month = Self.november
        #expect(AppCopy.recapMonthTitle(month.month, isCurrent: true).text == "November so far")
        #expect(AppCopy.recapMonthTitle(R.october, isCurrent: false).text == "October 2026")
        let totals = month.text(.totals, bodegasAdded: 0)
        #expect(totals.bandMonth == "Nov 1\u{2013}5, 2026")
        #expect(totals.detail == "1 day walked")
        #expect(totals.spokenValue == "November so far, 1 new block, 1 day walked")
        let firstDay = WalkRecapMonth(month: R.november, history: R.history(), today: WalkedDayKey(value: 20261101))
        #expect(firstDay.text(.totals, bodegasAdded: 0).bandMonth == "Nov 1, 2026")
    }

    /// protects=DS8's fixed strings with their kinds (the tab, chevrons,
    /// Play and Pause, the hint, the Day label, the no-new-blocks line);
    /// fails_when=a string drifts from the design review or the spec's "Try
    /// Again" returns; no_claim=where each is shown (the view, UI test).
    @Test func fixedStringsMatchTheDesignReview() {
        typealias Recap = AppCopy.Recap
        let table: [(Recap, CopyString.Kind, String)] = [
            (.tab, .label, "Recap"),
            (.previousMonth, .label, "Previous Month"),
            (.nextMonth, .label, "Next Month"),
            (.play, .label, "Play"),
            (.pause, .label, "Pause"),
            (.playHint, .body, "Plays the month."),
            (.day, .label, "Day"),
            (.noNewBlocks, .body, "No new blocks this month. Nothing to play.")
        ]
        #expect(table.count == Recap.allCases.count)
        for (string, kind, text) in table {
            #expect(string.copy.kind == kind && string.copy.text == text, "\(string)")
        }
        #expect(AppCopy.retryAction.copy.text == "Retry")
        #expect(AppCopy.ShareWalk.pictureFailed.copy.text == "The picture didn't come out. Try again.")
    }

    /// Every Recap string and template over the fixtures' start, days and
    /// totals, zero, one and many.
    private static var shippedCopy: [CopyString] {
        let months = [october(), october(estimate: true), november]
        let texts = months.flatMap { month in
            [WalkRecapPresentation.stop(0), .stop(3), .stop(14), .stop(month.dayCount), .totals].flatMap {
                [month.text($0, bodegasAdded: 0), month.text($0, bodegasAdded: 2)]
            }
        }
        return AppCopy.Recap.allCases.map(\.copy)
            + [AppCopy.recapMonthTitle(R.october, isCurrent: false), AppCopy.recapMonthTitle(R.november, isCurrent: true)]
            + [AppCopy.recapBefore(R.october), AppCopy.recapDay(R.oct14)]
            + [0, 1, 9, 1_204].flatMap {
                [AppCopy.recapThatDay($0), AppCopy.recapDaysWalked($0), AppCopy.recapBodegasAdded($0)]
            }
            + texts.map { AppCopy.recapSpokenValue($0) }
    }

    /// protects=the voice rules (AppCopyVoiceTests' `VoiceRule`) over every
    /// Recap string; the Day element's value, which runs past a value's four
    /// words as Rewind's does, holds every other rule and at most twelve
    /// words; fails_when=a string gains "!", "we", an em dash, the app's
    /// name, a period on a value, a lowercase start, or a short value runs
    /// long; no_claim=tone.
    @Test func everyRecapStringKeepsTheVoice() {
        for copy in Self.shippedCopy {
            for rule in VoiceRule.allCases where rule != .valueShape {
                #expect(rule.passes(copy), "\(rule) fails for \"\(copy.text)\"")
            }
            let words = copy.text.split(whereSeparator: \.isWhitespace).count
            if copy.kind == .value, words > 4 {
                // Only the spoken values run long.
                #expect(copy.text.contains(", "), "\"\(copy.text)\" runs long")
                #expect(words <= 12 && copy.text.last?.isLetter == true && copy.text.first?.isLowercase == false)
            } else {
                #expect(VoiceRule.valueShape.passes(copy), "valueShape fails for \"\(copy.text)\"")
            }
        }
    }
}
