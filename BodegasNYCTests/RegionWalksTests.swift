//
//  RegionWalksTests.swift
//  BodegasNYCTests
//
//  Your Walks, Rewind, the recap and Share a Walk across regions (#249 PR 3
//  step 2): one calendar for every region (design DS2), a day opening in the
//  region it was walked, the held region and date (DS4.4), the place named
//  outside New York City, and 4 a.m. in the region walked (DS4.8, eng A13).
//  On the two made-up regions of `RegionFixtures`: south is region 1 in New
//  York's zone, north region 2 in Los Angeles' zone, whose one area is the
//  catalog's Lancaster area (so it reads "Lancaster").
//

import CoreLocation
import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct RegionWalksTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures
    private typealias K = WalkedDayKeyTests

    private static let pacific = TimeZone(identifier: "America/Los_Angeles")!
    private static let inSouth = F.coordinate(x: 50, y: 0)
    private static let inNorth = F.coordinate(x: 50, y: 80)

    // MARK: One calendar (DS2)

    /// protects=design DS2: the calendar shows every region's walked days, while Progress, Rewind and the
    /// recap read the active region's history only; fails_when=the calendar drops the other region's days
    /// (spec's "active region only"), or Progress or the recap count the other region's blocks;
    /// no_claim=the calendar's drawing (`RegionUITests` checks New York's days with the map on Lancaster).
    @Test func theCalendarShowsEveryRegionWhileProgressAndRecapFollowTheMap() async throws {
        let harness = try makeHarness()
        let southDay = K.newYork(2027, 1, 10, 12)
        let northDay = Self.pacificDate(2027, 1, 12, 12)
        try F.seed(Self.walk(y: 0, at: southDay) + Self.walk(y: 80, at: northDay), in: harness.context)
        let viewModel = harness.viewModel
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        viewModel.yourWalksDidOpen()
        await viewModel.refreshWalkedBlocks()
        let now = Self.pacificDate(2027, 1, 14, 12)
        let content = viewModel.yourWalks(now: now)
        #expect(content.walkedDays == [WalkedDayKey(value: 20270110), WalkedDayKey(value: 20270112)])
        #expect(viewModel.walksHistory?.walkedDays.map(\.day) == [WalkedDayKey(value: 20270112)])
        #expect(viewModel.walkRecap(now: now)?.history.walkedDays.count == 1)
        #expect(viewModel.walkProgress(now: now)?.headline == 1, "Progress counts the north's one block")
        viewModel.yourWalksDidClose()
    }

    /// protects=design DS2: a day walked in two regions opens both, one section each, in the order walked,
    /// judged by each region's first fix of its own walk day; the calendar's cell adds both regions'
    /// blocks; a one-region calendar is that region's history untouched; fails_when=the sections come in
    /// catalog order whatever the walk order, a region walked that day is missing, or the merged day counts
    /// one region only; no_claim=the two maps' drawing (`WalkDayView`), and a day walked on two continents
    /// in the same walk day (possible only by a flight between the walks, as here).
    @Test func aDayWalkedInTwoRegionsShowsBothInTheOrderWalked() async throws {
        for northFirst in [false, true] {
            let harness = try makeHarness()
            // Jan 15: 06:00 Pacific is 09:00 Eastern; noon Eastern is 09:00 Pacific.
            let north = Self.pacificDate(2027, 1, 15, northFirst ? 6 : 11)
            let south = K.newYork(2027, 1, 15, 12)
            try F.seed(Self.walk(y: 0, at: south) + Self.walk(y: 80, at: north), in: harness.context)
            let viewModel = harness.viewModel
            viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
            viewModel.yourWalksDidOpen()
            await viewModel.refreshWalkedBlocks()
            let day = WalkedDayKey(value: 20270115)
            let regions = await viewModel.walkDayRegions(day)
            #expect(regions.map(\.id) == (northFirst ? [2, 1] : [1, 2]), "north first: \(northFirst)")
            let cell = try #require(viewModel.calendarHistory?.summary(for: day))
            #expect(cell.walkedIDs == [10, 20] && cell.newCount == 2)
            viewModel.yourWalksDidClose()
        }
        let one = WalkedHistory(days: [], cumulative: [], estimatedThroughDay: nil, version: 7)
        #expect(WalkedHistory.calendar(merging: [one]) == one)
    }

    // MARK: The hold (DS4.4)

    /// protects=design DS4.4 with Rewind: while Rewind is open a fix or a map settle in another region does
    /// not change the region, the selected day or the card; closing Rewind lets the region follow;
    /// fails_when=Rewind's region or day moves under the user, or the region stays held after Rewind closes;
    /// no_claim=the map's drawing of the layer (`MapRewindTests`).
    @Test func rewindHoldsItsRegionAndDay() async throws {
        let harness = try makeHarness()
        try F.seed(
            Self.walk(y: 0, at: K.newYork(2027, 1, 10, 12)) + Self.walk(y: 0, at: K.newYork(2027, 1, 12, 12), x: 20),
            in: harness.context
        )
        let viewModel = harness.viewModel
        viewModel.rewind.clock = { K.newYork(2027, 1, 13, 12) }
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        await viewModel.refreshWalkedBlocks()
        viewModel.openRewind()
        let picked = WalkedDayKey(value: 20270110)
        viewModel.selectRewindDay(picked)
        let card = viewModel.rewindCard
        #expect(viewModel.isRewindOpen && card != nil)
        viewModel.locationFixDidArrive(Self.inNorth)
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        #expect(viewModel.region.id == 1 && viewModel.rewindSelection == picked && viewModel.rewindCard == card)
        await viewModel.waitForRewindLayer()
        #expect(viewModel.rewindLayer?.day == picked)
        viewModel.closeRewind()
        #expect(viewModel.region.id == 2, "the map's region once Rewind closes")
    }

    /// protects=design DS4.4 with Your Walks: while it is open (its days, the recap and Share a Walk live in
    /// it) the region does not follow the map, and a share form made then keeps its region and walk;
    /// fails_when=a settle swaps the recap's or the form's region; no_claim=the share sheet's view.
    @Test func yourWalksHoldsItsRegionAndTheShareFormKeepsItsWalk() async throws {
        let harness = try makeHarness()
        try F.seed(Self.walk(y: 80, at: Self.pacificDate(2027, 1, 12, 12)), in: harness.context)
        let viewModel = harness.viewModel
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        viewModel.yourWalksDidOpen()
        await viewModel.refreshWalkedBlocks()
        let latest = try #require(viewModel.latestWalk)
        #expect(latest.region.id == 2 && latest.day == WalkedDayKey(value: 20270112))
        let history = try #require(viewModel.regionHistories[latest.region.id])
        let form = try #require(ShareWalkForm(
            history: history, preset: latest.day, today: WalkedDayKey(value: 20270114), regionID: latest.region.id
        ))
        viewModel.mapDidSettle(center: Self.inSouth, isFallbackCamera: false)
        #expect(viewModel.region.id == 2 && viewModel.walkRecap(now: Self.pacificDate(2027, 1, 14, 12))?.place == "Lancaster")
        #expect(form.walk.regionID == 2 && form.walk.blockIDs == [20])
        viewModel.yourWalksDidClose()
        #expect(viewModel.region.id == 1)
    }

    // MARK: 4 a.m. in the region walked (DS4.8, A13)

    /// protects=design DS4.8 and eng A13: a walk at 2 a.m. Pacific on February 1st in the Pacific region is
    /// January 31st there, in the calendar, Rewind's range, the recap's months and a shared picture's dates
    /// (the place first); the same instant is February 1st in New York; fails_when=any of them keys the walk
    /// in New York time (February 1st) or the calendar's today is New York's; no_claim=a real Lancaster walk
    /// (`LancasterMatchingTests` covers real blocks) and the drawn picture (its text is checked).
    @Test func aWalkAt2AMOnTheFirstIsTheLastDayOfTheMonthWhereItWasWalked() async throws {
        let harness = try makeHarness()
        let instant = Self.pacificDate(2027, 2, 1, 2)
        try F.seed(Self.walk(y: 80, at: instant), in: harness.context)
        let viewModel = harness.viewModel
        let now = Self.pacificDate(2027, 2, 3, 12)
        viewModel.rewind.clock = { now }
        viewModel.mapDidSettle(center: Self.inNorth, isFallbackCamera: false)
        viewModel.yourWalksDidOpen()
        await viewModel.refreshWalkedBlocks()
        let january31 = WalkedDayKey(value: 20270131)
        #expect(WalkedDayKey(date: instant, in: .newYork) == WalkedDayKey(value: 20270201))
        let content = viewModel.yourWalks(now: now)
        #expect(content.walkedDays == [january31])
        #expect(content.months.map(\.first) == [WalkedDayKey(value: 20270101), WalkedDayKey(value: 20270201)])
        let range = try #require(viewModel.walksHistory.flatMap { WalkRewind(history: $0, today: WalkedDayKey(date: now, in: Self.pacific)) })
        #expect(range.first == january31 && range.today == WalkedDayKey(value: 20270203))
        #expect(viewModel.walkRecap(now: now)?.months == [RecapMonth(year: 2027, month: 1)])
        let north = try #require(viewModel.walksHistory)
        let form = try #require(ShareWalkForm(
            history: north, preset: january31, today: WalkedDayKey(date: now, in: Self.pacific), regionID: 2
        ))
        #expect(form.walk.firstDay == january31)
        // #251 PR B: region 2's place reads "Los Angeles County" (both areas counted).
        #expect(AppCopy.sharedWalkPlacedDates(form.walk) == "Los Angeles County\(AppCopy.walksSeparator)Jan 31, 2027")
        #expect(RecapOffer.lastFinishedMonth(now: Self.pacificDate(2027, 2, 1, 2), in: Self.pacific)
            == RecapMonth(year: 2026, month: 12))
        viewModel.yourWalksDidClose()
    }

    /// protects=eng A13 for files: an export is named for the active region's calendar date, and an
    /// import's preview counts each fix's walk day in the zone of the region it was recorded in;
    /// fails_when=New York's date names a file exported in Los Angeles, or a Lancaster fix's day is counted
    /// in New York time; no_claim=the view model's wiring (it passes `region.timeZone`).
    @Test func filesAndImportsUseTheRegionsZone() throws {
        let evening = Self.pacificDate(2027, 1, 31, 22) // 01:00 on February 1st in New York
        #expect(WalkHistoryFile.fileName(exportedAt: evening, part: 1, of: 1, in: Self.pacific).contains("2027-01-31"))
        #expect(WalkHistoryFile.fileName(exportedAt: evening, part: 1, of: 1, in: .newYork).contains("2027-02-01"))
        let instant = K.newYork(2027, 2, 1, 5, 30) // 02:30 Pacific
        func fix(_ latitude: Double, _ longitude: Double) -> WalkHistoryFile.Fix {
            WalkHistoryFile.Fix(id: UUID(), latitude: latitude, longitude: longitude, recordedAt: instant, ride: 0)
        }
        #expect(WalkHistoryTransfer.walkDays([fix(34.698, -118.137)], in: .newYork) == [WalkedDayKey(value: 20270131)])
        #expect(WalkHistoryTransfer.walkDays([fix(40.75, -73.99)], in: Self.pacific) == [WalkedDayKey(value: 20270201)])
        #expect(WalkHistoryTransfer.walkDays([fix(39.0, -95.0)], in: Self.pacific) == [WalkedDayKey(value: 20270131)],
                "outside every region: the zone given (the active region's)")
    }

    // MARK: The place named (DS4.4)

    /// protects=design DS4.4's place name and the voice rules: outside New York City the picture's dates,
    /// the share text, the link's title, the spoken preview and the recap's month name the place; New York
    /// City's read exactly as before; every new form keeps the voice rules but a value's four words (as the
    /// long date ranges do); fails_when=a Lancaster share reads like a New York one, a New York share gains
    /// a place, or a string breaks a rule; no_claim=how the picture draws the line (`SharedWalkCard`).
    @Test func sharesOutsideNewYorkNameThePlace() {
        let lancaster = SharedWalk(
            firstDay: WalkedDayKey(value: 20261103), lastDay: WalkedDayKey(value: 20261109), blockIDs: [1, 2],
            meters: 400, newCount: 1, isEstimate: false, regionID: 2
        )
        let newYork = SharedWalk(
            firstDay: WalkedDayKey(value: 20261103), lastDay: WalkedDayKey(value: 20261109), blockIDs: [1, 2],
            meters: 400, newCount: 1, isEstimate: false
        )
        // #251 PR B: region 2's place reads "Los Angeles County" (both areas counted).
        #expect(AppCopy.sharedWalkText(lancaster).text == "2 blocks, 1 new, 0.2 miles. Los Angeles County, Nov 3\u{2013}9, 2026.")
        #expect(AppCopy.sharedWalkText(newYork).text == "2 blocks, 1 new, 0.2 miles. Nov 3\u{2013}9, 2026.")
        #expect(AppCopy.sharedWalkLinkTitle(lancaster).text == "Walk, Los Angeles County, Nov 3\u{2013}9, 2026")
        #expect(AppCopy.sharedWalkPictureValue(lancaster).text.hasPrefix("Los Angeles County, November 3 to November 9, 2026"))
        #expect(AppCopy.sharedWalkPlacedDates(newYork) == "Nov 3\u{2013}9, 2026")
        let copies = [
            AppCopy.sharedWalkText(lancaster), AppCopy.sharedWalkPictureValue(lancaster),
            AppCopy.sharedWalkLinkTitle(lancaster)
        ]
        for copy in copies {
            for rule in VoiceRule.allCases where rule != .valueShape {
                #expect(rule.passes(copy), "\(rule) fails for \"\(copy.text)\"")
            }
        }
        #expect(AppCopy.YourBlocks.lancasterShort.copy.text == "AV")
    }

    // MARK: Fixtures

    private static func pacificDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: hour)
        return WalkedDayKey.calendar(in: pacific).date(from: parts) ?? .distantPast
    }

    /// A walk along y (0: block 10 in the south, 80: block 20 in the north), 10 m a fix at 1.4 m/s from `x`.
    private static func walk(y: Double, at start: Date, x: Double = 0) -> [WalkedPointSnapshot] {
        (0 ... 8).map { step in
            WalkedPointSnapshot(
                coordinate: F.coordinate(x: x + Double(step) * 10, y: y),
                recordedAt: start.addingTimeInterval(Double(step) * 7)
            )
        }
    }

    private struct Harness {
        let viewModel: StreetsWalkedViewModel
        let context: ModelContext
    }

    private func makeHarness() throws -> Harness {
        let container = try makeInMemoryModelContainer()
        let defaults = try #require(UserDefaults(suiteName: "RegionWalksTests.\(UUID().uuidString)"))
        let motion = FakeMotionProvider()
        let viewModel = StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(),
            modelContainer: container,
            recorder: WalkRecorder(
                modelContainer: container,
                userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access },
                backend: FakeWalkBackend(),
                now: { Date() }
            ),
            userDefaults: defaults,
            motion: motion,
            matcher: R.actor(container, motion: motion),
            firstCountRetryDelay: .zero
        )
        return Harness(viewModel: viewModel, context: container.mainContext)
    }
}
