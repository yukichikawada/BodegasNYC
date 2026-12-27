//
//  BottomCardUITests.swift
//  BodegasNYCUITests
//
//  The map's bottom cards at the largest accessibility text size in landscape
//  (#291): the "Recording paused." card and the add tip, which scroll, and the
//  placement and Rewind cards, which fit. Runs against the DEBUG `-UITestFixtures` seam; the
//  paused card uses `-UITestLocationWhenInUse`, so location reads as While
//  Using whatever the pinned device last granted. In portrait, the same card
//  leaves no room for Locate Me under MapKit's 3D toggle (#299).
//  The cards that are flicked away and show no close (#313), at the default
//  size: the paused card here; the streets banner and the add tip in
//  `BottomCardParts`, on the launches of `MilestonesUITests` and
//  `BodegasNYCUITests` (#328); the recap card is in `RecapCardUITests`.
//

import XCTest

final class BottomCardUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(
        recording: Bool, size: String = "UICTContentSizeCategoryAccessibilityXXXL", _ extraArguments: [String]
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", recording ? "YES" : "NO",
            "-UIPreferredContentSizeCategoryName", size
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

    /// One launch (#328) for the paused card and the card that waits under it, since the map's fetches all fail: Dismiss
    /// in the first part brings up "Couldn't reach the map.", which goes last. The device is upright between them, so
    /// each card turns to landscape while it is up.
    @MainActor
    func testThePausedAndLoadFailedCardsInLandscapeAtTheLargestTextSize() throws {
        let app = launch(recording: true, ["-UITestLocationWhenInUse", "-UITestBodegaFailures", "9"])
        defer { _ = rotate(app, to: .portrait) }
        XCTContext.runActivity(named: "testThePausedCardFitsInLandscapeAtTheLargestTextSize") { _ in
            thePausedCardFitsInLandscape(app)
        }
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled in portrait")
        XCTContext.runActivity(named: "testTheLoadFailedCardDropsItsSymbolBeforeRetryInLandscape") { _ in
            theLoadFailedCardDropsItsSymbolBeforeRetryInLandscape(app)
        }
    }

    /// protects=#291: at the largest accessibility text size in landscape the "Recording paused." card stays on
    /// screen: its title is wholly inside the window and under the top bar, Dismiss is hittable, Open Settings is
    /// hittable after a swipe up on the card, and Dismiss (after swiping back) closes the card. This is the scrolling form of
    /// #313 O1, the one with a close: a 60 pt drag down, which sends a card that fits away, leaves it up;
    /// fails_when=the card grows past the top of the screen, does not scroll, a scrolled card drops an action, the form
    /// has no Dismiss, or a drag meant to scroll throws the card away;
    /// no_claim=other cards, text sizes and phones (`MapBottomCardFitTests`), that no grabber is drawn (the kept
    /// capture), VoiceOver.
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
        XCTAssertGreaterThanOrEqual(dismiss.frame.minY, bar.maxY, "Dismiss is under the top bar")

        dragDown(title, by: 60)
        XCTAssertTrue(staysFalse(for: 1) { !title.exists }, "a drag sent the scrolling card away")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the card never came back to rest")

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

    /// One launch (#328) for the paused card over Locate Me and the add tip, both at the largest text size: the first
    /// part sends the paused card away, and the tip comes with the first detail opened and closed. The map is at block
    /// zoom on the fixture bodega, for the first part.
    @MainActor
    func testLocateMeUnderThePausedCardThenTheAddTipAtTheLargestTextSize() throws {
        // `BodegasNYCUITestsLaunchTests` leaves the device in landscape, where the card sits beside the rail. Set
        // before the launch too: a map turned to portrait shows about twice the height, so the span is small enough
        // for the 3D toggle (840 m) either way.
        XCUIDevice.shared.orientation = .portrait
        let app = launch(recording: true, [
            "-UITestLocationWhenInUse", "-UITestMapCenter", "40.7128,-74.0060", "-UITestMapSpan", "0.0012"
        ] + BottomCardParts.addTipArguments)
        defer { _ = rotate(app, to: .portrait) }
        XCTContext.runActivity(named: "testLocateMeGivesWayToATallCardUnderTheMapsOwnControls") { _ in
            locateMeGivesWayToATallCardUnderTheMapsOwnControls(app)
        }
        XCTContext.runActivity(named: "testTheAddTipScrollsInLandscapeAtTheLargestTextSize") { _ in
            theAddTipScrollsInLandscape(app)
        }
    }

    /// protects=#299: in portrait at the largest text size the paused card leaves 8 pt over Locate Me on an iPhone 17
    /// Pro, so with MapKit's 3D toggle up (block zoom) Locate Me is gone, element included, and it is back and
    /// hittable once the card is dragged 60 pt down and away (#313: it fits, so it has no Dismiss); fails_when=the button lies over the toggle, as on main d18f640 (both at
    /// y 124 to 176), or stays away, or the card has a close or does not leave; no_claim=the iPhone SE, where the card alone leaves no room (unit test, live QA).
    @MainActor
    private func locateMeGivesWayToATallCardUnderTheMapsOwnControls(_ app: XCUIApplication) {
        let title = app.staticTexts["Recording paused."]
        XCTAssertTrue(title.waitUntilExists(timeout: 30), "the paused card never showed")
        XCTAssertTrue(rotate(app, to: .portrait), "the window never settled in portrait")
        XCTAssertTrue(app.buttons["ModeButton3D"].waitUntilExists(timeout: 15), "no 3D toggle at block zoom")
        let locateMe = app.buttons["map.locateMe"]
        XCTAssertTrue(locateMe.waitUntilGone(timeout: 5), "Locate Me \(locateMe.frame) has no room but is up")
        capture("paused-card-ax5-portrait-block-zoom")

        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the card never came to rest")
        XCTAssertFalse(app.buttons["Dismiss"].exists, "a card that fits has an x")
        dragDown(title, by: 60)
        XCTAssertTrue(title.waitUntilGone(timeout: 1), "the drag left the card up")
        XCTAssertTrue(locateMe.waitUntilHittable(timeout: 5), "Locate Me did not come back")
    }

    /// protects=#291 QA: "Couldn't reach the map." with its symbol is too tall for an iPhone 17 Pro in landscape at the
    /// largest text size, so it is drawn without: the title is the card's first line and Retry is on the card;
    /// fails_when=the symbol pushes Retry off the card, or the card is measured in one form and drawn in another;
    /// no_claim=other cards and phones (`MapBottomCardFitTests`, which measures and does not see what is drawn).
    @MainActor
    private func theLoadFailedCardDropsItsSymbolBeforeRetryInLandscape(_ app: XCUIApplication) {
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

    /// protects=#313 DS11: on an iPhone 17 Pro the add tip is too tall for the room in landscape at the largest text
    /// size, so it scrolls under the top bar with a hittable Dismiss instead of rising behind the bar with its grabber
    /// off screen; a 60 pt drag leaves it up, Add a Bodega is on the card after a swipe up, and Dismiss closes it for the
    /// launch; fails_when=the tip rises past the bar, has no way out in view, drops its action, or comes back;
    /// no_claim=other phones (`TipView` renders nothing in a unit host), that it stays closed after a relaunch
    /// (`-ResetTips` wipes TipKit's store at each launch here), VoiceOver focus after Dismiss.
    @MainActor
    private func theAddTipScrollsInLandscape(_ app: XCUIApplication) {
        let pin = app.buttons["Fixture Deli"].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 30), "the fixture pin never appeared")
        pin.tapAtRest()
        XCTAssertTrue(app.buttons["Edit"].firstMatch.waitUntilExists(timeout: 10), "the detail did not open")
        tapBack(app, from: "Fixture Deli", to: app.buttons["Filters"].firstMatch)
        let title = app.staticTexts[BottomCardParts.addTip]
        XCTAssertTrue(title.waitUntilExists(timeout: 10), "no add tip after a detail was opened")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the add tip never came to rest")
        capture("add-tip-ax5-landscape")
        let bar = app.navigationBars.firstMatch.frame
        XCTAssertGreaterThanOrEqual(title.frame.minY, bar.maxY, "the title is under the top bar")
        let dismiss = app.buttons["Dismiss"].firstMatch
        XCTAssertTrue(dismiss.waitUntilHittable(timeout: 5), "Dismiss \(dismiss.frame) is not hittable")
        XCTAssertGreaterThanOrEqual(dismiss.frame.minY, bar.maxY, "Dismiss is under the top bar")

        dragDown(title, by: 60)
        XCTAssertTrue(staysFalse(for: 1) { !title.exists }, "a drag sent the scrolling tip away")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the tip never came back to rest")

        title.swipeUp()
        let add = app.buttons["Add a Bodega"].firstMatch
        XCTAssertTrue(add.waitUntilAtRest(timeout: 5), "the tip never stopped scrolling")
        assertOnTheCard(add, "Add a Bodega", card: "map.addTipCard", app)
        capture("add-tip-ax5-landscape-scrolled")

        // By coordinate, as for the paused card.
        let start = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 200)))
        XCTAssertTrue(dismiss.waitUntilHittable(timeout: 5), "Dismiss did not come back")
        dismiss.tapAtRest()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Dismiss left the add tip up")
        XCTAssertTrue(staysFalse(for: 2) { title.exists }, "the add tip came back")
    }

    /// One launch (#313) for the paused card at the default text size: what leaves it up, then what sends it away. Both
    /// of the launch's fetches fail, so "Couldn't reach the map." waits under it (O3), and the load-failed card's own
    /// checks (#328) follow on it: the landscape part only reads the map and turns back, and Retry, which closes the
    /// card, goes last.
    @MainActor
    func testThePausedCardIsFlickedAwayAndTheLoadFailedCardStays() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = launch(recording: true, size: "UICTContentSizeCategoryL", [
            "-UITestLocationWhenInUse", "-UITestBodegaFailures", "2"
        ])
        let title = app.staticTexts["Recording paused."]
        XCTAssertTrue(title.waitUntilExists(timeout: 30), "the paused card never showed")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the card never came to rest")
        capture("paused-card-portrait")
        XCTContext.runActivity(named: "aDragThatIsNotAFlickLeavesItUp") { _ in aDragThatIsNotAFlickLeavesItUp(app, title) }
        XCTContext.runActivity(named: "openSettingsStillOpensSettings") { _ in openSettingsStillOpensSettings(app, title) }
        XCTContext.runActivity(named: "aDragFromItsButtonSendsItAway") { _ in aDragFromItsButtonSendsItAway(app, title) }
        XCTContext.runActivity(named: "testLandscapeKeepsBothButtonsBesideTheCard") { _ in
            FloatingButtonsParts.landscapeKeepsBothButtonsBesideTheCard(app)
        }
        XCTContext.runActivity(named: "testAFailedLoadShowsTheLoadFailedCardAndRetryLoadsThePin") { _ in
            FloatingButtonsParts.aFailedLoadShowsTheLoadFailedCardAndRetryLoadsThePin(app)
        }
    }

    /// protects=#313 criteria 1, 3 and 4: a card that fits has no Dismiss, and a held drag of 20 pt down, or of 100 pt up
    /// or to the side, ends with the card where it was within a second; fails_when=the card has an x, or any of the three
    /// sends it away or leaves it out of place; no_claim=how far it moves under the finger (`MilestoneMapMedalTests`: 12
    /// pt at most up and sideways), the grabber (the kept capture).
    @MainActor
    private func aDragThatIsNotAFlickLeavesItUp(_ app: XCUIApplication, _ title: XCUIElement) {
        XCTAssertFalse(app.buttons["Dismiss"].exists, "a card that fits has an x")
        let rest = title.frame
        for offset in [CGVector(dx: 0, dy: 20), CGVector(dx: 0, dy: -100), CGVector(dx: 100, dy: 0)] {
            drag(title, by: offset)
            XCTAssertTrue(title.waitUntil("to be back in place", timeout: 1) { $0.exists && $0.frame == rest },
                          "a drag by \(offset) moved it from \(rest)")
            XCTAssertTrue(staysFalse(for: 0.5) { !title.exists }, "a drag by \(offset) sent it away")
        }
    }

    /// protects=#313 criterion 5: the drag over the whole card leaves its button a button: a tap on Open Settings opens
    /// Settings, and the card is there on return; fails_when=the drag's gesture swallows the tap; no_claim=which page of
    /// Settings opens.
    @MainActor
    private func openSettingsStillOpensSettings(_ app: XCUIApplication, _ title: XCUIElement) {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        app.buttons["Open Settings"].tapAtRest()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10), "Open Settings opened nothing")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "the app did not come back")
        XCTAssertTrue(title.waitUntilExists(timeout: 5), "the card is gone after Settings")
    }

    /// protects=#313 criteria 2 and 5, O3: a 60 pt drag down that starts on Open Settings sends the card away within a
    /// second and presses nothing, the card stays away for its problem, and the card that waited under it is up and at rest
    /// within 2 s, its Retry in reach; fails_when=the drag opens Settings, the card stays or returns, or the next card is
    /// held up or arrives moved; no_claim=the fall and the overlap of the two cards (recording), a new problem or launch
    /// bringing the card back (unit tests).
    @MainActor
    private func aDragFromItsButtonSendsItAway(_ app: XCUIApplication, _ title: XCUIElement) {
        let openSettings = app.buttons["Open Settings"]
        XCTAssertTrue(openSettings.waitUntilAtRest(timeout: 5), "the card never came to rest")
        dragDown(openSettings, by: 60)
        let next = app.staticTexts["Couldn't reach the map."]
        XCTAssertTrue(title.waitUntilGone(timeout: 1), "the drag left the card up")
        XCTAssertTrue(next.waitUntilAtRest(timeout: 2), "the next card is not up")
        XCTAssertTrue(app.buttons["Retry"].isHittable, "the next card's Retry is out of reach")
        XCTAssertTrue(
            staysFalse(for: 1) { app.state != .runningForeground || title.exists }, "it opened Settings, or came back"
        )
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
    /// Wednesday and a drag on the ruler moves the day; a 60 pt drag down leaves the card where it is (#313 D2);
    /// fails_when=the card can be flicked away, or it scrolls (the element then runs past the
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

        let rest = day.frame
        dragDown(day, by: 60)
        XCTAssertTrue(staysFalse(for: 1) { !day.exists || day.frame != rest }, "a drag down moved the Rewind card")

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

    /// protects=#291 QA: Near Me, Cancel and Use This Location are each wholly on the placement card, and a 60 pt drag
    /// down on its title leaves it up (#313 D8); fails_when=it can be flicked away, or it scrolls and cuts Use This Location (which `isHittable` still passes);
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
        let rest = use.frame
        dragDown(app.staticTexts["Line the marker up with the door."], by: 60)
        XCTAssertTrue(staysFalse(for: 1) { !use.exists || use.frame != rest }, "a drag moved the placement card")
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

/// The bottom cards' checks at the default text size that run on another class's launch (#328).
@MainActor
enum BottomCardParts {
    static let addTip = "Know one that's not here?"
    /// `-ResetTips`: a tip closed or an add made in an earlier run would keep this one away.
    static let addTipArguments = ["-ResetTips", "-firstRun.hasAddedFirstBodega", "NO"]

    /// The tip shows once a detail was opened and closed: the map as it is right after that, on a launch with
    /// `addTipArguments`.
    ///
    /// protects=#313: at the default size the add tip has no Dismiss, and a 60 pt drag down that starts on Add a Bodega
    /// closes it for the launch without starting placement; fails_when=the tip keeps its x, stays, comes back, or the
    /// drag presses its button; no_claim=the fall, where TipKit empties the tip while it leaves (recording), a relaunch.
    static func theAddTipIsFlickedAway(_ app: XCUIApplication) {
        let title = app.staticTexts[addTip]
        XCTAssertTrue(title.waitUntilExists(timeout: 10), "no add tip after a detail was opened")
        let add = app.buttons["Add a Bodega"].firstMatch
        XCTAssertTrue(add.waitUntilAtRest(timeout: 5), "the add tip never came to rest")
        XCTAssertFalse(app.buttons["Dismiss"].exists, "a tip that fits has an x")
        dragDown(add, by: 60)
        XCTAssertTrue(title.waitUntilGone(timeout: 1), "the drag left the add tip up")
        XCTAssertTrue(
            staysFalse(for: 2) { title.exists || app.buttons["Use This Location"].exists },
            "the add tip came back, or the drag pressed its button"
        )
    }

    /// On a launch that records with nothing walked (`-UITestLocationAlways`, `-UITestEmptyWalks`) and a first bodega
    /// added. Leaves the map without the banner.
    ///
    /// protects=#313 O2: "No streets yet." has no Dismiss, and a 60 pt drag down hides it for the launch; fails_when=it
    /// keeps its x, does not leave, or comes back while recording goes on with nothing walked; no_claim=that the next
    /// launch shows it again.
    static func theStreetsBannerIsFlickedAway(_ app: XCUIApplication) {
        let title = app.staticTexts["No streets yet."]
        XCTAssertTrue(title.waitUntilExists(timeout: 60), "no streets banner")
        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the banner never came to rest")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "streets-banner-portrait"
        shot.lifetime = .keepAlways
        XCTContext.runActivity(named: "streets-banner-portrait") { $0.add(shot) }
        XCTAssertFalse(app.buttons["Dismiss"].exists, "the banner has an x")
        dragDown(title, by: 60)
        XCTAssertTrue(title.waitUntilGone(timeout: 1), "the drag left the banner up")
        XCTAssertTrue(staysFalse(for: 2) { title.exists }, "the banner came back")
    }
}
