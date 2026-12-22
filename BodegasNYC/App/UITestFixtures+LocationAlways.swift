#if DEBUG
import CoreLocation
import Foundation

/// `-UITestLocationAlways` (#213 PR 3): with `-UITestFixtures`, location reads
/// as Always and Precise everywhere the app asks (`LocationPermissionClient`,
/// `LocationAccessReader`), no system prompt is shown, and the recorder runs
/// on a backend that delivers nothing. Start and Stop Recording then complete
/// in a UI test without a permission alert the test runner cannot answer
/// deterministically. No fix is ever delivered: Locate Me and distances find
/// nothing under this argument.
///
/// `-UITestLocationWhenInUse` (#291) reads as While Using and Precise in the
/// same places, whatever the device last granted: with
/// `-streetsWalked.isTrackingEnabled YES` the map shows the "Recording
/// paused." card. Nothing records, since that needs Always.
nonisolated extension UITestFixtures {
    static let locationAlwaysArgument = "-UITestLocationAlways"

    static var grantsLocationAlways: Bool {
        isEnabled && CommandLine.arguments.contains(locationAlwaysArgument)
    }

    static let locationWhenInUseArgument = "-UITestLocationWhenInUse"

    /// The status an argument pins, `nil` without one.
    static var pinnedLocationStatus: CLAuthorizationStatus? {
        if grantsLocationAlways { return .authorizedAlways }
        return isEnabled && CommandLine.arguments.contains(locationWhenInUseArgument) ? .authorizedWhenInUse : nil
    }

    /// The status the app reports: the pinned one, else `status`.
    static func reportedStatus(_ status: CLAuthorizationStatus) -> CLAuthorizationStatus {
        pinnedLocationStatus ?? status
    }
}

/// A recorder backend that holds no session and delivers no update.
final class SilentWalkLocationBackend: WalkLocationBackend {
    private var continuation: AsyncStream<WalkUpdate>.Continuation?

    func start() -> AsyncStream<WalkUpdate> {
        AsyncStream { continuation = $0 }
    }

    func stop() {
        continuation?.finish()
        continuation = nil
    }
}
#endif
