//
//  RegionDistanceUITests.swift
//  BodegasNYCUITests
//
//  Distance in the style of the region the fix is in (#249 AC 14, design
//  DS4.5): the Filters sheet's result row measures from the simulator's
//  location (`XCUIDevice.location`) to the fixture bodega, which
//  `-UITestBodegaAt` places 400 m north of it. The When-In-Use prompt is
//  reset before the first launch and answered on SpringBoard after a Locate
//  Me tap (the distances never ask, PRD §4.2); the simulator's location is
//  put back where `LocateMeUITests` leaves it.
//

import CoreLocation
import XCTest

final class RegionDistanceUITests: XCTestCase {
    /// Must match `BodegaFilterSheet.searchFieldID` / `resultRowID`.
    private static let searchFieldID = "filters.search"
    private static let resultRowID = "filters.searchResult"
    /// Lancaster city centre and New York's (`LocateMeUITests`' fix), each
    /// with a point about 400 m due north (0.0036 degrees of latitude).
    private static let lancasterFix = CLLocation(latitude: 34.698, longitude: -118.137)
    private static let lancasterBodega = "34.7016,-118.137"
    private static let newYorkFix = CLLocation(latitude: 40.7291, longitude: -73.9965)
    private static let newYorkBodega = "40.7327,-73.9965"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.location = XCUILocation(location: Self.newYorkFix)
        super.tearDown()
    }

    @MainActor
    private func launch(fix: CLLocation, bodega: String, resetLocation: Bool) -> XCUIApplication {
        XCUIDevice.shared.location = XCUILocation(location: fix)
        let app = XCUIApplication()
        if resetLocation { app.resetAuthorizationStatus(for: .location) }
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestBodegaAt", bodega,
            "-UITestMapCenter", bodega
        ]
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// Taps Locate Me and allows location While Using, retrying the tap until the alert goes.
    @MainActor
    private func allowLocation(_ app: XCUIApplication) {
        let locateMe = app.buttons["map.locateMe"]
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 20), "no floating Locate Me")
        locateMe.tapAtRest()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        if allow.waitUntilExists(timeout: 5) {
            XCTAssertTrue(
                waitUntil("the location alert to close", timeout: 10) {
                    guard allow.exists else { return true }
                    if allow.isHittable { allow.tap() }
                    return !allow.exists
                },
                "the location alert never closed"
            )
        }
    }

    /// The fixture bodega's result row once it carries a distance.
    @MainActor
    private func resultRowLabel(_ app: XCUIApplication, endingWith sentence: String) -> String {
        let filters = app.buttons["Filters"].firstMatch
        XCTAssertTrue(filters.waitUntilExists(timeout: 20), "the Filters button never appeared")
        filters.tap()
        let field = app.textFields[Self.searchFieldID]
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "the Filters sheet has no search field")
        field.tap()
        field.typeText("deli")
        let row = app.buttons[Self.resultRowID].firstMatch
        _ = row.waitUntil("the row to end with \(sentence)", timeout: 15) { $0.exists && $0.label.hasSuffix(sentence) }
        return row.exists ? row.label : ""
    }

    /// protects=AC 14 end to end: with the simulator in Lancaster and the bodega 400 m north, the Filters
    /// result row reads "0.2 miles from you."; with the simulator in New York and the bodega 400 m north,
    /// "5 blocks from you."; fails_when=the row keeps New York's blocks in Lancaster, follows the map
    /// instead of the fix, or New York's wording changes; no_claim=the detail header (it calls the same
    /// `blockDistance(from:)`, unit-tested in `RegionDistanceTests`), a real phone's fix and accuracy, and
    /// the short end ("Under 0.1 miles", unit-tested).
    @MainActor
    func testADistanceReadsMilesFromLancasterAndBlocksFromNewYork() throws {
        let lancaster = launch(fix: Self.lancasterFix, bodega: Self.lancasterBodega, resetLocation: true)
        allowLocation(lancaster)
        XCTAssertEqual(
            resultRowLabel(lancaster, endingWith: "from you."),
            "Fixture Deli, 1 Fixture St, 0.2 miles from you.",
            "a 400 m distance from a Lancaster fix"
        )
        lancaster.terminate()

        let newYork = launch(fix: Self.newYorkFix, bodega: Self.newYorkBodega, resetLocation: false)
        XCTAssertEqual(
            resultRowLabel(newYork, endingWith: "from you."),
            "Fixture Deli, 1 Fixture St, 5 blocks from you.",
            "a 400 m distance from a New York fix"
        )
    }
}
