//
//  RecapUITests.swift
//  BodegasNYCUITests
//
//  Your Walks' Recap tab (#221 PR 1): the third segment opens on the most
//  recent finished month with a new block, Play plays it and Pause stops it
//  on a step, and the month row steps months. Runs against the DEBUG
//  `-UITestFixtures` seam with the five walk days of `-UITestWalkedDays`
//  (100, 35, 9, 3 and 1 days back from a pinned clock, so August 18,
//  October 22, and November 17, 23 and 25) and the flat snapshot stub
//  (`UITestFixtures.FlatWalkSnapshotter`); signed out, so no pins.
//

import XCTest

final class RecapUITests: XCTestCase {
    /// As `BodegasNYCUITests.pinnedNow`: 2:18 am on November 27, so today's
    /// walk day is November 26.
    private static let pinnedNow = ISO8601DateFormatter().date(from: "2026-11-27T02:18:00-05:00")!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The landscape test's device goes back to portrait even when it fails,
    /// after the rotation settles, so later suites start upright.
    @MainActor
    override func tearDown() async throws {
        guard XCUIDevice.shared.orientation != .portrait else { return }
        XCUIDevice.shared.orientation = .portrait
        try await Task.sleep(for: .seconds(2))
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            // Recording off: the persisted intent outlives a run on the pinned device (#227).
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestWalkedDays", "-streetsWalked.lastActiveRegion", "1",
            "-UITestNow", ISO8601DateFormatter().string(from: Self.pinnedNow)
        ] + RegionParts.lancasterOnReturn
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// One launch for Rewind, playback, landscape (#311) and Share Video (#236): Rewind closes, the next two end with
    /// Done, upright, and Your Walks keeps its tab and Recap month in view state that a new presentation starts afresh (October, not
    /// playing), so the next part opens Recap as a fresh launch would.
    /// Then New York's history with the map moved to Lancaster by a return (#328). An activity named after each old test wraps its part, so a failure names it.
    @MainActor
    func testRewindThenRecapPlaysPausesTurnsAndSharesItsVideo() throws {
        let app = launch()
        XCTContext.runActivity(named: "testRewindStepsBackHidesPinsAndCloses") { _ in
            RewindParts.rewindStepsBackHidesPinsAndCloses(app)
        }
        XCTContext.runActivity(named: "testRecapPlaysAndPauses") { _ in recapPlaysAndPauses(app) }
        XCTContext.runActivity(named: "testRecapInLandscape") { _ in recapInLandscape(app) }
        XCTContext.runActivity(named: "testShareVideoReachesTheShareSheet") { _ in shareVideoReachesTheShareSheet(app) }
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["recap.shareVideo"].waitUntilGone(timeout: 5), "Done left the sheet up")
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testNewYorkHistoryWithTheMapOnLancaster") { _ in
            RegionParts.newYorkHistoryWithTheMapOnLancaster(app)
        }
    }

    /// protects=#221 AC 1, AC 2 and DS3 to DS5, DS7 end to end: Your Walks shows Calendar, Progress and Recap;
    /// Recap opens on October 2026 (the latest finished month with a new block; November is "so far"), whose
    /// "Day" element reads the totals ("October 2026, 1 new block, 1 day walked, estimate": October 22's block,
    /// 35 days back, is an estimate); Play becomes Pause and moves the value off the totals; Pause becomes Play
    /// and the value then holds still on a step ("Before October…" or "October <day>…"); the previous chevron
    /// steps to August 2026, where it is disabled; Done closes the sheet.
    /// fails_when=there is no Recap segment, the tab opens on another month, Play stays disabled with a ready
    /// picture, Play does not toggle to Pause, Pause leaves playback running or jumps to the totals, or the
    /// chevrons do not step months.
    /// no_claim=the picture's look and MapKit's tiles (the flat stub stands in under `-UITestFixtures`), the
    /// pace of playback (unit tests on a manual clock), pins (signed out), VoiceOver focus and announcements.
    @MainActor
    private func recapPlaysAndPauses(_ app: XCUIApplication) {
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()
        let recapTab = app.buttons["Recap"].firstMatch
        XCTAssertTrue(recapTab.waitUntilExists(timeout: 20), "there is no Recap tab")
        XCTAssertTrue(app.buttons["Calendar"].firstMatch.exists && app.buttons["Progress"].firstMatch.exists)
        recapTab.tap()

        let month = app.staticTexts["recap.month"]
        XCTAssertTrue(month.waitUntilExists(timeout: 20), "Recap shows no month row")
        XCTAssertEqual(month.label, "October 2026")
        let play = app.buttons["recap.play"]
        XCTAssertTrue(play.waitUntilExists(timeout: 10), "Recap has no Play button")
        XCTAssertTrue(play.waitUntilEnabled(timeout: 20), "Play never enabled: the picture was not made")
        XCTAssertEqual(play.label, "Play")
        let day = app.descendants(matching: .any)["recap.day"]
        XCTAssertTrue(day.waitUntilExists(timeout: 5), "no Day element")
        XCTAssertEqual(day.label, "Day")
        let totals = "October 2026, 1 new block, 1 day walked, estimate"
        XCTAssertEqual(day.value as? String, totals)

        play.tap()
        XCTAssertTrue(play.waitUntil(label: "Pause", timeout: 3), "Play did not become Pause")
        play.tap()
        XCTAssertTrue(play.waitUntil(label: "Play", timeout: 3), "Pause did not become Play")
        let paused = day.value as? String ?? ""
        XCTAssertNotEqual(paused, totals, "Pause showed the totals")
        XCTAssertTrue(paused.hasPrefix("Before October") || paused.hasPrefix("October "), "paused on \"\(paused)\"")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(day.value as? String, paused, "playback kept running after Pause")

        let previous = app.buttons["Previous Month"]
        XCTAssertTrue(previous.isEnabled)
        previous.tap()
        XCTAssertTrue(month.waitUntil(label: "August 2026", timeout: 5), "the chevron did not step back")
        XCTAssertTrue(staysFalse(for: 1) { previous.isEnabled }, "Previous Month is enabled at the first month")
        XCTAssertTrue(app.buttons["Next Month"].isEnabled)

        app.buttons["Done"].tap()
        XCTAssertTrue(month.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// protects=#221 DS3's compact-height layout on iPhone 17 Pro: in landscape the month row, the "Day" element
    /// (the picture, labels and slider, one element by DS7) and Play are on screen and hittable, the picture
    /// leading and Play in the trailing column (over 100 pt right of the Day element's leading edge and in its
    /// upper part, beside the picture rather than under it), and Play and Pause still toggle; the device is put
    /// back in portrait before the test ends; a screenshot is kept on the result for review.
    /// fails_when=the tab clips or hides the play row in landscape, the layout stays one column, or Play stops
    /// working after the rotation.
    /// no_claim=the picture, labels and slider one by one (they are one VoiceOver element, so the tree holds the
    /// group), large Dynamic Type in landscape (the page scrolls; not driven here), other phones.
    @MainActor
    private func recapInLandscape(_ app: XCUIApplication) {
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()
        let recapTab = app.buttons["Recap"].firstMatch
        XCTAssertTrue(recapTab.waitUntilExists(timeout: 20), "there is no Recap tab")
        recapTab.tap()
        let play = app.buttons["recap.play"]
        XCTAssertTrue(play.waitUntilExists(timeout: 10), "Recap has no Play button")
        XCTAssertTrue(play.waitUntilEnabled(timeout: 20), "Play never enabled: the picture was not made")

        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        let month = app.staticTexts["recap.month"]
        let day = app.descendants(matching: .any)["recap.day"]
        // The rotation's layout settles before the frames below are read.
        XCTAssertTrue(day.waitUntilAtRest(timeout: 5, interval: 0.25), "the Day element never came to rest")
        XCTAssertTrue(play.waitUntilAtRest(timeout: 5, interval: 0.25), "Play never came to rest")
        XCTAssertTrue(month.waitUntilExists(timeout: 5) && month.isHittable, "no month row in landscape")
        XCTAssertTrue(day.waitUntilExists(timeout: 5) && day.isHittable, "no Day element in landscape")
        XCTAssertTrue(play.isHittable, "Play is not on screen in landscape")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(window.width, window.height, "the device did not rotate")
        XCTAssertGreaterThan(play.frame.minX, day.frame.minX + 100, "Play is not in a trailing column")
        XCTAssertLessThan(play.frame.maxY, day.frame.maxY - 40, "Play is under the picture, not beside it")
        XCTAssertLessThanOrEqual(play.frame.maxY, window.maxY, "Play is below the screen")

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "recap-landscape"
        shot.lifetime = .keepAlways
        add(shot)

        play.tap()
        XCTAssertTrue(play.waitUntil(label: "Pause", timeout: 3), "Play did not become Pause in landscape")
        play.tap()
        XCTAssertTrue(play.waitUntil(label: "Play", timeout: 3), "Pause did not become Play in landscape")

        XCTAssertTrue(rotate(app, to: .portrait), "the device did not come back to portrait")
        app.buttons["Done"].tap()
        XCTAssertTrue(month.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// protects=#221 PR 2 end to end (DS3 items 5 and 6, DS5, DS8): the privacy lines show above Share Video;
    /// Share Video makes October's video and the system share sheet opens with it, titled "Walks, October 2026";
    /// closing the sheet leaves the tab as it was, Share Video enabled and no failure line.
    /// fails_when=there is no Share Video or privacy lines, the render fails, or no share sheet opens.
    /// no_claim=the video's frames (decoded in unit tests), the file's deletion (unit tests: the app's tmp is
    /// out of the runner's reach), Save Video (the share sheet's actions are the system's), MapKit's tiles
    /// (the flat stub), the making state's look (it lasts well under a second for October here).
    @MainActor
    private func shareVideoReachesTheShareSheet(_ app: XCUIApplication) {
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()
        let recapTab = app.buttons["Recap"].firstMatch
        XCTAssertTrue(recapTab.waitUntilExists(timeout: 20), "there is no Recap tab")
        recapTab.tap()

        let share = app.buttons["recap.shareVideo"]
        XCTAssertTrue(share.waitUntilExists(timeout: 10), "Recap has no Share Video")
        XCTAssertTrue(share.waitUntilEnabled(timeout: 20), "Share Video never enabled")
        XCTAssertTrue(app.descendants(matching: .any)["recap.privacy"].exists, "no privacy lines")
        XCTAssertTrue(
            app.staticTexts["Where you walk most can show where you live."].exists, "the privacy lines are not DS8's"
        )

        share.tap()
        // The system sheet: its list, or its header naming the file.
        let sheet = app.otherElements["ActivityListView"]
        let title = app.staticTexts["Walks, October 2026"]
        XCTAssertTrue(waitUntil("a share sheet", timeout: 30) { sheet.exists || title.exists }, "no share sheet opened")
        let failed = app.descendants(matching: .any)["recap.videoFailed"]
        XCTAssertTrue(staysFalse(for: 1) { failed.exists }, "the video failed")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "recap-share-sheet"
        shot.lifetime = .keepAlways
        add(shot)

        // Close the sheet by tapping above it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(
            waitUntil("the share sheet to close", timeout: 10) { !sheet.exists && !title.exists },
            "the share sheet did not close"
        )
        XCTAssertTrue(share.waitUntilEnabled(timeout: 5), "Share Video is not back after the sheet")
    }
}
