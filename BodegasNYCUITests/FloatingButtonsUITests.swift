//
//  FloatingButtonsUITests.swift
//  BodegasNYCUITests
//
//  The map's floating buttons (#213 PR 2): Locate Me and the Streets Walked
//  button at the bottom-trailing corner, what the Streets Walked button opens
//  with and without history, and both hiding during placement. Runs against
//  the app's DEBUG `-UITestFixtures` seam (#101). Label assertions use NYC:
//  the default camera shows several boroughs; single-borough scopes are unit
//  tests (`MapFloatingButtonsTests`).
//

import XCTest

final class FloatingButtonsUITests: XCTestCase {
    /// `LocateMeMapButton` / `StreetsWalkedMapButton` identifiers.
    private static let locateMeID = "map.locateMe"
    private static let streetsWalkedID = "map.streetsWalked"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            // Recording off: the persisted intent outlives a run on the pinned device (#227).
            "-streetsWalked.isTrackingEnabled", "NO"
        ] + extraArguments
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    @MainActor
    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval) -> Bool {
        element.waitUntil(value: value, timeout: timeout)
    }

    /// protects=with recording off and no history the Streets Walked button shows its symbol face, reads
    /// "Streets Walked" with the intro hint's destination, and opens the intro (#213 AC 7, face table row 1);
    /// fails_when=the button is missing, opens Your Blocks, or opens nothing; no_claim=the glyph and glass
    /// (live QA), the paused face (unit tests). The pinned device's walk store is assumed empty
    /// (`-streetsWalked.isTrackingEnabled NO`, as the intro test assumes).
    @MainActor
    func testTheButtonOpensTheIntroWithNoHistory() throws {
        let app = launch(["-streetsWalked.isTrackingEnabled", "NO"])
        let button = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(button.waitUntilExists(timeout: 20), "the Streets Walked button never appeared")
        XCTAssertEqual(button.label, "Streets Walked", "the symbol face is not labelled Streets Walked")
        button.tapAtRest()
        let headline = app.staticTexts["The blocks you walk, drawn in."]
        XCTAssertTrue(headline.waitUntilExists(timeout: 5), "the button did not open the intro")
        let yourBlocksRow = app.descendants(matching: .any)["yourBlocks.row.0"]
        XCTAssertTrue(staysFalse(for: 1) { yourBlocksRow.exists }, "the button opened Your Blocks")
        app.buttons["Not Now"].tap()
        XCTAssertTrue(headline.waitUntilGone(timeout: 5), "Not Now left the intro up")
    }

    /// protects=with the seeded walked block (`-UITestWalkedBlocks`, one Manhattan block) the button shows the
    /// progress face, read by VoiceOver as label "Your Blocks" and value "New York City, less than 0.1 percent"
    /// at the default camera (several boroughs in view, so NYC), and opens Your Blocks (#213 AC 7, face table
    /// row 4, the design review's VoiceOver strings); fails_when=the face never leaves counting, reads a borough
    /// at a city-wide camera, prints another percent, or the tap opens the intro; no_claim=the visible "NYC" and
    /// "<0.1%" glyphs (the element's children are not exposed; the value is built from the same face), a
    /// single-borough camera (unit tests), the cross-fade.
    @MainActor
    func testWithTheSeededBlockTheButtonShowsNYCAndOpensYourBlocks() throws {
        let app = launch(["-UITestWalkedBlocks"])
        let button = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(button.waitUntilExists(timeout: 20), "the Streets Walked button never appeared")
        XCTAssertTrue(
            waitForValue(button, "New York City, less than 0.1 percent", timeout: 30),
            "the button reads \"\(button.label)\", \"\(button.value as? String ?? "")\""
        )
        XCTAssertEqual(button.label, "Your Blocks")
        button.tapAtRest()
        let manhattan = app.descendants(matching: .any)["yourBlocks.row.1"]
        XCTAssertTrue(manhattan.waitUntilExists(timeout: 10), "the button did not open Your Blocks")
        app.buttons["Done"].tap()
        XCTAssertTrue(manhattan.waitUntilGone(timeout: 5), "Done left Your Blocks up")
    }

    /// One launch for the buttons' place and their hiding during placement (#236): the first part only reads the
    /// map. An activity named after each old test wraps its part, so a failure names it.
    @MainActor
    func testLocateMeIsOnTheMapAndBothButtonsHideDuringPlacement() throws {
        let app = launch()
        XCTContext.runActivity(named: "testLocateMeIsOnTheMapAndNotInTheTopBar") { _ in
            locateMeIsOnTheMapAndNotInTheTopBar(app)
        }
        XCTContext.runActivity(named: "testBothButtonsHideDuringPlacement") { _ in bothButtonsHideDuringPlacement(app) }
    }

    /// protects=Locate Me is no longer in the top bar and is a floating button at the map's bottom-trailing
    /// corner, labelled "Locate Me", with the Streets Walked button above it, trailing edges aligned 16 pt in
    /// (#213 AC 6, DS1, DS8); fails_when=a Locate Me remains in the navigation bar, the floating one is missing
    /// or mislabelled, it sits outside the bottom-trailing quarter, or the Streets Walked button is not above it;
    /// no_claim=its 15 LocateMeTests decisions (unit), the glass look, overlap with the Legal link (live QA).
    @MainActor
    private func locateMeIsOnTheMapAndNotInTheTopBar(_ app: XCUIApplication) {
        let locateMe = app.buttons[Self.locateMeID]
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 20), "no floating Locate Me")
        XCTAssertEqual(locateMe.label, "Locate Me")
        XCTAssertFalse(app.navigationBars.buttons["Locate Me"].exists, "Locate Me is still in the top bar")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(locateMe.frame.minX, window.midX, "Locate Me is not on the trailing side")
        XCTAssertGreaterThan(locateMe.frame.minY, window.midY, "Locate Me is not in the bottom half")
        let streets = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(streets.exists, "no floating Streets Walked button")
        XCTAssertLessThan(streets.frame.maxY, locateMe.frame.minY, "the Streets Walked button is not above Locate Me")
        XCTAssertEqual(streets.frame.maxX, locateMe.frame.maxX, accuracy: 1, "the trailing edges are not aligned")
    }

    /// protects=DS8 in phone landscape (iPhone 17 Pro, 750 pt safe width) with the load-failed card up at the
    /// launch camera (no compass, no pitch toggle): both buttons show, Streets Walked above Locate Me with their
    /// trailing edges aligned, the rail beside the 480 pt card (left on the card's baseline, not raised over it),
    /// and clear of the bottom edge's attribution row; fails_when=the Streets Walked button hides with no MapKit
    /// control up, the rail rises over a card that is beside it (the safe insets taken off twice measured 626 pt
    /// and did this), or it overlaps the card; no_claim=AX5 (live QA), the compass and pitch-toggle case (unit
    /// tests on the measured control geometry), pixels.
    @MainActor
    func testLandscapeKeepsBothButtonsBesideTheCard() throws {
        let app = launch(["-UITestBodegaFailures", "2"])
        defer { _ = rotate(app, to: .portrait) }
        let retry = app.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.waitUntilExists(timeout: 20), "the load-failed card never showed")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        let locateMe = app.buttons[Self.locateMeID]
        let streets = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 10), "no Locate Me in landscape")
        // Let the rotation's layout settle before reading frames.
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertTrue(streets.exists, "the Streets Walked button hid in landscape with no MapKit control up")
        XCTAssertLessThan(streets.frame.maxY, locateMe.frame.minY, "the Streets Walked button is not above Locate Me")
        XCTAssertEqual(streets.frame.maxX, locateMe.frame.maxX, accuracy: 1, "the trailing edges are not aligned")
        let title = app.staticTexts["Couldn't reach the map."]
        XCTAssertGreaterThan(locateMe.frame.minX, retry.frame.maxX, "the rail overlaps the card")
        XCTAssertGreaterThan(locateMe.frame.minY, title.frame.minY, "the rail rose over a card that is beside it")
        let window = app.windows.firstMatch.frame
        XCTAssertLessThan(locateMe.frame.maxY, window.maxY - 24, "Locate Me sits on the attribution row")
    }

    /// protects=both floating buttons leave the screen, with their accessibility elements, while placing a pin,
    /// and return after Cancel (#213 AC 11, the design review's hidden rule); fails_when=either stays in the
    /// tree during placement or does not come back; no_claim=the first-add sequence (its gate is the unit-tested
    /// `ignoresLocateMe`), the 0.25 s fade.
    @MainActor
    private func bothButtonsHideDuringPlacement(_ app: XCUIApplication) {
        let locateMe = app.buttons[Self.locateMeID]
        let streets = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 20), "no floating Locate Me")
        XCTAssertTrue(streets.exists, "no floating Streets Walked button")
        app.buttons["Add Bodega"].firstMatch.tap()
        let drop = app.buttons["Drop a Pin on Map"].firstMatch
        XCTAssertTrue(drop.waitUntilExists(timeout: 5), "the Add menu has no Drop a Pin on Map")
        drop.tap()
        let useThisLocation = app.buttons["Use This Location"]
        XCTAssertTrue(useThisLocation.waitUntilExists(timeout: 10), "placement never started")
        XCTAssertTrue(locateMe.waitUntilGone(timeout: 5), "Locate Me stayed up during placement")
        XCTAssertFalse(streets.exists, "the Streets Walked button stayed up during placement")
        // The placement tip ("Put the marker on the door.", #22) covers the
        // card's Near Me and Cancel row on a fresh device; its close goes first.
        let tipClose = app.buttons["Dismiss"].firstMatch
        if tipClose.waitUntilExists(timeout: 3) {
            tipClose.tap()
            _ = tipClose.waitUntilGone(timeout: 3)
        }
        let cancel = app.buttons.matching(identifier: "Cancel").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(cancel, "the placement card has no hittable Cancel")
        cancel?.tapAtRest()
        XCTAssertTrue(useThisLocation.waitUntilGone(timeout: 5), "Cancel did not end placement")
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 5), "Locate Me did not come back after Cancel")
        XCTAssertTrue(streets.exists, "the Streets Walked button did not come back after Cancel")
    }
}
