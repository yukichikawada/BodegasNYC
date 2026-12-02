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

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            // Recording off: the persisted intent outlives a run on the pinned device (#227).
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestWalkedDays",
            "-UITestNow", ISO8601DateFormatter().string(from: Self.pinnedNow)
        ]
        app.launch()
        return app
    }

    private func wait(_ element: XCUIElement, _ format: String, _ argument: Any, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: format, argumentArray: [argument])
        return XCTWaiter().wait(for: [expectation(for: predicate, evaluatedWith: element)], timeout: timeout) == .completed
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
    func testRecapPlaysAndPauses() throws {
        let app = launch()
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitForExistence(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()
        let recapTab = app.buttons["Recap"].firstMatch
        XCTAssertTrue(recapTab.waitForExistence(timeout: 20), "there is no Recap tab")
        XCTAssertTrue(app.buttons["Calendar"].firstMatch.exists && app.buttons["Progress"].firstMatch.exists)
        recapTab.tap()

        let month = app.staticTexts["recap.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 20), "Recap shows no month row")
        XCTAssertEqual(month.label, "October 2026")
        let play = app.buttons["recap.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10), "Recap has no Play button")
        XCTAssertTrue(wait(play, "isEnabled == %@", true, timeout: 20), "Play never enabled: the picture was not made")
        XCTAssertEqual(play.label, "Play")
        let day = app.descendants(matching: .any)["recap.day"]
        XCTAssertTrue(day.waitForExistence(timeout: 5), "no Day element")
        XCTAssertEqual(day.label, "Day")
        let totals = "October 2026, 1 new block, 1 day walked, estimate"
        XCTAssertEqual(day.value as? String, totals)

        play.tap()
        XCTAssertTrue(wait(play, "label == %@", "Pause", timeout: 3), "Play did not become Pause")
        play.tap()
        XCTAssertTrue(wait(play, "label == %@", "Play", timeout: 3), "Pause did not become Play")
        let paused = day.value as? String ?? ""
        XCTAssertNotEqual(paused, totals, "Pause showed the totals")
        XCTAssertTrue(paused.hasPrefix("Before October") || paused.hasPrefix("October "), "paused on \"\(paused)\"")
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertEqual(day.value as? String, paused, "playback kept running after Pause")

        let previous = app.buttons["Previous Month"]
        XCTAssertTrue(previous.isEnabled)
        previous.tap()
        XCTAssertTrue(wait(month, "label == %@", "August 2026", timeout: 5), "the chevron did not step back")
        XCTAssertFalse(previous.isEnabled, "Previous Month is enabled at the first month")
        XCTAssertTrue(app.buttons["Next Month"].isEnabled)

        app.buttons["Done"].tap()
        XCTAssertTrue(month.waitForNonExistence(timeout: 5), "Done left the sheet up")
    }
}
