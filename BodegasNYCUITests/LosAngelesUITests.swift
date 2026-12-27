//
//  LosAngelesUITests.swift
//  BodegasNYCUITests
//
//  The Los Angeles screens (#251 PR C, design DS2, DS3.1 to DS3.7) on the
//  DEBUG `-UITestLosAngeles` fixture: walked, driven and walked-and-driven
//  Lancaster streets at one corner, a drive on the 14, and a walk-only
//  (Nov 23), a drive-only (Nov 24) and a both day (Nov 25), with the map on
//  Lancaster and Motion & Fitness denied (`-UITestMotionDenied`).
//

import XCTest

final class LosAngelesUITests: XCTestCase {
    private static let streetsWalkedID = "map.streetsWalked"
    private static let lancaster = "34.698,-118.137"
    /// Inside region 2's rectangle, over the ocean off Palos Verdes.
    private static let ocean = "33.5,-118.6"
    /// As `RegionUITests.pinnedNow`: today's Los Angeles walk day is Nov 26.
    private static let pinnedNow = "2026-11-27T02:18:00-05:00"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", "YES",
            "-UITestLocationAlways", "-UITestLocationAccuracy", "1500",
            "-UITestNow", Self.pinnedNow,
            "-UITestLosAngeles", "-UITestMotionDenied",
            "-streetsWalked.lastActiveRegion", "2"
        ] + extra
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// One launch (#236) for the map button, Your Blocks, the calendar, Progress and Rewind in Lancaster, then, with the
    /// map moved over the ocean by a return (#328), Your Blocks there, which is left open.
    @MainActor
    func testLosAngelesScreens() throws {
        let app = launch(["-UITestMapCenter", Self.lancaster, "-UITestMapCenterOnReturn", Self.ocean])
        XCTContext.runActivity(named: "testTheButtonReadsLancaster") { _ in buttonReadsLancaster(app) }
        XCTContext.runActivity(named: "testYourBlocksInLosAngeles") { _ in yourBlocksInLosAngeles(app) }
        XCTContext.runActivity(named: "testCalendarMarksAndADrivenDay") { _ in calendarMarksAndADrivenDay(app) }
        XCTContext.runActivity(named: "testRewindSaysWalksOnly") { _ in rewindSaysWalksOnly(app) }
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testOffTheStreetsInsideTheRectangle") { _ in offTheStreetsInsideTheRectangle(app) }
    }

    /// protects=DS3.3: with the map on Lancaster the button's VoiceOver value names Lancaster in full with
    /// its walked-or-driven number (the face draws "AV"), its label stays "Your Blocks"; fails_when=it reads
    /// the county, the short label, or stays counting; no_claim=the drawn glyphs (screenshots).
    @MainActor
    private func buttonReadsLancaster(_ app: XCUIApplication) {
        let button = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(
            button.waitUntil("to read Lancaster's number", timeout: 40) {
                let value = $0.value as? String ?? ""
                return value.hasPrefix("Lancaster, ") && !value.hasSuffix("counting")
            },
            "the button reads \"\(button.value as? String ?? "")\""
        )
        XCTAssertEqual(button.label, "Your Blocks")
    }

    /// protects=DS3.1, DS3.2, DS3.6: Your Blocks lists a "Los Angeles County" total and one "Lancaster" row,
    /// each with "walked" and "driven" counts in one VoiceOver element, no second county row, the Freeways
    /// section with the 14 first ("the 14, ... miles, ... percent"), "Each direction counts.", the footer's
    /// "A block walked and driven counts once.", and the Motion row's "Drives aren't counted without Motion &
    /// Fitness."; fails_when=any of those is missing, a second "Los Angeles County" row shows, or a freeway
    /// reads its file name ("I-14"); no_claim=the counts' arithmetic (`DrivingScreensTests`) and the layout at
    /// large sizes (AX5 screenshots).
    @MainActor
    private func yourBlocksInLosAngeles(_ app: XCUIApplication) {
        app.buttons[Self.streetsWalkedID].tapAtRest()
        let total = app.descendants(matching: .any)["yourBlocks.row.2.0"]
        let lancaster = app.descendants(matching: .any)["yourBlocks.row.2.1"]
        XCTAssertTrue(total.waitUntil("to count", timeout: 20) { $0.label.contains(" driven.") }, total.label)
        XCTAssertTrue(total.label.hasPrefix("Los Angeles County, "), total.label)
        XCTAssertTrue(total.label.contains(" walked, "), total.label)
        XCTAssertTrue(lancaster.label.hasPrefix("Lancaster, ") && lancaster.label.contains(" driven."), lancaster.label)
        XCTAssertTrue(
            staysFalse(for: 1) { app.descendants(matching: .any)["yourBlocks.row.2.2"].exists },
            "a second county row"
        )
        let fourteen = app.descendants(matching: .any)["yourBlocks.freeway.14"]
        XCTAssertTrue(scroll(app, to: fourteen), "no row for the 14")
        XCTAssertTrue(fourteen.label.hasPrefix("the 14, ") && fourteen.label.contains(" miles, "), fourteen.label)
        XCTAssertFalse(fourteen.label.contains("I-"), fourteen.label)
        XCTAssertTrue(app.staticTexts["Freeways"].exists || app.staticTexts["FREEWAYS"].exists)
        XCTAssertTrue(scroll(app, to: app.staticTexts["Each direction counts."]))
        let footer = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "A block walked and driven counts once.")
        ).firstMatch
        XCTAssertTrue(scroll(app, to: footer), "no footer line about blocks walked and driven")
        XCTAssertTrue(scroll(app, to: app.staticTexts["yourBlocks.drivesNeedMotion"]), "no Motion line")
        app.buttons["Done"].tap()
        XCTAssertTrue(total.waitUntilGone(timeout: 5))
    }

    /// protects=DS2, DS3.4: the calendar is "Walks and Drives"; the walk-only day is a button with no
    /// drive, the drive-only day is a button whose label names "blocks driven", the both day names both;
    /// the driven day opens and reads "... blocks driven, ... miles"; Progress says "Blocks walked" over the
    /// chart and the bars (DS3.5); fails_when=a drive-only day is not a button, a mode is not named, or the
    /// labels are missing; no_claim=the dash's drawing (screenshots).
    @MainActor
    private func calendarMarksAndADrivenDay(_ app: XCUIApplication) {
        let calendar = app.navigationBars.firstMatch.buttons["Walks and Drives"]
        XCTAssertTrue(calendar.waitUntilExists(timeout: 20), "the top bar has no Walks and Drives")
        calendar.tap()
        let walkDay = app.buttons["yourWalks.day.20261123"]
        let driveDay = app.buttons["yourWalks.day.20261124"]
        let bothDay = app.buttons["yourWalks.day.20261125"]
        XCTAssertTrue(driveDay.waitUntilExists(timeout: 20), "the drive-only day is not a button")
        XCTAssertTrue(walkDay.exists && bothDay.exists)
        XCTAssertFalse(walkDay.label.contains("driven"), walkDay.label)
        XCTAssertTrue(driveDay.label.contains("blocks driven") || driveDay.label.contains("block driven"), driveDay.label)
        XCTAssertTrue(bothDay.label.contains("walked, ") && bothDay.label.contains(" driven, "), bothDay.label)
        driveDay.tap()
        let line = app.staticTexts.matching(identifier: "walkDay.modeLine").firstMatch
        XCTAssertTrue(line.waitUntilExists(timeout: 10), "the driven day has no line")
        XCTAssertTrue(line.label.contains("driven, ") && line.label.hasSuffix("miles"), line.label)
        tapBack(app, from: "Nov 24, 2026", to: driveDay)
        XCTAssertFalse(line.exists, "Back left the driven day up")
        app.buttons["Progress"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["yourWalks.progress.blocksWalked"].waitUntilExists(timeout: 10))
        XCTAssertTrue(scroll(app, to: app.staticTexts["yourWalks.bars.blocksWalked"]))
        app.buttons["Done"].tap()
        XCTAssertTrue(calendar.waitUntilHittable(timeout: 5))
    }

    /// protects=DS3.5: Rewind's card says "Walks only for now." in Los Angeles; fails_when=it does not;
    /// no_claim=that the driven layer hides (unit `MapRewindTests` covers the layer source).
    @MainActor
    private func rewindSaysWalksOnly(_ app: XCUIApplication) {
        let rewind = app.buttons["map.rewind"]
        XCTAssertTrue(rewind.waitUntilExists(timeout: 20), "no Rewind button")
        rewind.tapAtRest()
        XCTAssertTrue(app.staticTexts["Walks only for now."].waitUntilExists(timeout: 5))
        app.buttons["Close Rewind"].tapAtRest()
        XCTAssertTrue(app.staticTexts["Walks only for now."].waitUntilGone(timeout: 5), "Close left the Rewind card up")
    }

    /// protects=DS3.7 and DS3.3: inside region 2's rectangle over the ocean, Your Blocks opens with "Blocks
    /// aren't counted here yet. Your history is still saved." and still lists the county, and the button reads
    /// the county ("Los Angeles County, ..."); fails_when=the line is missing, the zero line shows, or the
    /// button reads Lancaster; no_claim=Orange County's streets (the same rule, another point).
    @MainActor
    private func offTheStreetsInsideTheRectangle(_ app: XCUIApplication) {
        let button = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(
            button.waitUntil("to read the county", timeout: 40) {
                let value = $0.value as? String ?? ""
                return value.hasPrefix("Los Angeles County, ") && !value.hasSuffix("counting")
            },
            "the button reads \"\(button.value as? String ?? "")\""
        )
        button.tapAtRest()
        let line = app.staticTexts["yourBlocks.offStreet"]
        XCTAssertTrue(line.waitUntilExists(timeout: 20))
        XCTAssertEqual(line.label, "Blocks aren't counted here yet. Your history is still saved.")
        XCTAssertTrue(app.descendants(matching: .any)["yourBlocks.row.2.0"].waitUntilExists(timeout: 10))
        XCTAssertTrue(
            staysFalse(for: 1) { app.staticTexts["Walk or drive somewhere. This fills in on its own."].exists }
        )
    }

    @MainActor
    private func scroll(_ app: XCUIApplication, to element: XCUIElement) -> Bool {
        scrollSheet(app, to: element)
    }
}
