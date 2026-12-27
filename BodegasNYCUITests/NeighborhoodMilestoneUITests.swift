//
//  NeighborhoodMilestoneUITests.swift
//  BodegasNYCUITests
//
//  Half of a neighborhood (#297 PR 1), from the map's medal to its row in
//  Your Blocks, over the seeded walks of `-UITestMilestoneCard neighborhood`:
//  120 blocks of Greenwich Village, a quarter of it seen and half of it new.
//

import XCTest

final class NeighborhoodMilestoneUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testHalfOfANeighborhood() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-firstRun.hasAddedFirstBodega", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestNow", "2026-11-27T02:18:00-05:00",
            "-streetsWalked.lastActiveRegion", "1",
            "-UITestMilestones", "-UITestMilestoneCard", "neighborhood"
        ] + UITestLaunch.noAnimations
        app.launch()
        XCTContext.runActivity(named: "testHalfCelebrates") { _ in halfCelebrates(app) }
        XCTContext.runActivity(named: "testItsRowIsInYourBlocksOnly") { _ in itsRowIsInYourBlocksOnly(app) }
    }

    /// protects=half of a neighborhood end to end: one medal by its sentence on the map, and a tap plays its screen to
    /// rest with the sentence, the count now, the date and Share, and Done returns to the map with no medal;
    /// fails_when=it is quiet, says another place, or the quarter seen before is offered with it; no_claim=the look
    /// (the capture) and the motion.
    @MainActor
    private func halfCelebrates(_ app: XCUIApplication) {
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

    /// protects=DS5: its row in Your Blocks has its sentence, two of four tiers and the number now, and the full list
    /// has no row for it; fails_when=the row is missing or has a borough's tiers, or See All lists it; no_claim=what
    /// a tap on the row opens (`NeighborhoodsUITests`).
    @MainActor
    private func itsRowIsInYourBlocksOnly(_ app: XCUIApplication) {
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
        seeAll.tap()
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "the list did not open")
        let manhattan = app.descendants(matching: .any)["milestones.row.1.1"]
        XCTAssertTrue(manhattan.waitUntilExists(timeout: 5), "the list is empty")
        let listed = app.descendants(matching: .any)["milestones.row.1.MN0202"]
        for _ in 0 ..< 3 {
            XCTAssertFalse(listed.exists, "the full list has the neighborhood")
            app.swipeUp()
        }
        XCTAssertTrue(staysFalse(for: 1) { listed.exists }, "the full list has the neighborhood")
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
