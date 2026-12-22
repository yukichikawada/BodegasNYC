//
//  SettingsMenuUITests.swift
//  BodegasNYCUITests
//
//  The top bar after #213 PR 3: Filters | Your Walks, Settings, Add; Your Walks
//  in one tap; the Settings (gear) menu's sections, order and enabled rules
//  with and without history; and Start and Stop Recording from Your Blocks'
//  status section. Runs against the app's DEBUG `-UITestFixtures` seam (#101):
//  no network and no session, so every menu here is the signed-out one.
//

import XCTest

final class SettingsMenuUITests: XCTestCase {
    /// `StreetsWalkedMapButton`'s identifier.
    private static let streetsWalkedID = "map.streetsWalked"
    /// The menu's rows in the design review's order, signed out, up to the
    /// version row (found by its identifier, `account.version`).
    private static let menuOrder = [
        "Sign In", "Show Blocks", "Start Recording", "Export History\u{2026}", "Import History\u{2026}",
        "Clear History\u{2026}", "Show Intro Again", "Share Usage and Diagnostics", "Privacy Policy"
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            // Recording off: the persisted intent outlives a run on the pinned device (#227).
            "-streetsWalked.isTrackingEnabled", "NO"
        ] + extraArguments
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    /// The status section is the sheet's last, below the `.medium` detent's
    /// fold, and a `List` builds its rows lazily: wait for the sheet, then tap
    /// its grabber to raise it to `.large`, and scroll past the Milestones
    /// section (#280 PR 2), with which the sheet no longer fits. Not a first
    /// `swipeUp()` (#227): Xcode 27.2 synthesizes it as press, hold, a 57 pt
    /// drag and hold, so it ends with no velocity and the sheet settles back
    /// at `.medium` with the line never built.
    @MainActor
    private func revealStatus(_ app: XCUIApplication, _ status: XCUIElement) {
        let city = app.descendants(matching: .any)["yourBlocks.row.0"]
        guard city.waitUntilExists(timeout: 10), !status.isHittable else { return }
        let grabber = app.buttons["Sheet Grabber"].firstMatch
        guard grabber.exists, grabber.value as? String == "Half screen" else { return }
        grabber.tap()
        _ = grabber.waitUntil("to leave Half screen", timeout: 5) { $0.exists && $0.value as? String != "Half screen" }
        _ = scrollSheet(app, to: status)
    }

    @MainActor
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval) -> Bool {
        element.waitUntil(label: label, timeout: timeout)
    }

    /// A menu row by its label: rows are buttons, switches or links depending on their control.
    @MainActor
    private func row(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        let gear = app.navigationBars.firstMatch.buttons["Settings"]
        XCTAssertTrue(gear.waitUntilExists(timeout: 20), "the top bar has no Settings")
        gear.tap()
        XCTAssertTrue(row(app, "Sign In").waitUntilExists(timeout: 5), "the Settings menu did not open signed out")
    }

    /// Every row present, in `menuOrder` top to bottom, then the version row.
    @MainActor
    private func assertMenuOrder(_ app: XCUIApplication, _ step: String, line: UInt = #line) {
        let rows = Self.menuOrder.map { row(app, $0) }
        for (label, element) in zip(Self.menuOrder, rows) {
            XCTAssertTrue(element.exists, "\(step): the menu has no \(label)", line: line)
        }
        let version = app.descendants(matching: .any)["account.version"].firstMatch
        XCTAssertTrue(version.exists, "\(step): the menu has no version row", line: line)
        let ys = (rows + [version]).map(\.frame.midY)
        XCTAssertEqual(ys, ys.sorted(), "\(step): the rows are not in the design order: y \(ys)", line: line)
        // In no menu (#213 PR 2, PR 3).
        for retired in ["How Streets Walked Works", "Account"] {
            XCTAssertFalse(app.buttons[retired].exists, "\(step): \(retired) is still offered", line: line)
        }
    }

    /// protects=the top bar reads Filters | Your Walks, Settings, Add Bodega left to right, with no Account or
    /// Streets Walked item in it (`figure.walk` lives only on the floating button), and one tap on Your Walks
    /// opens the Your Walks sheet, which Done closes (#213 AC 4, DS3); fails_when=an item is missing, out of
    /// order, the old Account or Streets Walked item remains, or Your Walks needs a second tap (a menu);
    /// no_claim=the glyphs (live QA captures), VoiceOver's order and focus return (not observable from
    /// XCUITest; live QA), other widths (FiltersSearchUITests covers AX5 landscape).
    @MainActor
    func testTopBarOrderAndYourWalksInOneTap() throws {
        let app = launch(["-UITestWalkedBlocks"])
        let bar = app.navigationBars.firstMatch
        let order = ["Filters", "Your Walks", "Settings", "Add Bodega"]
        let buttons = order.map { bar.buttons[$0].firstMatch }
        XCTAssertTrue(buttons[1].waitUntilExists(timeout: 20), "the top bar has no Your Walks")
        for (label, button) in zip(order, buttons) {
            XCTAssertTrue(button.exists, "the top bar has no \(label)")
        }
        let xs = buttons.map(\.frame.minX)
        XCTAssertEqual(xs, xs.sorted(), "the top bar is not \(order): x origins \(xs)")
        XCTAssertFalse(bar.buttons["Account"].exists, "the Account menu is still in the top bar")
        XCTAssertFalse(bar.buttons["Streets Walked"].exists, "the Streets Walked menu is still in the top bar")

        buttons[1].tap()
        let sheet = app.navigationBars["Your Walks"]
        XCTAssertTrue(sheet.waitUntilExists(timeout: 10), "one tap on Your Walks did not open its sheet")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(sheet.waitUntilGone(timeout: 5), "Done left Your Walks up")
    }

    /// protects=with history (`-UITestWalkedBlocks`) and recording off, the signed-out Settings menu holds Sign
    /// In, Show Blocks, Start Recording, Export History…, Import History…, Clear History…, Show Intro Again,
    /// Share Usage and Diagnostics, Privacy Policy and the version, in that order, with Show Blocks, Export,
    /// Import and Clear enabled, and no How Streets Walked Works or Account row (#213 AC 5, design review
    /// "Settings menu", DS6); fails_when=a row is missing, disabled with history, out of order, or a retired
    /// row is back; no_claim=the section separators and the "Streets Walked" header's look (live QA captures),
    /// the signed-in "Your Account…" row (fixtures have no session; SettingsMenuTests covers the model), each
    /// row's flow (the export and import tests).
    @MainActor
    func testSettingsMenuWithHistoryInOrder() throws {
        let app = launch(["-UITestWalkedBlocks", "-streetsWalked.isTrackingEnabled", "NO"])
        let button = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(button.waitUntilExists(timeout: 20), "the floating Streets Walked button never appeared")
        XCTAssertTrue(waitForLabel(button, "Your Blocks", timeout: 20), "the seeded history was never read")
        openSettings(app)
        assertMenuOrder(app, "with history")
        for label in ["Show Blocks", "Export History\u{2026}", "Import History\u{2026}", "Clear History\u{2026}"] {
            XCTAssertTrue(row(app, label).isEnabled, "\(label) is disabled with history")
        }
    }

    /// protects=with no history and recording off the Settings menu keeps every row in the same order, with
    /// Show Blocks and Export History… disabled and Import History…, Clear History… and Start Recording
    /// enabled, the old menus' rules unchanged (#213 AC 5; Clear is disabled only while a transfer is busy,
    /// `canClearHistory`); fails_when=a row is missing or out of order, Show Blocks or Export is enabled with
    /// nothing to act on, or a rule changed in the move; no_claim=a busy transfer's disabling (SettingsMenuTests), signed in.
    /// The pinned device's on-disk walk store is assumed empty (as the intro test assumes).
    @MainActor
    func testSettingsMenuWithoutHistory() throws {
        let app = launch(["-streetsWalked.isTrackingEnabled", "NO"])
        openSettings(app)
        assertMenuOrder(app, "without history")
        for label in ["Show Blocks", "Export History\u{2026}"] {
            XCTAssertFalse(row(app, label).isEnabled, "\(label) is enabled with no history")
        }
        for label in ["Import History\u{2026}", "Clear History\u{2026}", "Start Recording"] {
            XCTAssertTrue(row(app, label).isEnabled, "\(label) is disabled with no history")
        }
    }

    /// protects=Your Blocks' status section (#213 PR 3): recording off it reads "Recording is off. Your blocks
    /// stay." over Start Recording, which closes the sheet and starts recording through the Settings menu's
    /// path; reopened, it reads "Recording is on." over Stop Recording, which stops it in place; the gear then
    /// offers Start Recording again. `-UITestLocationAlways` reports Always with no prompt and a recorder
    /// backend that delivers nothing; fails_when=the line or action is wrong for the state, Start leaves the
    /// sheet up or does not start recording, Stop closes the sheet or does not stop it, or the gear disagrees;
    /// no_claim=the real permission prompts and the paused line with Open Settings (YourBlocksTests, live QA),
    /// any fix being recorded, VoiceOver focus after the sheet closes.
    @MainActor
    func testStartAndStopRecordingFromYourBlocks() throws {
        let app = launch(["-UITestWalkedBlocks", "-UITestLocationAlways", "-streetsWalked.isTrackingEnabled", "NO"])
        let button = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(button.waitUntilExists(timeout: 20), "the floating Streets Walked button never appeared")
        XCTAssertTrue(waitForLabel(button, "Your Blocks", timeout: 20), "the seeded history was never read")
        button.tapAtRest()

        let status = app.staticTexts["yourBlocks.status"]
        revealStatus(app, status)
        XCTAssertTrue(status.waitUntilExists(timeout: 10), "Your Blocks has no status line")
        XCTAssertEqual(status.label, "Recording is off. Your blocks stay.")
        let start = app.buttons["Start Recording"].firstMatch
        XCTAssertTrue(start.exists, "the off status has no Start Recording")
        start.tap()
        XCTAssertTrue(status.waitUntilGone(timeout: 5), "Start Recording left Your Blocks up")

        button.tapAtRest()
        revealStatus(app, status)
        XCTAssertTrue(status.waitUntilExists(timeout: 10), "Your Blocks did not reopen")
        XCTAssertTrue(waitForLabel(status, "Recording is on.", timeout: 10), "after Start it reads \"\(status.label)\"")
        let stop = app.buttons["Stop Recording"].firstMatch
        XCTAssertTrue(stop.exists, "the on status has no Stop Recording")
        stop.tap()
        XCTAssertTrue(
            waitForLabel(status, "Recording is off. Your blocks stay.", timeout: 5),
            "after Stop it reads \"\(status.label)\""
        )
        XCTAssertTrue(status.exists, "Stop Recording closed Your Blocks")
        XCTAssertTrue(app.buttons["Start Recording"].firstMatch.exists, "the off status has no Start Recording")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(status.waitUntilGone(timeout: 5), "Done left Your Blocks up")

        openSettings(app)
        XCTAssertTrue(row(app, "Start Recording").exists, "the gear does not offer Start Recording after Stop")
        let stopRow = row(app, "Stop Recording")
        XCTAssertTrue(staysFalse(for: 1) { stopRow.exists }, "the gear still offers Stop Recording")
    }
}
