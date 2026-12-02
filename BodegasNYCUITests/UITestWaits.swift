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

    @MainActor
    func waitUntil(label: String, timeout: TimeInterval) -> Bool {
        waitUntil("to read label \"\(label)\"", timeout: timeout) { $0.exists && $0.label == label }
    }

    @MainActor
    func waitUntil(value: String, timeout: TimeInterval) -> Bool {
        waitUntil("to read value \"\(value)\"", timeout: timeout) { $0.exists && $0.value as? String == value }
    }

    @MainActor
    func waitUntilEnabled(timeout: TimeInterval) -> Bool {
        waitUntil("to be enabled", timeout: timeout) { $0.exists && $0.isEnabled }
    }

    @MainActor
    func waitUntilHittable(timeout: TimeInterval) -> Bool {
        waitUntil("to be hittable", timeout: timeout) { $0.exists && $0.isHittable }
    }

    /// Polls `condition` on this element, in an activity named like
    /// XCUITest's own waits ("Waiting 5.0s for ... to ...") so the result
    /// bundle's timeline and `scripts/ui-test-profile.py` count it as a wait.
    /// Element conditions read an attribute only after `exists`: reading one of
    /// an element that is not there records a failure.
    @MainActor
    func waitUntil(_ what: String, timeout: TimeInterval, _ condition: (XCUIElement) -> Bool) -> Bool {
        XCTContext.runActivity(named: "Waiting \(timeout)s for \(description) \(what)") { _ in
            pollUntil(timeout: timeout) { condition(self) }
        }
    }
}
