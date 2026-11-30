import SwiftUI

// The SwiftUI side of `BrowseMotion`'s pure decisions (#23): each style maps
// to its transition here, so the views never restate a duration or curve.

extension BrowseMotion.SlotStyle {
    var transition: AnyTransition {
        switch self {
        case .moveAndFade: .move(edge: .bottom).combined(with: .opacity)
        case .fade: .opacity
        }
    }
}

extension BrowseMotion.Crosshair {
    static func transition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .scale(scale: entranceScale).combined(with: .opacity),
                removal: .opacity
            )
    }

    /// Keyed on the new value of `isPlacing`, so landing and leaving each get
    /// their own curve: the pin's spring (a 0.2s fade under Reduce Motion) in,
    /// a 0.15s fade out.
    static func animation(isPlacing: Bool, reduceMotion: Bool) -> Animation {
        guard isPlacing else { return .easeOut(duration: fadeOutSeconds) }
        return reduceMotion
            ? .easeInOut(duration: fadeInSeconds)
            : .spring(duration: springSeconds, bounce: springBounce)
    }
}

/// Runs `body` in a transaction with animations disabled, so neither its
/// changes nor any `.animation(_:value:)` keyed on them animate: the photo
/// gallery's programmatic scroll (#107).
func withoutAnimation<Result>(_ body: () throws -> Result) rethrows -> Result {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    return try withTransaction(transaction, body)
}
