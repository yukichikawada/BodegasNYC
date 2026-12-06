//
//  DrivingScreensTests.swift
//  BodegasNYCTests
//
//  #251 PR C: what the Los Angeles screens read. The summary numbers behind
//  Your Blocks' rows (either count, the second line, freeway miles by
//  tenths, route order), the map layers, the map button's scope rule, the
//  calendar's marks, the shared walk's place, palette and voice by region,
//  and the new strings' voice. A made-up two-area region with driving stands
//  in for Los Angeles County where the real file is not needed.
//

import Foundation
import MapKit
import Testing

@testable import BodegasNYC

@MainActor
struct DrivingScreensTests {
    private typealias F = StreetFixtures

    static let near = Area(code: 1, name: "Near", shortName: "NR", modes: [.walking, .driving])
    static let rest = Area(code: 2, name: "Rest", shortName: "RS", modes: [.walking, .driving], isListed: false)
    static let region = Region(
        id: 9,
        name: "Driving Region",
        shortName: "DR",
        timeZone: TimeZone(identifier: "America/Los_Angeles")!,
        bounds: RegionBounds(minLatitude: 40, maxLatitude: 41.5, minLongitude: -74.5, maxLongitude: -73.5),
        center: Coordinate(latitude: 40.75, longitude: -73.99),
        span: 0.2,
        distanceStyle: .miles,
        streetFile: "test-region",
        areas: [near, rest],
        voice: .southernCalifornia,
        palette: .losAngeles
    )

    /// Area 1: three 100 m street blocks on y = 0. Area 2: two 100 m street
    /// blocks on y = 2,000. Route 405: block 10 (1,000 m) and block 11
    /// (500 m), freeways of area 2 on y = 4,000. Route 5: block 12 (200 m).
    static func grid() -> StreetGrid {
        func street(_ id: UInt32, _ area: UInt8, x: Double, y: Double, length: Double = 100) -> StreetGrid.Segment {
            StreetGrid.Segment(
                physicalID: id, areaCode: area, coordinates: [F.coordinate(x: x, y: y), F.coordinate(x: x + length, y: y)]
            )
        }
        var freeways = [street(10, 2, x: 0, y: 4_000, length: 1_000), street(11, 2, x: 1_000, y: 4_000, length: 500),
                        street(12, 2, x: 0, y: 6_000, length: 200)]
        for index in freeways.indices { freeways[index].roadClass = StreetGrid.freewayClass }
        let segments = [street(1, 1, x: 0, y: 0), street(2, 1, x: 100, y: 0), street(3, 1, x: 200, y: 0),
                        street(4, 2, x: 0, y: 2_000), street(5, 2, x: 100, y: 2_000)] + freeways
        return StreetGrid(
            regionID: 9,
            segments: segments,
            routes: [StreetGrid.Route(id: 405, name: "I-405", physicalIDs: [10, 11]),
                     StreetGrid.Route(id: 5, name: "I-5", physicalIDs: [12])]
        )
    }

    /// Tenths 0 to `count - 1` set.
    static func mask(_ count: Int) -> UInt16 { UInt16((1 << count) - 1) }

    /// Walked: 1, 2, 4. Driven: 2, 3, freeway 10 at 6 tenths, freeway 11 at 3 tenths.
    static func summary() -> WalkedSummary {
        WalkedSummary(
            masks: [1: mask(10), 2: mask(10), 4: mask(8)],
            driven: [2: mask(10), 3: mask(7), 10: mask(6), 11: mask(3)],
            grid: grid(),
            region: region
        )
    }

    // MARK: Summary and Your Blocks

    /// protects=DS3.2's numbers: per area blocks walked or driven counted once (Near: 1, 2 walked, 2, 3
    /// driven, 3 either), the second line's walked and driven counts, freeways in no count;
    /// fails_when=a block walked and driven counts twice, a freeway is counted, or the second line drops a
    /// mode; no_claim=real matching (PR B's tests) and the real county file.
    @Test func yourBlocksRowsCountEitherOnceWithTheSecondLine() {
        let summary = Self.summary()
        let near = try! #require(summary.modeCounts.first { $0.area == Self.near })
        #expect((near.walked, near.driven, near.either, near.total) == (2, 2, 3, 3))
        let content = YourBlocksRegion(
            region: Self.region, countState: .ready, hasCounted: true,
            progress: summary.progress, modeCounts: summary.modeCounts, routes: summary.routes
        )
        #expect(content.citywide.walked == 4 && content.citywide.total == 5)
        #expect(content.citywide.modes == YourBlocksContent.ModeLine(walked: 3, driven: 2))
        #expect(content.areas.map(\.area) == [Self.near], "the unlisted area has a row")
        #expect(content.areas.first?.modes == YourBlocksContent.ModeLine(walked: 2, driven: 2))
        #expect(content.citywide.accessibilityLabel
            == "Driving Region, 4 of 5 blocks, 80 percent, 3 walked, 2 driven.")
    }

    /// protects=DS3.1's freeway miles by tenths: a block's driven share is its driven tenths of ten times its
    /// length (1,000 m at 6 tenths is 600 m, 500 m at 3 tenths is 150 m), and PR B's whole-block metres stay;
    /// fails_when=a partly driven long block reads as zero or whole; no_claim=the route table of the real file.
    @Test func freewayMilesCountByTenths() throws {
        let grid = Self.grid()
        let long = grid.length(of: try #require(grid.index(ofPhysicalID: 10)))
        let short = grid.length(of: try #require(grid.index(ofPhysicalID: 11)))
        let route = try #require(Self.summary().routes.first { $0.routeID == 405 })
        #expect(abs(route.drivenTenthMeters - (0.6 * long + 0.3 * short)) < 0.01)
        #expect(abs(route.drivenMeters - long) < 0.01, "PR B's whole blocks: only the 6-tenths block")
        #expect(abs(route.totalMeters - (long + short)) < 0.01)
        let row = YourBlocksFreeway(route, voice: .southernCalifornia)
        #expect(row.name == "the 405")
        #expect(row.milesText == "0.4 of 0.9 miles")
        // Half the route by tenths, give or take the fixture's metres: 49 or 50 percent, rounded down.
        #expect(row.percent == .whole(49) || row.percent == .whole(50))
        #expect(row.accessibilityLabel == "the 405, 0.4 of 0.9 miles, \(AppCopy.spokenPercent(row.percent))")
    }

    /// protects=DS3.1's order: routes with something driven first, by number, then the rest by number;
    /// fails_when=an undriven route leads or numbers are out of order; no_claim=none beyond protects.
    @Test func routesWithADriveComeFirstByNumber() {
        func route(_ id: UInt16, _ driven: Double) -> RouteProgress {
            var route = RouteProgress(routeID: id, name: "", drivenMeters: 0, totalMeters: 100)
            route.drivenTenthMeters = driven
            return route
        }
        let ordered = RouteProgress.ordered([route(405, 0), route(110, 5), route(5, 0), route(14, 1)])
        #expect(ordered.map(\.routeID) == [14, 110, 5, 405])
    }

    /// protects=DS3.1's figures: "31 of 96 miles", one decimal under 10, the driven part rounded down;
    /// fails_when=a part reads as the whole or miles lose their decimal under 10; no_claim=none beyond protects.
    @Test func freewayMilesText() {
        let mile = BlockDistance.metersPerMile
        #expect(AppCopy.freewayMiles(drivenMeters: 31.7 * mile, totalMeters: 96.2 * mile) == "31 of 96 miles")
        #expect(AppCopy.freewayMiles(drivenMeters: 0, totalMeters: 96 * mile) == "0 of 96 miles")
        #expect(AppCopy.freewayMiles(drivenMeters: 4.19 * mile, totalMeters: 4.2 * mile) == "4.1 of 4.2 miles")
    }

    /// protects=QA's finding on DS3.1: a route with a drive that rounds down to zero miles reads "Under 0.1 of
    /// 4.2 miles" (VoiceOver "the 5, under 0.1 of 4.2 miles, 1.1 percent"), never "0 of" beside a percent
    /// above zero, while nothing driven stays "0 of 4.2 miles"; fails_when=a small drive reads "0 of", or no
    /// drive reads "Under 0.1"; no_claim=none beyond protects.
    @Test func aDriveUnderATenthOfAMileSaysSo() {
        let mile = BlockDistance.metersPerMile
        #expect(AppCopy.freewayMiles(drivenMeters: 80, totalMeters: 4.2 * mile) == "Under 0.1 of 4.2 miles")
        #expect(AppCopy.freewayMiles(drivenMeters: 0, totalMeters: 4.2 * mile) == "0 of 4.2 miles")
        let row = YourBlocksFreeway(routeID: 5, drivenMeters: 80, totalMeters: 4.2 * mile, voice: .southernCalifornia)
        #expect(row.milesText == "Under 0.1 of 4.2 miles")
        #expect(row.percentText == "1.1%")
        #expect(row.accessibilityLabel == "the 5, under 0.1 of 4.2 miles, 1.1 percent")
        for rule in [VoiceRule.noExclamation, .noEmoji, .noFirstPersonPlural, .noAppName, .noEmDash] {
            #expect(rule.passes(CopyString(kind: .body, text: row.milesText)))
        }
    }

    /// protects=the map's three layers: walked only, driven only, and both are disjoint and draw every block
    /// once; with nothing driven the walked trail is every walked run, as in New York; fails_when=a block
    /// walked and driven draws as a plain walk or drive, or a region without driving gets layers;
    /// no_claim=MapKit's drawing (the tile screenshots).
    @Test func layersSplitWalkedDrivenAndBoth() {
        let summary = Self.summary()
        let layers = summary.layers
        func ids(_ index: WalkedRunIndex) -> Set<UInt32> { Set(index.runs.map(\.id)) }
        #expect(ids(layers.both) == [2])
        #expect(ids(layers.walkedOnly) == [1, 4])
        #expect(ids(layers.drivenOnly).contains(3))
        let walking = WalkedSummary(masks: [1: Self.mask(10)], grid: Self.grid(), region: Self.region)
        #expect(walking.modeRuns == nil)
        #expect(walking.layers.walkedOnly == walking.runIndex)
    }

    /// protects=a drive reaches the screens: a summary whose walked runs did not change but whose drives did
    /// advances `runsVersion` (the view model publishes on it); fails_when=a drive-only pass is never shown;
    /// no_claim=the store's caching (PR B).
    @Test func aDriveAloneMovesTheVersion() {
        let before = WalkedSummary(masks: [1: Self.mask(10)], grid: Self.grid(), region: Self.region)
        let after = WalkedSummary(
            masks: [1: Self.mask(10)], driven: [3: Self.mask(10)], grid: Self.grid(), region: Self.region
        ).reconciled(with: before)
        #expect(after.runsVersion == before.runsVersion + 1)
        let same = WalkedSummary(masks: [1: Self.mask(10)], grid: Self.grid(), region: Self.region).reconciled(with: before)
        #expect(same.runsVersion == before.runsVersion)
    }

    /// protects=DS3.6, DS3.7: in a driving region the Motion row carries the drives line and the off-street
    /// line drops the zero line; New York shows neither; fails_when=the drives line shows in New York or the
    /// zero line shows off the streets; no_claim=the sheet's layout (UI test).
    @Test func motionLineAndOffStreetFollowTheRegion() {
        func content(_ region: Region, offStreet: Bool) -> YourBlocksContent {
            YourBlocksContent(
                countState: .ready, hasCounted: true, region: region,
                progress: region.countedAreas.map { AreaProgress(area: $0, walked: 0, total: 5) },
                isRecording: true, motion: .denied, isOffStreet: offStreet
            )
        }
        #expect(content(Self.region, offStreet: false).showsDrivesNeedMotion)
        #expect(!content(.newYorkCity, offStreet: false).showsDrivesNeedMotion)
        let off = content(Self.region, offStreet: true)
        #expect(off.isOffStreet && !off.showsZeroLine)
    }

    // MARK: Map button

    /// protects=DS3.3's scope: a listed area at the map's centre ("AV") is the scope; the unlisted area, or a
    /// view centred off every listed street, is the region ("LA"); New York's one-area rule is unchanged;
    /// fails_when=the county area becomes a scope of its own, or Lancaster reads while the centre is away;
    /// no_claim=the real county's cells (UI test on the real file).
    @Test func theButtonReadsTheListedAreaAtTheCentreElseTheRegion() {
        let mask = Self.grid().areaMask(areas: Self.region.countedAreas)
        func frame(x: Double, y: Double, meters: Double) -> MKCoordinateRegion {
            MKCoordinateRegion(
                center: F.coordinate(x: x, y: y).clLocationCoordinate,
                latitudinalMeters: meters, longitudinalMeters: meters
            )
        }
        #expect(mask.scope(for: frame(x: 150, y: 0, meters: 300)) == Self.near)
        // A wide view centred on Near still reads Near: its streets are at the centre.
        #expect(mask.scope(for: frame(x: 150, y: 0, meters: 6_000)) == Self.near)
        #expect(mask.scope(for: frame(x: 150, y: 2_000, meters: 300)) == nil)
        #expect(mask.scope(for: frame(x: 150, y: 1_000, meters: 6_000)) == nil)
        #expect(StreetsWalkedViewModel.buttonScope(Self.rest, in: Self.region) == nil)
        #expect(StreetsWalkedViewModel.buttonScope(Self.near, in: Self.region) == Self.near)
        #expect(StreetsWalkedViewModel.buttonScope(.brooklyn, in: .newYorkCity) == .brooklyn)
    }

    /// protects=DS3.3's labels: region 2 reads "LA" and "Los Angeles County" for its own scope and "AV" and
    /// "Lancaster" for Lancaster; VoiceOver and the large-content viewer name the place in full;
    /// fails_when=the button says "AV" for the county or speaks the short label; no_claim=the drawn capsule.
    @Test func losAngelesLabelsOnTheButton() {
        let county = Region.lancaster
        let progress = county.countedAreas.map { AreaProgress(area: $0, walked: 1, total: 100_000) }
        func face(_ scope: Area?) -> StreetsWalkedButtonFace {
            StreetsWalkedButtonFace(
                hasHistory: true, recordingState: .off, count: .ready, scope: scope, region: county, progress: progress
            )
        }
        #expect(face(nil).scopeLabel == "LA")
        #expect(face(nil).accessibilityValue == "Los Angeles County, less than 0.1 percent")
        #expect(face(nil).largeContentTitle == "Los Angeles County <0.1%")
        #expect(face(.lancaster).scopeLabel == "AV")
        #expect(face(.lancaster).accessibilityValue == "Lancaster, less than 0.1 percent")
        #expect(county.placeName == "Los Angeles County" && county.placeShortName == "LA")
    }

    // MARK: Calendar

    /// protects=DS3.4's marks: a walked day has the dot, a driven day the dash and opens, a day with both
    /// shows both and reads both lines; a walk-only day reads as before; fails_when=a drive-only day is not
    /// a button, or VoiceOver drops a mode; no_claim=the drawn dash (UI test and screenshots).
    @Test func calendarMarksWalkedDrivenAndBoth() {
        let walkDay = WalkedDayKey(value: 20261123), driveDay = WalkedDayKey(value: 20261124)
        let bothDay = WalkedDayKey(value: 20261125)
        let walked = WalkedHistory(days: [
            WalkedDaySummary(day: walkDay, walkedIDs: [1, 2], newCount: 2, meters: 2_253),
            WalkedDaySummary(day: bothDay, walkedIDs: Set(1 ... 14), newCount: 1, meters: 2_253)
        ], cumulative: [], estimatedThroughDay: nil, version: 1)
        let driven = WalkedHistory(days: [
            WalkedDaySummary(day: driveDay, walkedIDs: [3], newCount: 1, meters: 500),
            WalkedDaySummary(day: bothDay, walkedIDs: Set(1 ... 212), newCount: 0, meters: 28_968)
        ], cumulative: [], estimatedThroughDay: nil, version: 1)
        let month = WalkMonth.month(
            WalkedDayKey(year: 2026, month: 11, day: 1), history: walked, today: WalkedDayKey(value: 20261127),
            layout: YourWalksContent.layoutCalendar(in: Self.region.timeZone),
            drivenHistory: driven, dayPalettes: [walkDay: .losAngeles]
        )
        func day(_ key: WalkedDayKey) -> WalkCalendarDay { month.days.first { $0.key == key }! }
        #expect(day(walkDay).isWalked && !day(walkDay).isDriven && day(walkDay).palette == .losAngeles)
        #expect(!day(driveDay).isWalked && day(driveDay).isDriven && day(driveDay).opensDay)
        #expect(day(bothDay).isWalked && day(bothDay).isDriven)
        #expect(day(bothDay).accessibilityLabel
            == "Wednesday, November 25, 14 blocks walked, 1.4 miles, 212 blocks driven, 18 miles.")
        #expect(day(walkDay).accessibilityLabel == "Monday, November 23, 2 blocks, 2 new, 1.4 miles.")
        #expect(month.openedDays.map(\.key) == [walkDay, driveDay, bothDay])
        #expect(month.modeLines == ["14 blocks walked, 2.8 miles", "212 blocks driven, 18.3 miles"])
        let content = YourWalksContent(
            countState: .ready, hasHistory: true, history: .empty, historyFailed: false, isRecording: false,
            pausedProblem: nil, now: Date(), layout: YourWalksContent.layoutCalendar(in: Self.region.timeZone),
            drivenHistory: driven
        )
        #expect(content.phase == .ready, "someone with drives and no walks has a calendar")
    }

    // MARK: Shared walk place, palette and voice

    /// protects=item 9: a shared walk names the area walked: Lancaster for a walk in Lancaster, "Los Angeles
    /// County" elsewhere or across both, nothing in New York (as before); fails_when=a Lancaster walk reads
    /// the county or a county walk reads Lancaster; no_claim=a link made by an older build (no area).
    @Test func aSharedWalkNamesTheAreaWalked() {
        func walk(_ ids: Set<UInt32>, region: Int) -> SharedWalk {
            SharedWalk(firstDay: WalkedDayKey(value: 20261103), lastDay: WalkedDayKey(value: 20261103),
                       blockIDs: ids, meters: 100, newCount: 0, isEstimate: false, regionID: region)
        }
        let grid = Self.grid()
        #expect(walk([1, 2], region: 9).placed(on: grid).areaCode == 1)
        #expect(walk([1, 4], region: 9).placed(on: grid).areaCode == nil)
        var lancaster = walk([1], region: 2)
        lancaster.areaCode = Area.lancaster.code
        #expect(AppCopy.sharedWalkPlace(lancaster) == "Lancaster")
        lancaster.areaCode = Area.losAngelesCounty.code
        #expect(AppCopy.sharedWalkPlace(lancaster) == "Los Angeles County")
        lancaster.areaCode = nil
        #expect(AppCopy.sharedWalkPlace(lancaster) == "Los Angeles County")
        #expect(AppCopy.sharedWalkPlace(walk([1], region: 1)) == nil)
    }

    /// protects=the recap names each month by the area walked, as a shared walk is named: a month walked only in
    /// the listed area reads its name ("Near", as "Lancaster"), a month across both or only elsewhere the
    /// region's ("Driving Region", as "Los Angeles County"), in the place line, the band's month and the
    /// spoken value; without the parsed file the region's; fails_when=a month walked only in Lancaster reads
    /// the county, or the place is the same for every month; no_claim=the drawn frames and video (same
    /// `month.place`, not rendered here) and the real county file.
    @Test func theRecapNamesEachMonthByTheAreaWalked() {
        let history = WalkedHistory(days: [
            WalkedDaySummary(day: WalkedDayKey(value: 20261015), walkedIDs: [1, 4], newCount: 2, meters: 200),
            WalkedDaySummary(day: WalkedDayKey(value: 20261103), walkedIDs: [1, 2], newCount: 1, meters: 200),
            WalkedDaySummary(day: WalkedDayKey(value: 20261203), walkedIDs: [4], newCount: 1, meters: 100)
        ], cumulative: [], estimatedThroughDay: nil, version: 1)
        var recap = try! #require(WalkRecap(history: history, today: WalkedDayKey(value: 20261205)))
        recap.place = Self.region.placeName
        recap.placeByArea = RecapPlace(region: Self.region, grid: Self.grid())
        let october = recap.month(RecapMonth(WalkedDayKey(value: 20261015)))
        let november = recap.month(RecapMonth(WalkedDayKey(value: 20261103)))
        let december = recap.month(RecapMonth(WalkedDayKey(value: 20261203)))
        #expect(october.place == "Driving Region" && november.place == "Near" && december.place == "Driving Region")
        let text = WalkRecapText(month: november, presentation: .totals, bodegasAdded: 0)
        #expect(text.bandMonth == "Near \u{00B7} November 2026")
        #expect(AppCopy.recapSpokenValue(text).text.hasPrefix("Near, November 2026"))
        recap.placeByArea = RecapPlace(region: Self.region, grid: nil)
        #expect(recap.month(RecapMonth(WalkedDayKey(value: 20261103))).place == "Driving Region")
        // Region 2's real names by the same rule.
        #expect(Region.lancaster.walkPlaceName(areaCode: Area.lancaster.code) == "Lancaster")
        #expect(Region.lancaster.walkPlaceName(areaCode: Area.losAngelesCounty.code) == "Los Angeles County")
        #expect(Region.lancaster.walkPlaceName(areaCode: nil) == "Los Angeles County")
    }

    /// protects=DS1, DS2: Los Angeles County takes the Pacific palette and the Southern California voice, New
    /// York keeps its own, and `voiced` returns New York's string unchanged; fails_when=a New York string or
    /// colour changes, or Los Angeles reads New York's names; no_claim=the asset values (screenshots).
    @Test func paletteAndVoiceFollowTheRegion() {
        #expect(Region.lancaster.palette == .losAngeles && Region.lancaster.voice == .southernCalifornia)
        #expect(Region.newYorkCity.palette == .newYork && Region.newYorkCity.voice == .newYork)
        #expect(!Region.newYorkCity.hasDriving && Region.lancaster.hasDriving)
        #expect(RegionPalette.of(regionID: 2) == .losAngeles && RegionPalette.of(regionID: 1) == .newYork)
        #expect(AppCopy.voiced(AppCopy.YourWalks.title.copy, .calendarTitle, in: .newYork).text == "Your Walks")
        #expect(AppCopy.voiced(AppCopy.YourWalks.title.copy, .calendarTitle, in: .southernCalifornia).text
            == "Walks and Drives")
        #expect(AppCopy.voiced(.emptyNoStreetsBody, .zeroBody, in: .newYork).text
            == "Walk somewhere. This fills in on its own.")
        #expect(AppCopy.SoCal.featureTitle.copy.text == "Your Streets")
        #expect(Region.lancaster.listedAreas == [.lancaster])
        #expect(Region.newYorkCity.listedAreas == Region.newYorkCity.areas)
    }

    /// protects=the new strings' voice: every Southern California string and template passes the voice rules
    /// (the templates the five global ones); fails_when=a string breaks a rule; no_claim=tone.
    @Test func southernCaliforniaCopyKeepsTheVoice() {
        let global: [VoiceRule] = [.noExclamation, .noEmoji, .noFirstPersonPlural, .noAppName, .noEmDash]
        for copy in AppCopy.SoCal.allCases.map(\.copy) {
            for rule in VoiceRule.allCases { #expect(rule.passes(copy), "\(rule): \(copy.text)") }
        }
        let summaries = [
            WalkedDaySummary(day: WalkedDayKey(value: 20261103), walkedIDs: [1], newCount: 0, meters: 40),
            WalkedDaySummary(day: WalkedDayKey(value: 20261103), walkedIDs: Set(1 ... 1_204), newCount: 0, meters: 28_968)
        ]
        var templates = [
            AppCopy.freewayName(405, in: .southernCalifornia),
            AppCopy.freewayRowLabel(5, drivenMeters: 0, totalMeters: 100, in: .southernCalifornia)
        ]
        for summary in summaries {
            templates += [TravelMode.walking, .driving].map { AppCopy.walkDayModeLine(summary, mode: $0) }
        }
        templates.append(AppCopy.modeCountLine(walked: 1_204, driven: 0))
        for text in templates {
            for rule in global { #expect(rule.passes(CopyString(kind: .body, text: text)), "\(rule): \(text)") }
        }
        for count in [0, 1, 1_904] {
            let parts = AppCopy.modeCountParts(walked: count, driven: count)
            for rule in VoiceRule.allCases { #expect(rule.passes(parts.walked) && rule.passes(parts.driven)) }
        }
        #expect(AppCopy.walkDayModeLine(summaries[0], mode: .walking) == "1 block walked, less than 0.1 miles")
    }
}
