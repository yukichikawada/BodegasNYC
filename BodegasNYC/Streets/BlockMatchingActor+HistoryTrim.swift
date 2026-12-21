import Foundation
import os

// The store's change log trim (#274, `WalkStoreHistory`), run here, in the
// actor's queue, never on the main actor.
extension BlockMatchingActor {
    /// Queues a trim of the change log, at most once per
    /// `WalkStoreHistory.interval` in a process: from `catchUp(showing:)`,
    /// the view model's pass, so on a process's first pass and then daily.
    ///
    /// The trim is one queued job per batch. A job queued while a batch runs
    /// (a pass, a history read) runs before the next batch, and the actor's
    /// unqueued calls (`areaMask`) run between batches, so either waits for
    /// one batch at most (`WalkStoreHistory` says how large), never the
    /// whole trim. The cutoff is fixed here: a
    /// pass in between saves newer history, which this trim keeps. Returns
    /// the trim, or `nil` when none was due (tests await it).
    @discardableResult
    func trimHistoryIfDue(
        now: Date = Date(),
        batches: WalkStoreHistory.BatchSize = .init()
    ) -> Task<WalkStoreHistory.TrimRun, Never>? {
        if let last = historyTrimmedAt, now.timeIntervalSince(last) < WalkStoreHistory.interval { return nil }
        historyTrimmedAt = now
        let cutoff = now.addingTimeInterval(-WalkStoreHistory.window)
        return Task { await trimHistory(before: cutoff, batches: batches) }
    }

    /// Batches until none is left, one failed, or `maxBatches` ran (a
    /// guard: every batch deletes at least one transaction while any is
    /// left; a million one-fix transactions take about 31,500). What is
    /// left waits for the next trim.
    private func trimHistory(
        before cutoff: Date,
        batches: WalkStoreHistory.BatchSize
    ) async -> WalkStoreHistory.TrimRun {
        let maxBatches = 100_000
        var size = batches
        var run = WalkStoreHistory.TrimRun()
        while run.batches < maxBatches {
            let limit = size.limit
            let (next, elapsed) = await enqueue { $0.trimBatch(before: cutoff, limit: limit) }
            run.batches += 1
            run.longest = max(run.longest, elapsed)
            run.total += elapsed
            guard let next else { break }
            size.adapt(to: elapsed, nextChanges: next)
        }
        return run
    }

    /// One batch, timed: the next transaction's change count while history
    /// before `cutoff` is left, else nil (a failure is logged and ends the
    /// trim), and how long it held the actor.
    private func trimBatch(before cutoff: Date, limit: Int) -> (next: Int?, elapsed: Duration) {
        let clock = ContinuousClock()
        let began = clock.now
        do {
            let next = try WalkStoreHistory.trimBatch(in: container, before: cutoff, limit: limit)
            return (next, clock.now - began)
        } catch {
            WalkRecorder.logger.error("history trim: \(error.localizedDescription, privacy: .public)")
            return (nil, clock.now - began)
        }
    }
}
