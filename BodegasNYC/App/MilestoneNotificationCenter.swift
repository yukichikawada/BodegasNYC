import Foundation
import UserNotifications

/// One local notification about milestones (#280 PR 4).
nonisolated struct MilestoneNote: Sendable, Equatable {
    /// `Milestone.id` of each it stands for; what a tap hands back.
    let milestones: Set<String>
    let title: String
    let body: String?
    /// While driving: it waits in the list, with no sound and no banner (DS10).
    let isPassive: Bool
}

/// Whether the phone lets the app notify.
nonisolated enum MilestoneNotificationAccess: Sendable, Equatable {
    case notAsked, allowed, denied
}

/// The system's notification centre as milestones use it: a seam, so no test
/// raises the real permission prompt or posts a real notification.
@MainActor
protocol MilestoneNotificationCenter: AnyObject {
    /// Every tap from here on, and the one that launched the app, by the
    /// note's milestones. Called before `didFinishLaunching` returns.
    func deliverTaps(to onTap: @escaping @MainActor (Set<String>) -> Void)
    func access() async -> MilestoneNotificationAccess
    /// Raises the system prompt if it has never been answered.
    func requestAccess() async -> MilestoneNotificationAccess
    func post(_ note: MilestoneNote) async throws
    /// Takes the app's notifications out of Notification Center.
    func removeDelivered()
}

/// The live one. Local notifications only: no remote registration.
final class LiveMilestoneNotificationCenter: NSObject, MilestoneNotificationCenter {
    nonisolated static let milestonesKey = "milestones"
    private var onTap: (@MainActor (Set<String>) -> Void)?

    func deliverTaps(to onTap: @escaping @MainActor (Set<String>) -> Void) {
        self.onTap = onTap
        UNUserNotificationCenter.current().delegate = self
    }

    func access() async -> MilestoneNotificationAccess {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .authorized, .provisional, .ephemeral: .allowed
        case .denied: .denied
        @unknown default: .denied
        }
    }

    func requestAccess() async -> MilestoneNotificationAccess {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return await access()
    }

    func post(_ note: MilestoneNote) async throws {
        try await UNUserNotificationCenter.current().add(Self.request(note))
    }

    func removeDelivered() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    /// Shown at once, in one thread, with no badge (DESIGN.md: no count badge).
    nonisolated static func request(_ note: MilestoneNote) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = note.title
        if let body = note.body { content.body = body }
        content.threadIdentifier = milestonesKey
        content.userInfo = [milestonesKey: note.milestones.sorted()]
        content.interruptionLevel = note.isPassive ? .passive : .active
        content.sound = note.isPassive ? nil : .default
        return UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
    }

    nonisolated static func milestones(in userInfo: [AnyHashable: Any]) -> Set<String> {
        Set(userInfo[milestonesKey] as? [String] ?? [])
    }
}

extension LiveMilestoneNotificationCenter: UNUserNotificationCenterDelegate {
    /// UIKit calls both of these on the main thread.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let milestones = Self.milestones(in: response.notification.request.content.userInfo)
        MainActor.assumeIsolated { onTap?(milestones) }
        completionHandler()
    }

    /// The app came to the front as it was posted: the map's medal says it.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }
}
