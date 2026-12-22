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
        XCTAssertEqual(app.staticTexts["milestone.detail"].label, "960 of 9,300 blocks.")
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

        relaunched.buttons["map.streetsWalked"].tap()
        let seeAll = relaunched.descendants(matching: .any)["yourBlocks.milestones.seeAll"]
        XCTAssertTrue(scrollSheet(relaunched, to: seeAll), "no See All")
        seeAll.tap()
        let row = relaunched.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Manhattan, 3 of 7")).firstMatch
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
        XCTAssertFalse(app.staticTexts["milestone.title"].exists, "a small milestone celebrated")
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
        XCTAssertFalse(app.navigationBars["Milestones"].exists, "closing it opened the list")
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled in portrait")

        let relaunched = launch("reveal", relaunch: true)
        waitForCount(relaunched)
        XCTAssertTrue(staysFalse(for: 2) { relaunched.staticTexts["Nine milestones so far."].exists }, "it came back")
    }

    /// protects=DS12: in landscape at the largest text the screen's name, count and both buttons can all be reached
    /// and lie inside the window; fails_when=a button is cut off or the words cannot be scrolled to;
    /// no_claim=the look (the kept capture).
    @MainActor
    func testLargestTextInLandscape() throws {
        let app = launch("freeway", [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        defer { _ = rotate(app, to: .portrait) }
        XCTAssertTrue(app.buttons["See It"].waitUntilExists(timeout: 60), "no card")
        tapOnCard(app, "See It")
        let done = app.buttons["milestone.done"]
        XCTAssertTrue(waitForRest(app, timeout: 15), "it never came to rest")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        let window = app.windows.firstMatch.frame
        for button in [done, app.buttons["milestone.share"]] {
            XCTAssertTrue(button.isHittable && window.contains(button.frame), "\(button.label): \(button.frame)")
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "milestone-ax5-landscape"
        shot.lifetime = .keepAlways
        add(shot)
        let date = app.staticTexts["milestone.date"]
        for _ in 0 ..< 6 where !date.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(date.isHittable, "the date cannot be reached")
        done.tap()
        XCTAssertTrue(done.waitUntilGone(timeout: 5), "Done left the screen up")
    }
}
