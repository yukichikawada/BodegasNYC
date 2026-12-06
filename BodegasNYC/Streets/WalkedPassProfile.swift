import Foundation
import Synchronization

/// Stage marks inside a match pass (#251 PR B2), for the scale tests' stage
/// tables: each mark names the stage that just ended. Nothing observes them
/// in the app; a test installs `observer` to read the clock and the
/// footprint at each mark. Costs one lock per mark, a few per pass or per
/// window, never one per fix.
nonisolated enum WalkedPassProfile {
    private static let observer = Mutex<(@Sendable (String) -> Void)?>(nil)

    /// Installs (or with `nil` removes) the observer.
    static func observe(_ handler: (@Sendable (String) -> Void)?) {
        observer.withLock { $0 = handler }
    }

    /// The stage `name` just ended.
    static func mark(_ name: @autoclosure () -> String) {
        guard let handler = observer.withLock({ $0 }) else { return }
        handler(name())
    }
}
