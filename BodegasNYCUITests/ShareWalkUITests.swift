//
//  ShareWalkUITests.swift
//  BodegasNYCUITests
//
//  The Share a Walk form at the largest text size (#292). The form's other
//  UI tests are in `BodegasNYCUITests`.
//

import XCTest

final class ShareWalkUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// protects: #292 QA: at the largest text size, picking a wider date in From's calendar leaves the calendar open
    /// and the date button its size, and the pick is applied: today holds no walk, so the form says so. The clock is
    /// 2:18 am on May 23, 2026: the form opens on yesterday's walk day, May 21, and today's, May 22, is one of the
    /// year's widest dates, which passes a 402 pt phone's row where May 21 does not.
    /// fails_when: the button's size follows its date, which swaps the picker, closing its calendar.
    /// no_claim: other widths and languages (`ShareWalkSheetFitTests`).
    @MainActor
    func testPickingAWiderDateKeepsTheCalendarOpen() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestWalkedDays", "-UITestNow", "2026-05-23T02:18:00-04:00",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ] + UITestLaunch.noAnimations
        app.launch()
        let yourWalks = app.navigationBars.firstMatch.buttons["Your Walks"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        yourWalks.tap()
        let entry = app.buttons["shareWalk.entry"].firstMatch
        XCTAssertTrue(entry.waitUntilExists(timeout: 20), "Your Walks has no Share a Walk button")
        entry.tap()
        let picture = app.descendants(matching: .any)["shareWalk.picture"].firstMatch
        XCTAssertTrue(picture.waitUntilExists(timeout: 15), "the form never showed its picture")
        XCTAssertTrue((picture.value as? String)?.hasPrefix("May 21, 2026") == true, "opened on \(String(describing: picture.value))")

        // From sits under the picture: a slow drag of a third of the screen brings it clear of the bars.
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(
            forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)),
            withVelocity: .slow, thenHoldForDuration: 0.2
        )
        let from = app.datePickers["shareWalk.from"].firstMatch
        XCTAssertTrue(from.waitUntilAtRest(timeout: 5), "the form has no From row at rest")
        let height = from.frame.height
        from.tap()
        let calendar = app.buttons["PopoverDismissRegion"].firstMatch
        XCTAssertTrue(calendar.waitUntilExists(timeout: 15), "tapping From opened no calendar")
        let today = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", ", May 22")).firstMatch
        XCTAssertTrue(today.waitUntilExists(timeout: 10), "the calendar has no May 22")
        today.tap()
        XCTAssertTrue(staysFalse(for: 1) { !calendar.exists }, "picking a wider date closed the calendar")

        // Above the calendar, on the form's title.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(calendar.waitUntilGone(timeout: 5), "a tap outside left the calendar open")
        XCTAssertTrue(app.staticTexts["No blocks counted on these days."].waitUntilExists(timeout: 5), "the pick was lost")
        XCTAssertEqual(from.frame.height, height, accuracy: 1, "the date button changed size")
        XCTAssertEqual(app.datePickers["shareWalk.to"].firstMatch.frame.height, height, accuracy: 1, "From and To differ")
    }
}
