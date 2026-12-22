//
//  BottomCardUITests.swift
//  BodegasNYCUITests
//
//  The map's bottom card where it is taller than the room it has (#291): the
//  "Recording paused." card at the largest accessibility text size in
//  landscape. Runs against the DEBUG `-UITestFixtures` seam with
//  `-UITestLocationWhenInUse`, so location reads as While Using whatever the
//  pinned device last granted.
//

import XCTest

final class BottomCardUITests: XCTestCase {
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
            "-streetsWalked.isTrackingEnabled", "YES",
            "-UITestLocationWhenInUse",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ]
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// protects=#291: at the largest accessibility text size in landscape the "Recording paused." card stays on
    /// screen: its title is wholly inside the window and under the top bar, Dismiss is hittable, Open Settings is
    /// hittable after a swipe up on the card, and Dismiss (after swiping back) closes the card;
    /// fails_when=the card grows past the top of the screen, does not scroll, or a scrolled card drops an action;
    /// no_claim=other cards, text sizes and phones (`MapBottomCardFitTests`), the look, VoiceOver.
    @MainActor
    func testThePausedCardFitsInLandscapeAtTheLargestTextSize() throws {
        let app = launch()
        defer { _ = rotate(app, to: .portrait) }
        let title = app.staticTexts["Recording paused."]
        XCTAssertTrue(title.waitUntilExists(timeout: 30), "the paused card never showed")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the card never came to rest")
        capture("paused-card-ax5-landscape")

        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.contains(title.frame), "the title \(title.frame) is outside the window \(window)")
        let bar = app.navigationBars.firstMatch.frame
        XCTAssertGreaterThanOrEqual(title.frame.minY, bar.maxY, "the title is under the top bar")
        let dismiss = app.buttons["Dismiss"].firstMatch
        XCTAssertTrue(dismiss.waitUntilHittable(timeout: 5), "Dismiss \(dismiss.frame) is not hittable")

        title.swipeUp()
        let openSettings = app.buttons["Open Settings"].firstMatch
        XCTAssertTrue(openSettings.waitUntilAtRest(timeout: 5), "the card never stopped scrolling")
        XCTAssertTrue(window.contains(openSettings.frame), "Open Settings \(openSettings.frame) is cut off")
        XCTAssertTrue(openSettings.isHittable, "Open Settings is not hittable")
        capture("paused-card-ax5-landscape-scrolled")

        // Dragged by coordinate, on the card's text: `swipeDown()` on the scrolled button fails with "visible
        // frame is empty" though the button is on screen and hittable (Xcode 27.2).
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 200)))
        XCTAssertTrue(dismiss.waitUntilHittable(timeout: 5), "Dismiss did not come back")
        dismiss.tap()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Dismiss left the card up")
    }
}
