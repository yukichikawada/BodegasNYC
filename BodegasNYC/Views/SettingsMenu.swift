import SwiftUI

/// The Settings (gear) menu's sections, in order (#213 PR 3, design review
/// "Settings menu"), as a pure function of the account and Streets Walked
/// state, so the order and the enabled rules are unit-tested without a menu.
/// `MapScreenView+SettingsMenu.swift` renders exactly these sections.
///
/// [Your Account… or Sign In] · "Streets Walked": [Show Blocks] · [Start or
/// Stop Recording; while paused "Recording Paused" with Open Settings where it
/// helps, then Stop Recording] · [Milestone Notifications, only after a no
/// (#280 PR 4)] · [Export History…, Import History…] ·
/// [Clear History…] · [Show Intro Again] · [Share Usage and Diagnostics,
/// Privacy Policy, version]. With no Streets Walked (the view model is nil)
/// only the account and app sections remain. How Streets Walked Works, Your
/// Blocks and Your Walks are in no menu.
enum SettingsMenu {
    enum Section: Hashable {
        case account(isSignedIn: Bool)
        /// Carries the "Streets Walked" header.
        case showBlocks(isEnabled: Bool)
        case recording(Recording)
        /// Turns milestone notifications on after a no (#280 DS10).
        case milestoneNotifications
        case historyFiles(canExport: Bool, canImport: Bool)
        case clearHistory(isEnabled: Bool)
        case introAgain
        /// Share Usage and Diagnostics, Privacy Policy, the version.
        case app
    }

    /// The recording section by state (#123 design DS3).
    enum Recording: Hashable {
        case start
        case stop
        /// "Recording Paused": Open Settings when Settings can fix the
        /// problem, then Stop Recording, which clears the intent.
        case paused(opensSettings: Bool)

        init(_ state: StreetsWalkedViewModel.RecordingState) {
            switch state {
            case .off: self = .start
            case .recording: self = .stop
            case .paused(let problem): self = .paused(opensSettings: problem.opensSettings)
            }
        }
    }

    /// What the Streets Walked half reads from the view model.
    struct Streets: Equatable {
        var recordingState: StreetsWalkedViewModel.RecordingState
        var hasHistory: Bool
        var canExport: Bool
        var canImport: Bool
        var canClear: Bool
        var offersMilestoneNotifications = false
    }

    static func sections(isSignedIn: Bool, streets: Streets?) -> [Section] {
        var sections: [Section] = [.account(isSignedIn: isSignedIn)]
        if let streets {
            sections += [
                // Show Blocks needs something to show (the menu's old rule).
                .showBlocks(isEnabled: streets.hasHistory),
                .recording(Recording(streets.recordingState))
            ]
            if streets.offersMilestoneNotifications { sections.append(.milestoneNotifications) }
            sections += [
                .historyFiles(canExport: streets.canExport, canImport: streets.canImport),
                .clearHistory(isEnabled: streets.canClear)
            ]
        }
        return sections + [.introAgain, .app]
    }
}

extension SettingsMenu.Streets {
    @MainActor
    init(_ viewModel: StreetsWalkedViewModel) {
        self.init(
            recordingState: viewModel.recordingState,
            hasHistory: viewModel.hasHistory,
            canExport: viewModel.canExportHistory,
            canImport: viewModel.canImportHistory,
            canClear: viewModel.canClearHistory,
            offersMilestoneNotifications: viewModel.notifications?.showsSettingsItem ?? false
        )
    }
}

/// The Settings menu's account and app sections (#213 eng R5): `BrowseView`
/// owns the account, the sign-in and Account sheets, the onboarding replay
/// and the telemetry switch, so it builds these and hands them to
/// `MapScreenView`, which renders the gear. Plain values and closures, no
/// shared observable state.
struct SettingsAccountSections {
    let isSignedIn: Bool
    let telemetry: Telemetry
    let showAccount: () -> Void
    let showSignIn: () -> Void
    let showIntroAgain: () -> Void

    /// "Your Account…" opens the Account sheet (#127 DS1), or Sign In. The
    /// same rows signed in or out otherwise (#147 DS7).
    var accountSection: some View {
        Section {
            if isSignedIn {
                Button(AppCopy.Account.menuItem.menuItemWithEllipsis, action: showAccount)
            } else {
                Button(AppCopy.MapButtons.signIn.copy.text, action: showSignIn)
            }
        }
    }

    var introAgainSection: some View {
        Section {
            Button(AppCopy.onboardingReplayMenuItem.copy.text, action: showIntroAgain)
        }
    }

    /// The sharing switch with the Privacy Policy directly under it as its
    /// explanation (#147 DS2), then the version (#191).
    var appSection: some View {
        Section {
            // A native toggle (a checkmark item, DS6): flipping it closes
            // the menu and nothing else happens (DS7).
            Toggle(AppCopy.Telemetry.shareUsage.copy.text, isOn: telemetryIsEnabled)
            Link(AppCopy.Account.privacyPolicy.copy.text, destination: AppCopy.Account.privacyPolicyURL)
            versionRow
        }
    }

    /// The installed version and build under Privacy Policy (#191), signed in
    /// or out: a disabled `Button`, which a menu draws as a dimmed row nothing
    /// can tap. A plain `Text` draws the same; the disabled button is the form
    /// an XCUITest probe showed carrying both the spoken label and the
    /// identifier onto the menu item. VoiceOver hears "Version 1.1.0, build 4".
    private var versionRow: some View {
        let appVersion = Bundle.main.appVersion
        return Button(AppCopy.Account.version(appVersion).text) {}
            .disabled(true)
            .accessibilityLabel(AppCopy.Account.versionSpoken(appVersion).text)
            .accessibilityIdentifier("account.version")
    }

    /// The setting, written only through `Telemetry.setEnabled(_:)` (eng E3).
    private var telemetryIsEnabled: Binding<Bool> {
        let telemetry = telemetry
        return Binding(
            get: { telemetry.isEnabled },
            set: { telemetry.setEnabled($0) }
        )
    }
}
