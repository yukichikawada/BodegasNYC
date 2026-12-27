//
//  UITestWaits.swift
//  BodegasNYCUITests
//
//  Waits that return as soon as their condition holds (#236). XCUITest's own
//  `waitForExistence(timeout:)`, `waitForNonExistence(timeout:)` and
//  `XCTNSPredicateExpectation` first check about 1 s after they start, even
//  when the element is already there (measured on Xcode 27.2: "Waiting 20.0s
//  for Filters Button to exist" took 1.04 s for a button already on screen),
//  which was about 45% of the UI suite's time. These check at once, then
//  every 0.1 s up to the same timeout, so a deadline is never shorter than the
//  call site's: the saving comes only from not sleeping when the condition
//  already holds.
//

import XCTest

/// Checks `condition` now, then every `interval` until it holds or `timeout`
/// has passed (one last check at the deadline).
@MainActor
func pollUntil(timeout: TimeInterval, interval: TimeInterval = 0.1, _ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while true {
        if condition() { return true }
        let now = Date()
        if now >= deadline { return false }
        RunLoop.current.run(until: min(deadline, now.addingTimeInterval(interval)))
    }
}

/// `pollUntil` in an activity named like XCUITest's waits, for conditions on
/// more than one element (the replacement for a predicate expectation
/// evaluated with no object).
@MainActor
func waitUntil(_ what: String, timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
    XCTContext.runActivity(named: "Waiting \(timeout)s for \(what)") { _ in
        pollUntil(timeout: timeout, condition)
    }
}

/// For a negative check after a wait that returned at once: holds `window`
/// seconds, checking `condition` now and every 0.1 s, and returns false the
/// moment it holds. XCUITest's old waits gave the unwanted thing about a second
/// to show up before such a check (#236); use a 1 s window to match. The
/// activity ("Checking for 1.0s that ...") is counted by the profile script.
@MainActor
func staysFalse(
    for window: TimeInterval, _ what: String = "nothing unwanted appears", _ condition: () -> Bool
) -> Bool {
    XCTContext.runActivity(named: "Checking for \(window)s that \(what)") { _ in
        !pollUntil(timeout: window, condition)
    }
}

/// Sets the device orientation and waits until the app's window has that
/// orientation's shape, sits at the origin and has kept the same frame for
/// 0.25 s. Mid-rotation the window is already the new width but offset and
/// turning (measured {-14, -179} 876 x 397), and elements that exist in both
/// orientations exist at once, so neither tells that the rotation is over.
@MainActor
func rotate(_ app: XCUIApplication, to orientation: UIDeviceOrientation, timeout: TimeInterval = 10) -> Bool {
    XCUIDevice.shared.orientation = orientation
    let landscape = orientation.isLandscape
    let window = app.windows.firstMatch
    var last = CGRect.null
    let shape = landscape ? "landscape" : "portrait"
    return XCTContext.runActivity(named: "Waiting \(timeout)s for the window to settle in \(shape)") { _ in
        pollUntil(timeout: timeout, interval: 0.25) {
            let frame = window.frame
            defer { last = frame }
            let shaped = landscape ? frame.width > frame.height : frame.height > frame.width
            return shaped && frame.origin == .zero && frame == last
        }
    }
}

/// Sends the app to the background and brings it back, as a person does between two looks at it. What a fixture holds
/// for a return (the `-UITest...OnReturn` arguments: another medal, file, map place or notification tap) arrives then.
@MainActor
func leaveAndReturn(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "the app never left", file: file, line: line)
    app.activate()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "the app did not come back", file: file, line: line)
}

/// Closes the open Settings menu with a tap in the far bottom corner, which the menu does not reach at any text size.
@MainActor
func closeSettingsMenu(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.95)).tap()
    XCTAssertTrue(
        app.buttons["Import History\u{2026}"].waitUntilGone(timeout: 5), "the menu stayed open", file: file, line: line
    )
}

/// Taps Back on the pushed screen whose navigation bar is titled `title`, then checks that its bar is gone and
/// that `previous`, something on the screen it returns to, is there where a tap reaches it.
///
/// Never `app.navigationBars.buttons.element(boundBy: 0)` (#305): under a sheet that is the map's covered Filters
/// button. XCUITest finds no hit point for it, does not fail, and taps its centre, (38, 84) on an iPhone 17 Pro.
/// That is inside the sheet's Back button there, so those taps worked, but only while the two overlap.
@MainActor
func tapBack(
    _ app: XCUIApplication, from title: String, to previous: XCUIElement,
    file: StaticString = #filePath, line: UInt = #line
) {
    let bar = app.navigationBars[title]
    let back = bar.buttons["BackButton"]
    XCTAssertTrue(back.waitUntilExists(timeout: 5), "\"\(title)\" has no Back button", file: file, line: line)
    back.tapAtRest(file: file, line: line)
    XCTAssertTrue(bar.waitUntilGone(timeout: 5), "Back left \"\(title)\" up", file: file, line: line)
    XCTAssertTrue(
        previous.waitUntilHittable(timeout: 5), "Back from \"\(title)\" did not return to \(previous)",
        file: file, line: line
    )
}

/// Swipes `row` left and waits for its swipe action. If the action never shows, the failure says what the row was
/// before and after, and attaches the screen and the element tree. The one failure seen (#305, 2026-12-22) left
/// nothing to tell a swipe that did nothing from an action that opened and closed. Its cause is unknown: the rows
/// do not move by then, and the swipe is a 200 pt drag where a held 30 pt one already opens the action. No retry
/// here, so a real fault still fails.
@MainActor
func swipeLeft(
    _ app: XCUIApplication, _ row: XCUIElement, toReveal action: XCUIElement,
    file: StaticString = #filePath, line: UInt = #line
) {
    // One query only: a slower check here would change the timing it is meant to describe.
    let before = row.frame
    row.swipeLeft()
    guard !action.waitUntilExists(timeout: 5) else { return }
    let after = row.exists ? "\(row.frame), hittable \(row.isHittable)" : "missing"
    XCTContext.runActivity(named: "The swipe revealed nothing") { activity in
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        let tree = XCTAttachment(string: app.debugDescription)
        for (attachment, name) in [(screen, "swipe-screen"), (tree, "swipe-element-tree")] {
            attachment.name = name
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }
    }
    XCTFail(
        "swipe did not reveal \(action). Row before: \(before). After: \(after). "
            + "Cells: \(app.cells.count), keyboard up: \(app.keyboards.count > 0), alert up: \(app.alerts.count > 0)",
        file: file, line: line
    )
}

/// Drags `element` down by `distance`, slowly, from its middle, and holds before letting go, so the drag has no speed
/// left to be a flick: only the distance counts. For the milestone medal and the bottom cards that are sent away with
/// a flick (#307, #313): 40 pt and more dismisses, less springs back. The element must be at rest.
@MainActor
func dragDown(_ element: XCUIElement, by distance: CGFloat) {
    drag(element, by: CGVector(dx: 0, dy: distance))
}

/// `dragDown`'s drag in any direction.
@MainActor
func drag(_ element: XCUIElement, by offset: CGVector) {
    let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(forDuration: 0.05, thenDragTo: start.withOffset(offset), withVelocity: .slow, thenHoldForDuration: 0.5)
}

extension XCUIElement {
    /// As `waitForExistence(timeout:)`, without its first second's sleep.
    @MainActor
    func waitUntilExists(timeout: TimeInterval) -> Bool {
        waitUntil("to exist", timeout: timeout) { $0.exists }
    }

    /// As `waitForNonExistence(timeout:)`, without its first second's sleep.
    @MainActor
    func waitUntilGone(timeout: TimeInterval) -> Bool {
        waitUntil("to not exist", timeout: timeout) { !$0.exists }
    }

    // The label, value and enabled waits read one snapshot per poll: a missing
    // element throws, which reads as "not yet", as the old predicates did.

    @MainActor
    func waitUntil(label: String, timeout: TimeInterval) -> Bool {
        waitUntil("to read label \"\(label)\"", timeout: timeout) { (try? $0.snapshot())?.label == label }
    }

    @MainActor
    func waitUntil(value: String, timeout: TimeInterval) -> Bool {
        waitUntil("to read value \"\(value)\"", timeout: timeout) { (try? $0.snapshot())?.value as? String == value }
    }

    @MainActor
    func waitUntilEnabled(timeout: TimeInterval) -> Bool {
        waitUntil("to be enabled", timeout: timeout) { (try? $0.snapshot())?.isEnabled == true }
    }

    /// `isHittable` is not on a snapshot, so this reads `exists` and then
    /// `isHittable` as two queries: an element removed between them records a
    /// failure where the old predicate evaluated false. Rare (the element
    /// would have to vanish within one poll), and left as is.
    @MainActor
    func waitUntilHittable(timeout: TimeInterval) -> Bool {
        waitUntil("to be hittable", timeout: timeout) { $0.exists && $0.isHittable }
    }

    /// Waits until the element exists and its frame has stayed the same from
    /// one check to the next, `interval` apart. For a coordinate tap on an
    /// element that arrives with a SwiftUI transition: `-UITestNoAnimations`
    /// turns off UIKit animations only, so a SwiftUI `.transition` still runs,
    /// the element exists from its first frame, and XCUITest's idle wait does
    /// not wait for it. A frame read mid-transition is neither the start nor
    /// the end position (#264: the map's Rewind card, mid-slide, read
    /// 156 and 172 pt tall, taller than at rest, and an offset computed from
    /// that height tapped the map under the card). Each check reads one snapshot,
    /// so a missing element reads as "not yet".
    @MainActor
    func waitUntilAtRest(timeout: TimeInterval, interval: TimeInterval = 0.15) -> Bool {
        var last = CGRect.null
        return XCTContext.runActivity(named: "Waiting \(timeout)s for \(description) to come to rest") { _ in
            pollUntil(timeout: timeout, interval: interval) {
                guard let frame = try? snapshot().frame else {
                    last = .null
                    return false
                }
                defer { last = frame }
                return frame == last
            }
        }
    }

    /// Taps once the element is hittable and its frame has stayed the same from
    /// one check to the next, `interval` apart; fails if that never happens.
    /// For the map's floating buttons and its cards' buttons (#300). When a
    /// card arrives (the add tip does so on its own, after launch) the card
    /// slides in and the floating buttons climb above it, 0.25 s in SwiftUI,
    /// which `-UITestNoAnimations` does not turn off. A tap on a button that
    /// still overlaps the card's place does nothing, though the button exists
    /// and reads hittable: 10 of 10 plain taps sent as the add tip arrived were
    /// lost. XCUITest does not fail such a tap, so the test fails later, on
    /// whatever the tap should have opened.
    @MainActor
    func tapAtRest(
        timeout: TimeInterval = 10, interval: TimeInterval = 0.15,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        var last = CGRect.null
        let settled = XCTContext.runActivity(
            named: "Waiting \(timeout)s for \(description) to be hittable at rest"
        ) { _ in
            pollUntil(timeout: timeout, interval: interval) {
                guard let frame = try? snapshot().frame else {
                    last = .null
                    return false
                }
                defer { last = frame }
                return frame == last && isHittable
            }
        }
        XCTAssertTrue(settled, "\(description) never came to rest where a tap reaches it", file: file, line: line)
        tap()
    }

    /// Polls `condition` on this element, in an activity named like
    /// XCUITest's own waits ("Waiting 5.0s for ... to ...") so the result
    /// bundle's timeline and `scripts/ui-test-profile.py` count it as a wait.
    /// A condition that reads an attribute must not do so on a missing
    /// element (that records a failure): check `exists` first, or read a
    /// `snapshot()`, which throws instead. `exists` then an attribute is two
    /// queries, so an element removed between them still records one.
    @MainActor
    func waitUntil(_ what: String, timeout: TimeInterval, _ condition: (XCUIElement) -> Bool) -> Bool {
        XCTContext.runActivity(named: "Waiting \(timeout)s for \(description) \(what)") { _ in
            pollUntil(timeout: timeout) { condition(self) }
        }
    }
}
