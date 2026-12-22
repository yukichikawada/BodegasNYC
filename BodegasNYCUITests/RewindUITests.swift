//
//  RewindUITests.swift
//  BodegasNYCUITests
//
//  Rewind on the main map (#220 PR 2): the rail button opens the card on
//  today, the Previous Day chevron steps the selection back, bodega pins
//  leave the map while it is open and return on close. Runs against the
//  DEBUG `-UITestFixtures` seam with the five walk days of
//  `-UITestWalkedDays` (100, 35, 9, 3 and 1 days back) on a pinned clock.
//  The camera is not asserted here (eng E5: no UI test can read it; the
//  unit test `RewindCommandsHoldNoCamera` covers Rewind's paths).
//

import XCTest

final class RewindUITests: XCTestCase {
    /// Must match `UITestFixtures.bodegaName` in the app target.
    private static let fixtureBodegaName = "Fixture Deli"
    /// As `BodegasNYCUITests.pinnedNow`: 2:18 am on November 27, so today's
    /// walk day is November 26 and yesterday's walk is November 25.
    private static let pinnedNow = ISO8601DateFormatter().date(from: "2026-11-27T02:18:00-05:00")!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            // Recording off: the persisted intent outlives a run on the pinned device (#227).
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestWalkedDays",
            "-UITestNow", ISO8601DateFormatter().string(from: Self.pinnedNow)
        ]
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// protects=spec AC 6 and rule 12, design DS4.8 and DS4.11: with walk days before today the Rewind button
    /// is on the rail; tapping it shows the card on today ("Day" valued "Thursday, November 26, today, …"),
    /// the Previous Day chevron moves the value to Wednesday, November 25, no bodega pin is in the tree while
    /// it is open, and the card's close removes the card and brings the pin back; fails_when=the button never
    /// appears with this history, the card opens on another day, the chevron does not step back one day, the
    /// fixture pin stays in the accessibility tree while open, or close leaves the card up or the pin gone;
    /// no_claim=the map's drawn blocks (simulator captures on the PR), the camera (eng E5, unit test), the
    /// drag and its snap, VoiceOver focus moves (device check), the fixture history stands in for a real one.
    @MainActor
    func testRewindStepsBackHidesPinsAndCloses() throws {
        let app = launch()
        let pin = app.buttons[Self.fixtureBodegaName].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 20), "the fixture pin never appeared")
        let rewind = app.buttons["map.rewind"]
        XCTAssertTrue(rewind.waitUntilExists(timeout: 30), "no Rewind button with the five walk days")
        rewind.tapAtRest()

        let day = app.descendants(matching: .any)["rewind.day"]
        XCTAssertTrue(day.waitUntilExists(timeout: 5), "the Rewind card did not open")
        XCTAssertEqual(day.label, "Day")
        let todayValue = day.value as? String ?? ""
        XCTAssertTrue(todayValue.hasPrefix("Thursday, November 26, today"), "opened on \"\(todayValue)\"")
        XCTAssertTrue(pin.waitUntilGone(timeout: 5), "a bodega pin stayed on the map while Rewind is open")

        // The Previous Day chevron is hidden from VoiceOver (the adjustable
        // action covers it), so it is tapped where it sits: the leading
        // 44 pt of the ruler row at the card's bottom, once the card has
        // finished sliding in (#264).
        XCTAssertTrue(day.waitUntilAtRest(timeout: 5), "the Rewind card never came to rest")
        let chevron = CGVector(dx: 22, dy: day.frame.height - 29)
        day.coordinate(withNormalizedOffset: .zero).withOffset(chevron).tap()
        XCTAssertTrue(
            day.waitUntil("to step to Wednesday", timeout: 5) {
                $0.exists && ($0.value as? String)?.hasPrefix("Wednesday, November 25") == true
            },
            "Previous Day left the value at \"\(day.value as? String ?? "")\""
        )
        XCTAssertTrue(staysFalse(for: 1) { pin.exists }, "a bodega pin came back while Rewind is still open")

        app.buttons["Close Rewind"].tap()
        XCTAssertTrue(day.waitUntilGone(timeout: 5), "Close left the Rewind card up")
        XCTAssertTrue(pin.waitUntilExists(timeout: 10), "the bodega pin did not come back after close")
    }
}
