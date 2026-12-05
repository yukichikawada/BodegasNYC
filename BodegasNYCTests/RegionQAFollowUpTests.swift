//
//  RegionQAFollowUpTests.swift
//  BodegasNYCTests
//
//  QA's four items on #249 PR 3a: a share outside New York City carries no
//  link until PR 3b writes version 2, a calendar day after "today" still
//  shows, block ids never collide between the bundled regions, and walk day
//  keys format as their own date in every formatter that uses `walkZone`.
//

import Foundation
import Testing
import UIKit

@testable import BodegasNYC

@MainActor
struct RegionQAFollowUpTests {
    private static let pacific = TimeZone(identifier: "America/Los_Angeles")!

    private static func walk(regionID: Int) -> SharedWalk {
        SharedWalk(
            firstDay: WalkedDayKey(value: 20261103), lastDay: WalkedDayKey(value: 20261109), blockIDs: [100, 205],
            meters: 400, newCount: 1, isEstimate: false, regionID: regionID
        )
    }

    // MARK: 1. No link outside New York City until PR 3b

    /// protects=a Lancaster share is the picture and its text only (no link a recipient would read against
    /// New York's street file), its form is not refused as "too many blocks", and its first consequence line
    /// names no link; a New York share keeps exactly version 1's link and its three items; fails_when=a
    /// Lancaster share carries a version 1 link, is disabled, or a New York share loses or changes its link;
    /// no_claim=version 2 links (#249 PR 3b removes this rule) and the share sheet's own presentation.
    @Test func aLancasterShareHasNoLinkAndANewYorkShareKeepsItsLink() throws {
        let lancaster = Self.walk(regionID: 2)
        let newYork = Self.walk(regionID: 1)
        #expect(ShareWalkForm.link(for: lancaster) == nil && !ShareWalkForm.carriesLink(lancaster))
        guard case .url(let encoded) = SharedWalkLink.encode(newYork) else {
            Issue.record("the New York walk encodes")
            return
        }
        #expect(ShareWalkForm.link(for: newYork) == encoded && encoded.absoluteString.contains("#1."))

        let history = WalkedHistory(
            days: [WalkedDaySummary(day: WalkedDayKey(value: 20261103), walkedIDs: [100], newCount: 1, meters: 90)],
            cumulative: [], estimatedThroughDay: nil, version: 1
        )
        let form = try #require(ShareWalkForm(
            history: history, preset: WalkedDayKey(value: 20261103), today: WalkedDayKey(value: 20261104), regionID: 2
        ))
        #expect(form.link == nil && form.phase == .making && form.disabledReason == nil)

        let image = UIImage()
        let lancasterItems = try #require(ShareSheetPresenter.items(for: SharedWalkPicture(walk: lancaster, png: Data(), image: image)))
        #expect(lancasterItems.count == 2 && !lancasterItems.contains { $0 is URL })
        let newYorkItems = try #require(ShareSheetPresenter.items(for: SharedWalkPicture(walk: newYork, png: Data(), image: image)))
        #expect(newYorkItems.count == 3 && (newYorkItems.last as? URL) == encoded)

        let lines = ShareWalkSheet.consequenceTexts(lancaster)
        #expect(lines.first == AppCopy.shareWalkPictureOnlyConsequence.text && !lines[0].contains("link"))
        #expect(ShareWalkSheet.consequenceTexts(newYork) == ShareWalkSheet.consequences.map(\.copy.text))
        for rule in VoiceRule.allCases {
            #expect(rule.passes(AppCopy.shareWalkPictureOnlyConsequence), "\(rule)")
        }
    }

    // MARK: 2. A walked day after today

    /// protects=QA's case: with Lancaster active at 2:00 a.m. Pacific on December 1st (its walk day is still
    /// November 30th), a New York walk at 5:00 a.m. Eastern that morning is keyed December 1st; the merged
    /// calendar runs through December and shows that day walked; fails_when=the grid stops at today's month
    /// and hides the day (as it did), or drops the walked flag; no_claim=the view's scroll position.
    @Test func aWalkedDayAfterTodayInTheMergedCalendarShows() throws {
        var eastern = Calendar(identifier: .gregorian)
        eastern.timeZone = .newYork
        let instant = try #require(eastern.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 5)))
        let newYorkDay = WalkedDayKey(date: instant, in: .newYork)
        let lancasterToday = WalkedDayKey(date: instant, in: Self.pacific)
        #expect(newYorkDay == WalkedDayKey(value: 20261201) && lancasterToday == WalkedDayKey(value: 20261130))
        let lancaster = WalkedHistory(
            days: [WalkedDaySummary(day: WalkedDayKey(value: 20261120), walkedIDs: [141_846_752], newCount: 1, meters: 90)],
            cumulative: [], estimatedThroughDay: nil, version: 1
        )
        let newYork = WalkedHistory(
            days: [WalkedDaySummary(day: newYorkDay, walkedIDs: [100], newCount: 1, meters: 90)],
            cumulative: [], estimatedThroughDay: nil, version: 1
        )
        let merged = try #require(WalkedHistory.calendar(merging: [lancaster, newYork]))
        let content = YourWalksContent(
            countState: .ready, hasHistory: true, history: merged, historyFailed: false, isRecording: false,
            pausedProblem: nil, now: instant, layout: YourWalksContent.layoutCalendar(in: Self.pacific)
        )
        #expect(content.months.map(\.first) == [WalkedDayKey(value: 20261101), WalkedDayKey(value: 20261201)])
        let december = try #require(content.months.last)
        #expect(december.days.first { $0.key == newYorkDay }?.isWalked == true)
        #expect(content.months.flatMap(\.days).first { $0.isToday }?.key == lancasterToday)
    }

    // MARK: 3. Block ids per region

    /// protects=the calendar's merge (`WalkedHistory.calendar(merging:)`) counts a day walked in two
    /// regions by the union of their block ids, which is right only while no id is in two bundled street
    /// files; fails_when=a region added to the catalog reuses an id another region has: that day's block
    /// count would come out low, silently (and a future link or cache keyed by id alone would mix them);
    /// no_claim=ids in street files not bundled yet (each new region's file must keep passing this).
    @Test func noBlockIDIsInTwoBundledRegions() throws {
        var seen: [UInt32: Int] = [:]
        for region in RegionCatalog.shipped.regions {
            let grid = try StreetGridLoader.bundled(region.id)
            #expect(grid.segmentCount > 0, "\(region.id) has blocks")
            for id in grid.physicalIDs {
                if let other = seen[id], other != region.id {
                    Issue.record("block \(id) is in region \(other) and region \(region.id)")
                    return
                }
                seen[id] = region.id
            }
        }
        #expect(Set(seen.values) == Set(RegionCatalog.shipped.regions.map(\.id)))
    }

    // MARK: 4. Walk days format as their own date

    /// The days checked: a month end, a year end, and both 2026 daylight-saving changes (US dates, the
    /// same for both zones), with their weekdays.
    private static let days: [(value: Int, weekday: String, month: String, monthShort: String, day: Int, year: Int)] = [
        (20270131, "Sunday", "January", "Jan", 31, 2027),
        (20261231, "Thursday", "December", "Dec", 31, 2026),
        (20260308, "Sunday", "March", "Mar", 8, 2026),
        (20261101, "Sunday", "November", "Nov", 1, 2026)
    ]

    /// protects=eng A13 with `walkZone` as UTC: a walk day key made at noon on its date in New York or in
    /// Lancaster reads as that same date, weekday and month in every `AppCopy` formatter built on
    /// `walkZone`, on a month end, a year end and both daylight-saving change dates; fails_when=a formatter
    /// shows the day before or after (a zone mismatch between the key's noon and the formatter), or a
    /// weekday off by one; no_claim=the bar chart's range formatters, which take whole `WalkDailyBars`
    /// (`WalkDailyBarsCopyTests`) and format through the same `walkDateStyle`.
    @Test func walkDayKeysFormatAsTheirOwnDateInBothRegions() throws {
        for zone in [TimeZone.newYork, Self.pacific] {
            var local = Calendar(identifier: .gregorian)
            local.timeZone = zone
            for day in Self.days {
                let parts = DateComponents(year: day.year, month: day.value / 100 % 100, day: day.day, hour: 12)
                let key = WalkedDayKey(date: try #require(local.date(from: parts)), in: zone)
                #expect(key == WalkedDayKey(value: day.value), "\(zone.identifier) \(day.value)")
                let shortDate = "\(day.monthShort) \(day.day)"
                let longDate = "\(day.month) \(day.day)"
                #expect(AppCopy.walkDayTitle(key).text == "\(shortDate), \(day.year)")
                #expect(AppCopy.walkMonthTitle(key).text == "\(day.month) \(day.year)")
                #expect(AppCopy.walkDayDate(key).text == "\(day.weekday), \(longDate)")
                #expect(AppCopy.recapDay(key).text == shortDate)
                let month = RecapMonth(key)
                #expect(AppCopy.recapBefore(month).text == "Before \(day.month)")
                #expect(AppCopy.recapCardTitle(month).text == "\(day.month) is in.")
                #expect(AppCopy.sharedWalkDates(first: key, last: key).text == "\(shortDate), \(day.year)")
                #expect(AppCopy.sharedWalkSpokenDates(first: key, last: key) == "\(longDate), \(day.year)")
                let later = WalkedDayKey(value: (day.year + 1) * 10_000 + 101)
                let weekdayShort = String(day.weekday.prefix(3))
                #expect(AppCopy.rewindDateLine(key, today: later).text == "\(weekdayShort), \(shortDate), \(day.year)")
                #expect(AppCopy.walkChartAxisLabel(key, style: .weekday).text == weekdayShort)
                #expect(AppCopy.walkChartAxisLabel(key, style: .monthDay).text == shortDate)
                #expect(AppCopy.walkChartAxisLabel(key, style: .month).text == day.monthShort)
                #expect(AppCopy.walkChartAxisLabel(key, style: .year).text == "\(day.year)")
            }
        }
    }
}
