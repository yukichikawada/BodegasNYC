//
//  MilestoneMomentUITests.swift
//  BodegasNYCUITests
//
//  The milestone medal on the map (#307) and the screen it opens (#280 PR 3,
//  design DS2, DS6, DS7). `-UITestMilestoneCard <kind>` turns it on over the seeded
//  walks of `-UITestMilestones`; a relaunch with `-UITestMilestoneRelaunch`
//  keeps the ledger the launch before it left. `-UITestMilestoneCardOnReturn`
//  starts the ledger over with another medal when the app comes back from the
//  background, so one launch shows several (#328); the record's and the
//  notifications' parts on these launches are in `MilestonesParts` and
//  `MilestoneNotificationParts`. A first bodega counts as added, so the
//  first-add flow is not under way.
//

import XCTest

final class MilestoneMomentUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// A test that stops while in landscape must not leave it to the next.
    override func tearDown() async throws {
        await MainActor.run { XCUIDevice.shared.orientation = .portrait }
    }

    /// At rest: the date and the buttons are only there once the celebration
    /// is over, or from the start when it does not play.
    @MainActor
    private func waitForRest(_ app: XCUIApplication, timeout: TimeInterval) -> Bool {
        app.staticTexts["milestone.date"].waitUntilExists(timeout: timeout)
            && app.buttons["milestone.done"].waitUntilHittable(timeout: 5)
    }

    @MainActor
    private func launch(_ kind: String, relaunch: Bool = false, _ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-firstRun.hasAddedFirstBodega", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestNow", "2026-11-27T02:18:00-05:00",
            "-streetsWalked.lastActiveRegion", "1",
            "-UITestMilestones", "-UITestMilestoneCard", kind
        ] + (relaunch ? ["-UITestMilestoneRelaunch"] : []) + arguments + UITestLaunch.noAnimations
        app.launch()
        return app
    }

    @MainActor
    private func medal(_ app: XCUIApplication) -> XCUIElement { app.buttons["map.milestoneMedal"] }

    @MainActor
    private func waitForCount(_ app: XCUIApplication) {
        XCTAssertTrue(
            app.buttons["map.streetsWalked"].waitUntil("to show a count", timeout: 60) {
                $0.exists && ($0.value as? String)?.hasSuffix("percent") == true
            },
            "the walks were never counted"
        )
    }

    /// Two launches (#328): the medal's celebration with the notification row on its screen, whose checks go between the
    /// celebration's own; then the relaunch, on which a return with the medal new again is the landscape part.
    @MainActor
    func testTheCelebrationItsNotifyRowTheRelaunchAndLandscape() throws {
        let app = launch("area", MilestoneNotificationParts.arguments)
        XCTContext.runActivity(named: "testMedalOpensTheCelebrationOnce") { _ in medalOpensTheCelebration(app) }

        let relaunched = launch("area", relaunch: true, [
            "-UITestMilestoneCardOnReturn", "area", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"
        ])
        XCTContext.runActivity(named: "testMedalOpensTheCelebrationOnce, relaunched") { _ in
            aRelaunchDoesNotBringItBack(relaunched)
        }
        relaunched.buttons["Done"].tap()
        XCTAssertTrue(relaunched.navigationBars["Milestones"].waitUntilGone(timeout: 5), "Done left the sheet up")
        leaveAndReturn(relaunched)
        XCTContext.runActivity(named: "testLandscape") { _ in landscape(relaunched, "") }
    }

    /// One launch (#328) at the largest text size: the notification row below the fold, twice, then landscape, each on a
    /// medal that a return makes new, then the record in landscape, which leaves its list open.
    @MainActor
    func testTheLargestTextSize() throws {
        let app = launch("area", MilestoneNotificationParts.arguments + [
            "-UITestMilestoneCardOnReturn", "area,area",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        XCTContext.runActivity(named: "testARowBelowTheFoldIsNotSpent") { _ in
            MilestoneNotificationParts.aRowBelowTheFoldIsNotSpent(app, scrolls: false)
            leaveAndReturn(app)
            MilestoneNotificationParts.aRowBelowTheFoldIsNotSpent(app, scrolls: true)
        }
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testLandscape, largest text") { _ in landscape(app, "-ax5") }
        XCTContext.runActivity(named: "testLargestTextInLandscape") { _ in MilestonesParts.largestTextInLandscape(app) }
    }

    /// One launch (#328) for the medals that open no celebration, then the reveal's relaunch: the small one's list leads
    /// to Start Recording in the same sheet, then the record, which is read while recording, and recording is turned
    /// off again; several and the reveal each come new with a return.
    @MainActor
    func testTheMedalsThatOpenTheList() throws {
        let app = launch("small", ["-UITestLocationAlways", "-UITestMilestoneCardOnReturn", "several,reveal"])
        XCTContext.runActivity(named: "testSmallMilestoneOpensTheListAndStartsRecording") { _ in
            smallMilestoneOpensTheListAndStartsRecording(app)
        }
        app.buttons["Done"].tap()
        XCTAssertTrue(app.navigationBars["Your Blocks"].waitUntilGone(timeout: 5), "Done left Your Blocks up")
        MilestonesParts.openYourBlocks(app)
        XCTContext.runActivity(named: "testRecordInYourBlocksAndSeeAll") { _ in
            MilestonesParts.recordInYourBlocksAndSeeAll(app)
        }
        stopRecordingInYourBlocks(app)
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testSeveralOpenTheList") { _ in severalOpenTheList(app) }
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testRevealShowsOnce") { _ in revealShowsOnce(app) }
    }

    /// protects=DS2 and DS7 end to end: ten percent of Manhattan drops its medal, no card, See It or close, and
    /// VoiceOver hears its count; nothing opens by itself; a drag of 20 pt, held, leaves the medal where it was and
    /// marks nothing; a tap opens the screen, which comes to rest on the name, count, date, Share and Done; Done returns
    /// to the map with no medal; a relaunch shows neither, and the trophy case's cell still opens it, at rest;
    /// fails_when=the celebration starts without a tap, never comes to rest, leaves the medal up, or comes back,
    /// or a short drag dismisses it; no_claim=the motion itself (`MilestoneMapMedalTests`, `MilestoneMomentTests`,
    /// recordings), the haptics and VoiceOver.
    @MainActor
    private func medalOpensTheCelebration(_ app: XCUIApplication) {
        let medal = medal(app)
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no milestone medal")
        XCTAssertEqual(medal.label, "Ten percent of Manhattan. 960 of 9,300 blocks.")
        XCTAssertFalse(app.descendants(matching: .any)["map.milestoneCard"].exists, "the card is still there")
        XCTAssertFalse(app.buttons["See It"].exists || app.buttons["Dismiss"].exists, "the card's buttons are there")
        let done = app.buttons["milestone.done"]
        let title = app.staticTexts["milestone.title"]
        XCTAssertTrue(staysFalse(for: 1) { title.exists }, "the screen opened by itself")

        XCTContext.runActivity(named: "A short drag leaves it up") { _ in
            XCTAssertTrue(medal.waitUntilAtRest(timeout: 5), "the medal never came to rest")
            let rest = medal.frame
            XCTAssertLessThan(rest.minX, 20, "not at the leading edge")
            dragDown(medal, by: 20)
            XCTAssertTrue(medal.waitUntil("to be back in place", timeout: 5) {
                $0.exists && abs($0.frame.minY - rest.minY) <= 1 && abs($0.frame.minX - rest.minX) <= 1
            }, "it did not come back to \(rest)")
            XCTAssertTrue(
                staysFalse(for: 1) { !medal.exists || title.exists }, "a short drag sent it away or opened it"
            )
        }

        XCTContext.runActivity(named: "testTheRowAsksOnceAndTheMenuHasTheWayBack, before") { _ in
            MilestoneNotificationParts.theMenuHasNoItemBeforeTheAsk(app)
        }

        medal.tapAtRest()
        XCTAssertTrue(title.waitUntilExists(timeout: 5), "the medal opened nothing")
        XCTAssertTrue(waitForRest(app, timeout: 15), "the celebration never came to rest")
        XCTAssertEqual(title.label, "Ten percent of Manhattan.")
        XCTAssertEqual(app.staticTexts["milestone.detail"].label, "960 of 9,300 blocks now.", "earned on an earlier day")
        app.buttons["milestone.share"].tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitUntilExists(timeout: 30), "Share opened no share sheet")
        // Close it by tapping above it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(sheet.waitUntilGone(timeout: 10), "the share sheet did not close")
        XCTContext.runActivity(named: "testTheRowAsksOnceAndTheMenuHasTheWayBack, on the screen") { _ in
            MilestoneNotificationParts.theRowAsksOnce(app)
        }
        done.tap()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the screen up")
        XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "not back on the map")
        XCTAssertTrue(staysFalse(for: 1) { medal.exists }, "the medal stayed")
        XCTContext.runActivity(named: "testTheRowAsksOnceAndTheMenuHasTheWayBack, after") { _ in
            MilestoneNotificationParts.theMenuHasTheWayBack(app)
        }
    }

    /// The relaunch of `medalOpensTheCelebration`, which has its claims. Ends in the trophy case.
    @MainActor
    private func aRelaunchDoesNotBringItBack(_ relaunched: XCUIApplication) {
        waitForCount(relaunched)
        XCTAssertTrue(staysFalse(for: 2) {
            self.medal(relaunched).exists || relaunched.staticTexts["milestone.title"].exists
        }, "it came back after a relaunch")

        let row = manhattanRow(relaunched)
        XCTAssertTrue(row.waitUntilHittable(timeout: 5), "Manhattan's cell opens nothing")
        row.tap()
        // At rest from the start: its date is there before a celebration (4 s and more to its date) could show it.
        XCTAssertTrue(waitForRest(relaunched, timeout: 3), "it played again")
        relaunched.buttons["milestone.done"].tap()
        XCTAssertTrue(row.waitUntilHittable(timeout: 5), "Done did not return to the trophy case")
    }

    /// protects=DS6 for a small milestone: a tap opens the trophy case with its cell on screen and no celebration, and
    /// the medal is gone after; fails_when=it celebrates, or opens at the top; no_claim=the medal's look and size
    /// (`MilestoneMapMedalTests`, recordings), and that it stays gone after a relaunch.
    /// The way out of the trophy case is Back, to the Start Recording part (#311), whose button closes the sheet. Done from the
    /// trophy case is `severalOpenTheList`'s. Ends in Your Blocks, recording.
    @MainActor
    private func smallMilestoneOpensTheListAndStartsRecording(_ app: XCUIApplication) {
        let medal = medal(app)
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no medal")
        XCTAssertTrue(medal.label.hasPrefix("500 blocks in New York City."), "it reads \"\(medal.label)\"")
        medal.tapAtRest()
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "the trophy case did not open")
        // Under every place, so below the sheet's edge unless the trophy case opened at it.
        XCTAssertTrue(
            app.descendants(matching: .any)["milestones.row.1.distance"].waitUntilHittable(timeout: 5),
            "it did not open at its cell"
        )
        XCTAssertTrue(staysFalse(for: 1) { app.staticTexts["milestone.title"].exists }, "a small milestone celebrated")
        tapBack(app, from: "Milestones", to: app.navigationBars["Your Blocks"])
        XCTContext.runActivity(named: "testStartRecordingFromTheMedalsList") { _ in
            startRecordingFromTheMedalsList(app, medal)
        }
    }

    /// protects=the QA bug: Start Recording works in Your Blocks opened from the medal, as from the button: it closes
    /// the sheet and recording is on; fails_when=the sheet stays up or recording stays off; no_claim=the system's
    /// location prompt (the fixture has Always) and that fixes are then recorded.
    @MainActor
    private func startRecordingFromTheMedalsList(_ app: XCUIApplication, _ medal: XCUIElement) {
        let start = app.buttons["Start Recording"].firstMatch
        XCTAssertTrue(scrollSheet(app, to: start), "no Start Recording")
        start.tap()
        let status = app.staticTexts["yourBlocks.status"]
        XCTAssertTrue(status.waitUntilGone(timeout: 5), "Start Recording left Your Blocks up")
        XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "not back on the map")
        XCTAssertTrue(staysFalse(for: 1) { medal.exists }, "the medal stayed")
        app.buttons["map.streetsWalked"].tapAtRest()
        XCTAssertTrue(scrollSheet(app, to: status), "Your Blocks did not reopen")
        XCTAssertTrue(status.waitUntil(label: "Recording is on.", timeout: 10), "it reads \"\(status.label)\"")
    }

    /// From Your Blocks, recording, to the map with recording off, as the launch had it.
    @MainActor
    private func stopRecordingInYourBlocks(_ app: XCUIApplication) {
        let stop = app.buttons["Stop Recording"].firstMatch
        XCTAssertTrue(scrollSheet(app, to: stop), "no Stop Recording")
        stop.tap()
        let status = app.staticTexts["yourBlocks.status"]
        XCTAssertTrue(
            status.waitUntil(label: "Recording is off. Your blocks stay.", timeout: 5), "it reads \"\(status.label)\""
        )
        app.buttons["Done"].tap()
        XCTAssertTrue(status.waitUntilGone(timeout: 5), "Done left Your Blocks up")
    }

    /// protects=owner O3: three new ones are one medal by that name, and a tap opens the trophy case, with no celebration,
    /// and marks them all: nothing is left on the map; fails_when=one of them is offered alone, or a tap opens the
    /// screen; no_claim=the fan's look (recording) and its order (`MilestoneMapMedalTests`).
    @MainActor
    private func severalOpenTheList(_ app: XCUIApplication) {
        let medal = medal(app)
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no medal")
        XCTAssertEqual(medal.label, "Three new milestones.")
        medal.tapAtRest()
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "the trophy case did not open")
        XCTAssertTrue(staysFalse(for: 1) { app.staticTexts["milestone.title"].exists }, "several celebrated")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "Done did not close the sheet")
        XCTAssertTrue(staysFalse(for: 1) { medal.exists }, "the medal stayed")
    }

    /// protects=owner D1's one-time reveal: the old milestones are one medal, a drag of 70 pt down (in landscape) is
    /// enough to send it away, and a relaunch does not bring it back; the floating buttons then have the frames they
    /// had beside it; fails_when=it returns, the flick opens something, or the medal moves the buttons; no_claim=the
    /// fan's look and the fall (recordings), and VoiceOver's own ways to dismiss it (`MilestoneCardTests`).
    @MainActor
    private func revealShowsOnce(_ app: XCUIApplication) {
        let medal = medal(app)
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no reveal")
        XCTAssertEqual(medal.label, "Nine milestones so far.")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        XCTAssertTrue(medal.waitUntilAtRest(timeout: 5), "the medal never came to rest")
        let beside = railFrames(app)
        XCTAssertFalse(beside.contains { $0.intersects(medal.frame) }, "\(medal.frame) is over \(beside)")
        dragDown(medal, by: 70)
        XCTAssertTrue(medal.waitUntilGone(timeout: 5), "the flick left it up")
        XCTAssertTrue(staysFalse(for: 1) { app.navigationBars["Milestones"].exists }, "the flick opened the trophy case")
        XCTAssertEqual(railFrames(app), beside, "the medal moved the buttons")
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled in portrait")

        let relaunched = launch("reveal", relaunch: true)
        waitForCount(relaunched)
        XCTAssertTrue(staysFalse(for: 2) { self.medal(relaunched).exists }, "it came back")
    }

    /// Locate Me and Streets Walked, each where a tap reaches it.
    @MainActor
    private func railFrames(_ app: XCUIApplication) -> [CGRect] {
        ["map.locateMe", "map.streetsWalked"].map { name in
            let button = app.buttons[name]
            XCTAssertTrue(button.waitUntilHittable(timeout: 5), "\(name) is out of reach")
            return button.frame
        }
    }

    /// protects=a way out while the place is still being read: Dismiss shows, leaves, and does not spend the
    /// celebration, which plays from the trophy case's cell after; fails_when=there is no close during the hold, or closing
    /// marks it seen, so the row opens at rest; no_claim=how long a real read takes.
    /// The celebration that the row plays is the one the second part leaves (#311), so it comes to rest there.
    @MainActor
    func testLeavingTheHoldAndTheCelebration() throws {
        let app = launch("area", ["-UITestMilestoneSlowScene", "4"])
        XCTAssertTrue(medal(app).waitUntilExists(timeout: 60), "no medal")
        medal(app).tapAtRest()
        let close = app.buttons["milestone.close"]
        XCTAssertTrue(close.waitUntilHittable(timeout: 3), "no way out of the hold")
        XCTAssertEqual(close.label, "Dismiss")
        close.tap()
        let title = app.staticTexts["milestone.title"]
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Dismiss left the screen up")

        let row = manhattanRow(app)
        XCTAssertTrue(row.waitUntilHittable(timeout: 5), "Manhattan's cell opens nothing")
        row.tap()
        XCTAssertTrue(title.waitUntilExists(timeout: 5), "the row opened nothing")
        XCTAssertTrue(close.waitUntilExists(timeout: 3), "it did not hold again, so it opened at rest")
        // The hold is 4 s; with it over the celebration plays.
        XCTAssertTrue(close.waitUntilGone(timeout: 10), "the hold never ended")
        XCTContext.runActivity(named: "testLeavingRestartsTheCelebration") { _ in leavingRestartsTheCelebration(app) }
        XCTAssertFalse(close.exists)
    }

    /// protects=a celebration left as it starts: it is not over on return, it plays
    /// again and comes to rest; fails_when=the return opens at rest, or never gets there;
    /// no_claim=when it is marked (`MilestonePlaybackTests`).
    @MainActor
    private func leavingRestartsTheCelebration(_ app: XCUIApplication) {
        XCTAssertFalse(app.staticTexts["milestone.date"].exists, "the celebration was over before it was left")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "the app never left")
        // Longer than the whole play: it must not run on behind.
        XCTAssertFalse(app.wait(for: .runningForeground, timeout: 9))
        app.activate()
        let date = app.staticTexts["milestone.date"]
        XCTAssertTrue(app.staticTexts["milestone.title"].waitUntilExists(timeout: 5), "the screen closed")
        XCTAssertTrue(staysFalse(for: 1) { date.exists }, "it came back already over")
        XCTAssertTrue(waitForRest(app, timeout: 15), "it never came to rest")
    }

    /// Manhattan's cell of the trophy case, from the map.
    @MainActor
    private func manhattanRow(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["map.streetsWalked"].tapAtRest()
        let seeAll = app.descendants(matching: .any)["yourBlocks.milestones.seeAll"]
        XCTAssertTrue(scrollSheet(app, to: seeAll), "no See All")
        seeAll.tap()
        return app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Manhattan, 3 of 7")).firstMatch
    }

    /// protects=DS12 in landscape, and #307 DS5: at the largest text the medal and its label are on screen, under the
    /// top bar and clear of the floating buttons, in portrait and landscape, and what it opens plays there and comes to
    /// rest with the name, count and both buttons
    /// within reach and inside the window; so at the default size; fails_when=the medal or a button is cut off, or the
    /// words cannot be scrolled to; no_claim=that no lights play there (`MilestonePlaybackTests`), the look (the kept
    /// captures).
    /// `name` tells the captures at each text size apart. Starts with the medal up or on its way.
    @MainActor
    private func landscape(_ app: XCUIApplication, _ name: String) {
        let medal = medal(app)
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no medal")
        checkMedalIsClear(app, "medal-area\(name)-portrait")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        checkMedalIsClear(app, "medal-area\(name)-landscape")
        let window = app.windows.firstMatch.frame
        medal.tapAtRest()

        XCTAssertTrue(waitForRest(app, timeout: 15), "it never came to rest")
        let done = app.buttons["milestone.done"]
        for button in [done, app.buttons["milestone.share"]] {
            XCTAssertTrue(button.isHittable && window.contains(button.frame), "\(button.label): \(button.frame)")
        }
        app.staticTexts["milestone.title"].tap() // past the last coins, to the state it keeps
        capture("milestone\(name)-landscape")
        let date = app.staticTexts["milestone.date"]
        for _ in 0 ..< 6 where !date.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(date.isHittable, "the date cannot be reached")
        done.tap()
        XCTAssertTrue(done.waitUntilGone(timeout: 5), "Done left the screen up")
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled in portrait")
    }

    /// The medal, at rest, is inside the window under the top bar, and the floating buttons beside it are within
    /// reach and not under it.
    @MainActor
    private func checkMedalIsClear(_ app: XCUIApplication, _ name: String) {
        let medal = medal(app)
        XCTAssertTrue(medal.waitUntilAtRest(timeout: 5), "the medal never came to rest")
        let frame = medal.frame
        let rail = railFrames(app)
        capture(name)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(frame), "\(name): \(frame) is outside the window")
        XCTAssertGreaterThanOrEqual(frame.minY, app.navigationBars.firstMatch.frame.maxY, "\(name): under the top bar")
        XCTAssertFalse(rail.contains { $0.intersects(frame) }, "\(name): \(frame) is over \(rail)")
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
