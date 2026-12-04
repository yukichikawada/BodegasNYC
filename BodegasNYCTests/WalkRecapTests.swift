//
//  WalkRecapTests.swift
//  BodegasNYCTests
//
//  The monthly recap's pure model (#221 PR 1): the months with walked days
//  and where the tab opens (spec rules 2, 3 as amended by design DS5), a
//  month's N + 1 steps and its counts (eng E3, E4, AC 3), the timeline
//  (design D5), the region (eng E2, DS1), the owner's own bodegas (eng E6,
//  AC 5) and the copy (DS1, DS3, DS7, D7). No views.
//

import Foundation
import MapKit
import Testing

@testable import BodegasNYC

@Suite
struct WalkRecapTests {
    private typealias F = StreetFixtures

    static let sep28 = WalkedDayKey(value: 20260928)
    static let oct3 = WalkedDayKey(value: 20261003)
    static let oct14 = WalkedDayKey(value: 20261014)
    static let oct20 = WalkedDayKey(value: 20261020)
    static let oct25 = WalkedDayKey(value: 20261025)
    static let nov2 = WalkedDayKey(value: 20261102)
    static let nov5 = WalkedDayKey(value: 20261105)
    static let october = RecapMonth(year: 2026, month: 10)
    static let november = RecapMonth(year: 2026, month: 11)

    /// Blocks of the corner grid: 100 on Sep 28; 100 again and 200 (new) on
    /// Oct 3; 201 and 300 (new) on Oct 14; 100 again (no new) on Oct 20; a
    /// distance-only row on Oct 25 (not walked); 400 (new) on Nov 2.
    static func history(estimatedThroughDay: WalkedDayKey? = nil, version: Int = 1) -> WalkedHistory {
        WalkedHistory.build(
            dayMasks: [
                sep28: [100: 0x3FF],
                oct3: [100: 0x3FF, 200: 0x3FF],
                oct14: [201: 0x3FF, 300: 0x3FF],
                oct20: [100: 0x3FF],
                nov2: [400: 0x3FF]
            ],
            dayMeters: [oct25: 120],
            grid: F.cornerGrid(),
            estimatedThroughDay: estimatedThroughDay,
            version: version
        )
    }

    // MARK: Months (spec rules 2, 3; DS5; AC 2)

    /// protects=AC 2: the month row lists exactly the months with a walked
    /// day, oldest first, the current month (today's) last, and nothing for
    /// a history without a walked day; the current month is the month of
    /// the last walk day even when a row is later than today (E4);
    /// fails_when=a month without a walked day is listed (Oct 25's
    /// distance-only row does not make a month), a month is missing or out
    /// of order, or an empty history yields a recap; no_claim=the row's
    /// chevrons (the view, UI test).
    @Test func monthsAreExactlyThoseWithAWalkedDay() throws {
        let recap = try #require(WalkRecap(history: Self.history(), today: Self.nov5))
        #expect(recap.months == [RecapMonth(year: 2026, month: 9), Self.october, Self.november])
        #expect(recap.currentMonth == Self.november)
        #expect(recap.previous(of: Self.october) == RecapMonth(year: 2026, month: 9))
        #expect(recap.next(of: Self.october) == Self.november)
        #expect(recap.previous(of: RecapMonth(year: 2026, month: 9)) == nil)
        #expect(recap.next(of: Self.november) == nil)

        let distanceOnly = WalkedHistory.build(
            dayMasks: [:], dayMeters: [Self.oct25: 50], grid: F.cornerGrid(), estimatedThroughDay: nil, version: 1
        )
        #expect(WalkRecap(history: distanceOnly, today: Self.nov5) == nil)
        #expect(WalkRecap(history: .empty, today: Self.nov5) == nil)

        // A row after today (a clock moved back) is still the current month.
        let early = try #require(WalkRecap(history: Self.history(), today: WalkedDayKey(value: 20261020)))
        #expect(early.today == Self.nov2 && early.currentMonth == Self.november)
    }

    /// protects=DS5: the tab opens on the most recent finished month with a
    /// new block, else the most recent month with a walked day; a listed
    /// opening month is kept, an unlisted one falls back; fails_when=it
    /// opens on the current month while a finished month has new blocks, on
    /// a finished month with no new block, or keeps a month that is gone;
    /// no_claim=the sheet's opening from the card (PR 3).
    @Test func opensOnTheLatestFinishedMonthWithANewBlock() throws {
        let recap = try #require(WalkRecap(history: Self.history(), today: Self.nov5))
        #expect(recap.openingMonth == Self.october)
        #expect(recap.listed(Self.november) == Self.november)
        #expect(recap.listed(RecapMonth(year: 2026, month: 8)) == Self.october)
        #expect(recap.listed(nil) == Self.october)

        // October walks only an old block: September opens.
        let repeatOnly = WalkedHistory.build(
            dayMasks: [Self.sep28: [100: 0x3FF], Self.oct20: [100: 0x3FF]],
            dayMeters: [:], grid: F.cornerGrid(), estimatedThroughDay: nil, version: 1
        )
        let still = try #require(WalkRecap(history: repeatOnly, today: Self.nov5))
        #expect(still.months == [RecapMonth(year: 2026, month: 9), Self.october])
        #expect(still.openingMonth == RecapMonth(year: 2026, month: 9))

        // Only the current month: it opens.
        let thisMonth = WalkedHistory.build(
            dayMasks: [Self.nov2: [400: 0x3FF]], dayMeters: [:], grid: F.cornerGrid(), estimatedThroughDay: nil, version: 1
        )
        #expect(WalkRecap(history: thisMonth, today: Self.nov5)?.openingMonth == Self.november)
    }

    // MARK: A month's steps and counts (E3, E4, AC 3)

    /// protects=AC 3 and E3: a finished month has N + 1 steps for its N
    /// days; the totals' new blocks are the sum of `newCount` over the
    /// month's days and the days walked the month's walked days (a
    /// distance-only row is not one); each step's running count and own
    /// count; the month is an estimate when its first walked day is;
    /// fails_when=a step is missing, a count includes another month's day
    /// or a repeat, a distance-only day counts as walked, or the estimate
    /// follows a later day; no_claim=the drawn blocks (WalkRecapRendererTests).
    @Test func aFinishedMonthsStepsAndTotals() throws {
        let history = Self.history(estimatedThroughDay: Self.oct3)
        let recap = try #require(WalkRecap(history: history, today: Self.nov5))
        let october = recap.month(Self.october)
        #expect(!october.isCurrent && october.lastDay == WalkedDayKey(value: 20261031))
        #expect(october.dayCount == 31 && october.timeline.stopCount == 32)
        let monthDays = history.days.filter { RecapMonth($0.day) == Self.october }
        #expect(october.newBlocks == monthDays.reduce(0) { $0 + $1.newCount })
        #expect(october.newBlocks == 3)
        #expect(october.daysWalked == monthDays.filter(\.isWalked).count)
        #expect(october.daysWalked == 3)
        #expect(october.isEstimate)
        #expect(!recap.month(Self.november).isEstimate)

        #expect(october.day(at: 0) == nil)
        #expect(october.day(at: 14) == Self.oct14)
        #expect(october.newBlocks(through: 0) == 0)
        #expect(october.newBlocks(through: 3) == 1 && october.newBlocks(on: 3) == 1)
        #expect(october.newBlocks(through: 13) == 1 && october.newBlocks(on: 13) == 0)
        #expect(october.newBlocks(through: 14) == 3 && october.newBlocks(on: 14) == 2)
        #expect(october.newBlocks(through: 31) == 3)
        #expect(october.walkedIDs == [100, 200, 201, 300])
    }

    /// protects=DS4, E4: the current month ends today ("so far"), with one
    /// step per elapsed day; a month on its 1st has two steps; fails_when=the
    /// current month runs to its calendar end or stops a day short;
    /// no_claim=the 4 a.m. rollover's redraw (the view's request key).
    @Test func theCurrentMonthEndsToday() throws {
        let recap = try #require(WalkRecap(history: Self.history(), today: Self.nov5))
        let november = recap.month(Self.november)
        #expect(november.isCurrent && november.lastDay == Self.nov5)
        #expect(november.dayCount == 5 && november.newBlocks == 1 && november.daysWalked == 1)

        let first = WalkRecapMonth(month: Self.november, history: Self.history(), today: WalkedDayKey(value: 20261101))
        #expect(first.dayCount == 1 && first.timeline.stopCount == 2)
    }

    // MARK: Timeline (D5, E3, AC 7's timing)

    /// protects=D5 amending E3: play time is min(8, N + 1) s at 30 fps, then
    /// a 2 s hold; frame f plays step min(N, f * (N + 1) / playFrames), so
    /// frame 0 is the start (state 0, AC 4), the last playing frame is day
    /// N, the hold shows the totals, every step gets its share, and
    /// `firstFrame` is each step's first frame; fails_when=a short month
    /// plays 8 s of dead air, a step is skipped or doubled, frame 0 shows
    /// day 1, the hold is short or plays a day; no_claim=the writer's real
    /// timestamps (PR 2).
    @Test(arguments: [1, 3, 6, 7, 28, 30, 31])
    func stepsSpreadEvenlyThenTheTotalsHold(days: Int) {
        let timeline = WalkRecapTimeline(days: days)
        let seconds = min(8, days + 1)
        #expect(timeline.playSeconds == seconds)
        #expect(timeline.playFrames == 30 * seconds)
        #expect(timeline.totalFrames == 30 * (seconds + 2))
        #expect(timeline.stop(atFrame: 0) == 0)
        #expect(timeline.presentation(atFrame: 0) == .stop(0))
        #expect(timeline.stop(atFrame: timeline.playFrames - 1) == days)
        #expect(timeline.presentation(atFrame: timeline.playFrames) == .totals)
        #expect(timeline.presentation(atFrame: timeline.totalFrames - 1) == .totals)

        var counts = Array(repeating: 0, count: days + 1)
        for frame in 0 ..< timeline.playFrames { counts[timeline.stop(atFrame: frame)] += 1 }
        let share = timeline.playFrames / (days + 1)
        #expect(counts.allSatisfy { $0 == share || $0 == share + 1 }, "frames per step \(counts)")
        for stop in 1 ... days {
            let first = timeline.firstFrame(of: stop)
            #expect(timeline.stop(atFrame: first) == stop && timeline.stop(atFrame: first - 1) == stop - 1)
        }
        #expect(timeline.firstFrame(of: days + 1) == timeline.playFrames)
    }

    /// protects=the 31-day and one-day months at the frames E3 named: frames
    /// 0, 239, 240 and 299 of a 31-day month are the start, day 31, the
    /// totals and the totals; a one-day month is a 4 s video, 2 s on the
    /// start and the day then 2 s of hold; and elapsed time maps to frames
    /// exactly on a frame's instant; fails_when=a boundary frame shows the
    /// wrong step, or a wake on a frame's instant reads the frame before;
    /// no_claim=none beyond protects.
    @Test func boundaryFrames() {
        let long = WalkRecapTimeline(days: 31)
        #expect(long.totalFrames == 300)
        #expect(long.presentation(atFrame: 0) == .stop(0))
        #expect(long.presentation(atFrame: 239) == .stop(31))
        #expect(long.presentation(atFrame: 240) == .totals)
        #expect(long.presentation(atFrame: 299) == .totals)
        let short = WalkRecapTimeline(days: 1)
        #expect(short.totalFrames == 120)
        #expect(short.presentation(atFrame: 29) == .stop(0) && short.presentation(atFrame: 30) == .stop(1))
        #expect(short.presentation(atFrame: 59) == .stop(1) && short.presentation(atFrame: 60) == .totals)
        for frame in [0, 1, 7, 8, 30, 239, 240] {
            #expect(WalkRecapTimeline.frame(at: WalkRecapTimeline.time(ofFrame: frame)) == frame)
        }
        #expect(WalkRecapTimeline.frame(at: .milliseconds(266)) == 7)
    }

    // MARK: Region (E2, DS1)

    /// protects=DS1: the month's fitted region is widened, never cut, to the
    /// map's 360:424 ground shape, a wide region growing north-south and a
    /// tall one east-west, about the same centre; fails_when=a span shrinks,
    /// the shape differs from the map's, or the centre moves;
    /// no_claim=MapKit's own fit of a region into a snapshot (Mercator; the
    /// difference is under a pixel at city scale).
    @Test func theRegionIsWidenedToTheMapsShape() {
        let center = CLLocationCoordinate2D(latitude: 40.75, longitude: -73.99)
        let metersPerDegreeLongitude = cos(40.75 * .pi / 180) * StreetGrid.metersPerDegreeLongitudeAtEquator
        func groundAspect(_ region: MKCoordinateRegion) -> Double {
            region.span.longitudeDelta * metersPerDegreeLongitude
                / (region.span.latitudeDelta * StreetGrid.metersPerDegreeLatitude)
        }
        let wide = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.005, longitudeDelta: 0.05))
        let tall = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.005))
        for region in [wide, tall] {
            let widened = WalkRecap.widened(region, to: WalkRecapRenderer.mapSize)
            #expect(abs(groundAspect(widened) - 360.0 / 424.0) < 1e-9)
            #expect(widened.span.latitudeDelta >= region.span.latitudeDelta)
            #expect(widened.span.longitudeDelta >= region.span.longitudeDelta)
            #expect(widened.center.latitude == center.latitude && widened.center.longitude == center.longitude)
        }
        #expect(WalkRecap.widened(wide, to: WalkRecapRenderer.mapSize).span.longitudeDelta == 0.05)
        #expect(WalkRecap.widened(tall, to: WalkRecapRenderer.mapSize).span.latitudeDelta == 0.05)
    }

    // MARK: Bodegas you added (E6, AC 5)

    static let owner = UUID(uuidString: "3FA85F64-5717-4562-B3FC-2C963F66AFA6")!
    static let other = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!

    /// A bodega decoded from a row, as the service decodes it.
    static func bodega(
        _ index: Int,
        createdBy: UUID?,
        createdAt: Date,
        hidden: Bool = false,
        cat: Bool = false
    ) throws -> Bodega {
        let row: [String: Any] = [
            "id": String(format: "00000000-0000-4000-8000-%012d", index),
            "created_by": createdBy?.uuidString as Any? ?? NSNull(),
            "name": "Deli \(index)",
            "latitude": 40.75,
            "longitude": -73.99,
            "has_cat": cat, "serves_hot_food": false, "sells_cigarettes": false, "sells_beer": false,
            "sells_lotto": false, "has_atm": false, "has_bathroom": false,
            "is_hidden": hidden,
            "created_at": createdAt.timeIntervalSinceReferenceDate,
            "updated_at": createdAt.timeIntervalSinceReferenceDate
        ]
        return try JSONDecoder().decode(Bodega.self, from: JSONSerialization.data(withJSONObject: row))
    }

    /// A New York wall-clock instant.
    static func newYork(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        WalkedDayKey.calendar(in: .newYork).date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    /// protects=AC 5 and E6: only bodegas whose unwrapped creator is the
    /// signed-in user, not hidden, created inside the month's 4 a.m. New
    /// York instants and by its last step are drawn, each from its walk
    /// day's step, with its pin kind; signed out draws none;
    /// fails_when=signed out "owns" an ownerless bodega (nil == nil),
    /// another user's or a hidden bodega is drawn, 3:59 a.m. on the 1st
    /// counts for the new month (calendar midnight), 4:00 a.m. does not, or
    /// a bodega appears on its calendar date instead of its walk day;
    /// no_claim=the server's own filter and RLS (the request shape is in
    /// BodegaServiceTests).
    @Test func onlyTheOwnersVisibleBodegasOfTheMonth() throws {
        let month = WalkRecapMonth(month: Self.october, history: Self.history(), today: Self.nov5)
        let rows = [
            try Self.bodega(1, createdBy: Self.owner, createdAt: Self.newYork(10, 14, 18), cat: true),
            try Self.bodega(2, createdBy: nil, createdAt: Self.newYork(10, 14, 18)),
            try Self.bodega(3, createdBy: Self.other, createdAt: Self.newYork(10, 14, 18)),
            try Self.bodega(4, createdBy: Self.owner, createdAt: Self.newYork(10, 14, 18), hidden: true),
            try Self.bodega(5, createdBy: Self.owner, createdAt: Self.newYork(10, 1, 3, 59)),
            try Self.bodega(6, createdBy: Self.owner, createdAt: Self.newYork(10, 1, 4, 0)),
            // 1 a.m. on Oct 21 is Oct 20's walk day.
            try Self.bodega(7, createdBy: Self.owner, createdAt: Self.newYork(10, 21, 1)),
            try Self.bodega(8, createdBy: Self.owner, createdAt: Self.newYork(11, 1, 3, 59)),
            try Self.bodega(9, createdBy: Self.owner, createdAt: Self.newYork(11, 1, 4, 0))
        ]
        let own = WalkRecap.ownBodegas(rows, userID: Self.owner, month: month)
        #expect(own.map(\.stop) == [1, 14, 20, 31])
        #expect(own.map { $0.id.uuidString.suffix(1) } == ["6", "1", "7", "8"])
        #expect(own.first(where: { $0.stop == 14 })?.kind == .cat)
        #expect(WalkRecap.ownBodegas(rows, userID: nil, month: month).isEmpty)

        // The current month stops at today.
        let november = WalkRecapMonth(month: Self.november, history: Self.history(), today: Self.nov5)
        let late = [try Self.bodega(10, createdBy: Self.owner, createdAt: Self.newYork(11, 9, 12))]
        #expect(WalkRecap.ownBodegas(late, userID: Self.owner, month: november).isEmpty)
    }

    /// protects=E6's window: October runs from 4 a.m. on Oct 1 to 4 a.m. on
    /// Nov 1, New York time, across the DST change; fails_when=the window is
    /// calendar midnight or UTC; no_claim=none beyond protects.
    @Test func aMonthsInstantsStartAtFourAM() {
        #expect(Self.october.interval(in: .newYork).start == Self.newYork(10, 1, 4))
        #expect(Self.october.interval(in: .newYork).end == Self.newYork(11, 1, 4))
        #expect(Self.october.dayCount == 31 && RecapMonth(year: 2028, month: 2).dayCount == 29)
        #expect(RecapMonth(year: 2026, month: 12).next == RecapMonth(year: 2027, month: 1))
        #expect(RecapMonth(year: 2027, month: 1).previous == RecapMonth(year: 2026, month: 12))
        #expect(Self.october.description == "2026-10")
    }
}
