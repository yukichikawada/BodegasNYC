//
//  NeighborhoodMilestoneUITests.swift
//  BodegasNYCUITests
//
//  Half of a neighborhood (#297 PR 1), from the map's medal to its row in
//  Your Blocks, over seeded walks with 120 blocks of Greenwich
//  Village, a quarter of it seen and half of it new.
//

import XCTest

/// Half of Greenwich Village, on `NeighborhoodsUITests`' launch (#328) with its medal the one new milestone. Leaves the
/// trophy case open.
@MainActor
enum NeighborhoodMilestoneParts {
    static func halfOfANeighborhood(_ app: XCUIApplication) {
        XCTContext.runActivity(named: "testHalfCelebrates") { _ in halfCelebrates(app) }
        XCTContext.runActivity(named: "testItsRowIsInYourBlocksOnly") { _ in itsRowIsInYourBlocksOnly(app) }
    }

    /// protects=half of a neighborhood end to end: one medal by its sentence on the map, and a tap plays its screen to
    /// rest with the sentence, the count now, the date and Share, and Done returns to the map with no medal;
    /// fails_when=it is quiet, says another place, or the quarter seen before is offered with it; no_claim=the look
    /// (the capture) and the motion.
    private static func halfCelebrates(_ app: XCUIApplication) {
        let medal = app.buttons["map.milestoneMedal"]
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no medal")
        XCTAssertTrue(medal.label.hasPrefix("Walked half of Greenwich Village."), "it reads \"\(medal.label)\"")
        XCTAssertTrue(medal.waitUntilAtRest(timeout: 5), "the medal never came to rest")
        capture("neighborhood-map")
        medal.tapAtRest()
        let title = app.staticTexts["milestone.title"]
        XCTAssertTrue(title.waitUntilExists(timeout: 5), "the medal opened nothing")
        let done = app.buttons["milestone.done"]
        XCTAssertTrue(
            app.staticTexts["milestone.date"].waitUntilExists(timeout: 15) && done.waitUntilHittable(timeout: 5),
            "the celebration never came to rest"
        )
        XCTAssertEqual(title.label, "Walked half of Greenwich Village.")
        let detail = app.staticTexts["milestone.detail"].label
        XCTAssertTrue(detail.hasSuffix(" of 203 blocks now."), "it says \"\(detail)\"")
        XCTAssertTrue(app.buttons["milestone.share"].isHittable, "no Share")
        title.tap() // past the last coins, to the state it keeps
        capture("neighborhood-screen")
        done.tap()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the screen up")
        XCTAssertTrue(staysFalse(for: 1) { medal.exists }, "the medal stayed")
    }

    /// protects=DS5: its row in Your Blocks has its sentence, two of four tiers and the number now, and the trophy
    /// case has no cell for it but the Neighborhoods tile (#323 criterion 10), which says what their row does, opens
    /// that screen and is there on Back; fails_when=the row is missing or has a borough's tiers, See All lists it, or
    /// the tile leads elsewhere; no_claim=what a tap on the row opens (`NeighborhoodsUITests`).
    private static func itsRowIsInYourBlocksOnly(_ app: XCUIApplication) {
        app.buttons["map.streetsWalked"].tapAtRest()
        let row = app.descendants(matching: .any)["yourBlocks.milestone.1.MN0202"]
        XCTAssertTrue(creepSheet(app, to: row), "no row in Your Blocks")
        XCTAssertTrue(
            row.label.hasPrefix("Walked half of Greenwich Village, 2 of 4 tiers, ")
                && row.label.contains("percent now, 75 percent next"),
            "it reads \"\(row.label)\""
        )
        capture("neighborhood-row")
        let seeAll = app.descendants(matching: .any)["yourBlocks.milestones.seeAll"]
        XCTAssertTrue(scrollSheet(app, to: seeAll), "no See All")
        let started = app.buttons["yourBlocks.neighborhoods"].label
        seeAll.tap()
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "the trophy case did not open")
        let manhattan = app.descendants(matching: .any)["milestones.row.1.1"]
        XCTAssertTrue(manhattan.waitUntilExists(timeout: 5), "the trophy case is empty")
        let tile = app.buttons["milestones.neighborhoods"]
        XCTAssertTrue(scrollSheet(app, to: tile), "no Neighborhoods tile")
        XCTAssertTrue(started.hasSuffix(" of 197 started."), "the row reads \"\(started)\"")
        XCTAssertEqual(tile.label, started, "the tile does not say what the row says")
        capture("trophy-case")
        tile.tap()
        XCTAssertTrue(app.navigationBars["Neighborhoods"].waitUntilExists(timeout: 5), "the tile opened nothing")
        tapBack(app, from: "Neighborhoods", to: tile)
        let listed = app.descendants(matching: .any)["milestones.row.1.MN0202"]
        for _ in 0 ..< 3 {
            XCTAssertFalse(listed.exists, "the trophy case has the neighborhood")
            app.swipeUp()
        }
        XCTAssertTrue(staysFalse(for: 1) { listed.exists }, "the trophy case has the neighborhood")
    }

    private static func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        XCTContext.runActivity(named: name) { $0.add(shot) }
    }
}
