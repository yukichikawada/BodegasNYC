//
//  RegionQAFollowUpTests.swift
//  BodegasNYCTests
//
//  QA's four items on #249 PR 3a: a share outside New York City carries a
//  link (version 2 since PR 3b), a calendar day after "today" still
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

    // MARK: 1. A link in every region (#249 PR 3b replaced PR 3a's picture-only share)

    /// protects=a Lancaster share carries a version 2 link (`#2.`) as its third share item, the form is not
    /// refused, and the link decodes to the same walk in region 2, whose every block is in Lancaster's street
    /// file and draws from a fresh loader with no Streets Walked store (eng A5); a New York share's link is
    /// version 1, byte for byte the URL an independent version 1 builder makes, with the same three items;
    /// the form's first consequence line, in every region, says a picture and a link are sent; fails_when=the
    /// first line stops naming the link (the picture-only line of PR 3a returning), a Lancaster share has no link, a
    /// version 1 link, or one that decodes to New York or to other blocks, or New York's link gains a region id
    /// or changes a byte; no_claim=the share sheet's own presentation and what Messages does with the link
    /// (owner device check); five real Lancaster blocks in file order stand in for a walk.
    @Test func aLancasterShareHasAVersion2LinkAndANewYorkLinkIsUnchanged() async throws {
        let lancasterGrid = try StreetGridLoader.shared.grid(for: Region.lancaster.id)
        let ids = Set((0 ..< 5).map { lancasterGrid.physicalIDs[$0] })
        let lancaster = SharedWalk(
            firstDay: WalkedDayKey(value: 20261103), lastDay: WalkedDayKey(value: 20261109), blockIDs: ids,
            meters: 400, newCount: 1, isEstimate: false, regionID: Region.lancaster.id
        )
        let link = try #require(ShareWalkForm.link(for: lancaster))
        #expect(link.absoluteString.hasPrefix(SharedWalkLink.base + "#2."))
        #expect(SharedWalkLink.decode(link) == .walk(lancaster))
        let drawing = await SharedWalkDrawing.load(lancaster, loader: StreetGridLoader { try StreetGridLoader.shared.grid(for: $0) })
        guard case .ready(let runs, let known) = drawing else {
            Issue.record("the Lancaster link did not draw: \(drawing)")
            return
        }
        #expect(known == 5 && !runs.isEmpty)

        let newYork = Self.walk(regionID: 1)
        let newYorkLink = try #require(ShareWalkForm.link(for: newYork))
        var varints: [UInt8] = []
        for value: UInt32 in [20261103, 6, 400, 1, 0, 2, 100, 105] {
            SharedWalkLink.appendVarint(value, to: &varints)
        }
        let deflated = try #require((Data(varints) as NSData).compressed(using: .zlib) as Data)
        let expected = SharedWalkLink.base + "#1." + SharedWalkLink.base64URL(deflated) + ".w"
        #expect(newYorkLink.absoluteString == expected)

        let history = WalkedHistory(
            days: [WalkedDaySummary(day: WalkedDayKey(value: 20261103), walkedIDs: ids, newCount: 1, meters: 90)],
            cumulative: [], estimatedThroughDay: nil, version: 1
        )
        let form = try #require(ShareWalkForm(
            history: history, preset: WalkedDayKey(value: 20261103), today: WalkedDayKey(value: 20261104), regionID: 2
        ))
        #expect(form.link?.absoluteString.hasPrefix(SharedWalkLink.base + "#2.") == true)
        #expect(form.phase == .making && form.disabledReason == nil)

        let image = UIImage()
        let lancasterItems = try #require(ShareSheetPresenter.items(for: SharedWalkPicture(walk: lancaster, png: Data(), image: image)))
        #expect(lancasterItems.count == 3 && (lancasterItems.last as? URL) == link)
        let newYorkItems = try #require(ShareSheetPresenter.items(for: SharedWalkPicture(walk: newYork, png: Data(), image: image)))
        #expect(newYorkItems.count == 3 && (newYorkItems.last as? URL) == newYorkLink)
        let firstLine = try #require(ShareWalkSheet.consequences.first).copy.text
        #expect(ShareWalkSheet.consequences.count == 3)
        let reviewed = "This sends a picture and a link with the blocks you walked on these days, "
            + "the dates, counts and distance. No times of day."
        #expect(firstLine == reviewed)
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
            let grid = try StreetGridLoader.shared.grid(for: region.id)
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
