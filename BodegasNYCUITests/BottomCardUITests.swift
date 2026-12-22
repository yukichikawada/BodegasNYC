//
//  BottomCardUITests.swift
//  BodegasNYCUITests
//
//  The map's bottom cards at the largest accessibility text size in landscape
//  (#291): the "Recording paused." card, which scrolls, and the placement and
//  Rewind cards, which fit. Runs against the DEBUG `-UITestFixtures` seam; the
//  paused card uses `-UITestLocationWhenInUse`, so location reads as While
//  Using whatever the pinned device last granted.
//

import XCTest

final class BottomCardUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(recording: Bool, _ extraArguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", recording ? "YES" : "NO",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ] + extraArguments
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
        let app = launch(recording: true, ["-UITestLocationWhenInUse"])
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

    /// One launch (#236) for the two cards that fit without scrolling; placement, which closes Rewind, goes last.
    @MainActor
    func testRewindAndPlacementShowEveryControlInLandscapeAtTheLargestTextSize() throws {
        let app = launch(recording: false, [
            "-firstRun.hasAddedFirstBodega", "YES", "-UITestWalkedDays", "-UITestNow", "2026-11-27T07:18:00Z"
        ])
        defer { _ = rotate(app, to: .portrait) }
        XCTAssertTrue(app.buttons["Locate Me"].firstMatch.waitUntilExists(timeout: 30), "the map never appeared")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        XCTContext.runActivity(named: "rewindShowsItsRulerAndChevrons") { _ in rewindShowsItsRulerAndChevrons(app) }
        XCTContext.runActivity(named: "placementShowsItsThreeButtons") { _ in placementShowsItsThreeButtons(app) }
    }

    /// protects=#291 QA: Rewind's date, count, ruler and chevrons are one element ("Day") whose whole frame is
    /// above the card's clearance from the window's bottom, so none is under a fold; the leading chevron steps to
    /// Wednesday and a drag on the ruler moves the day; fails_when=the card scrolls (the element then runs past the
    /// card's bottom edge), or the ruler row is not where it is drawn; no_claim=other phones (unit tests).
    @MainActor
    private func rewindShowsItsRulerAndChevrons(_ app: XCUIApplication) {
        let rewind = app.buttons["map.rewind"]
        XCTAssertTrue(rewind.waitUntilExists(timeout: 30), "no Rewind button in landscape")
        rewind.tap()
        let day = app.descendants(matching: .any)["rewind.day"]
        XCTAssertTrue(day.waitUntilExists(timeout: 5), "the Rewind card did not open")
        XCTAssertTrue(day.waitUntilAtRest(timeout: 5), "the Rewind card never came to rest")
        capture("rewind-ax5-landscape")
        assertOnTheCard(day, "the ruler row", app)

        let height = day.frame.height
        let origin = day.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: 22, dy: height - 29)).tap()
        XCTAssertTrue(day.waitUntil("to step to Wednesday", timeout: 5) { Self.reads($0, "Wednesday, November 25") },
                      "Previous Day left \"\(day.value as? String ?? "")\"")
        let ruler = origin.withOffset(CGVector(dx: day.frame.width / 2, dy: height - 29))
        ruler.press(forDuration: 0.05, thenDragTo: ruler.withOffset(CGVector(dx: 100, dy: 0)))
        XCTAssertTrue(day.waitUntil("to move off Wednesday", timeout: 5) { !Self.reads($0, "Wednesday, November 25") },
                      "a drag on the ruler did nothing")
        app.buttons["Close Rewind"].tap()
        XCTAssertTrue(day.waitUntilGone(timeout: 5), "Close left the Rewind card up")
    }

    /// protects=#291 QA: Near Me, Cancel and Use This Location are each wholly on the placement card;
    /// fails_when=the card scrolls and cuts Use This Location (which `isHittable` still passes);
    /// no_claim=the crosshair's place, other phones (unit tests).
    @MainActor
    private func placementShowsItsThreeButtons(_ app: XCUIApplication) {
        app.buttons["Add Bodega"].firstMatch.tap()
        let drop = app.buttons["Drop a Pin on Map"].firstMatch
        XCTAssertTrue(drop.waitUntilExists(timeout: 5), "the Add menu has no Drop a Pin on Map")
        drop.tap()
        let use = app.buttons["Use This Location"].firstMatch
        XCTAssertTrue(use.waitUntilExists(timeout: 10), "placement never started")
        XCTAssertTrue(use.waitUntilAtRest(timeout: 5), "the placement card never came to rest")
        capture("placement-ax5-landscape")
        for name in ["Near Me", "Cancel", "Use This Location"] {
            assertOnTheCard(app.buttons[name].firstMatch, name, app)
        }
    }

    @MainActor
    private static func reads(_ day: XCUIElement, _ prefix: String) -> Bool {
        ((try? day.snapshot())?.value as? String)?.hasPrefix(prefix) == true
    }

    /// Inside the window, and above the 32 pt the card keeps from the safe area's bottom: a card's bottom edge
    /// never moves, so content past it is cut by the card though it may still be inside the window.
    @MainActor
    private func assertOnTheCard(_ element: XCUIElement, _ name: String, _ app: XCUIApplication, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        let frame = element.frame
        XCTAssertTrue(window.contains(frame), "\(name) \(frame) is outside the window \(window)", line: line)
        XCTAssertLessThanOrEqual(frame.maxY, window.maxY - 32, "\(name) \(frame) is cut by the card", line: line)
    }
}
