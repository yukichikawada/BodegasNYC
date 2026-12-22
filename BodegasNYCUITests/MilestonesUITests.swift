//
//  MilestonesUITests.swift
//  BodegasNYCUITests
//
//  The milestones record (#280 PR 2, design DS4, DS9) in Your Blocks: a
//  seeded ledger (`-UITestMilestones`) and nothing earned
//  (`-UITestEmptyWalks`).
//

import XCTest

final class MilestonesUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func openYourBlocks(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", "YES",
            "-UITestLocationAlways",
            "-UITestNow", "2026-11-27T02:18:00-05:00",
            "-streetsWalked.lastActiveRegion", "1"
        ] + arguments + UITestLaunch.noAnimations
        app.launch()
        let button = app.buttons["map.streetsWalked"]
        XCTAssertTrue(
            button.waitUntil("to show a count", timeout: 40) {
                $0.exists && ($0.value as? String)?.hasSuffix("percent") == true
            },
            "the button never showed a count"
        )
        button.tapAtRest()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// protects=DS4, DS8, DS11: with a ledger, Your Blocks' Milestones section lists the three latest places
    /// newest first, each titled as an event with its tiers, number now, next tier and date (month and year
    /// alone where no day is known), then what is next; See All pushes the list, one row per place with the
    /// firsts last, and Back returns to the section; fails_when=the section is missing or below the status
    /// line, a row is out of order or repeats a place, or See All or Back leads elsewhere; no_claim=the dots'
    /// drawing and the largest sizes (captures), VoiceOver's focus after Back (`AccessibilityFocusState` does
    /// nothing without VoiceOver).
    @MainActor
    func testRecordInYourBlocksAndSeeAll() throws {
        let app = openYourBlocks(["-UITestMilestones"])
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
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(seeAll.waitUntilHittable(timeout: 5), "Back did not return to the section")
    }

    /// protects=DS9's empty state on both surfaces: nothing earned reads "Nothing yet. One percent of
    /// Manhattan is 93 blocks." over the nearest three, and the list opens with the same line and every place at
    /// no tiers; fails_when=the section hides, a row reads as earned, or the list leaves a place out;
    /// no_claim=the state after Clear History (`MilestonesRecordViewModelTests`).
    @MainActor
    func testNothingEarned() throws {
        let app = openYourBlocks(["-UITestEmptyWalks"])
        let line = "Nothing yet. One percent of Manhattan is 93 blocks."
        let seeAll = element(app, "yourBlocks.milestones.seeAll")
        XCTAssertTrue(scrollSheet(app, to: seeAll), "no See All")
        XCTAssertEqual(element(app, "yourBlocks.milestones.empty").label, line)
        XCTAssertEqual(
            element(app, "yourBlocks.milestone.1.1").label, "Manhattan, 0 of 7 tiers, 0 percent now, 1 percent next."
        )
        seeAll.tap()
        let listed = element(app, "milestones.empty")
        XCTAssertTrue(listed.waitUntilExists(timeout: 5), "the list has no empty line")
        XCTAssertEqual(listed.label, line)
        for place in ["all", "1", "3", "4", "2", "5"] {
            let row = element(app, "milestones.row.1.\(place)")
            XCTAssertTrue(scrollSheet(app, to: row), "no row for \(place)")
            XCTAssertTrue(row.label.contains(", 0 of 7 tiers, 0 percent now"), row.label)
        }
        // The region's last row, then the end of the list, where the firsts would be.
        let last = element(app, "milestones.row.1.distance")
        XCTAssertTrue(scrollSheet(app, to: last), "no row for the blocks walked")
        app.collectionViews.firstMatch.swipeUp()
        XCTAssertTrue(last.waitUntilHittable(timeout: 5), "the end of the list does not show its last row")
        let first = element(app, "milestones.row.first.walked")
        XCTAssertTrue(staysFalse(for: 1) { first.exists }, "a first is listed with nothing earned")
        app.buttons["Done"].tap()
        XCTAssertTrue(listed.waitUntilGone(timeout: 5), "Done left the sheet up")
    }

    /// protects=DS12: at the largest text in landscape, See All, the list's rows and a first are reached by
    /// scrolling, and each row stays inside the window's width; fails_when=a row runs past an edge, or the
    /// list cannot be opened there; no_claim=text cut inside a row's own frame (the kept captures are for
    /// the eye).
    @MainActor
    func testLargestTextInLandscape() throws {
        let app = openYourBlocks([
            "-UITestMilestones", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"
        ])
        defer { _ = rotate(app, to: .portrait) }
        XCTAssertTrue(rotate(app, to: .landscapeLeft), "the window never settled in landscape")
        let window = app.windows.firstMatch.frame
        func check(_ row: XCUIElement, _ name: String) {
            XCTAssertTrue(scrollSheet(app, to: row), "\(name) is out of reach")
            XCTAssertTrue(row.frame.minX >= window.minX && row.frame.maxX <= window.maxX, "\(name): \(row.frame)")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "milestones-ax5-landscape-\(name)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        check(element(app, "yourBlocks.milestone.1.1"), "section")
        let seeAll = element(app, "yourBlocks.milestones.seeAll")
        check(seeAll, "see-all")
        seeAll.tap()
        XCTAssertTrue(app.navigationBars["Milestones"].waitUntilExists(timeout: 5), "See All opened nothing")
        check(element(app, "milestones.row.1.1"), "list")
    }
}
