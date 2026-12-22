//
//  MilestoneMomentUITests.swift
//  BodegasNYCUITests
//
//  The milestone card and the screen it opens (#280 PR 3, design DS2, DS6,
//  DS7). `-UITestMilestoneCard <kind>` turns the card on over the seeded
//  walks of `-UITestMilestones`; a relaunch with `-UITestMilestoneRelaunch`
//  keeps the ledger the launch before it left. A first bodega counts as
//  added, so the first-add flow is not under way.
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

    /// Taps a button of the card once the card has stopped sliding in: a tap
    /// worked out on its way up lands below it.
    @MainActor
    private func tapOnCard(_ app: XCUIApplication, _ label: String) {
        let button = app.buttons[label]
        var last = CGRect.null
        XCTAssertTrue(button.waitUntil("to stop moving", timeout: 10) {
            guard $0.exists else { return false }
            defer { last = $0.frame }
            return $0.frame == last && $0.isHittable
        }, "\(label) never settled")
        button.tap()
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
    private func waitForCount(_ app: XCUIApplication) {
        XCTAssertTrue(
            app.buttons["map.streetsWalked"].waitUntil("to show a count", timeout: 60) {
                $0.exists && ($0.value as? String)?.hasSuffix("percent") == true
            },
            "the walks were never counted"
        )
    }

    /// protects=DS2 and DS7 end to end: ten percent of Manhattan shows its card with the count; nothing opens by
    /// itself; See It opens the screen, which comes to rest on the name, count, date, Share and Done; Done returns
    /// to the map with no card; a relaunch shows neither card nor screen, and the list's row still opens it, at rest;
    /// fails_when=the celebration starts without a tap, never comes to rest, leaves the card up, or comes back;
    /// no_claim=the motion itself (`MilestoneMomentTests`, recordings), the haptic and VoiceOver.
    @MainActor
    func testCardOpensTheCelebrationOnce() throws {
        let app = launch("area")
        let card = app.staticTexts["Ten percent of Manhattan."]
        XCTAssertTrue(card.waitUntilExists(timeout: 60), "no milestone card")
        XCTAssertTrue(app.staticTexts["960 of 9,300 blocks."].exists, "the card has no count")
        let done = app.buttons["milestone.done"]
        let title = app.staticTexts["milestone.title"]
        XCTAssertTrue(staysFalse(for: 1) { title.exists }, "the screen opened by itself")

        tapOnCard(app, "See It")
        XCTAssertTrue(title.waitUntilExists(timeout: 5), "See It opened nothing")
        XCTAssertTrue(waitForRest(app, timeout: 15), "the celebration never came to rest")
        XCTAssertEqual(title.label, "Ten percent of Manhattan.")
        XCTAssertEqual(app.staticTexts["milestone.detail"].label, "960 of 9,300 blocks now.", "earned on an earlier day")
        app.buttons["milestone.share"].tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitUntilExists(timeout: 30), "Share opened no share sheet")
        // Close it by tapping above it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(sheet.waitUntilGone(timeout: 10), "the share sheet did not close")
        done.tap()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the screen up")
        XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "not back on the map")
        XCTAssertTrue(staysFalse(for: 1) { app.buttons["See It"].exists }, "the card stayed")

        let relaunched = launch("area", relaunch: true)
        waitForCount(relaunched)
        XCTAssertTrue(staysFalse(for: 2) {
            relaunched.buttons["See It"].exists || relaunched.staticTexts["milestone.title"].exists
        }, "it came back after a relaunch")

        let row = manhattanRow(relaunched)
        XCTAssertTrue(row.waitUntilHittable(timeout: 5), "Manhattan's row opens nothing")
        row.tap()
        // At rest from the start: its date is there before a celebration (4 s and more to its date) could show it.
        XCTAssertTrue(waitForRest(relaunched, timeout: 3), "it played again")
        relaunched.buttons["milestone.done"].tap()
        XCTAssertTrue(row.waitUntilHittable(timeout: 5), "Done did not return to the list")
    }

    /// protects=DS6 for a small milestone: See It opens the list with its row on screen and no celebration, and
    /// the card is gone after; fails_when=it celebrates, or opens elsewhere.
    @MainActor
    func testSmallMilestoneOpensTheList() throws {
        let app = launch("small")
        XCTAssertTrue(app.staticTexts["Five percent of Manhattan."].waitUntilExists(timeout: 60), "no card")
        tapOnCard(app, "See It")
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "the list did not open")
        XCTAssertTrue(
            app.descendants(matching: .any)["milestones.row.1.1"].waitUntilHittable(timeout: 5), "its row is off screen"
        )
        XCTAssertTrue(staysFalse(for: 1) { app.staticTexts["milestone.title"].exists }, "a small milestone celebrated")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "Done did not close the sheet")
        XCTAssertTrue(staysFalse(for: 1) { app.buttons["See It"].exists }, "the card stayed")
    }

    /// protects=owner D1's one-time reveal: the old milestones are one card, closing it (in landscape) is enough, and a relaunch
    /// does not bring it back; fails_when=it returns, or closing opens something.
    @MainActor
    func testRevealShowsOnce() throws {
        let app = launch("reveal")
        let card = app.staticTexts["Nine milestones so far."]
        XCTAssertTrue(card.waitUntilExists(timeout: 60), "no reveal")
        XCTAssertTrue(app.buttons["See Them"].exists)
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        tapOnCard(app, "Dismiss")
        XCTAssertTrue(card.waitUntilGone(timeout: 5), "the close left it up")
        XCTAssertTrue(staysFalse(for: 1) { app.navigationBars["Milestones"].exists }, "closing it opened the list")
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled in portrait")

        let relaunched = launch("reveal", relaunch: true)
        waitForCount(relaunched)
        XCTAssertTrue(staysFalse(for: 2) { relaunched.staticTexts["Nine milestones so far."].exists }, "it came back")
    }

    /// protects=the QA bug: Start Recording works in Your Blocks opened from the card, as from the button: it closes
    /// the sheet and recording is on; fails_when=the sheet stays up or recording stays off.
    @MainActor
    func testStartRecordingFromTheCardsList() throws {
        let app = launch("small", ["-UITestLocationAlways"])
        XCTAssertTrue(app.buttons["See It"].waitUntilExists(timeout: 60), "no card")
        tapOnCard(app, "See It")
        let list = app.navigationBars["Milestones"]
        XCTAssertTrue(list.waitUntilExists(timeout: 5), "the list did not open")
        list.buttons.firstMatch.tap()
        let start = app.buttons["Start Recording"].firstMatch
        XCTAssertTrue(scrollSheet(app, to: start), "no Start Recording")
        start.tap()
        let status = app.staticTexts["yourBlocks.status"]
        XCTAssertTrue(status.waitUntilGone(timeout: 5), "Start Recording left Your Blocks up")
        app.buttons["map.streetsWalked"].tap()
        XCTAssertTrue(scrollSheet(app, to: status), "Your Blocks did not reopen")
        XCTAssertTrue(status.waitUntil(label: "Recording is on.", timeout: 10), "it reads \"\(status.label)\"")
    }

    /// protects=a way out while the place is still being read: Dismiss shows, leaves, and does not spend the
    /// celebration, which plays from the list's row after; fails_when=there is no close during the hold, or closing
    /// marks it seen, so the row opens at rest; no_claim=how long a real read takes.
    @MainActor
    func testLeavingTheHoldKeepsTheCelebration() throws {
        let app = launch("area", ["-UITestMilestoneSlowScene", "4"])
        XCTAssertTrue(app.buttons["See It"].waitUntilExists(timeout: 60), "no card")
        tapOnCard(app, "See It")
        let close = app.buttons["milestone.close"]
        XCTAssertTrue(close.waitUntilHittable(timeout: 3), "no way out of the hold")
        XCTAssertEqual(close.label, "Dismiss")
        close.tap()
        let title = app.staticTexts["milestone.title"]
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Dismiss left the screen up")

        let row = manhattanRow(app)
        XCTAssertTrue(row.waitUntilHittable(timeout: 5), "Manhattan's row opens nothing")
        row.tap()
        XCTAssertTrue(title.waitUntilExists(timeout: 5), "the row opened nothing")
        XCTAssertTrue(close.waitUntilExists(timeout: 3), "it did not hold again, so it opened at rest")
        XCTAssertTrue(waitForRest(app, timeout: 20), "the celebration never came to rest")
        XCTAssertFalse(close.exists)
    }

    /// Manhattan's row of the full list, from the map.
    @MainActor
    private func manhattanRow(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["map.streetsWalked"].tap()
        let seeAll = app.descendants(matching: .any)["yourBlocks.milestones.seeAll"]
        XCTAssertTrue(scrollSheet(app, to: seeAll), "no See All")
        seeAll.tap()
        return app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Manhattan, 3 of 7")).firstMatch
    }

    /// protects=a celebration left a second in: it is not over on return, it plays
    /// again and comes to rest; fails_when=the return opens at rest, or never gets there;
    /// no_claim=when it is marked (`MilestonePlaybackTests`).
    @MainActor
    func testLeavingRestartsTheCelebration() throws {
        let app = launch("area")
        XCTAssertTrue(app.buttons["See It"].waitUntilExists(timeout: 60), "no card")
        tapOnCard(app, "See It")
        XCTAssertTrue(app.staticTexts["milestone.title"].waitUntilExists(timeout: 5), "See It opened nothing")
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

    /// protects=DS12 in landscape: at the largest text the card is on screen under the top bar, its close clear and
    /// See It within reach, and what it opens plays there and comes to rest with the name, count and both buttons
    /// within reach and inside the window; so at the default size; fails_when=the card or a button is cut off, or the
    /// words cannot be scrolled to; no_claim=that no lights play there (`MilestonePlaybackTests`), the look (the kept
    /// captures).
    @MainActor
    func testLandscape() throws {
        for (name, size) in [("", "UICTContentSizeCategoryL"), ("-ax5", "UICTContentSizeCategoryAccessibilityXXXL")] {
            let app = launch("area", ["-UIPreferredContentSizeCategoryName", size])
            let title = app.staticTexts["Ten percent of Manhattan."]
            XCTAssertTrue(title.waitUntilExists(timeout: 60), "no card")
            XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
            XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the card never came to rest")
            capture("card-area\(name)-landscape")
            let window = app.windows.firstMatch.frame
            XCTAssertTrue(window.contains(title.frame), "the card's title \(title.frame) is outside \(window)")
            XCTAssertTrue(app.buttons["Dismiss"].firstMatch.isHittable, "the card's close is covered")
            let seeIt = app.buttons["See It"].firstMatch
            let card = app.descendants(matching: .any)["map.milestoneCard"].frame
            if !card.insetBy(dx: 0, dy: 8).contains(seeIt.frame) { title.swipeUp() }
            XCTAssertTrue(seeIt.waitUntilAtRest(timeout: 5), "the card never stopped scrolling")
            seeIt.tap()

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
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
