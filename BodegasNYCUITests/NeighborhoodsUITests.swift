//
//  NeighborhoodsUITests.swift
//  BodegasNYCUITests
//
//  The Neighborhoods screen and one neighborhood's own (#297 PR 2, design DS3
//  to DS6, DS9, DS11), over the seeded walks of `-UITestMilestoneCard
//  neighborhoods`: six neighborhoods in three boroughs, Stuyvesant Town
//  finished, Sunset Park (East) finished with fewer blocks now, and half of
//  Greenwich Village new with it, so the map's medal is a fan of neighborhoods
//  alone.
//

import XCTest

final class NeighborhoodsUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-firstRun.hasAddedFirstBodega", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestNow", "2026-11-27T02:18:00-05:00",
            "-streetsWalked.lastActiveRegion", "1",
            "-UITestMilestones", "-UITestMilestoneCard", "neighborhoods"
        ] + arguments + UITestLaunch.noAnimations
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    @MainActor
    private func badge(_ app: XCUIApplication, _ code: String) -> XCUIElement {
        app.buttons["neighborhoods.badge.\(code)"]
    }

    /// One launch (#328): from a notification first, which is why the launch has the tap; then, the medal new again after a
    /// return, the screen, a neighborhood and Your Blocks; then, after another, half of a neighborhood, which leaves its
    /// list open.
    @MainActor
    func testTheScreenAndANeighborhood() throws {
        let app = launch([
            "-UITestMilestoneTap", "neighborhood.1.MN0202.25", "-UITestMilestoneCardOnReturn", "neighborhoods,neighborhood"
        ])
        XCTContext.runActivity(named: "testASmallOneOpensItsNeighborhood") { _ in aSmallOneOpensItsNeighborhood(app) }
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testAFanOfNeighborhoodsOpensTheScreen") { _ in aFanOpensTheScreen(app) }
        XCTContext.runActivity(named: "testABadgeOpensItsNeighborhood") { _ in aBadgeOpensItsNeighborhood(app) }
        XCTContext.runActivity(named: "testAFinishedOneKeepsItsLook") { _ in aFinishedOneKeepsItsLook(app) }
        XCTContext.runActivity(named: "testTheRowsInYourBlocks") { _ in theRowsInYourBlocks(app) }
        app.navigationBars["Your Blocks"].buttons["Done"].tapAtRest()
        XCTAssertTrue(app.navigationBars["Your Blocks"].waitUntilGone(timeout: 5), "Done left Your Blocks up")
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testHalfOfANeighborhood") { _ in
            NeighborhoodMilestoneParts.halfOfANeighborhood(app)
        }
    }

    /// protects=DS9 as amended and DS4: a medal for several milestones, all neighborhoods', says so and opens the
    /// Neighborhoods screen, with the borough walked in last on top, its counts, and no borough without progress;
    /// fails_when=the Milestones list opens, Manhattan is over Brooklyn, a count is off, or Queens shows;
    /// no_claim=the maps' and badges' look (captures).
    @MainActor
    private func aFanOpensTheScreen(_ app: XCUIApplication) {
        let medal = app.buttons["map.milestoneMedal"]
        XCTAssertTrue(medal.waitUntilExists(timeout: 60), "no medal")
        XCTAssertTrue(medal.label.hasPrefix("Two new milestones."), "it reads \"\(medal.label)\"")
        XCTAssertTrue(medal.waitUntilAtRest(timeout: 5), "the medal never came to rest")
        medal.tapAtRest()
        XCTAssertTrue(app.navigationBars["Neighborhoods"].waitUntilExists(timeout: 5), "the screen did not open")
        let brooklyn = element(app, "neighborhoods.borough.3")
        XCTAssertTrue(
            brooklyn.waitUntil(label: "Brooklyn, 2 of 53 neighborhoods started, 1 finished.", timeout: 10),
            "Brooklyn reads \"\(brooklyn.exists ? brooklyn.label : "nothing")\""
        )
        capture("neighborhoods-screen")
        let manhattan = element(app, "neighborhoods.borough.1")
        XCTAssertTrue(listsInOrder(app, first: brooklyn, then: manhattan), "Brooklyn is not over Manhattan")
        XCTAssertEqual(manhattan.label, "Manhattan, 3 of 32 neighborhoods started, 1 finished.")
        for other in ["2", "4"] {
            XCTAssertFalse(element(app, "neighborhoods.borough.\(other)").exists, "borough \(other) has no progress")
        }
    }

    /// protects=DS6 and the accessibility text: a badge is one button with its number, tiers and next tier, and opens
    /// its neighborhood, with the number and blocks now, each earned tier's date and what is left to the next; the
    /// earned half opens its own medal and Done comes back to it; Back returns to the badge; fails_when=a word, a
    /// date or the blocks left is wrong, the half opens nothing, or Back leads elsewhere; no_claim=where VoiceOver's
    /// focus lands (`AccessibilityFocusState` does nothing without VoiceOver).
    @MainActor
    private func aBadgeOpensItsNeighborhood(_ app: XCUIApplication) {
        let village = badge(app, "MN0202")
        XCTAssertTrue(creepSheet(app, to: village), "no badge for Greenwich Village")
        XCTAssertTrue(
            village.label.hasPrefix("Greenwich Village, ")
                && village.label.hasSuffix(" percent now, 2 of 4 tiers, 75 percent next."),
            "it reads \"\(village.label)\""
        )
        village.tapAtRest()
        XCTAssertTrue(app.navigationBars["Greenwich Village"].waitUntilExists(timeout: 5), "the badge opened nothing")
        XCTAssertEqual(element(app, "neighborhood.name").label, "Greenwich Village")
        let share = element(app, "neighborhood.share").label
        XCTAssertTrue(share.contains(" percent, ") && share.hasSuffix(" of 203 blocks"), "it says \"\(share)\"")
        XCTAssertEqual(element(app, "neighborhood.tier.25").label, "A quarter, November 14, 2026.")
        let next = element(app, "neighborhood.tier.75").label
        XCTAssertTrue(next.hasPrefix("Three quarters, ") && next.hasSuffix(" more blocks."), "it says \"\(next)\"")
        XCTAssertEqual(element(app, "neighborhood.tier.finished").label, "Finished, not yet.")
        capture("neighborhood-detail")

        let half = app.buttons["neighborhood.tier.50"]
        XCTAssertEqual(half.label, "Half, November 18, 2026.")
        half.tapAtRest()
        let title = app.staticTexts["milestone.title"]
        XCTAssertTrue(title.waitUntilExists(timeout: 5), "the half opened nothing")
        XCTAssertEqual(title.label, "Walked half of Greenwich Village.")
        let done = app.buttons["milestone.done"]
        XCTAssertTrue(
            app.staticTexts["milestone.date"].waitUntilExists(timeout: 15) && done.waitUntilHittable(timeout: 5),
            "the celebration never came to rest"
        )
        done.tap()
        XCTAssertTrue(title.waitUntilGone(timeout: 5), "Done left the medal up")
        XCTAssertTrue(half.waitUntilHittable(timeout: 5), "Done did not return to the neighborhood")
        tapBack(app, from: "Greenwich Village", to: village)
    }

    /// protects=DS2, DS11: a finished neighborhood says so with its day, and one whose count has dropped since keeps
    /// its finish beside the true number, with nothing left to do; fails_when=it reads as under way, or asks for more
    /// blocks; no_claim=how a count drops.
    @MainActor
    private func aFinishedOneKeepsItsLook(_ app: XCUIApplication) {
        let town = badge(app, "MN0601")
        XCTAssertTrue(creepSheet(app, to: town), "no badge for Stuyvesant Town")
        XCTAssertTrue(
            town.label.hasPrefix("Stuyvesant Town, Peter Cooper Village, finished November 12, 2026, ")
                && town.label.hasSuffix(" percent now."),
            "it reads \"\(town.label)\""
        )
        let park = badge(app, "BK1201")
        XCTAssertTrue(creepSheet(app, to: park, towardsTop: true), "no badge for Sunset Park (East)")
        park.tapAtRest()
        let share = element(app, "neighborhood.share")
        XCTAssertTrue(share.waitUntilExists(timeout: 5), "the badge opened nothing")
        XCTAssertTrue(
            share.label.hasPrefix("Finished, ") && share.label.hasSuffix(" percent now"), "it says \"\(share.label)\""
        )
        XCTAssertEqual(element(app, "neighborhood.tier.finished").label, "Finished, October 30, 2026.")
        capture("neighborhood-detail-dropped")
        tapBack(app, from: "Sunset Park (East) \u{00B7} Borough Park (West)", to: park)
    }

    /// protects=DS5 and DS9: Back from the screen is Your Blocks, whose row says how many are started and opens the
    /// screen, and a neighborhood's own row opens it; fails_when=the row is missing or its number is not the badges',
    /// or a row opens another page; no_claim=what the rows do in the full list (`NeighborhoodMilestoneParts`).
    @MainActor
    private func theRowsInYourBlocks(_ app: XCUIApplication) {
        let done = app.navigationBars["Neighborhoods"].buttons["Done"]
        done.tapAtRest()
        XCTAssertTrue(app.navigationBars["Neighborhoods"].waitUntilGone(timeout: 5), "Done left the sheet up")
        app.buttons["map.streetsWalked"].tapAtRest()
        let row = element(app, "yourBlocks.neighborhoods")
        XCTAssertTrue(scrollSheet(app, to: row), "no Neighborhoods row")
        XCTAssertEqual(row.label, "Neighborhoods, 6 of 197 started.")
        capture("neighborhoods-row")
        row.tapAtRest()
        XCTAssertTrue(app.navigationBars["Neighborhoods"].waitUntilExists(timeout: 5), "the row opened nothing")
        tapBack(app, from: "Neighborhoods", to: row)

        let village = element(app, "yourBlocks.milestone.1.MN0202")
        XCTAssertTrue(creepSheet(app, to: village, towardsTop: true), "no row for Greenwich Village")
        village.tapAtRest()
        XCTAssertTrue(app.navigationBars["Greenwich Village"].waitUntilExists(timeout: 5), "its row opened nothing")
        tapBack(app, from: "Greenwich Village", to: village)
    }

    /// protects=DS9: a small neighborhood milestone's notification opens that neighborhood, with the Neighborhoods
    /// screen behind it, scrolled to its badge though its borough is the second, and Done there returns to the map;
    /// fails_when=the list opens, or Back leaves for Your Blocks or lands on another borough; no_claim=the medal, which
    /// opens by the same rule (`NeighborhoodContentTests`).
    @MainActor
    private func aSmallOneOpensItsNeighborhood(_ app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Greenwich Village"].waitUntilExists(timeout: 60), "it opened nothing")
        XCTAssertEqual(element(app, "neighborhood.tier.25").label, "A quarter, November 14, 2026.")
        XCTAssertFalse(app.buttons["neighborhood.tier.25"].exists, "a small tier has no medal to open")
        tapBack(app, from: "Greenwich Village", to: badge(app, "MN0202"))
        XCTAssertTrue(app.navigationBars["Neighborhoods"].exists, "Back left the Neighborhoods screen out")
        app.navigationBars["Neighborhoods"].buttons["Done"].tapAtRest()
        XCTAssertTrue(app.buttons["map.streetsWalked"].waitUntilHittable(timeout: 5), "Done did not return to the map")
    }

    @MainActor
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
