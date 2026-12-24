//
//  FloatingButtonsUITests.swift
//  BodegasNYCUITests
//
//  The map's floating buttons (#213 PR 2): Locate Me and the Streets Walked
//  button at the bottom-trailing corner, what the Streets Walked button opens
//  with and without history, and both hiding during placement. Runs against
//  the app's DEBUG `-UITestFixtures` seam (#101). Label assertions use NYC:
//  the default camera shows several boroughs; single-borough scopes are unit
//  tests (`MapFloatingButtonsTests`). The parts that need no launch of their own
//  are in `FloatingButtonsParts`, on `SettingsMenuUITests`' launches (#311).
//

import XCTest

final class FloatingButtonsUITests: XCTestCase {
    private static let locateMeID = FloatingButtonsParts.locateMeID
    private static let streetsWalkedID = FloatingButtonsParts.streetsWalkedID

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

    /// One launch for the load-failed card (#311): the landscape part only reads the map and turns back; Retry, which
    /// closes the card, goes last. An activity named after each old test wraps its part, so a failure names it.
    @MainActor
    func testTheLoadFailedCardInLandscapeAndItsRetry() throws {
        let app = launch(["-UITestBodegaFailures", "2"])
        XCTContext.runActivity(named: "testLandscapeKeepsBothButtonsBesideTheCard") { _ in
            landscapeKeepsBothButtonsBesideTheCard(app)
        }
        XCTContext.runActivity(named: "testAFailedLoadShowsTheLoadFailedCardAndRetryLoadsThePin") { _ in
            aFailedLoadShowsTheLoadFailedCardAndRetryLoadsThePin(app)
        }
    }

    /// protects=DS8 in phone landscape (iPhone 17 Pro, 750 pt safe width) with the load-failed card up at the
    /// launch camera (no compass, no pitch toggle): both buttons show, Streets Walked above Locate Me with their
    /// trailing edges aligned, the rail beside the 480 pt card (left on the card's baseline, not raised over it),
    /// and clear of the bottom edge's attribution row; fails_when=the Streets Walked button hides with no MapKit
    /// control up, the rail rises over a card that is beside it (the safe insets taken off twice measured 626 pt
    /// and did this), or it overlaps the card; no_claim=AX5 (live QA), the compass and pitch-toggle case (unit
    /// tests on the measured control geometry), pixels.
    @MainActor
    private func landscapeKeepsBothButtonsBesideTheCard(_ app: XCUIApplication) {
        defer { _ = rotate(app, to: .portrait) }
        let retry = app.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.waitUntilExists(timeout: 20), "the load-failed card never showed")
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        let locateMe = app.buttons[Self.locateMeID]
        let streets = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 10), "no Locate Me in landscape")
        // The rotation's layout settles before the frames below are read.
        XCTAssertTrue(retry.waitUntilAtRest(timeout: 5, interval: 0.25), "the card never came to rest")
        XCTAssertTrue(locateMe.waitUntilAtRest(timeout: 5, interval: 0.25), "Locate Me never came to rest")
        XCTAssertTrue(streets.exists, "the Streets Walked button hid in landscape with no MapKit control up")
        XCTAssertLessThan(streets.frame.maxY, locateMe.frame.minY, "the Streets Walked button is not above Locate Me")
        XCTAssertEqual(streets.frame.maxX, locateMe.frame.maxX, accuracy: 1, "the trailing edges are not aligned")
        let title = app.staticTexts["Couldn't reach the map."]
        XCTAssertGreaterThan(locateMe.frame.minX, retry.frame.maxX, "the rail overlaps the card")
        XCTAssertGreaterThan(locateMe.frame.minY, title.frame.minY, "the rail rose over a card that is beside it")
        let window = app.windows.firstMatch.frame
        XCTAssertLessThan(locateMe.frame.maxY, window.maxY - 24, "Locate Me sits on the attribution row")
    }

    /// protects=with both launch fetches failing the map shows the load-failed card with Retry and no close, a 60 pt
    /// drag down does not move it (#313 D8), and Retry loads the pin and removes the card (#213 eng R3); fails_when=a
    /// failed load shows a blank map, the card can be closed or flicked away, or Retry does not refetch; no_claim=the
    /// other cards that stay (`MapBottomCardTests`), that it does not move during the drag, a failure after a good load (unit tests), the
    /// sheet's failed Results state (unit tests), real network errors (the fixture answers 500).
    @MainActor
    private func aFailedLoadShowsTheLoadFailedCardAndRetryLoadsThePin(_ app: XCUIApplication) {
        // `UITestFixtures.bodegaName` in the app target.
        let pin = app.buttons["Fixture Deli"].firstMatch
        let title = app.staticTexts["Couldn't reach the map."]
        XCTAssertTrue(title.waitUntilExists(timeout: 20), "a failed load showed no load-failed card")
        XCTAssertTrue(app.staticTexts["Try again in a second."].exists, "the load-failed card has no body")
        XCTAssertTrue(staysFalse(for: 1) { app.buttons["Dismiss"].exists }, "the load-failed card can be closed")
        XCTAssertFalse(pin.exists, "a failed load drew the pin")

        XCTAssertTrue(title.waitUntilAtRest(timeout: 5), "the load-failed card never came to rest")
        let rest = title.frame
        dragDown(title, by: 60)
        XCTAssertTrue(staysFalse(for: 1) { !title.exists || title.frame != rest }, "a drag moved the load-failed card")

        let retry = app.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.exists, "the load-failed card has no Retry")
        retry.tapAtRest()
        XCTAssertTrue(pin.waitUntilExists(timeout: 10), "Retry did not load the pin")
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Retry left the load-failed card up")
    }
}

/// The floating buttons' checks that share a launch with the Settings menu's (#311), called from
/// `SettingsMenuUITests`: each is a former test, and leaves the map as a fresh launch has it.
@MainActor
enum FloatingButtonsParts {
    /// `LocateMeMapButton` / `StreetsWalkedMapButton` identifiers.
    nonisolated static let locateMeID = "map.locateMe"
    nonisolated static let streetsWalkedID = "map.streetsWalked"

    /// protects=with recording off and no history the Streets Walked button shows its symbol face, reads
    /// "Streets Walked" with the intro hint's destination, and opens the intro (#213 AC 7, face table row 1);
    /// fails_when=the button is missing, opens Your Blocks, or opens nothing; no_claim=the glyph and glass
    /// (live QA), the paused face (unit tests). The pinned device's walk store is assumed empty
    /// (`-streetsWalked.isTrackingEnabled NO`, as the intro test assumes).
    static func theButtonOpensTheIntroWithNoHistory(_ app: XCUIApplication) {
        let button = app.buttons[streetsWalkedID]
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
    static func withTheSeededBlockTheButtonShowsNYCAndOpensYourBlocks(_ app: XCUIApplication) {
        let button = app.buttons[streetsWalkedID]
        XCTAssertTrue(button.waitUntilExists(timeout: 20), "the Streets Walked button never appeared")
        XCTAssertTrue(
            button.waitUntil(value: "New York City, less than 0.1 percent", timeout: 30),
            "the button reads \"\(button.label)\", \"\(button.value as? String ?? "")\""
        )
        XCTAssertEqual(button.label, "Your Blocks")
        button.tapAtRest()
        let manhattan = app.descendants(matching: .any)["yourBlocks.row.1"]
        XCTAssertTrue(manhattan.waitUntilExists(timeout: 10), "the button did not open Your Blocks")
        XCTContext.runActivity(named: "testYourBlocksShowsTheSeededManhattanBlock") { _ in
            yourBlocksShowsTheSeededManhattanBlock(app, manhattan)
        }
        app.buttons["Done"].tap()
        XCTAssertTrue(manhattan.waitUntilGone(timeout: 5), "Done left Your Blocks up")
    }

    /// protects: a walk seeded by `-UITestWalkedBlocks` (one real Manhattan block from the bundle, in an in-memory
    /// store) is counted, matched and shown in Your Blocks as one VoiceOver element per row: "Manhattan, 1 of 9,300
    /// blocks, less than 0.1 percent." and the city row likewise (#108 PR 2, design D5, D7, D11; #213 percent format).
    /// Runs on the open sheet (#311; its own launch in `BodegasNYCUITests` before).
    /// fails_when: the count never lands, or the row is not a single element with that label.
    /// no_claim: the layout, colors, detents or the 0.5s counting line (screenshots, live QA); the bundle's
    /// totals (StreetGridTests); that the fixture walks one block (YourBlocksTests).
    private static func yourBlocksShowsTheSeededManhattanBlock(_ app: XCUIApplication, _ manhattan: XCUIElement) {
        XCTAssertTrue(
            manhattan.waitUntil(label: "Manhattan, 1 of 9,300 blocks, less than 0.1 percent.", timeout: 20),
            "Manhattan row reads \"\(manhattan.label)\""
        )
        let city = app.descendants(matching: .any)["yourBlocks.row.0"]
        XCTAssertEqual(city.label, "New York City, 1 of 99,360 blocks, less than 0.1 percent.")
    }

    /// protects=Locate Me is no longer in the top bar and is a floating button at the map's bottom-trailing
    /// corner, labelled "Locate Me", with the Streets Walked button above it, trailing edges aligned 16 pt in
    /// (#213 AC 6, DS1, DS8); fails_when=a Locate Me remains in the navigation bar, the floating one is missing
    /// or mislabelled, it sits outside the bottom-trailing quarter, or the Streets Walked button is not above it;
    /// no_claim=its 15 LocateMeTests decisions (unit), the glass look, overlap with the Legal link (live QA).
    static func locateMeIsOnTheMapAndNotInTheTopBar(_ app: XCUIApplication) {
        let locateMe = app.buttons[locateMeID]
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 20), "no floating Locate Me")
        XCTAssertEqual(locateMe.label, "Locate Me")
        XCTAssertFalse(app.navigationBars.buttons["Locate Me"].exists, "Locate Me is still in the top bar")
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(locateMe.frame.minX, window.midX, "Locate Me is not on the trailing side")
        XCTAssertGreaterThan(locateMe.frame.minY, window.midY, "Locate Me is not in the bottom half")
        let streets = app.buttons[streetsWalkedID]
        XCTAssertTrue(streets.exists, "no floating Streets Walked button")
        XCTAssertLessThan(streets.frame.maxY, locateMe.frame.minY, "the Streets Walked button is not above Locate Me")
        XCTAssertEqual(streets.frame.maxX, locateMe.frame.maxX, accuracy: 1, "the trailing edges are not aligned")
    }

    /// protects=both floating buttons leave the screen, with their accessibility elements, while placing a pin,
    /// and return after Cancel (#213 AC 11, the design review's hidden rule); fails_when=either stays in the
    /// tree during placement or does not come back; no_claim=the first-add sequence (its gate is the unit-tested
    /// `ignoresLocateMe`), the 0.25 s fade.
    static func bothButtonsHideDuringPlacement(_ app: XCUIApplication) {
        let locateMe = app.buttons[locateMeID]
        let streets = app.buttons[streetsWalkedID]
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
