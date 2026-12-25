import SwiftUI

/// A top-bar button that gets VoiceOver focus back when what it opened
/// closes (#213 PR 3).
enum TopBarButton: Hashable {
    case yourWalks
    case settings
}

/// Which button opened the Streets Walked sheet, so focus returns to it.
enum StreetsSheetOrigin {
    case yourWalksButton
    case mapButton
}

// The top bar's Your Walks button and Settings (gear) menu (#213 PR 3, design
// DS3, "Settings menu"; eng R5): the map renders both, before `BrowseView`'s
// Add, so the bar reads Filters | Your Walks, Settings, Add. The Settings
// menu's sections are `SettingsMenu.sections`; the account and app sections
// come from `BrowseView` as `SettingsAccountSections`.
extension MapScreenView {
    @ToolbarContentBuilder
    var topBarItems: some ToolbarContent {
        if streetsWalkedViewModel != nil {
            ToolbarItem(placement: .topBarTrailing) {
                // One tap to Your Walks (DS3); `figure.walk` is the floating
                // button's alone. With no history the sheet shows its own
                // empty state.
                Button {
                    streetsSheetOrigin = .yourWalksButton
                    streetsSheet = .yourWalks
                } label: {
                    // "Walks and Drives" in Los Angeles County (#251 DS2).
                    Label(
                        AppCopy.voiced(AppCopy.YourWalks.title.copy, .calendarTitle, in: streetsVoice).text,
                        systemImage: "calendar"
                    )
                }
                .accessibilityHint(
                    AppCopy.voiced(AppCopy.YourWalks.menuHint.copy, .calendarMenuHint, in: streetsVoice).text
                )
                .accessibilityFocused($focusedTopBarButton, equals: .yourWalks)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                ForEach(settingsMenuSections, id: \.self) { settingsSection($0) }
            } label: {
                settingsMenuLabel
            }
            .accessibilityFocused($focusedTopBarButton, equals: .settings)
        }
    }

    var settingsMenuSections: [SettingsMenu.Section] {
        SettingsMenu.sections(
            isSignedIn: settingsSections?.isSignedIn ?? false,
            streets: streetsWalkedViewModel.map(SettingsMenu.Streets.init)
        )
    }

    @ViewBuilder
    private func settingsSection(_ section: SettingsMenu.Section) -> some View {
        switch section {
        case .account:
            settingsSections?.accountSection
        case .showBlocks(let isEnabled):
            if let streetsWalkedViewModel {
                let section = AppCopy.voiced(
                    AppCopy.MapButtons.streetsWalkedSection.copy, .featureTitle, in: streetsVoice
                )
                Section(section.text) {
                    Toggle(
                        AppCopy.showBlocksToggle.copy.text,
                        isOn: Binding(
                            get: { streetsWalkedViewModel.isOverlayVisible },
                            set: { streetsWalkedViewModel.isOverlayVisible = $0 }
                        )
                    )
                    .disabled(!isEnabled)
                }
            }
        case .recording(let recording):
            recordingSection(recording)
        case .milestoneNotifications:
            Section {
                Button(AppCopy.MilestoneNotifications.menuItem.copy.text, action: openMilestoneNotificationSettings)
            }
        case .historyFiles:
            if let streetsWalkedViewModel { historyFileSection(streetsWalkedViewModel) }
        case .clearHistory(let isEnabled):
            Section {
                Button(AppCopy.clearHistoryMenuItem.menuItemWithEllipsis, role: .destructive) {
                    showingClearConfirmation = true
                }
                .disabled(!isEnabled)
            }
        case .introAgain:
            settingsSections?.introAgainSection
        case .app:
            settingsSections?.appSection
        }
    }

    /// The recording section by state (#123 design DS3): Start Recording when
    /// off, Stop Recording when recording, and while paused a "Recording
    /// Paused" section with Open Settings (when Settings can fix it) above
    /// Stop Recording, which clears the intent.
    @ViewBuilder
    private func recordingSection(_ recording: SettingsMenu.Recording) -> some View {
        switch recording {
        case .start:
            Section {
                Button(AppCopy.startRecordingAction.copy.text) {
                    Task { await toggleStreetsWalked() }
                }
            }
        case .stop:
            Section {
                Button(AppCopy.stopRecordingAction.copy.text) { streetsWalkedViewModel?.disableTracking() }
            }
        case .paused(let opensSettings):
            Section(AppCopy.Recorder.pausedSection.copy.text) {
                if opensSettings {
                    Button(AppCopy.YourBlocks.openSettings.copy.text) { openSettings() }
                }
                Button(AppCopy.stopRecordingAction.copy.text) { streetsWalkedViewModel?.disableTracking() }
            }
        }
    }

    /// The gear, in both signed-in states. It pulses from 0.5 s into an export
    /// (#180 design D7, the Locate Me precedent), never under Reduce Motion.
    private var settingsMenuLabel: some View {
        Label {
            Text(AppCopy.MapButtons.settings.copy.text)
        } icon: {
            Image(systemName: "gearshape")
                .symbolEffect(
                    .pulse,
                    isActive: (streetsWalkedViewModel?.showsHistoryExportProgress ?? false) && !reduceMotion
                )
        }
    }

    // MARK: Focus return

    /// A closed account sheet (Sign In, Your Account) returns focus to the
    /// gear it opened from; `BrowseView` counts the closes.
    func settingsFocusHooks(_ content: some View) -> some View {
        content
            .onChange(of: settingsFocusRequest) { focusedTopBarButton = .settings }
    }

    /// The floating Streets Walked button when it shows, else the gear, which
    /// holds recording now (#213 PR 3; the old Streets Walked menu before).
    func focusMapButtonOrSettings() {
        if floatingPlacement.showsStreetsWalked, !hidesFloatingButtons {
            isStreetsWalkedButtonFocused = true
        } else {
            focusedTopBarButton = .settings
        }
    }

    /// A Streets Walked sheet closed with nothing replacing it: focus goes
    /// back to what opened it. An import (from the gear's Import History…
    /// or an opened file) returns to the gear.
    func returnFocusAfterStreetsSheet(importWasUp: Bool) {
        defer { streetsSheetOrigin = nil }
        if importWasUp {
            focusedTopBarButton = .settings
            return
        }
        switch streetsSheetOrigin {
        case .yourWalksButton: focusedTopBarButton = .yourWalks
        case .mapButton: focusMapButtonOrSettings()
        case nil: break
        }
    }
}
