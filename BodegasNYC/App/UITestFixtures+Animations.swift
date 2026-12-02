#if DEBUG
import UIKit

/// `-UITestNoAnimations` (#236): with `-UITestFixtures`, UIKit animations are
/// off (`UIView.setAnimationsEnabled(false)`), so sheets, pushes, menus and
/// alerts appear in their settled state at once. XCUITest waits for the app
/// to go idle after each tap; with animations on that wait was 0.7 to 2.3 s,
/// while a tap that started no presentation went idle at once. What a test
/// asserts on is the settled state, which is the same without the motion.
///
/// Absent from Release builds; without both arguments nothing changes.
nonisolated extension UITestFixtures {
    static let noAnimationsArgument = "-UITestNoAnimations"

    static var disablesAnimations: Bool {
        isEnabled && CommandLine.arguments.contains(noAnimationsArgument)
    }

    @MainActor
    static func disableAnimationsIfAsked() {
        guard disablesAnimations else { return }
        UIView.setAnimationsEnabled(false)
    }
}
#endif
