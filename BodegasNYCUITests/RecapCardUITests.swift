//
//  RecapCardUITests.swift
//  BodegasNYCUITests
//
//  The month-end card on the map (#221 PR 3, design DS6, D4): offered for
//  the month that just ended, Play Recap opens Your Walks on Recap at that
//  month and plays it, and the card never returns. Runs against the DEBUG
//  `-UITestFixtures` seam with `-UITestRecapCard` (the card is off under the
//  fixtures otherwise, so the other suites never meet it), the five walk
//  days of `-UITestWalkedDays` from a clock pinned to November 2, 2026
//  (July 25, September 28, October 24, October 30 and November 1; October
//  has two walked days and two new blocks), and the flat snapshot stub.
//  A first bodega counts as added, so the tutorial's Add tip, which
//  outranks the card, is not offered. The first launch pins the stored month to an old one through the
//  argument domain, so whatever an earlier run left on the device cannot
//  hide the card; the relaunch reads what Play Recap stored.
//

import XCTest

final class RecapCardUITests: XCTestCase {
    /// 10 a.m. on November 2, 2026, New York: the last finished month is October.
    private static let pinnedNow = ISO8601DateFormatter().date(from: "2026-11-02T10:00:00-05:00")!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(storedMonth: String?) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            // A first bodega added: the tutorial's Add tip outranks the card in the slot (#221 eng E12).
            "-firstRun.hasAddedFirstBodega", "YES",
            // Recording off: the persisted intent outlives a run on the pinned device (#227).
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestWalkedDays",
            "-UITestRecapCard",
            "-UITestNow", ISO8601DateFormatter().string(from: Self.pinnedNow)
        ]
        if let storedMonth { app.launchArguments += ["-recap.retiredMonth", storedMonth] }
        app.launch()
        return app
    }

    private func wait(_ element: XCUIElement, _ format: String, _ argument: Any, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: format, argumentArray: [argument])
        return XCTWaiter().wait(for: [expectation(for: predicate, evaluatedWith: element)], timeout: timeout) == .completed
    }

    /// protects=#221 DS6 and D4 end to end: with October just ended and nothing stored for it, the map's bottom
    /// slot shows "October is in." with October's real numbers ("2 days walked, 2 new blocks. Watch the month fill
    /// in.") and Play Recap; Play Recap opens Your Walks on the Recap tab at October 2026 and plays it without a
    /// tap (Play reads Pause); after Done the card is gone, and a relaunch, once the walk history has landed (the
    /// Rewind button needs it too), shows no card.
    /// fails_when=the card is missing, names another month or wrong counts, Play Recap opens another tab or month,
    /// the month waits for a tap, or the card comes back after Play Recap.
    /// no_claim=the card's look and motion (simulator captures), VoiceOver focus (owner check), Close and opening
    /// Recap yourself (unit tests), and that iOS keeps the stored value across a real app update.
    @MainActor
    func testPlayRecapOpensRecapPlaysAndRetiresTheCard() throws {
        let app = launch(storedMonth: "2000-01")
        let title = app.staticTexts["October is in."]
        XCTAssertTrue(title.waitForExistence(timeout: 30), "no month-end card for October")
        XCTAssertTrue(app.staticTexts["2 days walked, 2 new blocks. Watch the month fill in."].exists, "wrong body")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "recap-card"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["Play Recap"].tap()
        let month = app.staticTexts["recap.month"]
        XCTAssertTrue(month.waitForExistence(timeout: 20), "Play Recap did not open the Recap tab")
        XCTAssertEqual(month.label, "October 2026")
        XCTAssertTrue(app.buttons["Recap"].firstMatch.isSelected, "Your Walks did not open on Recap")
        let play = app.buttons["recap.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10), "Recap has no Play button")
        XCTAssertTrue(wait(play, "label == %@", "Pause", timeout: 20), "October did not start playing by itself")

        app.buttons["Done"].tap()
        XCTAssertTrue(month.waitForNonExistence(timeout: 5), "Done left the sheet up")
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "the card stayed after Play Recap")

        let relaunched = launch(storedMonth: nil)
        let rewind = relaunched.buttons["map.rewind"]
        XCTAssertTrue(rewind.waitForExistence(timeout: 30), "the walk history never landed after the relaunch")
        // A beat for the slot's transition, had the card come back.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(relaunched.staticTexts["October is in."].exists, "the card came back after Play Recap")
    }
}
