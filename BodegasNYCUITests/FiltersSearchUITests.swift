//
//  FiltersSearchUITests.swift
//  BodegasNYCUITests
//
//  The map after the List tab left (#213 PR 1): the top bar without a
//  Map/List switch, search in the Filters sheet, the map's search-miss and
//  load-failed cards, and Show on Map from a detail opened after a search.
//  Runs against the app's DEBUG `-UITestFixtures` seam (#101): one fixture
//  bodega, "Fixture Deli" at "1 Fixture St", served locally.
//

import XCTest

final class FiltersSearchUITests: XCTestCase {
    /// Must match `UITestFixtures.bodegaName`.
    private static let fixtureBodegaName = "Fixture Deli"
    /// Must match `BodegaFilterSheet.searchFieldID` / `resultRowID`.
    private static let searchFieldID = "filters.search"
    private static let resultRowID = "filters.searchResult"
    /// The retired switch's identifiers (`browseMode.principal` / `.trailing`).
    private static let retiredSwitchIDs = ["browseMode.principal", "browseMode.trailing"]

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
    private func pin(_ app: XCUIApplication) -> XCUIElement {
        app.buttons[Self.fixtureBodegaName].firstMatch
    }

    /// Opens Filters and types `text` into the search field.
    @MainActor
    private func search(_ text: String, in app: XCUIApplication) -> XCUIElement {
        let filters = app.buttons["Filters"].firstMatch
        XCTAssertTrue(filters.waitUntilExists(timeout: 20), "the Filters button never appeared")
        filters.tap()
        let field = app.textFields[Self.searchFieldID]
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "the Filters sheet has no search field")
        XCTAssertEqual(field.label, "Search", "the search field's label is not its section header")
        field.tap()
        field.typeText(text)
        return field
    }

    @MainActor
    private func closeFilters(_ app: XCUIApplication) {
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitUntilExists(timeout: 5), "the Filters sheet has no Done")
        done.tap()
        XCTAssertTrue(app.buttons["Done"].waitUntilGone(timeout: 5), "Done left the Filters sheet up")
    }

    @MainActor
    private func waitForHittable(_ element: XCUIElement, _ message: String) {
        XCTAssertTrue(element.waitUntilHittable(timeout: 10), message)
    }

    /// protects=at the largest accessibility text size in landscape the top bar still shows every control
    /// (Filters | Your Walks, Settings, Add, in that trailing order since #213 PR 3; PR 2 moved Locate Me to the
    /// map's corner), none dropped or folded into an overflow menu, Locate Me is not in it, and no Map/List
    /// switch exists in portrait or landscape (#213 AC 1, the toolbar-fit assertion of the retired #160 eng D3
    /// test); fails_when=a control is missing or out of order, Locate Me is back in the bar, or any form of the
    /// switch (principal, trailing, a "List" button) is present; no_claim=overlap or truncation (screenshots),
    /// other widths and sizes, the Duo, the floating buttons at AX5 (FloatingButtonsUITests, live QA).
    @MainActor
    func testTopBarKeepsEveryControlAndNoModeSwitchAtAccessibilitySizeInLandscape() throws {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        // Restored before any assertion can throw: a device left in landscape
        // fails the Streets Walked intro and photo viewer tests.
        defer { _ = rotate(app, to: .portrait) }
        XCTAssertTrue(app.buttons["Locate Me"].firstMatch.waitUntilExists(timeout: 20), "the map never appeared")
        assertNoModeSwitch(app, "AX5 portrait")

        XCTAssertTrue(rotate(app, to: .landscapeLeft), "AX5: the window never settled in landscape")
        XCTAssertTrue(app.buttons["Filters"].firstMatch.waitUntilExists(timeout: 10), "AX5 landscape: no Filters")
        // Scoped to the bar, where `figure.walk` no longer appears (#213 DS3).
        let bar = app.navigationBars.firstMatch
        XCTAssertFalse(bar.buttons["Locate Me"].exists, "AX5 landscape: Locate Me is still in the top bar")
        let order = ["Your Walks", "Settings", "Add Bodega"]
        let buttons = order.map { bar.buttons[$0].firstMatch }
        for (label, button) in zip(order, buttons) {
            XCTAssertTrue(button.exists, "AX5 landscape: \(label) is missing from the top bar")
        }
        let xs = buttons.map(\.frame.minX)
        XCTAssertEqual(xs, xs.sorted(), "AX5 landscape trailing order is not \(order): x origins \(xs)")
        assertNoModeSwitch(app, "AX5 landscape")
    }

    @MainActor
    private func assertNoModeSwitch(_ app: XCUIApplication, _ step: String, line: UInt = #line) {
        for id in Self.retiredSwitchIDs {
            XCTAssertFalse(app.descendants(matching: .any)[id].exists, "\(step): \(id) exists", line: line)
        }
        XCTAssertFalse(app.buttons["List"].exists, "\(step): a List button exists", line: line)
        XCTAssertFalse(app.buttons["Browse Mode"].exists, "\(step): a Browse Mode control exists", line: line)
    }

    /// One launch for the three search parts below (#236): each ends on the map as a fresh launch shows it (no
    /// sheet up, no search, the pin there), except the last, which runs last. An activity named after the old
    /// test wraps each part, so a failure names it.
    @MainActor
    func testSearchRowsTheMissCardAndShowOnMap() throws {
        let app = launch()
        XCTContext.runActivity(named: "testFiltersSearchShowsRowsCountsOnTheBadgeAndClearFiltersEmptiesIt") { _ in
            filtersSearchShowsRowsCountsOnTheBadgeAndClearFiltersEmptiesIt(app)
        }
        XCTContext.runActivity(named: "testASearchMissShowsTheSearchMissCardAndClearSearchRestoresThePin") { _ in
            aSearchMissShowsTheSearchMissCardAndClearSearchRestoresThePin(app)
        }
        XCTContext.runActivity(named: "testShowOnMapFromADetailOpenedAfterASearchResult") { _ in
            showOnMapFromADetailOpenedAfterASearchResult(app)
        }
    }

    /// protects=typing in the Filters search field shows the matching bodega as a result row, keeps its pin,
    /// counts one on the Filters badge, and Clear Filters empties the field and the badge with the pin still
    /// there (#213 AC 2, DS4); fails_when=no field, no row, the badge does not count the search, or Clear
    /// Filters leaves the text; no_claim=pins hidden by a match on another bodega (one fixture bodega; the
    /// narrowing itself is BodegaFilterTests and the miss test below), the sheet's detent rise (live QA).
    @MainActor
    private func filtersSearchShowsRowsCountsOnTheBadgeAndClearFiltersEmptiesIt(_ app: XCUIApplication) {
        XCTAssertTrue(pin(app).waitUntilExists(timeout: 20), "the fixture pin never appeared")
        let field = search("deli", in: app)

        let row = app.buttons[Self.resultRowID].firstMatch
        XCTAssertTrue(row.waitUntilExists(timeout: 10), "typing a match showed no result row")
        XCTAssertTrue(row.label.hasPrefix(Self.fixtureBodegaName), "the row is not the fixture: \(row.label)")
        closeFilters(app)

        let filters = app.buttons["Filters"].firstMatch
        XCTAssertEqual(filters.value as? String, "1 active", "the badge does not count the search")
        XCTAssertTrue(pin(app).waitUntilExists(timeout: 5), "a matching search hid the pin")

        filters.tap()
        let clear = app.buttons["Clear Filters"].firstMatch
        XCTAssertTrue(clear.waitUntilExists(timeout: 5), "the sheet has no Clear Filters")
        clear.tap()
        XCTAssertEqual(field.value as? String ?? "", "Name or address", "Clear Filters left the search text")
        XCTAssertFalse(app.buttons[Self.resultRowID].exists, "Clear Filters left the Results section up")
        closeFilters(app)
        XCTAssertEqual(filters.value as? String, "None active", "Clear Filters left the badge on")
        XCTAssertTrue(pin(app).exists, "the pin is gone after Clear Filters")
    }

    /// protects=a search alone that matches nothing reads the search-miss line in the sheet, hides the pin, and
    /// puts the search-miss card with Clear Search on the map, and Clear Search brings the pin back and removes
    /// the card (#213 AC 3, spec 5); fails_when=the sheet or card reads other copy, the card offers Clear Filters
    /// or nothing, or Clear Search leaves the pin hidden or the card up; no_claim=the Must Have miss card (unit
    /// tests), the card's look and VoiceOver order (live QA).
    @MainActor
    private func aSearchMissShowsTheSearchMissCardAndClearSearchRestoresThePin(_ app: XCUIApplication) {
        XCTAssertTrue(pin(app).waitUntilExists(timeout: 20), "the fixture pin never appeared")
        _ = search("zaragoza", in: app)

        let sheetMiss = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Nothing called")).firstMatch
        XCTAssertTrue(sheetMiss.waitUntilExists(timeout: 10), "the sheet has no search-miss line")
        XCTAssertTrue(app.staticTexts["Try the cross street."].exists, "the sheet's miss has no body")
        closeFilters(app)

        XCTAssertTrue(pin(app).waitUntilGone(timeout: 5), "a missing search left the pin up")
        let clearSearch = app.buttons["Clear Search"].firstMatch
        XCTAssertTrue(clearSearch.waitUntilExists(timeout: 5), "the map shows no search-miss card")
        XCTAssertTrue(
            app.staticTexts["Nothing called \u{201C}zaragoza.\u{201D}"].exists,
            "the map card's title is not the search-miss copy"
        )
        let clearFilters = app.buttons["Clear Filters"]
        XCTAssertTrue(staysFalse(for: 1) { clearFilters.exists }, "the search-miss card offers Clear Filters")
        clearSearch.tapAtRest()

        XCTAssertTrue(pin(app).waitUntilExists(timeout: 5), "Clear Search did not bring the pin back")
        XCTAssertTrue(clearSearch.waitUntilGone(timeout: 5), "Clear Search left the card up")
        XCTAssertEqual(app.buttons["Filters"].firstMatch.value as? String, "None active")
    }

    /// protects=with both launch fetches failing the map shows the load-failed card with Retry and no close, and
    /// Retry loads the pin and removes the card (#213 eng R3); fails_when=a failed load shows a blank map, the
    /// card can be closed, or Retry does not refetch; no_claim=a failure after a good load (unit tests), the
    /// sheet's failed Results state (unit tests), real network errors (the fixture answers 500).
    @MainActor
    func testAFailedLoadShowsTheLoadFailedCardAndRetryLoadsThePin() throws {
        let app = launch(["-UITestBodegaFailures", "2"])
        let title = app.staticTexts["Couldn't reach the map."]
        XCTAssertTrue(title.waitUntilExists(timeout: 20), "a failed load showed no load-failed card")
        XCTAssertTrue(app.staticTexts["Try again in a second."].exists, "the load-failed card has no body")
        XCTAssertTrue(staysFalse(for: 1) { app.buttons["Dismiss"].exists }, "the load-failed card can be closed")
        XCTAssertFalse(pin(app).exists, "a failed load drew the pin")

        let retry = app.buttons["Retry"].firstMatch
        XCTAssertTrue(retry.exists, "the load-failed card has no Retry")
        retry.tapAtRest()
        XCTAssertTrue(pin(app).waitUntilExists(timeout: 10), "Retry did not load the pin")
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Retry left the load-failed card up")
    }

    /// protects=a search result row clears the search, closes the sheet and lands on the map with the bodega's
    /// pin there to tap (#213 DS5); the detail it opens shows the map preview and Directions, and Show on Map
    /// pops it with the pin still on screen (#150 AC 1, AC 3); the landing is pitched, MapKit's pitch toggle
    /// levels it, and the pin still opens its detail (#156 AC 8). Replaces the List-opened detail test (#213 R4);
    /// fails_when=the row leaves the sheet up or the search on, the pin is not hittable after the flight, the
    /// preview or Directions is missing, Show on Map leaves the detail up or the pin unhittable, the pitch toggle
    /// is missing or does not level, or the levelled pin no longer opens; no_claim=the camera's centre, pitch and
    /// flight (unit tests), the spotlight's look, VoiceOver focus after the flight, Apple Maps (never launched).
    @MainActor
    private func showOnMapFromADetailOpenedAfterASearchResult(_ app: XCUIApplication) {
        XCTAssertTrue(pin(app).waitUntilExists(timeout: 20), "the fixture pin never appeared")
        _ = search("fixture", in: app)
        let row = app.buttons[Self.resultRowID].firstMatch
        XCTAssertTrue(row.waitUntilExists(timeout: 10), "the search showed no result row")
        row.tap()

        XCTAssertTrue(app.buttons["Done"].waitUntilGone(timeout: 5), "the row left the Filters sheet up")
        XCTAssertEqual(app.buttons["Filters"].firstMatch.value as? String, "None active", "the row kept the search")
        waitForHittable(pin(app), "the pin is not hittable after the row's flight")
        pin(app).tapAtRest()

        XCTAssertTrue(app.navigationBars[Self.fixtureBodegaName].waitUntilExists(timeout: 10), "detail never opened")
        // `BodegaDetailMapPreview.accessibilityID`.
        let preview = app.buttons["bodegaDetail.mapPreview"]
        XCTAssertTrue(preview.waitUntilExists(timeout: 5), "the detail has no map preview")
        XCTAssertEqual(preview.label, "Map", "the preview's VoiceOver label is not Map")
        XCTAssertTrue(app.buttons["Directions"].exists, "the detail has no Directions button")
        let showOnMap = app.buttons["Show on Map"]
        XCTAssertTrue(showOnMap.exists, "the detail has no Show on Map button")
        showOnMap.tap()

        XCTAssertTrue(
            app.navigationBars[Self.fixtureBodegaName].waitUntilGone(timeout: 5),
            "Show on Map left the detail up"
        )
        XCTAssertTrue(app.buttons["Locate Me"].waitUntilExists(timeout: 5), "Show on Map did not land on the map")
        waitForHittable(pin(app), "the fixture pin is not hittable after Show on Map")

        // #156: the landing is pitched, so MapKit's pitch toggle offers 2D (design DS7); tapping it levels the
        // map, the toggle then offers 3D, and the spotlit pin is still there to tap through to its detail.
        // The identifiers are MapKit's own (`ModeButton2D` / `ModeButton3D`, labels "2D mode" / "3D mode").
        let toTwoD = app.buttons["ModeButton2D"]
        XCTAssertTrue(toTwoD.waitUntilExists(timeout: 5), "no pitch toggle offering 2D after the pitched landing")
        toTwoD.tapAtRest()
        XCTAssertTrue(app.buttons["ModeButton3D"].waitUntilExists(timeout: 5), "the pitch toggle did not level the map")
        waitForHittable(pin(app), "the levelled pin is not hittable")
        pin(app).tapAtRest()
        XCTAssertTrue(
            app.navigationBars[Self.fixtureBodegaName].waitUntilExists(timeout: 10),
            "the spotlit pin did not open its detail after levelling"
        )
    }
}
