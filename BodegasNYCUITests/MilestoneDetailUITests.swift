//
//  MilestoneDetailUITests.swift
//  BodegasNYCUITests
//
//  One milestone's own screen (#323 PR 2, design DS11, DS12 and "Where things
//  lead"), on `MilestoneMomentUITests`' launches (#328).
//

import XCTest

@MainActor
enum MilestoneDetailParts {
    private static func tier(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)["milestones.detail.tier.\(id)"]
    }

    /// Starts on the trophy case with `cell`, Manhattan's, whose ten percent has been celebrated, and ends there.
    ///
    /// protects=criterion 11 and "Where things lead": a cell opens its detail, no medal first, with the number now and a
    /// row per tier, each earned one's date, what is left to the next and nothing done on a later one; only the big
    /// earned one is a button, which opens its medal at rest, and Done returns to the row; Back returns to the cell;
    /// fails_when=the cell opens the medal, a row says another tier's date or number, a small tier opens something, or
    /// Done or Back leads elsewhere; no_claim=the badge's look (captures) and where VoiceOver's focus lands
    /// (`AccessibilityFocusState` does nothing without VoiceOver).
    static func aCellOpensItsDetail(_ app: XCUIApplication, _ cell: XCUIElement) {
        XCTAssertTrue(cell.waitUntilHittable(timeout: 5), "Manhattan's cell opens nothing")
        cell.tapAtRest()
        let title = app.staticTexts["milestone.title"]
        XCTAssertTrue(app.navigationBars["Manhattan"].waitUntilExists(timeout: 5), "the cell opened no detail")
        XCTAssertTrue(staysFalse(for: 1) { title.exists }, "a medal seen before came first")
        XCTAssertEqual(app.staticTexts["milestones.detail.name"].label, "Manhattan")
        XCTAssertEqual(app.staticTexts["milestones.detail.share"].label, "10 percent, 960 of 9,300 blocks")
        // The seed says November 21; the pass moved it to the day of the walk that reached ten percent (the 930th block).
        for (id, label) in [
            ("1", "1 percent, September 14, 2026."), ("5", "5 percent, October 30, 2026."),
            ("10", "10 percent, November 20, 2026."), ("25", "25 percent, 1,365 more blocks."),
            ("50", "50 percent, not yet."), ("75", "75 percent, not yet."), ("100", "100 percent, not yet.")
        ] {
            let row = tier(app, id)
            XCTAssertTrue(creepSheet(app, to: row), "no row for \(id) percent")
            XCTAssertEqual(row.label, label)
            XCTAssertEqual(app.buttons["milestones.detail.tier.\(id)"].exists, id == "10", "what opens at \(id) percent")
        }

        let ten = app.buttons["milestones.detail.tier.10"]
        XCTAssertTrue(creepSheet(app, to: ten, towardsTop: true), "ten percent is out of reach")
        ten.tapAtRest()
        // At rest from the start: its date is there before a celebration (4 s and more to its date) could show it.
        let done = app.buttons["milestone.done"]
        XCTAssertTrue(
            app.staticTexts["milestone.date"].waitUntilExists(timeout: 3) && done.waitUntilHittable(timeout: 5),
            "it played again"
        )
        XCTAssertEqual(title.label, "Ten percent of Manhattan.")
        done.tap()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the medal up")
        XCTAssertTrue(ten.waitUntilHittable(timeout: 5), "Done did not return to the detail")
        tapBack(app, from: "Manhattan", to: cell)
    }

    /// Starts on the medal that Manhattan's cell opened, at rest, and ends on the map.
    ///
    /// protects=DS12: Done on a medal that a cell opened for the first time lands on that milestone's detail, whose Back
    /// is the trophy case at the cell; its Done closes the sheet; fails_when=Done lands on the trophy case or the map, or
    /// the detail is not over the trophy case; no_claim=that the trophy case never shows on the way (a recording).
    static func doneLandsOnTheDetail(_ app: XCUIApplication, _ cell: XCUIElement) {
        app.buttons["milestone.done"].tap()
        XCTAssertTrue(app.staticTexts["milestone.title"].waitUntilGone(timeout: 5), "Done left the medal up")
        let bar = app.navigationBars["Manhattan"]
        XCTAssertTrue(bar.waitUntilExists(timeout: 5), "Done did not land on the detail")
        tapBack(app, from: "Manhattan", to: cell)
        // Celebrated now, so its detail comes first.
        cell.tapAtRest()
        XCTAssertTrue(bar.waitUntilExists(timeout: 5), "the cell opened no detail")
        bar.buttons["Done"].tapAtRest()
        XCTAssertTrue(bar.waitUntilGone(timeout: 5), "Done left the sheet up")
        XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "Done did not return to the map")
    }

    /// Starts on the map with `medal`, 500 blocks in New York City, and ends on the trophy case.
    ///
    /// protects=DS11: a small medal opens its milestone's detail, no celebration, with the trophy case behind it at its
    /// cell; fails_when=it opens the trophy case or a medal, or Back lands at the top; no_claim=a notification's tap,
    /// which opens by the same rule (`MilestoneNotificationTests`).
    static func aSmallMedalOpensItsDetail(_ app: XCUIApplication, _ medal: XCUIElement) {
        medal.tapAtRest()
        let name = "Blocks walked in New York City"
        XCTAssertTrue(app.navigationBars[name].waitUntilExists(timeout: 5), "the medal opened no detail")
        XCTAssertTrue(staysFalse(for: 1) { app.staticTexts["milestone.title"].exists }, "a small milestone celebrated")
        XCTAssertEqual(app.staticTexts["milestones.detail.share"].label, "720 blocks")
        XCTAssertEqual(tier(app, "500").label, "500 blocks, October 18, 2026.")
        XCTAssertEqual(tier(app, "1000").label, "1,000 blocks, 280 more blocks.")
        // Under every place, so below the sheet's edge unless the trophy case opened at it.
        tapBack(app, from: name, to: app.buttons["milestones.row.1.distance"])
        XCTAssertTrue(app.navigationBars["Milestones"].exists, "the trophy case is not behind it")
    }
}
