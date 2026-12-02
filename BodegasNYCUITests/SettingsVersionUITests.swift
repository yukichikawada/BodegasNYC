//
//  SettingsVersionUITests.swift
//  BodegasNYCUITests
//
//  The version row (#191), in the Settings menu since #213 PR 3 (the Account
//  menu before), on the `-UITestFixtures` seam: no network and no session, so
//  the menu is the signed-out one.
//

import XCTest

final class SettingsVersionUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// protects: signed out, the Settings menu (the Account menu before #213 PR 3) shows the installed version under Privacy Policy, VoiceOver hears
    /// "Version <version>, build <build>" with this build's values (#191 AC 1, AC 2, AC 4).
    /// fails_when: the row is missing, sits above Privacy Policy, reads the parenthesised form to VoiceOver, or
    /// carries a version or build other than the bundle's.
    /// no_claim: the row's look and that it does nothing on tap (live QA captures), accessibility text sizes
    /// (capture). The expected values come from this test bundle's Info.plist, which the project builds from the
    /// same MARKETING_VERSION and CURRENT_PROJECT_VERSION as the app target; a bump to one target alone fails here.
    @MainActor
    func testVersionRowIsInTheSignedOutSettingsMenu() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES"
        ]
        app.launchArguments += UITestLaunch.fastAnimations
        app.launch()

        let settings = app.navigationBars.firstMatch.buttons["Settings"]
        XCTAssertTrue(settings.waitUntilExists(timeout: 20), "the Settings menu never appeared")
        settings.tap()
        XCTAssertTrue(app.buttons["Sign In"].firstMatch.waitUntilExists(timeout: 5), "the menu is not signed out")

        let row = app.descendants(matching: .any)["account.version"].firstMatch
        XCTAssertTrue(row.waitUntilExists(timeout: 5), "the Settings menu has no version row")

        let info = Bundle(for: Self.self).infoDictionary
        let version = try XCTUnwrap(info?["CFBundleShortVersionString"] as? String)
        let build = try XCTUnwrap(info?["CFBundleVersion"] as? String)
        XCTAssertEqual(row.label, "Version \(version), build \(build)")

        let privacy = app.descendants(matching: .any)["Privacy Policy"].firstMatch
        XCTAssertTrue(privacy.exists, "the menu has no Privacy Policy")
        XCTAssertLessThan(privacy.frame.minY, row.frame.minY, "the version row is not under Privacy Policy")
        XCTAssertFalse(row.isEnabled, "the version row can be tapped")
    }
}
