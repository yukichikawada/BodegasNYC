import Foundation
import os

// The store's change log trim (#274, `WalkStoreHistory`), run here so it
// takes its turn with the passes: never on the main actor, never beside a
// pass's saves.
extension BlockMatchingActor {
    /// Queues a trim of the change log behind the jobs already queued, at
    /// most once per `WalkStoreHistory.interval` in a process: after the
    /// first foreground pass of a launch, then daily. The pass's results go
    /// out first; nothing waits for the trim. Returns the queued trim, or
    /// `nil` when none was due (tests await it).
    @discardableResult
    func trimHistoryIfDue(now: Date = Date()) -> Task<Void, Never>? {
        if let last = historyTrimmedAt, now.timeIntervalSince(last) < WalkStoreHistory.interval { return nil }
        historyTrimmedAt = now
        let cutoff = now.addingTimeInterval(-WalkStoreHistory.window)
        return Task { await enqueue { $0.trimHistory(before: cutoff) } }
    }

    /// A failed trim leaves the history as it was; the next one retries.
    private func trimHistory(before cutoff: Date) {
        do {
            try WalkStoreHistory.trim(in: container, before: cutoff)
        } catch {
            WalkRecorder.logger.error("history trim: \(error.localizedDescription, privacy: .public)")
        }
    }
}
