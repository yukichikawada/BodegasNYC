import Foundation
import Observation
import os

/// Milestone notifications (#280 PR 4, design DS7, DS10): whether the phone
/// allows them, the one ask, what a tap opens, and posting. One per process,
/// owned by `AppDelegate`, so it is there after a background relaunch with no
/// view model and no scene.
@Observable
final class MilestoneNotifications {
    /// A tapped notification, waiting for the map to open its milestones.
    struct Tap: Equatable {
        let id: Int
        let milestones: Set<String>
    }

    static let hasOfferedDefaultsKey = "milestones.hasOfferedNotifications"

    /// As last read: `nil` until then.
    private(set) var access: MilestoneNotificationAccess?
    /// The milestone screen's row has been shown. It is shown once (DS10).
    private(set) var hasOffered: Bool
    private(set) var tapped: Tap?

    @ObservationIgnored private let center: any MilestoneNotificationCenter
    @ObservationIgnored private let ledger: MilestoneLedger
    @ObservationIgnored private let catalog: RegionCatalog
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private var tapCount = 0

    init(
        center: any MilestoneNotificationCenter,
        ledger: MilestoneLedger,
        catalog: RegionCatalog = .shipped,
        userDefaults: UserDefaults = .standard
    ) {
        self.center = center
        self.ledger = ledger
        self.catalog = catalog
        self.userDefaults = userDefaults
        hasOffered = userDefaults.bool(forKey: Self.hasOfferedDefaultsKey)
        center.deliverTaps { [weak self] in self?.receiveTap($0) }
    }

    // MARK: The ask

    @discardableResult
    func refreshAccess() async -> MilestoneNotificationAccess {
        let current = await center.access()
        if access != current { access = current }
        return current
    }

    /// Whether the screen of `moment` carries the row: the first milestone
    /// opened that is not an old one, while the phone has not been asked. An
    /// old one is recorded as celebrated (owner D1), so it never does.
    func offers(on moment: MilestoneMoment) async -> Bool {
        guard moment.celebrates, !hasOffered else { return false }
        return await refreshAccess() == .notAsked
    }

    /// The row came on screen: it is not shown again, whatever is tapped.
    func didOffer() {
        guard !hasOffered else { return }
        hasOffered = true
        userDefaults.set(true, forKey: Self.hasOfferedDefaultsKey)
    }

    func requestAccess() async {
        access = await center.requestAccess()
    }

    /// The Settings menu has the item once the answer was no, or the row was
    /// passed over: iOS lists an app under Notifications only after it asked,
    /// so the item raises the prompt then.
    var showsSettingsItem: Bool {
        access == .denied || (access == .notAsked && hasOffered)
    }

    // MARK: Taps

    /// Tapping it is seeing them (DS7), whether or not the map can open them
    /// yet. A newer tap replaces one still waiting.
    func receiveTap(_ milestones: Set<String>) {
        guard !milestones.isEmpty else { return }
        tapCount += 1
        tapped = Tap(id: tapCount, milestones: milestones)
        Task { await ledger.markSeen(milestones) }
    }

    /// The map opens `tap` now: once.
    func take(_ tap: Tap) -> Bool {
        guard tapped == tap else { return false }
        tapped = nil
        return true
    }

    /// Clear History: nothing on the phone still names a cleared milestone.
    func historyDidClear() {
        tapped = nil
        center.removeDelivered()
    }

    // MARK: Posting

    /// One notification for everything a pass earned. A refused one is
    /// logged; the medal says it at the next open.
    func post(_ new: [EarnedMilestone], in snapshot: MilestoneSnapshot, isDriving: Bool) async {
        guard let text = AppCopy.milestoneNotification(new, in: snapshot, catalog: catalog) else { return }
        let note = MilestoneNote(
            milestones: Set(new.map(\.id)), title: text.title.text, body: text.body?.text, isPassive: isDriving
        )
        do {
            try await center.post(note)
        } catch {
            WalkRecorder.logger.error("milestone notification: \(error.localizedDescription, privacy: .public)")
        }
    }
}
