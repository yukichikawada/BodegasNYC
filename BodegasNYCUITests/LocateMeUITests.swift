//
//  LocateMeUITests.swift
//  BodegasNYCUITests
//
//  Locate Me's slow path (#246): a tap that waits for a new fix. The
//  simulator answers `requestLocation()` at once, so
//  `-UITestLocationFixDelay` holds every fix back and turns the at-once
//  landing off (`UserLocationProvider.debugFixDelay`). The location comes
//  from `XCUIDevice.location`; the When-In-Use prompt is reset before launch
//  and answered on SpringBoard.
//

import CoreLocation
import XCTest

final class LocateMeUITests: XCTestCase {
    private static let locateMeID = "map.locateMe"
    /// The fix delay: long enough that a flick's deceleration settles while
    /// the tap waits.
    private static let fixDelaySeconds = 3.0
    /// How far the dot may sit from its first landing and still count as
    /// landed there.
    private static let landedTolerance: CGFloat = 20

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(latitude: 40.7291, longitude: -73.9965))
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .location)
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", "NO",
            "-UITestLocationFixDelay", String(Self.fixDelaySeconds)
        ]
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// The location dot's centre, when it is on screen.
    @MainActor
    private func dotCentre(_ app: XCUIApplication) -> CGPoint? {
        let dot = app.descendants(matching: .any)["My Location"].firstMatch
        guard dot.exists else { return nil }
        let frame = dot.frame
        guard app.windows.firstMatch.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) else { return nil }
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    @MainActor
    private func isLanded(_ app: XCUIApplication, at landed: CGPoint) -> Bool {
        guard let centre = dotCentre(app) else { return false }
        return abs(centre.x - landed.x) <= Self.landedTolerance && abs(centre.y - landed.y) <= Self.landedTolerance
    }

    /// An upward drag in the map's open middle, clear of the card and the
    /// buttons. Fast with no hold is a flick: the camera is still
    /// decelerating when it returns. A hold before the lift leaves none.
    @MainActor
    private func drag(_ app: XCUIApplication, velocity: XCUIGestureVelocity, hold: TimeInterval) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: velocity, thenHoldForDuration: hold)
    }

    /// protects=with no fix that lands at once and a slow fix, a Locate Me tap made while a flick is still
    /// decelerating lands on the fix when it arrives (#246 item 1: the deceleration's settle belongs to motion
    /// from before the tap and is not a takeover); and a pan that begins after a still tap drops the result
    /// (#84 eng R1); fails_when=the mid-deceleration tap never lands (the #246 bug), or the result lands over a
    /// pan made after the tap; no_claim=the phone's real fix latency and CoreLocation's last known location
    /// (device check), the pulse (live QA), unit-tested decisions (`LocateMeTests`, `UserLocationProviderTests`).
    @MainActor
    func testATapDuringAFlickLandsAndAPanAfterTheTapDrops() throws {
        let app = launch()
        let locateMe = app.buttons[Self.locateMeID]
        XCTAssertTrue(locateMe.waitUntilExists(timeout: 20), "no floating Locate Me")

        // The first tap asks When-In-Use; it flies once the delayed fix
        // arrives, and the dot comes to rest where Locate Me lands it.
        // MapKit shows the dot as soon as location is allowed, at the launch
        // camera, seconds before the delayed fix flies the camera: the
        // flight is the dot leaving the spot where it first showed.
        locateMe.tapAtRest()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow While Using App"]
        // A tap the moment the button exists can land before the alert takes
        // touches (the alert stayed up): retry until it is gone.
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
        var firstDot: CGPoint?
        XCTAssertTrue(
            waitUntil("the dot to show", timeout: 5) {
                firstDot = dotCentre(app)
                return firstDot != nil
            },
            "the location dot never showed"
        )
        XCTAssertTrue(
            waitUntil("the first flight", timeout: Self.fixDelaySeconds + 10) {
                guard let centre = dotCentre(app), let firstDot else { return false }
                return hypot(centre.x - firstDot.x, centre.y - firstDot.y) > 2 * Self.landedTolerance
            },
            "the first Locate Me never flew"
        )
        var landed = CGPoint.zero
        var previous: CGPoint?
        var stillReads = 0
        XCTAssertTrue(
            waitUntil("the dot to rest for half a second", timeout: 5) {
                let centre = dotCentre(app)
                defer { previous = centre }
                guard let centre, let previous, hypot(centre.x - previous.x, centre.y - previous.y) < 1 else {
                    stillReads = 0
                    return false
                }
                stillReads += 1
                landed = centre
                return stillReads >= 5
            },
            "the dot never came to rest after the first landing"
        )

        XCTContext.runActivity(named: "testATapDuringAFlickLands") { _ in
            drag(app, velocity: .fast, hold: 0)
            locateMe.tap()
            XCTAssertTrue(
                waitUntil("the landing after the flick", timeout: Self.fixDelaySeconds + 5) {
                    isLanded(app, at: landed)
                },
                "a tap made while the map decelerated never landed (#246)"
            )
            XCTAssertTrue(
                staysFalse(for: 1, "the dot stays landed") { !isLanded(app, at: landed) },
                "the dot did not stay landed"
            )
        }

        XCTContext.runActivity(named: "testAPanAfterTheTapDrops") { _ in
            // Off the landing, at rest: a slow drag held before the lift leaves no deceleration.
            drag(app, velocity: .slow, hold: 0.5)
            XCTAssertFalse(isLanded(app, at: landed), "the drag did not move the map")
            let tapped = Date()
            locateMe.tap()
            drag(app, velocity: .fast, hold: 0)
            // Honesty check: the pan must begin before the fix arrives, or there is nothing to drop.
            XCTAssertLessThan(
                Date().timeIntervalSince(tapped), Self.fixDelaySeconds, "the pan came after the fix arrived"
            )
            XCTAssertTrue(
                staysFalse(for: Self.fixDelaySeconds + 2, "the result does not land over the pan") {
                    isLanded(app, at: landed)
                },
                "the result landed over a pan made after the tap"
            )
        }
    }
}
