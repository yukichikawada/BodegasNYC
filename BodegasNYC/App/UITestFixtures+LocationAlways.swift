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
nonisolated extension UITestFixtures {
    static let locationAlwaysArgument = "-UITestLocationAlways"

    static var grantsLocationAlways: Bool {
        isEnabled && CommandLine.arguments.contains(locationAlwaysArgument)
    }

    /// The status the app reports: Always under the argument, else `status`.
    static func reportedStatus(_ status: CLAuthorizationStatus) -> CLAuthorizationStatus {
        grantsLocationAlways ? .authorizedAlways : status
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
