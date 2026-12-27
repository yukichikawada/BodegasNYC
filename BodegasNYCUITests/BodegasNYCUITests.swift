//
//  BodegasNYCUITests.swift
//  BodegasNYCUITests
//
//  Created by Yukichi Kawada on 7/21/26.
//

import XCTest

/// Runs against the app's DEBUG `-UITestFixtures` seam (#101): one fixture
/// bodega served locally, no network or hosted database.
final class BodegasNYCUITests: XCTestCase {
    /// Must match `UITestFixtures.bodegaName` in the app target.
    private static let fixtureBodegaName = "Fixture Deli"
    /// Must match `FixtureURLProtocol.captionedPhotoCaption`.
    private static let fixtureCaption = "The cat runs the counter."
    /// Must match `FixtureURLProtocol.longPhotoCaption`.
    private static let fixtureLongCaption = "The menu board is handwritten, mostly trustworthy. "
        + "Chopped cheese, unadvertised, is available anyway. Hot sauce lives behind the register."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The app's "now" in every `-UITestWalkedDays` launch (`-UITestNow`, #201), and the instant `walkDay`
    /// counts from, so the walk days the tests name are the app's whenever the suite runs. 2:18 am on
    /// November 27 is before the 4 am day start (today's walk day is November 26) and, with yesterday's walk
    /// on November 25, keeps the Share a Walk picker's preset and today in one month: the picker opens on the
    /// preset's month, so a today in the next month (the 1st, or the 2nd before 4 am) is not on screen.
    private static let pinnedNow = ISO8601DateFormatter().date(from: "2026-11-27T02:18:00-05:00")!

    /// Launches past onboarding, onto the map, with the fixture bodega, and
    /// past the Streets Walked intro (#126) unless `seenStreetsWalkedIntro`
    /// is false. With `-UITestWalkedDays` the app's clock is `pinnedNow`.
    @MainActor
    private func launchWithFixtures(
        _ extraArguments: [String] = [],
        seenStreetsWalkedIntro: Bool = true
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            // NSArgumentDomain overrides UserDefaults: skip onboarding.
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", seenStreetsWalkedIntro ? "YES" : "NO",
            // Recording off: the persisted intent outlives a run on the pinned device (#227).
            "-streetsWalked.isTrackingEnabled", "NO"
        ] + extraArguments
        if extraArguments.contains("-UITestWalkedDays") {
            app.launchArguments += ["-UITestNow", ISO8601DateFormatter().string(from: Self.pinnedNow)]
        }
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// One launch (#328) for the intro, the photo that fails until Retry (`-UITestPhotoFailsUntilRetry` changes only it)
    /// and the add tip: the swipe leaves the map with no intro, the photo part opens the detail and goes Back, which is
    /// what the tip waits for, and the tip, flicked away, goes last. An activity named after each old test wraps its
    /// part, so a failure names it.
    @MainActor
    func testTheIntroAFailedPhotoAndTheAddTip() throws {
        // A device another test left in landscape would fail this one.
        XCUIDevice.shared.orientation = .portrait
        let app = launchWithFixtures(
            ["-UITestPhotoFailsUntilRetry", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
                + BottomCardParts.addTipArguments,
            seenStreetsWalkedIntro: false
        )
        XCTContext.runActivity(named: "testStreetsWalkedIntroPresentsClosesAndReopens") { _ in
            streetsWalkedIntroPresentsClosesAndReopens(app)
        }
        XCTContext.runActivity(named: "testPhotoViewerRetriesAFailedPhoto") { _ in photoViewerRetriesAFailedPhoto(app) }
        XCTContext.runActivity(named: "testTheAddTipIsFlickedAway") { _ in BottomCardParts.theAddTipIsFlickedAway(app) }
    }

    /// protects: on a map that has never shown the Streets Walked intro, with recording off, the sheet presents on
    /// its own; Not Now closes it with no permission prompt; the map's floating Streets Walked button reopens it
    /// (since #213 PR 2, which retired the menu's How Streets Walked Works row); a swipe down closes it (#126
    /// AC1, AC7, AC8).
    /// fails_when: the sheet never appears, Not Now or the swipe leaves it up, Not Now shows a system location
    /// alert, or the floating button does not reopen it.
    /// no_claim: the 1.5 s timing, the gate's other inputs (unit tests), that it shows only once across launches
    /// (the argument domain overrides the persisted flag), Start Recording's prompts (live QA), the layout. The
    /// pinned device's on-disk walk store is assumed empty and recording off (`-streetsWalked.isTrackingEnabled NO`).
    @MainActor
    private func streetsWalkedIntroPresentsClosesAndReopens(_ app: XCUIApplication) {
        let headline = app.staticTexts["The blocks you walk, drawn in."]
        XCTAssertTrue(headline.waitUntilExists(timeout: 20), "the intro never presented")
        let notNow = app.buttons["Not Now"]
        XCTAssertTrue(notNow.exists, "the intro has no Not Now")
        XCTAssertTrue(app.buttons["Start Recording"].exists, "the intro has no Start Recording")
        notNow.tap()
        XCTAssertTrue(headline.waitUntilGone(timeout: 5), "Not Now left the intro up")
        XCTAssertTrue(staysFalse(for: 1) { app.alerts.firstMatch.exists }, "Not Now raised an alert")

        let button = app.buttons["map.streetsWalked"]
        XCTAssertTrue(button.waitUntilExists(timeout: 10), "the floating Streets Walked button never appeared")
        button.tapAtRest()
        XCTAssertTrue(headline.waitUntilExists(timeout: 5), "the floating button did not reopen the intro")

        // A drag from the sheet's title bar to the bottom of the screen (a
        // plain swipeDown on the bar did not move the sheet, 2026-10-29).
        let bar = app.navigationBars["Streets Walked"]
        let top = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let bottom = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
        top.press(forDuration: 0.1, thenDragTo: bottom, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(headline.waitUntilGone(timeout: 5), "swipe down left the intro up")
    }

    /// One launch for the pin-to-detail check, the photo viewer, which starts on that detail (#236), and the data
    /// points in landscape, which scroll it and so go last (#311; `-UITestDataPoints` changes only them). An
    /// activity named after each old test wraps its part, so a failure names it.
    @MainActor
    func testTappingPinOpensTheDetailItsPhotoViewerAndDataPoints() throws {
        // A device another test left in landscape would fail this one.
        XCUIDevice.shared.orientation = .portrait
        let app = launchWithFixtures(["-UITestDataPoints", "mixed"])
        XCTContext.runActivity(named: "testTappingPinOpensBodegaDetail") { _ in tappingPinOpensBodegaDetail(app) }
        XCTContext.runActivity(named: "testThumbnailOpensPagingPhotoViewer") { _ in thumbnailOpensPagingPhotoViewer(app) }
        XCTContext.runActivity(named: "testDetailDataPointsKeepTheRowInLandscape") { _ in
            DataPointsParts.detailDataPointsKeepTheRowInLandscape(app)
        }
    }

    /// Tapping a bodega's pin pushes its detail (the Marker-to-Annotation
    /// and pin-to-detail paths, #23/#24).
    @MainActor
    private func tappingPinOpensBodegaDetail(_ app: XCUIApplication) {
        let pin = app.buttons[Self.fixtureBodegaName].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 20), "fixture pin never appeared on the map")
        pin.tap()

        let detailTitle = app.navigationBars[Self.fixtureBodegaName]
        XCTAssertTrue(detailTitle.waitUntilExists(timeout: 10), "detail title never appeared after tapping the pin")
    }

    // The top bar, search and Show on Map from a search-opened detail are in
    // `FiltersSearchUITests` (#213, which retired the Map/List switch tests).

    /// protects: tapping a thumbnail opens the viewer on that photo, swipes page in gallery order with the
    /// counter right at the last photo, and both the close button and a swipe down close it (#107 AC 1, AC 3).
    /// fails_when: the viewer opens on another photo, a swipe does not page or pages past the end, the counter
    /// is wrong, or either close path leaves the viewer up.
    /// no_claim: zoom, gesture feel, the zoom transition's look, VoiceOver (live QA); fixture photos are 3
    /// generated greys served by `FixtureURLProtocol`. Starts on the fixture's detail, opened from its pin by
    /// `tappingPinOpensBodegaDetail`.
    @MainActor
    private func thumbnailOpensPagingPhotoViewer(_ app: XCUIApplication) {
        let secondThumbnail = app.buttons["Photo 2 of 3"]
        XCTAssertTrue(secondThumbnail.waitUntilExists(timeout: 10), "gallery thumbnails never appeared")
        secondThumbnail.tap()

        let counter = app.staticTexts["photoViewer.counter"]
        XCTAssertTrue(counter.waitUntilExists(timeout: 10), "viewer never opened")
        XCTAssertEqual(counter.label, "2 of 3", "viewer did not open on the tapped photo")

        // QA P2: the page fills the screen whether or not the controls show,
        // so the photo is centred and does not move when they toggle.
        let page = app.images["Photo 2 of 3"]
        XCTAssertTrue(page.waitUntilExists(timeout: 10), "viewer page image never loaded")
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(page.frame, screen, "page does not fill the screen with the controls shown")
        page.tap()
        XCTAssertTrue(counter.waitUntilGone(timeout: 5), "single tap did not hide the controls")
        XCTAssertEqual(settledFrame(of: page), screen, "page moved when the controls hid")
        page.tap()
        XCTAssertTrue(counter.waitUntilExists(timeout: 5), "single tap did not show the controls again")
        XCTAssertEqual(settledFrame(of: page), screen, "page moved when the controls came back")

        app.swipeLeft()
        XCTAssertTrue(waitForLabel(counter, "3 of 3"), "swipe left did not page forward")

        // PR 2: photo 3's caption runs past three lines, so the band offers
        // More; expanded, the whole caption shows in a scroll capped at half
        // the screen (design D2).
        let more = app.buttons["photoViewer.captionMore"]
        XCTAssertTrue(more.waitUntilExists(timeout: 5), "a long caption shows no More")
        more.tap()
        XCTAssertTrue(more.waitUntilGone(timeout: 5), "More stayed after expanding")
        let expandedScroll = app.scrollViews["photoViewer.captionScroll"]
        XCTAssertTrue(expandedScroll.waitUntilExists(timeout: 5), "the caption did not expand")
        let expandedText = app.staticTexts.matching(identifier: "photoViewer.captionText").firstMatch
        XCTAssertEqual(expandedText.label, Self.fixtureLongCaption, "the expanded caption is not the whole caption")
        let expandedFrame = settledFrame(of: expandedScroll)
        XCTAssertTrue(screen.contains(expandedFrame), "the expanded caption runs off the screen")
        XCTAssertTrue(expandedFrame.contains(expandedText.frame), "the expanded caption is clipped")
        XCTAssertLessThanOrEqual(expandedFrame.height, screen.height * 0.5, "the expanded caption is over half the screen")

        app.swipeLeft()
        XCTAssertTrue(waitForLabel(counter, "3 of 3"), "paged past the last photo")
        app.swipeRight()
        XCTAssertTrue(waitForLabel(counter, "2 of 3"), "swipe right did not page back")

        app.buttons["photoViewer.close"].tap()
        XCTAssertTrue(counter.waitUntilGone(timeout: 5), "close button left the viewer up")

        app.buttons["Photo 1 of 3"].tap()
        XCTAssertTrue(counter.waitUntilExists(timeout: 10), "viewer did not reopen")
        XCTAssertEqual(counter.label, "1 of 3", "viewer did not reopen on the first photo")

        // PR 2: the first fixture photo is captioned; the band shows with the
        // controls and hides with them (design D2). It overlays the bottom of
        // the page, so the page still fills the screen either way (QA P2).
        let caption = app.staticTexts[Self.fixtureCaption]
        XCTAssertTrue(caption.waitUntilExists(timeout: 5), "caption band missing on the captioned photo")
        let captionedPage = app.images["Photo 1 of 3"]
        XCTAssertTrue(captionedPage.waitUntilExists(timeout: 10), "captioned page image never loaded")
        XCTAssertEqual(settledFrame(of: captionedPage), screen, "the caption band resized the page")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(caption.waitUntilGone(timeout: 5), "caption band stayed up with the controls hidden")
        XCTAssertEqual(settledFrame(of: captionedPage), screen, "page moved when the band hid")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        XCTAssertTrue(caption.waitUntilExists(timeout: 5), "caption band did not come back with the controls")

        app.swipeDown(velocity: .fast)
        XCTAssertTrue(counter.waitUntilGone(timeout: 5), "swipe down left the viewer up")
        XCTAssertTrue(app.navigationBars[Self.fixtureBodegaName].exists, "did not return to the detail")
    }

    /// protects: a viewer page whose image fails shows the voice body and a Retry that reloads that page
    /// (#107 design D17, DT3).
    /// fails_when: the failure shows no body or no Retry, or Retry does not request the image again and show it.
    /// no_claim: the failure state's look or a real network failure; the fixture answers 404 to every request
    /// for photo 3 (gallery thumbnail and viewer page alike) until Retry is tapped, and serves it after (#238).
    /// Ends on the map, the viewer and the detail closed.
    @MainActor
    private func photoViewerRetriesAFailedPhoto(_ app: XCUIApplication) {
        let pin = app.buttons[Self.fixtureBodegaName].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 20), "fixture pin never appeared on the map")
        pin.tap()

        let thirdThumbnail = app.buttons["Photo 3 of 3"]
        XCTAssertTrue(thirdThumbnail.waitUntilExists(timeout: 10), "gallery thumbnails never appeared")
        thirdThumbnail.tap()

        let failureBody = app.staticTexts["That one didn't load."]
        XCTAssertTrue(failureBody.waitUntilExists(timeout: 10), "failed photo shows no failure body")
        let retry = app.buttons["Retry"]
        XCTAssertTrue(retry.exists, "failed photo shows no Retry")
        XCTAssertTrue(staysFalse(for: 1) { app.images["Photo 3 of 3"].exists }, "failed photo shows an image")

        retry.tap()
        XCTAssertTrue(app.images["Photo 3 of 3"].waitUntilExists(timeout: 10), "Retry did not reload the photo")
        XCTAssertFalse(failureBody.exists, "failure body stayed after a successful retry")

        let close = app.buttons["photoViewer.close"]
        close.tapAtRest()
        XCTAssertTrue(close.waitUntilGone(timeout: 5), "close button left the viewer up")
        tapBack(app, from: Self.fixtureBodegaName, to: app.buttons["Filters"].firstMatch)
    }

    /// The walk day `days` before `pinnedNow`'s, as `WalkedDayKey`'s yyyymmdd: New York time, a day starting
    /// at 4 am.
    private static func walkDay(daysBefore days: Int) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let now = pinnedNow
        let startsToday = calendar.component(.hour, from: now) >= 4
        let date = calendar.date(byAdding: .day, value: -days - (startsToday ? 0 : 1), to: now) ?? now
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    /// One `-UITestWalkedDays` launch for the Your Walks, Share a Walk and Export parts (#236, #311). Each Your Walks
    /// part ends with Done, and the sheet and the share form keep their tab, range, path and dates in view state that
    /// a new presentation starts afresh (Calendar, 1 month, yesterday), so the next part opens Your Walks as a fresh
    /// launch would. Then Export, whose menu a tap beside it closes, and last Rewind with a fix that lands in Los
    /// Angeles County (#328; `-UITestFixOnRewind` does nothing before Rewind opens), which leaves that region active. An
    /// activity named after each old test wraps its part, so a failure names it.
    @MainActor
    func testYourWalksShareAndExportWithWalkedDays() throws {
        let app = launchWithFixtures(["-UITestWalkedDays", "-streetsWalked.lastActiveRegion", "1"] + RegionParts.fixOnRewind)
        XCTContext.runActivity(named: "testYourWalksOpensAWalkedDay") { _ in yourWalksOpensAWalkedDay(app) }
        XCTContext.runActivity(named: "testYourWalksProgressSwitchesRange") { _ in yourWalksProgressSwitchesRange(app) }
        XCTContext.runActivity(named: "testYourWalksProgressBarsFollowTheRange") { _ in
            yourWalksProgressBarsFollowTheRange(app)
        }
        XCTContext.runActivity(named: "testShareFromAWalkedDayOpensOnThatDay") { _ in
            shareFromAWalkedDayOpensOnThatDay(app)
        }
        XCTContext.runActivity(named: "testShareFromYourWalksOpensOnTheLatestWalkedDay") { _ in
            shareFromYourWalksOpensOnTheLatestWalkedDay(app)
        }
        XCTContext.runActivity(named: "testShareARangeWithNoBlocksDisablesShare") { _ in
            shareARangeWithNoBlocksDisablesShare(app)
        }
        XCTContext.runActivity(named: "testExportHistoryReachesItsConfirmation") { _ in
            exportHistoryReachesItsConfirmation(app)
        }
        closeSettingsMenu(app)
        XCTContext.runActivity(named: "testRewindKeepsItsDayWhenAFixLandsInAnotherRegion") { _ in
            RegionParts.rewindKeepsItsDayWhenAFixLandsInAnotherRegion(app)
        }
    }

    /// protects: #170 AC 6: the top bar's Your Walks button (#213 DS3; the Streets Walked menu row before) opens
    /// the sheet; with
    /// `-UITestWalkedDays` (walks at noon 100, 35, 9, 3 and 1 days back, in an in-memory store) yesterday is one
    /// button whose label carries its counts, a day without walks is not a button, and the walked day opens
    /// its map, one element whose value is the day's counts; back returns to the calendar and Done closes it.
    /// fails_when: the top bar has no Your Walks, the walked day never becomes a button, a day without walks is
    /// a button, the day map or its value is missing, or Done leaves the sheet up.
    /// no_claim: the layout, colours, the dot or the trail (simulator captures); which blocks the fixture
    /// walks (YourWalksTests.uiFixtureWalksFourDays).
    @MainActor
    private func yourWalksOpensAWalkedDay(_ app: XCUIApplication) {
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()

        let yesterday = app.buttons["yourWalks.day.\(Self.walkDay(daysBefore: 1))"]
        XCTAssertTrue(yesterday.waitUntilExists(timeout: 20), "yesterday never became a walked day")
        XCTAssertTrue(yesterday.label.contains(", 1 block, 1 new, "), "yesterday reads \"\(yesterday.label)\"")
        let unwalked = app.buttons["yourWalks.day.\(Self.walkDay(daysBefore: 2))"]
        XCTAssertTrue(staysFalse(for: 1) { unwalked.exists }, "a day without walks is a button")

        yesterday.tap()
        let map = app.descendants(matching: .any)["Map of this day's walk."].firstMatch
        XCTAssertTrue(map.waitUntilExists(timeout: 10), "the day never showed its map")
        XCTAssertTrue((map.value as? String)?.hasPrefix("1 block, 1 new, ") == true, "the map's value is \(String(describing: map.value))")

        // Yesterday's walk day under `pinnedNow`, as the day's title writes it.
        tapBack(app, from: "Nov 25, 2026", to: yesterday)
        XCTAssertFalse(map.exists, "back left the day's map up")
        app.buttons["Done"].tap()
        XCTAssertTrue(yesterday.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// protects: #170 AC 12 and DS6 end to end: Your Walks' Calendar / Progress switch opens the chart on 1 month,
    /// whose one VoiceOver element reads the headline and the month's gain; the range segments are found by their
    /// spoken names ("1 year", "1 week", DS8.5) and each switches the gain; Calendar comes back with its days.
    /// With `-UITestWalkedDays` five blocks are new on days 100, 35, 9, 3 and 1 back, so the month gains 3, the
    /// year 5 and the week 2.
    /// fails_when: there is no Progress tab, the chart's value is missing or wrong for a range, a segment does
    /// not read its spoken name, or the Calendar does not come back.
    /// no_claim: the line's drawing, scrubbing, the axis or the 0.25 s fade (unit tests, simulator captures).
    @MainActor
    private func yourWalksProgressSwitchesRange(_ app: XCUIApplication) {
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()

        let yesterday = app.buttons["yourWalks.day.\(Self.walkDay(daysBefore: 1))"]
        XCTAssertTrue(yesterday.waitUntilExists(timeout: 20), "the sheet did not open on the Calendar")
        let progress = app.buttons["Progress"].firstMatch
        XCTAssertTrue(progress.waitUntilExists(timeout: 5), "there is no Progress tab")
        progress.tap()

        let chart = app.descendants(matching: .any)["yourWalks.progress.chart"].firstMatch
        XCTAssertTrue(chart.waitUntilExists(timeout: 10), "Progress never showed its chart")
        XCTAssertTrue(
            waitForValue(chart, "5 blocks, 3 new in the past month.", timeout: 20),
            "1 month reads \(String(describing: chart.value))"
        )
        for (segment, value) in [("1 year", "5 blocks, 5 new in the past year."), ("1 week", "5 blocks, 2 new in the past week.")] {
            let button = app.buttons[segment].firstMatch
            XCTAssertTrue(button.waitUntilExists(timeout: 5), "no range segment reads \"\(segment)\"")
            button.tap()
            XCTAssertTrue(waitForValue(chart, value, timeout: 5), "\(segment) reads \(String(describing: chart.value))")
        }

        app.buttons["Calendar"].firstMatch.tap()
        XCTAssertTrue(yesterday.waitUntilExists(timeout: 5), "the Calendar did not come back")
        app.buttons["Done"].tap()
        XCTAssertTrue(yesterday.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// protects: #188 AC 11 and DS7 end to end: Progress shows the bars as their own VoiceOver element,
    /// `yourWalks.progress.bars`, beside the line chart's, labelled "Bar chart of blocks per day." and valued by
    /// the range's walked days; the range picker between the charts changes it. With `-UITestWalkedDays` a block is
    /// walked 100, 35, 9, 3 and 1 days back (two, one new, 3 back), so the month has 3 walked days, the year 5 and
    /// the week 2 (`YourWalksTests.uiFixtureWalksFiveDays` checks those days against the bundle).
    /// fails_when: the bars are missing or merged into the line chart's element, the value counts blocks or
    /// calendar days, or a range change leaves the bars on the old range.
    /// no_claim: the bars' drawing, the two tones, scrubbing or the layout (unit tests, simulator captures); the
    /// fixture has no all-repeat day, so the walked-before tone is not seen here.
    @MainActor
    private func yourWalksProgressBarsFollowTheRange(_ app: XCUIApplication) {
        _ = openYourWalks(app)
        let progress = app.buttons["Progress"].firstMatch
        XCTAssertTrue(progress.waitUntilExists(timeout: 5), "there is no Progress tab")
        progress.tap()

        let bars = app.descendants(matching: .any)["yourWalks.progress.bars"].firstMatch
        XCTAssertTrue(bars.waitUntilExists(timeout: 10), "Progress never showed its bars")
        XCTAssertEqual(bars.label, "Bar chart of blocks per day.")
        XCTAssertTrue(
            waitForValue(bars, "Blocks counted on 3 days in the past month.", timeout: 20),
            "1 month reads \(String(describing: bars.value))"
        )
        let values = [
            ("1 year", "Blocks counted on 5 days in the past year.", "Bar chart of blocks per month."),
            ("1 week", "Blocks counted on 2 days in the past week.", "Bar chart of blocks per day.")
        ]
        for (segment, value, label) in values {
            let button = app.buttons[segment].firstMatch
            XCTAssertTrue(button.waitUntilExists(timeout: 5), "no range segment reads \"\(segment)\"")
            button.tap()
            XCTAssertTrue(waitForValue(bars, value, timeout: 5), "\(segment) reads \(String(describing: bars.value))")
            XCTAssertEqual(bars.label, label, "\(segment)")
        }
        XCTAssertTrue(app.descendants(matching: .any)["yourWalks.progress.chart"].firstMatch.exists, "the line chart is gone")
        app.buttons["Done"].tap()
        XCTAssertTrue(bars.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// A walk day (`yyyymmdd`) as the Share a Walk picture's VoiceOver value starts: "November 17, 2026".
    private static func spokenDay(_ day: Int) -> String {
        let months = DateFormatter()
        months.locale = Locale(identifier: "en_US")
        return "\(months.monthSymbols[day / 100 % 100 - 1]) \(day % 100), \(day / 10_000)"
    }

    /// The top bar's Your Walks button (#213 PR 3), on the `-UITestWalkedDays` fixture, waiting for yesterday's walked day.
    @MainActor
    private func openYourWalks(_ app: XCUIApplication) -> XCUIElement {
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()
        let yesterday = app.buttons["yourWalks.day.\(Self.walkDay(daysBefore: 1))"]
        XCTAssertTrue(yesterday.waitUntilExists(timeout: 20), "yesterday never became a walked day")
        return yesterday
    }

    /// protects: #177 AC 12 (amended by eng E4): from a walked day, Share a Walk opens the form on that day; the
    /// picture is made and is one element whose value starts with the day and its counts (3 days back walks a
    /// repeat and a new block: "2 blocks, 1 new"); Share is enabled; Cancel closes the form back to the day.
    /// fails_when: the walked day has no Share a Walk button, the form opens on another day or a week, the
    /// picture never becomes ready, Share stays disabled, or Cancel leaves the form up.
    /// no_claim: the picture's look and MapKit's tiles: under `-UITestFixtures` (no network) the snapshot is
    /// the DEBUG stub `UITestFixtures.FlatWalkSnapshotter`; the share sheet itself (out of process).
    @MainActor
    private func shareFromAWalkedDayOpensOnThatDay(_ app: XCUIApplication) {
        let yesterday = openYourWalks(app)
        let day = Self.walkDay(daysBefore: 3)
        app.buttons["yourWalks.day.\(day)"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["Map of this day's walk."].firstMatch.waitUntilExists(timeout: 10),
            "the day never showed its map"
        )
        let entry = app.buttons["shareWalk.entry"].firstMatch
        XCTAssertTrue(entry.waitUntilExists(timeout: 5), "the walked day has no Share a Walk button")
        XCTAssertEqual(entry.label, "Share a Walk")
        entry.tap()

        let picture = app.descendants(matching: .any)["shareWalk.picture"].firstMatch
        XCTAssertTrue(picture.waitUntilExists(timeout: 15), "the form never showed its picture")
        let expected = "\(Self.spokenDay(day)), 2 blocks, 1 new, "
        XCTAssertTrue((picture.value as? String)?.hasPrefix(expected) == true, "the picture's value is \(String(describing: picture.value))")
        let share = app.buttons["shareWalk.share"]
        XCTAssertTrue(share.waitUntilExists(timeout: 5) && share.isEnabled, "Share is not enabled with a picture")

        app.buttons["Cancel"].tap()
        XCTAssertTrue(picture.waitUntilGone(timeout: 5), "Cancel left the form up")
        XCTAssertTrue(entry.exists, "Cancel did not return to the day")
        // Three walk days before `pinnedNow`'s, as the day's title writes it.
        tapBack(app, from: "Nov 23, 2026", to: yesterday)
        app.buttons["Done"].tap()
        XCTAssertTrue(yesterday.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// protects: #177 eng E4: from Your Walks' root, Share a Walk (leading) opens the form on the most recent walked
    /// day (yesterday in the fixture, "1 block, 1 new"), with Share enabled once the picture is made.
    /// fails_when: Your Walks has no Share a Walk button, or the form opens on another day or a range.
    /// no_claim: the Progress tab's copy of the button (the same toolbar item); the picture's look (the DEBUG stub
    /// snapshotter `UITestFixtures.FlatWalkSnapshotter` stands in for MapKit under `-UITestFixtures`).
    @MainActor
    private func shareFromYourWalksOpensOnTheLatestWalkedDay(_ app: XCUIApplication) {
        _ = openYourWalks(app)
        let entry = app.buttons["shareWalk.entry"].firstMatch
        XCTAssertTrue(entry.waitUntilExists(timeout: 5), "Your Walks has no Share a Walk button")
        entry.tap()

        let picture = app.descendants(matching: .any)["shareWalk.picture"].firstMatch
        XCTAssertTrue(picture.waitUntilExists(timeout: 15), "the form never showed its picture")
        let expected = "\(Self.spokenDay(Self.walkDay(daysBefore: 1))), 1 block, 1 new, "
        XCTAssertTrue((picture.value as? String)?.hasPrefix(expected) == true, "the picture's value is \(String(describing: picture.value))")
        XCTAssertTrue(app.buttons["shareWalk.share"].isEnabled, "Share is not enabled with a picture")
        closeShareFormAndYourWalks(app)
    }

    /// Cancel on the share form, then Done on Your Walks: the map, as a fresh launch has it.
    @MainActor
    private func closeShareFormAndYourWalks(_ app: XCUIApplication) {
        let share = app.buttons["shareWalk.share"]
        app.buttons["Cancel"].tap()
        XCTAssertTrue(share.waitUntilGone(timeout: 5), "Cancel left the form up")
        let entry = app.buttons["shareWalk.entry"].firstMatch
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(entry.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// protects: #177 DS4's no-blocks state end to end: moving From to today (no walks) drags To along, the
    /// range holds no block, "No blocks counted on these days." shows above Share, Share is disabled and no
    /// picture is shown. At `pinnedNow` (2:18 am, #201) today is the walk day before the calendar date.
    /// fails_when: From cannot reach today, To stays before From, an empty range can be shared, or its line is
    /// missing.
    /// no_claim: the over-5,000 and failed states (ShareWalkFormTests; the DEBUG stub snapshotter
    /// `UITestFixtures.FlatWalkSnapshotter` never fails), the date picker's look.
    @MainActor
    private func shareARangeWithNoBlocksDisablesShare(_ app: XCUIApplication) {
        _ = openYourWalks(app)
        app.buttons["shareWalk.entry"].firstMatch.tap()
        let picture = app.descendants(matching: .any)["shareWalk.picture"].firstMatch
        XCTAssertTrue(picture.waitUntilExists(timeout: 15), "the form never showed its picture")

        let from = app.datePickers["shareWalk.from"].firstMatch
        XCTAssertTrue(from.waitUntilExists(timeout: 5), "the form has no From row")
        // The calendar popover, known by its full-screen dismiss region. #201: once, at night, the day was not
        // found within 5 s of a single tap; the date path was ruled out (the same 2:18 am configuration lists
        // the day), so the wait is longer, and the tap is retried once only if no popover is up after it: a
        // second tap on a popover that is merely slow would close it.
        let dismissRegion = app.buttons["PopoverDismissRegion"].firstMatch
        from.tap()
        if !dismissRegion.waitUntilExists(timeout: 15), !dismissRegion.exists { from.tap() }
        XCTAssertTrue(dismissRegion.waitUntilExists(timeout: 10), "tapping From opened no calendar")
        let today = Self.walkDay(daysBefore: 0)
        let months = DateFormatter()
        months.locale = Locale(identifier: "en_US")
        let todayLabel = "\(months.monthSymbols[today / 100 % 100 - 1]) \(today % 100)"
        // The day reads "Thursday, November 26" ("Today, Friday, November 27" on the simulator's own date):
        // matched on its end, so "November 2" cannot match November 20 to 29.
        let todayButton = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", ", \(todayLabel)")).firstMatch
        XCTAssertTrue(todayButton.waitUntilExists(timeout: 10), "the calendar has no \(todayLabel)")
        todayButton.tap()
        if dismissRegion.waitUntilExists(timeout: 2) { dismissRegion.tap() }

        let reason = app.staticTexts["No blocks counted on these days."]
        XCTAssertTrue(reason.waitUntilExists(timeout: 5), "the empty range shows no reason line")
        let share = app.buttons["shareWalk.share"]
        XCTAssertTrue(staysFalse(for: 1) { share.isEnabled }, "an empty range can be shared")
        XCTAssertFalse(picture.exists, "an empty range still shows a picture")
        closeShareFormAndYourWalks(app)
    }

    @MainActor
    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval) -> Bool {
        element.waitUntil(value: value, timeout: timeout)
    }

    /// protects: #180 PR 1 (design D11, DS2, DS3): with `-UITestWalkedDays` the Settings menu (#213 PR 3; the
    /// Streets Walked menu before) has an enabled
    /// "Export History…", which opens the export confirmation with DS2's body and an "Export History" action, and
    /// Cancel closes it; Clear History's confirmation offers "Export First", which opens the export confirmation
    /// instead of deleting.
    /// fails_when: the item is missing or disabled with history, the dialog's body or action differ, Export First
    /// is missing, it leads anywhere but the export confirmation, or it also clears the history (Export History…
    /// disabled afterwards).
    /// no_claim: the share sheet and the file itself (out of process; the file is decoded in unit tests), Export
    /// disabled with no history (WalkHistoryExportViewModelTests), the pulse.
    @MainActor
    private func exportHistoryReachesItsConfirmation(_ app: XCUIApplication) {
        let menu = app.navigationBars.firstMatch.buttons["Settings"]
        XCTAssertTrue(menu.waitUntilExists(timeout: 20), "the Settings menu never appeared")
        menu.tap()
        let exportItem = app.buttons["Export History\u{2026}"].firstMatch
        XCTAssertTrue(exportItem.waitUntilExists(timeout: 5), "the menu has no Export History…")
        XCTAssertTrue(exportItem.isEnabled, "Export History… is disabled with history")
        exportItem.tap()

        // A predicate, not a subscript: the message is past XCUITest's 128-character identifier limit.
        let message = "The file holds everywhere you walked and when, to the second. It isn't locked. "
            + "Anyone who gets it can read it. "
            + "Save it to Files or AirDrop it. On the other phone, open Settings and choose Import History."
        let body = app.staticTexts.matching(NSPredicate(format: "label == %@", message)).firstMatch
        XCTAssertTrue(body.waitUntilExists(timeout: 10), "Export History… never showed its confirmation")
        XCTAssertTrue(app.alerts.firstMatch.exists, "the export confirmation is not a centred alert")
        XCTAssertTrue(app.buttons["Export History"].firstMatch.exists, "the confirmation has no Export History action")
        dismissDialog(app)
        XCTAssertTrue(body.waitUntilGone(timeout: 5), "Cancel left the export confirmation up")

        menu.tap()
        let clearItem = app.buttons["Clear History\u{2026}"].firstMatch
        XCTAssertTrue(clearItem.waitUntilExists(timeout: 5), "the menu has no Clear History…")
        clearItem.tap()
        let exportFirst = app.buttons["Export First"].firstMatch
        XCTAssertTrue(exportFirst.waitUntilExists(timeout: 5), "Clear History's confirmation has no Export First")
        exportFirst.tap()
        XCTAssertTrue(body.waitUntilExists(timeout: 10), "Export First did not open the export confirmation")
        dismissDialog(app)
        XCTAssertTrue(body.waitUntilGone(timeout: 5), "Cancel left the export confirmation up")

        // Export First deleted nothing (DS3): the history is still there, so Export History… is still enabled.
        menu.tap()
        XCTAssertTrue(exportItem.waitUntilExists(timeout: 5), "the menu has no Export History… after Export First")
        XCTAssertTrue(exportItem.isEnabled, "Export History… is disabled after Export First: the history was cleared")

        // #236: one launch; the history is intact (just asserted) and the menu is open, as Import's check needs.
        XCTContext.runActivity(named: "testImportHistoryIsInTheMenu") { _ in importHistoryIsInTheOpenMenu(app) }
    }

    /// protects: #180 PR 2 (design D1, D2, D8, DS1, DS4; AC 9 import half): with history (`-UITestWalkedDays`) the
    /// Settings menu (#213 PR 3; the Streets Walked menu before) has an enabled "Import History…" directly under
    /// "Export History…".
    /// fails_when: the item is missing, disabled with history, or out of D11's order.
    /// no_claim: the system file picker (out of process, checked by hand), Import with no history (view model
    /// tests), the item while another window imports. Runs on the open menu that
    /// `exportHistoryReachesItsConfirmation` ends on (#236).
    @MainActor
    private func importHistoryIsInTheOpenMenu(_ app: XCUIApplication) {
        let importItem = app.buttons["Import History\u{2026}"].firstMatch
        XCTAssertTrue(importItem.waitUntilExists(timeout: 5), "the menu has no Import History…")
        XCTAssertTrue(importItem.isEnabled, "Import History… is disabled")
        let exportItem = app.buttons["Export History\u{2026}"].firstMatch
        XCTAssertLessThan(exportItem.frame.minY, importItem.frame.minY, "Import History… is not under Export History…")
    }

    /// One launch (#328) for a file opened at launch, on the map, and one opened on a return from the background, over a
    /// bodega's detail (`-UITestImportAgainOnReturn`), which leaves its import sheet up and goes last.
    @MainActor
    func testImportingAFileThenOneOpenedOverADetail() throws {
        let app = launchWithFixtures(["-UITestImportFixture", "-UITestImportAgainOnReturn"], seenStreetsWalkedIntro: false)
        XCTContext.runActivity(named: "testImportingAnOpenedFileAddsItsBlock") { _ in importingAnOpenedFileAddsItsBlock(app) }
        XCTContext.runActivity(named: "testAFileOpenedOverADetailLandsOnTheMap") { _ in
            aFileOpenedOverADetailLandsOnTheMap(app)
        }
    }

    /// protects=#180 D8: a file that brings the app back to a bodega's detail goes back to the map and shows its import
    /// sheet there, with no other tap; fails_when=the file waits for Back; no_claim=iOS handing over a file (by hand),
    /// a sheet in the way.
    @MainActor
    private func aFileOpenedOverADetailLandsOnTheMap(_ app: XCUIApplication) {
        let pin = app.buttons[Self.fixtureBodegaName].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 60), "no pin")
        pin.tapAtRest()
        let detail = app.navigationBars[Self.fixtureBodegaName]
        XCTAssertTrue(detail.waitUntilExists(timeout: 10), "the detail never opened")
        let heading = app.staticTexts["Add walks from this file?"].firstMatch
        XCTAssertFalse(heading.exists, "the file was opened before the return")

        leaveAndReturn(app)
        XCTAssertTrue(heading.waitUntilExists(timeout: 15), "the file waits for Back")
        XCTAssertFalse(detail.exists, "the sheet came up over the detail")
    }

    /// protects: #180 PR 2 end to end on the DEBUG hook (`-UITestImportFixture`: an empty in-memory store and a
    /// file holding one walked Manhattan block, handed to the inbox as `.onOpenURL` would): on a map that has never
    /// shown the Streets Walked intro, the import sheet presents instead of the intro (D8) with the preview's
    /// heading, "1 day of recording" (DS1, never points) and the consequence line (D2); Add Walks saves and counts
    /// and ends on "Your walks are in." with Show Your Walks and, recording being off, Start Recording (DS4); after
    /// Done, Your Blocks counts the imported block. The preview opens with its last line above Add Walks (#306).
    /// fails_when: the intro covers the file, the preview shows points or lacks the consequence, Add Walks covers
    /// the preview's notes, does
    /// not save, the result is silent, or Your Blocks does not count the block.
    /// no_claim: document registration and URL delivery from Files, AirDrop or Mail, warm or cold (eng A12: checked
    /// by hand), the picker, the Saving and Counting rows (too quick here), VoiceOver focus.
    @MainActor
    private func importingAnOpenedFileAddsItsBlock(_ app: XCUIApplication) {
        let heading = app.staticTexts["Add walks from this file?"].firstMatch
        XCTAssertTrue(heading.waitUntilExists(timeout: 30), "the import sheet never showed its preview")
        XCTAssertTrue(app.staticTexts["1 day of recording"].firstMatch.exists, "the preview has no days line")
        XCTAssertTrue(
            app.staticTexts[
                "They mix into your blocks, days and counts. Taking them out again means clearing everything."
            ].firstMatch.exists,
            "the preview has no consequence line"
        )
        XCTAssertTrue(
            app.staticTexts["Only add a file of your own walks."].firstMatch.exists,
            "the preview does not say the file should be your own walks (#203)"
        )
        XCTAssertTrue(
            staysFalse(for: 1) { app.navigationBars["Streets Walked"].exists }, "the intro presented over the opened file"
        )

        let add = app.buttons["historyImport.add"].firstMatch
        XCTAssertTrue(add.waitUntilExists(timeout: 5), "the preview has no Add Walks")
        let footer = app.staticTexts["Walks recorded on two phones can count distance twice."].firstMatch
        XCTAssertTrue(
            waitUntil("the whole preview is above Add Walks", timeout: 5) {
                footer.exists && footer.frame.maxY <= add.frame.minY
            },
            "the preview's last line is under Add Walks (#306)"
        )
        add.tapAtRest()
        // "Your walks are in." shows while the blocks are counted too (#306); the buttons only once they are.
        let done = app.staticTexts["Your walks are in."].firstMatch
        let showWalks = app.buttons["Show Your Walks"].firstMatch
        XCTAssertTrue(showWalks.waitUntilExists(timeout: 30), "the import never reached its result")
        XCTAssertTrue(done.exists, "the result does not say the walks are in")
        XCTAssertTrue(app.buttons["Start Recording"].firstMatch.exists, "the result does not offer recording")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(done.waitUntilGone(timeout: 5), "Done left the import sheet up")

        openYourBlocks(app)
        let manhattan = app.descendants(matching: .any)["yourBlocks.row.1"]
        XCTAssertTrue(manhattan.waitUntilExists(timeout: 10), "Your Blocks never showed a Manhattan row")
        XCTAssertTrue(
            waitForLabel(manhattan, "Manhattan, 1 of 9,300 blocks, less than 0.1 percent.", timeout: 20),
            "Manhattan row reads \"\(manhattan.label)\""
        )
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(manhattan.waitUntilGone(timeout: 5), "Done left Your Blocks up")
    }

    /// Your Blocks through the map's floating Streets Walked button (#213 PR 2): with history it shows the
    /// progress face, labelled "Your Blocks", and opens the sheet.
    @MainActor
    private func openYourBlocks(_ app: XCUIApplication) {
        let button = app.buttons["map.streetsWalked"]
        XCTAssertTrue(button.waitUntilExists(timeout: 20), "the floating Streets Walked button never appeared")
        XCTAssertTrue(waitForLabel(button, "Your Blocks", timeout: 20), "the button reads \"\(button.label)\"")
        button.tapAtRest()
    }

    /// Cancels a confirmation dialog: its Cancel button, or, where iOS 26 shows it as a popover from the toolbar
    /// with no Cancel, the popover's dismiss region or a tap near the bottom, away from the popover.
    @MainActor
    private func dismissDialog(_ app: XCUIApplication) {
        let cancel = app.buttons["Cancel"].firstMatch
        let dismissRegion = app.otherElements["PopoverDismissRegion"].firstMatch
        if cancel.waitUntilExists(timeout: 2), cancel.isHittable {
            cancel.tap()
        } else if dismissRegion.exists {
            dismissRegion.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap()
        }
    }

    /// The element's frame once it has stopped changing (the controls fade
    /// over 0.2s), polled every 0.25s for up to 2s.
    @MainActor
    private func settledFrame(of element: XCUIElement) -> CGRect {
        var last = element.frame
        for _ in 0..<8 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let current = element.frame
            print("settledFrame poll: \(current)")
            if current == last { return current }
            last = current
        }
        return last
    }

    /// protects: the Add Photos sheet end to end on fixtures (#107 eng O4, AC 5, AC 8): a row is removed by swipe,
    /// captions are typed, Upload sends the rest, the 2nd photo's injected failure shows "Didn't go through", a
    /// locked caption and "Retry 1", and the retry (whose Storage object already exists) finishes and closes the
    /// sheet, with both photos in the gallery.
    /// fails_when: a row can't be removed, the failure isn't shown, the retry count is wrong, the failed caption
    /// stays editable, the retry doesn't close the sheet, or the gallery doesn't gain the two photos.
    /// no_claim: the system PhotosPicker (out of process), real Storage/Postgres, the Stop and discard paths
    /// (unit tests, live QA), and anything visual.
    @MainActor
    func testAddPhotosSheetRemovesCaptionsFailsAndRetries() throws {
        let app = launchWithFixtures(["-UITestAddPhotos"])

        let pin = app.buttons[Self.fixtureBodegaName].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 20), "fixture pin never appeared on the map")
        pin.tap()

        let firstCaption = app.descendants(matching: .any)["addPhoto.caption.0"]
        XCTAssertTrue(firstCaption.waitUntilExists(timeout: 15), "upload sheet never filled in its rows")
        let thirdCaption = app.descendants(matching: .any)["addPhoto.caption.2"]
        XCTAssertTrue(thirdCaption.waitUntilExists(timeout: 10), "third row never filled in")
        // The visible placeholder is a wrapping overlay; the field's own
        // (clear) prompt keeps the placeholder for VoiceOver (QA round 1).
        XCTAssertEqual(firstCaption.placeholderValue, "What's in the shot?")

        let remove = app.buttons["Remove"]
        swipeLeft(app, app.cells.element(boundBy: 2), toReveal: remove)
        remove.tap()
        XCTAssertTrue(thirdCaption.waitUntilGone(timeout: 5), "third row was not removed")

        firstCaption.tap()
        firstCaption.typeText("Front door")
        let secondCaption = app.descendants(matching: .any)["addPhoto.caption.1"]
        secondCaption.tap()
        secondCaption.typeText("The counter")

        let upload = app.buttons["addPhoto.upload"]
        upload.tap()
        XCTAssertTrue(waitForLabel(upload, "Retry 1", timeout: 15), "partial failure did not offer Retry 1")
        XCTAssertTrue(app.staticTexts["Didn't go through"].exists, "failed row shows no failure")
        XCTAssertEqual(app.staticTexts["addPhoto.passFailed"].label, "1 went up. 1 didn't. Try again.")
        let lockedCaption = app.staticTexts["addPhoto.lockedCaption.1"]
        XCTAssertTrue(lockedCaption.exists, "failed row's caption is still editable")
        XCTAssertEqual(lockedCaption.label, "The counter")

        upload.tap()
        XCTAssertTrue(upload.waitUntilGone(timeout: 15), "retry did not finish and close the sheet")
        XCTAssertTrue(app.buttons["Photo 1 of 5"].waitUntilExists(timeout: 5), "gallery did not gain both photos")
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 5) -> Bool {
        element.waitUntil(label: label, timeout: timeout)
    }
}
