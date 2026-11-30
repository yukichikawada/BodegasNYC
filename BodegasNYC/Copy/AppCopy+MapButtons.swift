import Foundation

// MARK: - The map's floating buttons (#213 PR 2)

nonisolated extension AppCopy {
    /// The floating Locate Me button's strings. A nested enum like
    /// `YourBlocks`: `AppCopy`'s body sits at SwiftLint's type length. The
    /// Streets Walked button's strings are in `YourBlocks` (its scope labels
    /// and hints) and `streetsWalkedButtonValue`.
    nonisolated enum MapButtons: CaseIterable, Hashable, Sendable {
        /// Locate Me's VoiceOver label and large-content title (#84).
        case locateMe

        var copy: CopyString {
            switch self {
            case .locateMe: CopyString(kind: .label, text: "Locate Me")
            }
        }
    }
}
