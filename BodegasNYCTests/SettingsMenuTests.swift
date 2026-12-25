//
//  SettingsMenuTests.swift
//  BodegasNYCTests
//
//  The Settings (gear) menu's sections (#213 PR 3, design review "Settings
//  menu"): order, the recording section by state, the enabled rules, and the
//  menu without Streets Walked. `MapScreenView+SettingsMenu.swift` renders
//  exactly `SettingsMenu.sections`; the rendered menu is in
//  `SettingsMenuUITests`.
//

import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct SettingsMenuTests {
    private static func streets(
        _ state: StreetsWalkedViewModel.RecordingState = .off,
        hasHistory: Bool = true,
        canExport: Bool = true,
        canImport: Bool = true,
        canClear: Bool = true
    ) -> SettingsMenu.Streets {
        SettingsMenu.Streets(
            recordingState: state,
            hasHistory: hasHistory,
            canExport: canExport,
            canImport: canImport,
            canClear: canClear
        )
    }

    /// protects=the design review's order: account, Show Blocks (under the
    /// "Streets Walked" header), recording, export and import, Clear History,
    /// Show Intro Again, then the app section, signed in or out;
    /// fails_when=a section is missing, doubled or out of that order, or the
    /// account row ignores the sign-in state; no_claim=the rendered menu and
    /// its header (SettingsMenuUITests), the rows inside the injected
    /// sections.
    @Test func sectionsComeInTheDesignOrder() {
        for isSignedIn in [false, true] {
            #expect(SettingsMenu.sections(isSignedIn: isSignedIn, streets: Self.streets()) == [
                .account(isSignedIn: isSignedIn),
                .showBlocks(isEnabled: true),
                .recording(.start),
                .historyFiles(canExport: true, canImport: true),
                .clearHistory(isEnabled: true),
                .introAgain,
                .app
            ])
        }
    }

    /// protects=with Streets Walked unavailable (no view model) the menu keeps
    /// only the account and app sections (#213 PR 3); fails_when=any Streets
    /// Walked section shows, or the account or app sections go with it;
    /// no_claim=how the app ends up without the view model (AppDelegate).
    @Test func withoutStreetsWalkedOnlyAccountAndAppRemain() {
        #expect(SettingsMenu.sections(isSignedIn: false, streets: nil) == [
            .account(isSignedIn: false), .introAgain, .app
        ])
    }

    /// protects=the recording section by state (#123 design DS3): Start when
    /// off, Stop when recording, and while paused the "Recording Paused"
    /// section with Open Settings only for a problem Settings can fix;
    /// fails_when=a state maps to another section, or a restricted pause
    /// offers Settings; no_claim=Stop Recording's effect (view model tests).
    @Test func recordingSectionFollowsTheState() {
        #expect(SettingsMenu.Recording(.off) == .start)
        #expect(SettingsMenu.Recording(.recording) == .stop)
        #expect(SettingsMenu.Recording(.paused(.needsAlways)) == .paused(opensSettings: true))
        #expect(SettingsMenu.Recording(.paused(.denied)) == .paused(opensSettings: true))
        #expect(SettingsMenu.Recording(.paused(.restricted)) == .paused(opensSettings: false))
        let paused = SettingsMenu.sections(isSignedIn: false, streets: Self.streets(.paused(.preciseOff)))
        #expect(paused.contains(.recording(.paused(opensSettings: true))))
    }

    /// protects=#280 DS10: Milestone Notifications has a section of its own right after recording, only while the
    /// view model offers it; fails_when=it is always there, or elsewhere; no_claim=when it is offered
    /// (`MilestoneNotificationTests`) and what it opens.
    @Test func milestoneNotificationsFollowsRecordingWhenOffered() throws {
        var streets = Self.streets()
        #expect(!SettingsMenu.sections(isSignedIn: false, streets: streets).contains(.milestoneNotifications))
        streets.offersMilestoneNotifications = true
        let sections = SettingsMenu.sections(isSignedIn: false, streets: streets)
        let recording = try #require(sections.firstIndex(of: .recording(.start)))
        #expect(sections[recording + 1] == .milestoneNotifications && sections.count == 8)
    }

    /// protects=with no history Show Blocks and Export are disabled while
    /// Import and Clear stay enabled, the old menu's rules carried over (#213
    /// AC 5); a busy transfer disables Export, Import and Clear;
    /// fails_when=Show Blocks is enabled with nothing to show, or a flag is
    /// carried to the wrong row; no_claim=the view model's `can…` rules
    /// themselves (WalkHistoryExportViewModelTests and friends).
    @Test func enabledRulesFollowHistoryAndBusyState() {
        let empty = SettingsMenu.sections(
            isSignedIn: false,
            streets: Self.streets(hasHistory: false, canExport: false, canImport: true, canClear: true)
        )
        #expect(empty.contains(.showBlocks(isEnabled: false)))
        #expect(empty.contains(.historyFiles(canExport: false, canImport: true)))
        #expect(empty.contains(.clearHistory(isEnabled: true)))

        let busy = SettingsMenu.sections(
            isSignedIn: true,
            streets: Self.streets(.recording, canExport: false, canImport: false, canClear: false)
        )
        #expect(busy.contains(.showBlocks(isEnabled: true)))
        #expect(busy.contains(.recording(.stop)))
        #expect(busy.contains(.historyFiles(canExport: false, canImport: false)))
        #expect(busy.contains(.clearHistory(isEnabled: false)))
    }
}
