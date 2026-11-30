#if DEBUG
import Foundation

/// `-UITestBodegaFailures N` (#213 eng R3): the first N bodega fetches
/// (`bodegas` GETs and the nearby RPC) answer 500, later ones the fixture
/// row. The map and the search each fetch once at launch, so N = 2 fails
/// both and lets the map's load-failed card Retry succeed.
nonisolated extension UITestFixtures {
    static let bodegaFailuresArgument = "-UITestBodegaFailures"

    static var bodegaFailureCount: Int {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: bodegaFailuresArgument), flag + 1 < arguments.count else {
            return 0
        }
        return Int(arguments[flag + 1]) ?? 0
    }
}

nonisolated extension FixtureURLProtocol {
    static let failingBodegaRequests = RequestBudget(failures: UITestFixtures.bodegaFailureCount)

    /// A bodega fetch's answer: a forced 500 while the budget lasts, then
    /// the fixture row.
    static func bodegaResponse() -> (status: Int, body: Data) {
        if failingBodegaRequests.nextFails() {
            return (500, Data(#"{"code":"XX000","message":"UITestFixtures: forced failure"}"#.utf8))
        }
        return (200, Data(bodegaJSON.utf8))
    }
}
#endif
