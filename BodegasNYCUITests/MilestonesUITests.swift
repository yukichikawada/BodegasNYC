//
//  MilestonesUITests.swift
//  BodegasNYCUITests
//
//  The milestones record (#280 PR 2, design DS4, DS9) in Your Blocks: nothing
//  earned (`-UITestEmptyWalks`) here, and a seeded ledger
//  (`-UITestMilestones`) in `MilestonesParts`, on `MilestoneMomentUITests`'
//  launches (#328).
//

import XCTest

final class MilestonesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// One launch (#328) for the streets banner, which shows while recording with nothing walked and leaves the map
    /// without it, Your Blocks with nothing earned, and, with the map moved outside every region by a return, Your Blocks
    /// there, which is left open.
    @MainActor
    func testTheStreetsBannerThenNothingEarned() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-firstRun.hasAddedFirstBodega", "YES",
            "-streetsWalked.isTrackingEnabled", "YES",
            "-UITestLocationAlways", "-UITestEmptyWalks",
            "-UITestNow", "2026-11-27T02:18:00-05:00",
            "-streetsWalked.lastActiveRegion", "1",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"
        ] + RegionParts.outsideOnReturn + UITestLaunch.noAnimations
        app.launch()
        XCTContext.runActivity(named: "testTheStreetsBannerIsFlickedAway") { _ in
            BottomCardParts.theStreetsBannerIsFlickedAway(app)
        }
        XCTContext.runActivity(named: "testNothingEarned") { _ in nothingEarned(app) }
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testOutsideEveryRegionWithNoHistory") { _ in
            RegionParts.outsideEveryRegionWithNoHistory(app)
        }
    }

    /// protects=DS9's empty state on both surfaces: nothing earned reads "Nothing yet. One percent of
    /// Manhattan is 93 blocks." over the nearest three, and the trophy case opens with the same line and every
    /// place at no tiers; fails_when=the section hides, a cell reads as earned, or the trophy case leaves a place out;
    /// no_claim=the state after Clear History (`MilestonesRecordViewModelTests`).
    @MainActor
    private func nothingEarned(_ app: XCUIApplication) {
        MilestonesParts.openYourBlocks(app)
        let line = "Nothing yet. One percent of Manhattan is 93 blocks."
        let seeAll = MilestonesParts.element(app, "yourBlocks.milestones.seeAll")
        XCTAssertTrue(scrollSheet(app, to: seeAll), "no See All")
        XCTAssertEqual(MilestonesParts.element(app, "yourBlocks.milestones.empty").label, line)
        XCTAssertEqual(
            MilestonesParts.element(app, "yourBlocks.milestone.1.1").label, "Manhattan, 0 of 7 tiers, 0 percent now, 1 percent next."
        )
        seeAll.tap()
        let listed = MilestonesParts.element(app, "milestones.empty")
        XCTAssertTrue(listed.waitUntilExists(timeout: 5), "the trophy case has no empty line")
        XCTAssertEqual(listed.label, line)
        for place in ["all", "1", "3", "4", "2", "5"] {
            let row = MilestonesParts.element(app, "milestones.row.1.\(place)")
            XCTAssertTrue(scrollSheet(app, to: row), "no cell for \(place)")
            XCTAssertTrue(row.label.contains(", 0 of 7 tiers, 0 percent now"), row.label)
        }
        // The region's last cell, then the end of the screen, where the firsts would be.
        let last = MilestonesParts.element(app, "milestones.row.1.distance")
        XCTAssertTrue(scrollSheet(app, to: last), "no cell for the blocks walked")
        app.swipeUp()
        XCTAssertTrue(last.waitUntilHittable(timeout: 5), "the end of the trophy case does not show its last cell")
        let first = MilestonesParts.element(app, "milestones.row.first.walked")
        XCTAssertTrue(staysFalse(for: 1) { first.exists }, "a first is listed with nothing earned")
        app.buttons["Done"].tap()
        XCTAssertTrue(listed.waitUntilGone(timeout: 5), "Done left the sheet up")
    }
}

/// The record's checks on a `-UITestMilestones` ledger, on `MilestoneMomentUITests`' launches (#328).
@MainActor
enum MilestonesParts {
    /// Your Blocks from the map, once the walks are counted.
    static func openYourBlocks(_ app: XCUIApplication) {
        let button = app.buttons["map.streetsWalked"]
        XCTAssertTrue(
            button.waitUntil("to show a count", timeout: 40) {
                $0.exists && ($0.value as? String)?.hasSuffix("percent") == true
            },
            "the button never showed a count"
        )
        button.tapAtRest()
    }

    static func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// Starts and ends on Your Blocks, opened at the top of its list while recording, over the ledger of five percent of
    /// Manhattan.
    ///
    /// protects=DS4, DS8, DS11: with a ledger, Your Blocks' Milestones section lists the three latest places
    /// newest first, each titled as an event with its tiers, number now, next tier and date (month and year
    /// alone where no day is known), then what is next; See All pushes the trophy case, one cell per place with the
    /// firsts last and no button, and Back returns to the section; fails_when=the section is missing or below the status
    /// line, a row is out of order or repeats a place, or See All or Back leads elsewhere; no_claim=the dots'
    /// drawing and the largest sizes (captures), VoiceOver's focus after Back (`AccessibilityFocusState` does
    /// nothing without VoiceOver).
    static func recordInYourBlocksAndSeeAll(_ app: XCUIApplication) {
        let manhattan = element(app, "yourBlocks.milestone.1.1")
        let blocks = element(app, "yourBlocks.milestone.1.distance")
        let brooklyn = element(app, "yourBlocks.milestone.1.3")
        let city = element(app, "yourBlocks.milestone.1.all")
        let seeAll = element(app, "yourBlocks.milestones.seeAll")
        let status = app.staticTexts["yourBlocks.status"]
        XCTAssertTrue(scrollSheet(app, to: seeAll), "no See All")
        for (row, start, end) in [
            (manhattan, "Reached five percent of Manhattan, 2 of 7 tiers, 5.", "10 percent next, October 30, 2026."),
            (blocks, "Walked 500 blocks in New York City, 2 of 5 tiers, 7", "1,000 next, October 18, 2026."),
            (brooklyn, "Reached one percent of Brooklyn, 1 of 7 tiers, 1.", "5 percent next, October 2026."),
            (city, "New York City, 0 of 7 tiers, 0.7 percent now", "1 percent next.")
        ] {
            XCTAssertTrue(row.exists && row.label.hasPrefix(start) && row.label.hasSuffix(end), row.label)
        }
        let tops = [manhattan, blocks, brooklyn, city, seeAll].map(\.frame.minY)
        XCTAssertEqual(tops, tops.sorted(), "the section is out of order")
        XCTAssertTrue(scrollSheet(app, to: status), "no status line")
        XCTAssertTrue(seeAll.exists, "See All is not on screen with the status line to compare")
        XCTAssertGreaterThan(status.frame.minY, seeAll.frame.minY, "the status line comes first")

        seeAll.tap()
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "See All opened nothing")
        let listed = element(app, "milestones.row.1.1")
        XCTAssertTrue(listed.waitUntilExists(timeout: 5))
        XCTAssertTrue(listed.label.hasPrefix("Manhattan, 2 of 7 tiers, 5."), listed.label)
        let firstWalk = element(app, "milestones.row.first.walked")
        XCTAssertTrue(scrollSheet(app, to: firstWalk), "the first walk is not listed")
        XCTAssertEqual(firstWalk.label, "First block walked, September 2, 2026.")
        XCTAssertFalse(app.buttons["milestones.row.first.walked"].exists, "a first has no screen, and is a button")
        tapBack(app, from: "Milestones", to: seeAll)
        XCTAssertFalse(firstWalk.exists, "Back left the trophy case up")
    }

    /// `scrollSheet` in steps shorter than the list's part of the screen, slow enough that it hardly coasts: in
    /// landscape a swipe can carry a row from under the screen to over it.
    private static func scrollInLandscape(_ app: XCUIApplication, to element: XCUIElement) -> Bool {
        for _ in 0 ..< 20 {
            if element.exists, element.isHittable { return true }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).press(
                forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)),
                withVelocity: .slow, thenHoldForDuration: 0.2
            )
        }
        return element.exists && element.isHittable
    }

    /// Starts on the map, in portrait, and ends in the trophy case. Over a ledger whose Manhattan row opens its milestone: that
    /// row is a button with its label inside, both with the identifier, so only `app.buttons` finds one element. Recording
    /// may be on or off, which changes only the status line below See All, and Brooklyn's row is not read.
    ///
    /// protects=DS12: at the largest text in landscape, See All and the trophy case's cells are reached by
    /// scrolling, and each stays inside the window's width; fails_when=a row runs past an edge, or the
    /// list cannot be opened there; no_claim=text cut inside a row's own frame (the kept captures are for
    /// the eye).
    static func largestTextInLandscape(_ app: XCUIApplication) {
        openYourBlocks(app)
        defer { _ = rotate(app, to: .portrait) }
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        let window = app.windows.firstMatch.frame
        func check(_ row: XCUIElement, _ name: String) {
            XCTAssertTrue(scrollInLandscape(app, to: row), "\(name) is out of reach")
            XCTAssertTrue(row.frame.minX >= window.minX && row.frame.maxX <= window.maxX, "\(name): \(row.frame)")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "milestones-ax5-landscape-\(name)"
            shot.lifetime = .keepAlways
            XCTContext.runActivity(named: name) { $0.add(shot) }
        }
        check(element(app, "yourBlocks.milestone.1.1"), "section")
        let seeAll = element(app, "yourBlocks.milestones.seeAll")
        check(seeAll, "see-all")
        seeAll.tap()
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "See All opened nothing")
        check(app.buttons["milestones.row.1.1"], "trophy-case")
    }
}
