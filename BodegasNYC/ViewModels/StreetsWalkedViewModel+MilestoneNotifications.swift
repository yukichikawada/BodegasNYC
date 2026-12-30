import Foundation

// A tapped milestone notification (#280 PR 4): what it opens.
extension StreetsWalkedViewModel {
    /// What `tap` opens: a big milestone's screen, the trophy case, at a small
    /// one's cell, or for neighborhoods their own screens (#297). The record
    /// is read here, since after a cold launch nothing has read it. `nil`
    /// when Clear History took them.
    ///
    /// The screen says how many blocks a share is, which the launch's first
    /// pass has to count, so it waits up to 2 s for that and opens without
    /// the count after.
    func destination(of tap: MilestoneNotifications.Tap) async -> MilestoneOffer.Destination? {
        await matcher.milestones?.ledger.markSeen(tap.milestones)
        var earned: [EarnedMilestone] = []
        for _ in 0 ..< 20 {
            await readMilestones()
            earned = milestoneRecord.snapshot?.earned.filter { tap.milestones.contains($0.id) } ?? []
            guard earned.count == 1, let one = earned.first, one.milestone.goal.sharePercent != nil,
                  milestoneRecord.snapshot?.detail(of: one.milestone) == nil else { break }
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return nil }
        }
        return earned.isEmpty ? nil : MilestoneOffer.destination(for: earned)
    }
}
