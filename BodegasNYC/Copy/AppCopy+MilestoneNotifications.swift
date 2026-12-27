import Foundation

// MARK: - Milestone notifications (#280 PR 4, design DS10, DS13)

nonisolated extension AppCopy {
    nonisolated enum MilestoneNotifications: CaseIterable, Hashable, Sendable {
        /// The milestone screen's row, and its button.
        case offer, notifyMe
        /// The Settings menu's item, after a no.
        case menuItem

        var copy: CopyString {
            switch self {
            case .offer: CopyString(kind: .body, text: "Get these when they happen.")
            case .notifyMe: CopyString(kind: .label, text: "Notify Me")
            case .menuItem: CopyString(kind: .label, text: "Milestone Notifications")
            }
        }
    }

    /// A notification's text, in the map medal's words: "Ten percent of
    /// Manhattan." over "930 blocks.", or "Three new milestones." alone. It
    /// may be read hours later, so it never says "just" (DS10).
    static func milestoneNotification(
        _ new: [EarnedMilestone], in snapshot: MilestoneSnapshot, catalog: RegionCatalog = .shipped
    ) -> (title: CopyString, body: CopyString?)? {
        guard let first = new.first else { return nil }
        guard new.count == 1 else { return (milestonesNew(new.count), nil) }
        let subject = first.milestone.subject
        let region = subject.regionID.flatMap { catalog.region(id: $0) }
        var body: CopyString?
        if first.milestone.goal.sharePercent != nil,
           let share = region.flatMap({ snapshot.regions[$0.id]?.measures.share(of: subject) }) {
            body = CopyString(kind: .body, text: share.count == 1 ? "1 block." : "\(groupedCount(share.count)) blocks.")
        }
        return (milestoneName(first.milestone, in: region), body)
    }
}
