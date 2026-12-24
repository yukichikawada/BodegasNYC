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
    private static let pinnedNow = "2026-11-02T10:00:00-05:00"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(storedMonth: String?, now: String = pinnedNow) -> XCUIApplication {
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
            "-UITestNow", now
        ]
        if let storedMonth { app.launchArguments += ["-recap.retiredMonth", storedMonth] }
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// protects=#221 DS6 and D4 end to end: with October just ended and nothing stored for it, the map's bottom
    /// slot shows "October is in." with October's real numbers ("2 days walked, 2 new blocks. Watch the month fill
    /// in.") and Play Recap; Play Recap opens Your Walks on the Recap tab at October 2026 and plays it without a
    /// tap (Play reads Pause); after Done the card is gone, and a relaunch, once the walk history has landed (the
    /// Rewind button needs it too), shows no card.
    /// fails_when=the card is missing, names another month or wrong counts, Play Recap opens another tab or month,
    /// the month waits for a tap, or the card comes back after Play Recap.
    /// no_claim=the card's look and motion (simulator captures), VoiceOver focus (owner check), the flick (below) and opening
    /// Recap yourself (unit tests), and that iOS keeps the stored value across a real app update.
    @MainActor
    func testPlayRecapOpensRecapPlaysAndRetiresTheCard() throws {
        let app = launch(storedMonth: "2000-01")
        let title = app.staticTexts["October is in."]
        XCTAssertTrue(title.waitUntilExists(timeout: 30), "no month-end card for October")
        XCTAssertTrue(app.staticTexts["2 days walked, 2 new blocks. Watch the month fill in."].exists, "wrong body")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "recap-card"
        shot.lifetime = .keepAlways
        add(shot)

        app.buttons["Play Recap"].tapAtRest()
        let month = app.staticTexts["recap.month"]
        XCTAssertTrue(month.waitUntilExists(timeout: 20), "Play Recap did not open the Recap tab")
        XCTAssertEqual(month.label, "October 2026")
        XCTAssertTrue(app.buttons["Recap"].firstMatch.isSelected, "Your Walks did not open on Recap")
        let play = app.buttons["recap.play"]
        XCTAssertTrue(play.waitUntilExists(timeout: 10), "Recap has no Play button")
        XCTAssertTrue(play.waitUntil(label: "Pause", timeout: 20), "October did not start playing by itself")

        app.buttons["Done"].tap()
        XCTAssertTrue(month.waitUntilGone(timeout: 5), "Done left the sheet up")
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "the card stayed after Play Recap")

        let relaunched = launch(storedMonth: nil)
        let rewind = relaunched.buttons["map.rewind"]
        XCTAssertTrue(rewind.waitUntilExists(timeout: 30), "the walk history never landed after the relaunch")
        // A beat for the slot's transition, had the card come back.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(relaunched.staticTexts["October is in."].exists, "the card came back after Play Recap")
    }

    /// protects=#313 D7 and DS3: the month-end card has no Dismiss button; a held drag of 20 pt leaves it where it was; one
    /// of 60 pt that starts on Play Recap sends it away without playing, and a relaunch, once the walk history has landed,
    /// does not bring it back; fails_when=the card keeps its x, a short drag retires the month, the drag plays the recap,
    /// or the month is only hidden for the launch; no_claim=the grabber, the fall and the dip (recordings).
    /// The clock is a month later than the other test's, so the month that test stores (October) cannot be what hides
    /// this one. Run twice by itself, the relaunch would read this test's own earlier value.
    @MainActor
    func testAFlickDownRetiresTheCard() throws {
        let now = "2026-12-02T10:00:00-05:00"
        let app = launch(storedMonth: "2000-01", now: now)
        let title = app.staticTexts["November is in."]
        XCTAssertTrue(title.waitUntilExists(timeout: 30), "no month-end card for November")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the card never came to rest")
        XCTAssertFalse(app.buttons["Dismiss"].exists, "the card has an x")
        let rest = title.frame
        dragDown(title, by: 20)
        XCTAssertTrue(title.waitUntil("to be back in place", timeout: 1) { $0.exists && $0.frame == rest })
        XCTAssertTrue(staysFalse(for: 1) { !title.exists }, "a short drag sent it away")

        dragDown(app.buttons["Play Recap"], by: 60)
        XCTAssertTrue(title.waitUntilGone(timeout: 1), "the drag left the card up")
        XCTAssertTrue(staysFalse(for: 1) { app.staticTexts["recap.month"].exists }, "the drag played the recap")

        let relaunched = launch(storedMonth: nil, now: now)
        XCTAssertTrue(
            relaunched.buttons["map.rewind"].waitUntilExists(timeout: 30), "the walk history never landed after the relaunch"
        )
        XCTAssertTrue(staysFalse(for: 1) { relaunched.staticTexts["November is in."].exists }, "the card came back")
    }
}
