import Foundation

// MARK: - The map screen's buttons (#213 PR 2, PR 3)

nonisolated extension AppCopy {
    /// The map screen's own button strings: the floating Locate Me (PR 2) and
    /// the top bar's Settings menu (PR 3). A nested enum like `YourBlocks`:
    /// `AppCopy`'s body sits at SwiftLint's type length. The Streets Walked
    /// button's strings are in `YourBlocks` (its scope labels and hints) and
    /// `streetsWalkedButtonValue`; the Your Walks button reads
    /// `YourWalks.title` and `YourWalks.menuHint`.
    nonisolated enum MapButtons: CaseIterable, Hashable, Sendable {
        /// Locate Me's VoiceOver label and large-content title (#84).
        case locateMe
        /// The gear's label (owner decision 2026-11-30: the Account icon
        /// becomes a gear, and the menu takes the Streets Walked commands).
        case settings
        /// The Settings menu's Streets Walked section header.
        case streetsWalkedSection
        /// The Settings menu's first row while signed out.
        case signIn

        var copy: CopyString {
            switch self {
            case .locateMe: CopyString(kind: .label, text: "Locate Me")
            case .settings: CopyString(kind: .label, text: "Settings")
            case .streetsWalkedSection: CopyString(kind: .label, text: "Streets Walked")
            case .signIn: CopyString(kind: .label, text: "Sign In")
            }
        }
    }
}
