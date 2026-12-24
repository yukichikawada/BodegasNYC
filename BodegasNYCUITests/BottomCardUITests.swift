//
//  BottomCardUITests.swift
//  BodegasNYCUITests
//
//  The map's bottom cards at the largest accessibility text size in landscape
//  (#291): the "Recording paused." card, which scrolls, and the placement and
//  Rewind cards, which fit. Runs against the DEBUG `-UITestFixtures` seam; the
//  paused card uses `-UITestLocationWhenInUse`, so location reads as While
//  Using whatever the pinned device last granted. In portrait, the same card
//  leaves no room for Locate Me under MapKit's 3D toggle (#299).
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

    /// protects=#299: in portrait at the largest text size the paused card leaves 8 pt over Locate Me on an iPhone 17
    /// Pro, so with MapKit's 3D toggle up (block zoom) Locate Me is gone, element included, and it is back and
    /// hittable once the card is dismissed; fails_when=the button lies over the toggle, as on main d18f640 (both at
    /// y 124 to 176), or stays away; no_claim=the iPhone SE, where the card alone leaves no room (unit test, live QA).
    /// The landscape check runs between the two halves (#311): it is the one that dismisses the card.
    @MainActor
    func testThePausedCardHidesLocateMeAndFitsInLandscapeAtTheLargestTextSize() throws {
        // `BodegasNYCUITestsLaunchTests` leaves the device in landscape, where the card sits beside the rail. Set
        // before the launch too: a map turned to portrait shows about twice the height, so the span is small enough
        // for the 3D toggle (840 m) either way.
        XCUIDevice.shared.orientation = .portrait
        let app = launch(recording: true, [
            "-UITestLocationWhenInUse", "-UITestMapCenter", "40.7128,-74.0060", "-UITestMapSpan", "0.0012"
        ])
        defer { _ = rotate(app, to: .portrait) }
        let title = app.staticTexts["Recording paused."]
        XCTAssertTrue(title.waitUntilExists(timeout: 30), "the paused card never showed")
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled in portrait")
        XCTAssertTrue(app.buttons["ModeButton3D"].waitUntilExists(timeout: 15), "no 3D toggle at block zoom")
        let locateMe = app.buttons["map.locateMe"]
        XCTAssertTrue(locateMe.waitUntilGone(timeout: 5), "Locate Me \(locateMe.frame) has no room but is up")
        capture("paused-card-ax5-portrait-block-zoom")

        XCTContext.runActivity(named: "testThePausedCardFitsInLandscapeAtTheLargestTextSize") { _ in
            thePausedCardFitsInLandscape(app)
        }
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled back in portrait")
        XCTAssertFalse(title.exists, "the dismissed card came back")
        XCTAssertTrue(locateMe.waitUntilHittable(timeout: 5), "Locate Me did not come back")
    }

    /// protects=#291: at the largest accessibility text size in landscape the "Recording paused." card stays on
    /// screen: its title is wholly inside the window and under the top bar, Dismiss is hittable, Open Settings is
    /// hittable after a swipe up on the card, and Dismiss (after swiping back) closes the card;
    /// fails_when=the card grows past the top of the screen, does not scroll, or a scrolled card drops an action;
    /// no_claim=other cards, text sizes and phones (`MapBottomCardFitTests`), the look, VoiceOver.
    @MainActor
    private func thePausedCardFitsInLandscape(_ app: XCUIApplication) {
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
        assertOnTheCard(openSettings, "Open Settings", card: "map.recorderCard", app)
        XCTAssertTrue(openSettings.isHittable, "Open Settings is not hittable")
        capture("paused-card-ax5-landscape-scrolled")

        // Dragged by coordinate, on the card's text: `swipeDown()` on the scrolled button fails with "visible
        // frame is empty" though the button is on screen and hittable (Xcode 27.2).
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 200)))
        XCTAssertTrue(dismiss.waitUntilHittable(timeout: 5), "Dismiss did not come back")
        dismiss.tapAtRest()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Dismiss left the card up")
    }

    /// protects=#291 QA: "Couldn't reach the map." with its symbol is too tall for an iPhone 17 Pro in landscape at the
    /// largest text size, so it is drawn without: the title is the card's first line and Retry is on the card;
    /// fails_when=the symbol pushes Retry off the card, or the card is measured in one form and drawn in another;
    /// no_claim=other cards and phones (`MapBottomCardFitTests`, which measures and does not see what is drawn).
    @MainActor
    func testTheLoadFailedCardDropsItsSymbolBeforeRetryInLandscape() throws {
        let app = launch(recording: false, ["-UITestBodegaFailures", "9"])
        defer { _ = rotate(app, to: .portrait) }
        let title = app.staticTexts["Couldn't reach the map."]
        XCTAssertTrue(title.waitUntilExists(timeout: 30), "the load-failed card never showed")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the card never came to rest")
        capture("load-failed-ax5-landscape")
        assertOnTheCard(title, "the title", card: "map.emptyStateCard", app)
        assertOnTheCard(app.buttons["Retry"].firstMatch, "Retry", card: "map.emptyStateCard", app)
        let card = app.descendants(matching: .any)["map.emptyStateCard"].frame
        XCTAssertEqual(title.frame.minY, card.minY + 16, accuracy: 2, "the title is not the card's first line")
    }

    /// protects=#291 QA: on an iPhone 17 Pro the add tip, which just fits, keeps the frames it had before cards could
    /// scroll (measured on main c8919cd: Dismiss at y -1, Add a Bodega from 257 to 334), so its action is not below
    /// a fold; fails_when=the card scrolls or moves; no_claim=other phones (`TipView` renders nothing in a unit
    /// host). The numbers are main's, not the app's rule; another pinned device needs its own.
    @MainActor
    func testTheAddTipKeepsItsPlaceInLandscapeAtTheLargestTextSize() throws {
        // `-ResetTips`: a tip closed or an add made in an earlier run would keep this one away.
        let app = launch(recording: false, ["-ResetTips", "-firstRun.hasAddedFirstBodega", "NO"])
        defer { _ = rotate(app, to: .portrait) }
        let pin = app.buttons["Fixture Deli"].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 30), "the fixture pin never appeared")
        pin.tap()
        XCTAssertTrue(app.buttons["Edit"].firstMatch.waitUntilExists(timeout: 10), "the detail did not open")
        tapBack(app, from: "Fixture Deli", to: app.buttons["Filters"].firstMatch)
        let add = app.buttons["Add a Bodega"].firstMatch
        XCTAssertTrue(add.waitUntilExists(timeout: 10), "no add tip after a detail was opened")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        XCTAssertTrue(add.waitUntilAtRest(timeout: 5), "the add tip never came to rest")
        capture("add-tip-ax5-landscape")
        assertOnTheCard(add, "Add a Bodega", card: "map.addTipCard", app)
        XCTAssertEqual(add.frame.minY, 257, accuracy: 2)
        XCTAssertEqual(add.frame.maxY, 334, accuracy: 2)
        XCTAssertEqual(app.buttons["Dismiss"].firstMatch.frame.minY, -1, accuracy: 2)
    }

    /// One launch (#236) for the top bar (#311) and the two cards that fit without scrolling; placement, which closes
    /// Rewind, goes last.
    @MainActor
    func testTopBarRewindAndPlacementShowEveryControlInLandscapeAtTheLargestTextSize() throws {
        let app = launch(recording: false, [
            "-firstRun.hasAddedFirstBodega", "YES", "-UITestWalkedDays", "-UITestNow", "2026-11-27T07:18:00Z"
        ])
        defer { _ = rotate(app, to: .portrait) }
        XCTContext.runActivity(named: "testTopBarKeepsEveryControlAndNoModeSwitchAtAccessibilitySizeInLandscape") { _ in
            TopBarParts.topBarKeepsEveryControlAndNoModeSwitchInLandscape(app)
        }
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
        rewind.tapAtRest()
        let day = app.descendants(matching: .any)["rewind.day"]
        XCTAssertTrue(day.waitUntilExists(timeout: 5), "the Rewind card did not open")
        XCTAssertTrue(day.waitUntilAtRest(timeout: 5), "the Rewind card never came to rest")
        capture("rewind-ax5-landscape")
        assertOnTheCard(day, "the ruler row", card: "rewind.card", app)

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
            assertOnTheCard(app.buttons[name].firstMatch, name, card: "map.placementCard", app)
        }
    }

    @MainActor
    private static func reads(_ day: XCUIElement, _ prefix: String) -> Bool {
        ((try? day.snapshot())?.value as? String)?.hasPrefix(prefix) == true
    }

    /// Wholly inside its card's own frame and the window: `isHittable` passes for a control cut to a sliver.
    @MainActor
    private func assertOnTheCard(
        _ element: XCUIElement, _ name: String, card id: String, _ app: XCUIApplication, line: UInt = #line
    ) {
        let card = app.descendants(matching: .any)[id]
        XCTAssertTrue(card.exists, "no \(id)", line: line)
        let shown = card.frame.intersection(app.windows.firstMatch.frame).insetBy(dx: -0.5, dy: -0.5)
        XCTAssertTrue(shown.contains(element.frame), "\(name) \(element.frame) is cut by \(id) \(shown)", line: line)
    }
}
