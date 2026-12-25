#if DEBUG
import UIKit

// Milestone notifications under the UI-test fixtures (#280 PR 4): a centre
// that never raises the system prompt and posts nothing.
nonisolated extension UITestFixtures {
    /// `-UITestMilestoneNotifications <answer>`: the phone has not been asked
    /// yet, and Notify Me is answered with a yes (`allow`) or a no (`deny`).
    /// Without it notifications read as allowed, so no other suite meets the
    /// row or the Settings item.
    static let milestoneNotificationsArgument = "-UITestMilestoneNotifications"
    /// `-UITestMilestoneTap <ids>`: the app was launched by a tap on a
    /// notification for these milestones, comma-separated.
    static let milestoneTapArgument = "-UITestMilestoneTap"
    /// `-UITestMilestoneTapOnReturn <ids>`: such a tap each time the app comes
    /// back from the background.
    static let milestoneTapOnReturnArgument = "-UITestMilestoneTapOnReturn"

    static func milestoneIDs(after flag: String) -> Set<String> {
        Set((argumentValue(after: flag) ?? "").split(separator: ",").map(String.init))
    }
}

final class FixtureMilestoneNotificationCenter: MilestoneNotificationCenter {
    private var state: MilestoneNotificationAccess
    private let answer: MilestoneNotificationAccess

    init() {
        let argument = UITestFixtures.argumentValue(after: UITestFixtures.milestoneNotificationsArgument)
        state = argument == nil ? .allowed : .notAsked
        answer = argument == "deny" ? .denied : .allowed
    }

    func deliverTaps(to onTap: @escaping @MainActor (Set<String>) -> Void) {
        let launch = UITestFixtures.milestoneIDs(after: UITestFixtures.milestoneTapArgument)
        if !launch.isEmpty { onTap(launch) }
        let onReturn = UITestFixtures.milestoneIDs(after: UITestFixtures.milestoneTapOnReturnArgument)
        guard !onReturn.isEmpty else { return }
        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { onTap(onReturn) } }
    }

    func access() async -> MilestoneNotificationAccess { state }

    func requestAccess() async -> MilestoneNotificationAccess {
        if state == .notAsked { state = answer }
        return state
    }

    func post(_ note: MilestoneNote) async throws {}
    func removeDelivered() {}
}
#endif
