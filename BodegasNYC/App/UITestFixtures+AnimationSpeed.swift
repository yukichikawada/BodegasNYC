#if DEBUG
import UIKit

/// `-UITestAnimationSpeed <n>` (#236): with `-UITestFixtures`, every window's
/// layer runs its Core Animation timeline `n` times faster, so a sheet, push,
/// menu or rotation finishes in a fraction of its time. XCUITest waits for the
/// app to go idle after each tap (measured 0.7 to 2.3 s per tap, almost all of
/// it this wait), so the UI suite spends less time watching animations end.
/// What a test asserts on is the settled state, which is the same at any
/// speed. Timers, the app's clock and SwiftUI state are untouched.
///
/// Absent from Release builds; without both arguments nothing changes.
nonisolated extension UITestFixtures {
    static let animationSpeedArgument = "-UITestAnimationSpeed"

    static var animationSpeed: Float? {
        let arguments = CommandLine.arguments
        guard isEnabled, let flag = arguments.firstIndex(of: animationSpeedArgument), flag + 1 < arguments.count,
              let speed = Float(arguments[flag + 1]), speed > 0 else {
            return nil
        }
        return speed
    }

    /// Sets the speed on each window as it becomes visible: the app's own,
    /// and the ones UIKit adds later for menus, alerts and the keyboard.
    @MainActor
    static func speedUpAnimationsIfAsked() {
        guard let speed = animationSpeed else { return }
        let setter = WindowSpeedSetter(speed: speed)
        WindowSpeedSetter.installed = setter
        NotificationCenter.default.addObserver(
            setter, selector: #selector(WindowSpeedSetter.windowDidBecomeVisible(_:)),
            name: UIWindow.didBecomeVisibleNotification, object: nil
        )
    }
}

/// Sets the layer speed of each window that becomes visible.
@MainActor
final class WindowSpeedSetter: NSObject {
    /// Kept for the app's life: the notification center does not retain it.
    static var installed: WindowSpeedSetter?
    private let speed: Float

    init(speed: Float) {
        self.speed = speed
    }

    @objc func windowDidBecomeVisible(_ notification: Notification) {
        (notification.object as? UIWindow)?.layer.speed = speed
    }
}
#endif
