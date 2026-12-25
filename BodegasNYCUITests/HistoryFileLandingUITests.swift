//
//  HistoryFileLandingUITests.swift
//  BodegasNYCUITests
//
//  A walk history file opened from outside while a bodega's detail is up
//  (#180 design D8, `HistoryFileLanding`). The import itself is in
//  `BodegasNYCUITests.testImportingAnOpenedFileAddsItsBlock`.
//

import XCTest

final class HistoryFileLandingUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// protects=#180 D8: a file that brings the app back to a bodega's detail goes back to the map and shows its import
    /// sheet there, with no other tap; fails_when=the file waits for Back; no_claim=iOS handing over a file (by hand),
    /// a sheet in the way.
    @MainActor
    func testAFileOpenedOverADetailLandsOnTheMap() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-firstRun.hasAddedFirstBodega", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestImportFixture", "-UITestImportOnReturn"
        ] + UITestLaunch.noAnimations
        app.launch()

        let pin = app.buttons["Fixture Deli"].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 60), "no pin")
        pin.tapAtRest()
        let detail = app.navigationBars["Fixture Deli"]
        XCTAssertTrue(detail.waitUntilExists(timeout: 10), "the detail never opened")
        let heading = app.staticTexts["Add walks from this file?"].firstMatch
        XCTAssertFalse(heading.exists, "the file was opened at launch")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "the app never left")
        app.activate()
        XCTAssertTrue(heading.waitUntilExists(timeout: 15), "the file waits for Back")
        XCTAssertFalse(detail.exists, "the sheet came up over the detail")
    }
}
