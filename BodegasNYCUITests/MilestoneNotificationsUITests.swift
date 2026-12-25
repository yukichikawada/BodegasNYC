//
//  MilestoneNotificationsUITests.swift
//  BodegasNYCUITests
//
//  Milestone notifications (#280 PR 4, design DS7, DS10) over the seeded
//  walks of `-UITestMilestones`, with a notification centre that raises no
//  system prompt and posts nothing: the one row that asks, the Settings item
//  after a no, and what a tap opens (`-UITestMilestoneTap`), from a cold
//  launch and from the background.
//

import XCTest

final class MilestoneNotificationsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-firstRun.hasAddedFirstBodega", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-milestones.hasOfferedNotifications", "NO",
            "-UITestNow", "2026-11-27T02:18:00-05:00",
            "-streetsWalked.lastActiveRegion", "1",
            "-UITestMilestones", "-UITestMilestoneCard", "area"
        ] + arguments + UITestLaunch.noAnimations
        app.launch()
        return app
    }

    @MainActor
    private func waitForRest(_ app: XCUIApplication, timeout: TimeInterval) -> Bool {
        app.staticTexts["milestone.date"].waitUntilExists(timeout: timeout)
            && app.buttons["milestone.done"].waitUntilHittable(timeout: 5)
    }

    /// The gear menu's row, in the menu it opens.
    @MainActor
    private func settingsItem(_ app: XCUIApplication) -> XCUIElement {
        app.navigationBars.firstMatch.buttons["Settings"].tapAtRest()
        XCTAssertTrue(app.buttons["Show Blocks"].waitUntilExists(timeout: 5), "the Settings menu did not open")
        // The rows on both sides of it, which the largest text sizes put below the menu's fold.
        let next = app.buttons["Import History\u{2026}"]
        for _ in 0 ..< 6 where !next.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3)))
        }
        XCTAssertTrue(next.waitUntilExists(timeout: 5), "the menu's row after it is out of reach")
        return app.buttons["Milestone Notifications"]
    }

    /// protects=DS10 and AC 16's ask: the first new milestone's screen, at rest, carries "Get these when they happen."
    /// with Notify Me in reach, 44pt high to a finger; the menu has no Milestone Notifications before it; after a no the row is gone, the
    /// screen is still there, and the menu has the item under Start Recording; fails_when=the row is missing, cannot be
    /// tapped, stays after the answer, or a no has no way back; no_claim=the system's prompt and the Settings page it
    /// opens (a device), a yes (`MilestoneNotificationTests`).
    @MainActor
    func testTheRowAsksOnceAndTheMenuHasTheWayBack() throws {
        let app = launch(["-UITestMilestoneNotifications", "deny"])
        let medal = app.buttons["map.milestoneMedal"]
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no milestone medal")
        XCTAssertFalse(settingsItem(app).exists, "the menu has it before anything was asked")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        XCTAssertTrue(app.buttons["Show Intro Again"].waitUntilGone(timeout: 5), "the menu stayed open")

        medal.tapAtRest()
        XCTAssertTrue(waitForRest(app, timeout: 15), "the celebration never came to rest")
        let offer = app.staticTexts["milestone.notify.offer"]
        let notify = app.buttons["milestone.notify"]
        XCTAssertTrue(notify.waitUntilHittable(timeout: 5), "Notify Me is out of reach")
        XCTAssertEqual(offer.label, "Get these when they happen.")
        XCTAssertEqual(notify.label, "Notify Me")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "milestone-notify-row"
        shot.lifetime = .keepAlways
        add(shot)
        notify.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: -20)).tap()
        XCTAssertTrue(notify.waitUntilGone(timeout: 5), "the row stayed after the answer, or its top edge takes no tap")
        XCTAssertTrue(app.staticTexts["milestone.title"].exists, "the screen went with it")
        app.buttons["milestone.done"].tap()
        XCTAssertTrue(app.staticTexts["milestone.title"].waitUntilGone(timeout: 5), "Done left the screen up")

        let item = settingsItem(app)
        XCTAssertTrue(item.waitUntilExists(timeout: 5), "no way back after a no")
        XCTAssertGreaterThan(item.frame.midY, app.buttons["Start Recording"].frame.midY)
        XCTAssertLessThan(item.frame.midY, app.buttons["Import History\u{2026}"].frame.midY)
    }

    /// protects=DS10's one showing is one that was seen: at the largest text size, where the row starts below the fold,
    /// Done without scrolling leaves it unasked (no item in the menu, so the next new milestone has the row again), and
    /// scrolling to it and then Done counts as passed over (the item is there); fails_when=a row never in view is
    /// spent, or one that was in view is not; no_claim=the next milestone's screen, the prompt the item then raises.
    @MainActor
    func testARowBelowTheFoldIsNotSpent() throws {
        for scrolls in [false, true] {
            let app = launch([
                "-UITestMilestoneNotifications", "deny",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
            ])
            let medal = app.buttons["map.milestoneMedal"]
            XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no milestone medal")
            medal.tapAtRest()
            XCTAssertTrue(waitForRest(app, timeout: 15), "the celebration never came to rest")
            let notify = app.buttons["milestone.notify"]
            XCTAssertTrue(notify.waitUntilExists(timeout: 5), "no row")
            let done = app.buttons["milestone.done"]
            XCTAssertGreaterThan(notify.frame.midY, done.frame.minY, "the row is in view: this checks nothing")
            if scrolls {
                for _ in 0 ..< 6 where notify.frame.maxY > app.buttons["milestone.share"].frame.minY {
                    app.scrollViews.firstMatch.swipeUp()
                }
                XCTAssertTrue(notify.waitUntilHittable(timeout: 5), "Notify Me cannot be scrolled to")
            }
            done.tap()
            XCTAssertTrue(app.staticTexts["milestone.title"].waitUntilGone(timeout: 5), "Done left the screen up")
            let item = settingsItem(app)
            if scrolls {
                XCTAssertTrue(item.waitUntilExists(timeout: 5), "a row that was passed over left no way back")
            } else {
                XCTAssertTrue(staysFalse(for: 1) { item.exists }, "a row never in view was spent")
            }
            app.terminate()
        }
    }

    /// protects=AC 16's taps: a launch from a notification opens its milestone's screen with no other tap, which
    /// celebrates and comes to rest, and leaves no medal on the map; a tap that brings the app back while Your Blocks is
    /// up waits, and opens the same milestone once the sheet is closed; one that brings it back to a bodega's detail
    /// goes back to the map and opens it there with no other tap; notifications that are on ask nothing;
    /// fails_when=it opens nothing, covers the sheet, waits for Back, plays again, or the medal is still offered;
    /// no_claim=iOS handing over a real tap (the simulator check).
    @MainActor
    func testATapOpensItsMilestone() throws {
        let app = launch([
            "-UITestMilestoneTap", "coverage.1.1.10", "-UITestMilestoneTapOnReturn", "coverage.1.1.10"
        ])
        let title = app.staticTexts["milestone.title"]
        let done = app.buttons["milestone.done"]
        XCTContext.runActivity(named: "From a cold launch") { _ in
            XCTAssertTrue(title.waitUntilExists(timeout: 60), "the tap opened nothing")
            XCTAssertEqual(title.label, "Ten percent of Manhattan.")
            XCTAssertFalse(app.staticTexts["milestone.date"].exists, "it opened at rest, so nothing was celebrated")
            XCTAssertTrue(waitForRest(app, timeout: 15), "the celebration never came to rest")
            XCTAssertFalse(app.buttons["milestone.notify"].exists, "it asks though notifications are on")
            done.tap()
            XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the screen up")
            XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "not back on the map")
            XCTAssertTrue(staysFalse(for: 1) { app.buttons["map.milestoneMedal"].exists }, "the medal is still offered")
        }
        XCTContext.runActivity(named: "From the background, behind a sheet") { _ in
            app.buttons["map.streetsWalked"].tapAtRest()
            let sheet = app.navigationBars["Your Blocks"]
            XCTAssertTrue(sheet.waitUntilExists(timeout: 10), "Your Blocks did not open")
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "the app never left")
            app.activate()
            XCTAssertTrue(sheet.waitUntilExists(timeout: 10), "the sheet went")
            XCTAssertTrue(staysFalse(for: 1) { title.exists }, "it covered the sheet")
            app.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(title.waitUntilExists(timeout: 10), "it never opened after the sheet")
            XCTAssertTrue(waitForRest(app, timeout: 3), "it played again")
            done.tap()
            XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the screen up")
        }
        XCTContext.runActivity(named: "From the background, on a bodega's detail") { _ in
            app.buttons["Fixture Deli"].firstMatch.tapAtRest()
            let detail = app.navigationBars["Fixture Deli"]
            XCTAssertTrue(detail.waitUntilExists(timeout: 10), "the detail never opened")
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "the app never left")
            app.activate()
            XCTAssertTrue(title.waitUntilExists(timeout: 10), "it waits for Back")
            XCTAssertTrue(waitForRest(app, timeout: 3), "it played again")
            done.tap()
            XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the screen up")
            XCTAssertFalse(detail.exists, "it opened over the detail")
        }
    }
}
