import Foundation
import SwiftData

nonisolated extension WalkedBlockStore.Plan {
    /// The fixes the pass's legs touch: from the predecessor on (#192).
    var legSnapshots: [WalkedPointSnapshot] { Array(snapshots.dropFirst(firstNewIndex - 1)) }

    /// The span the pass's legs cover, which CoreMotion is asked about; the
    /// look-back fixes before the predecessor form no leg (#192).
    var range: DateInterval? {
        if let history {
            return history.span.map { DateInterval(start: $0.start, end: $0.end) }
        }
        let legs = snapshots.dropFirst(firstNewIndex - 1)
        guard let first = legs.first, let last = legs.last else { return nil }
        return DateInterval(start: first.recordedAt, end: last.recordedAt)
    }
}

// The fixes a pass reads but does not match (#192): an incremental pass's
// standing-still look-back, and a backfill's saved estimate.
nonisolated extension WalkedBlockStore {
    /// An incremental pass's leading context (#192 eng E3), in history
    /// order: the fixes before `oldestNew` recorded within
    /// `BlockMatcher.dwellWindowSeconds` of it, the newest
    /// `BlockMatcher.dwellMaxFixes` at most, and always `newest` (the
    /// newest matched fix, which closes the first new leg) even when it is
    /// older than the window. That covers every fix the dwell look-back of
    /// any new end fix can read, so incremental passes give the same meters
    /// as one pass over all history. The window holds matched fixes and
    /// unmatched ones a pass withheld (#249: in a region it did not match),
    /// never the pass's own new fixes (`excluding`).
    func lookBack(
        _ context: ModelContext,
        before oldestNew: WalkedPointSnapshot,
        newest: WalkedPointSnapshot,
        excluding newIDs: Set<UUID>
    ) throws -> [WalkedPointSnapshot] {
        let cutoff = oldestNew.recordedAt.addingTimeInterval(-BlockMatcher.dwellWindowSeconds)
        let latest = oldestNew.recordedAt
        let rows = try context.fetch(FetchDescriptor<WalkedPoint>(
            predicate: #Predicate { $0.recordedAt >= cutoff && $0.recordedAt <= latest }
        ))
        let window = Self.ordered(rows.filter { !newIDs.contains($0.id) })
            .filter { WalkedPointSnapshot.sortsBefore($0, oldestNew) }
            .suffix(BlockMatcher.dwellMaxFixes)
        if !window.contains(where: { $0.id == newest.id }) {
            // Older than the window: it closes the first leg all the same.
            return [newest] + window.filter { WalkedPointSnapshot.sortsBefore(newest, $0) }
        }
        return Array(window)
    }

    /// A backfill step for a region whose day rows are behind. A store that
    /// already had day rows (saved version 1 or more) keeps its saved
    /// estimate: a backfill asks no CoreMotion, so its own rule would mark
    /// every day up to the newest unknown fix an estimate, including recent
    /// days CoreMotion could still answer for (#192 eng E4). Only a store
    /// that never had day rows (version 0) uses that rule.
    static func backfillStep(_ state: RegionMatchState) -> RegionStep {
        RegionStep(
            kind: .backfill,
            keepsSavedEstimate: state.dayIndexVersion >= 1,
            savedEstimate: state.estimatedThroughDay.map(WalkedDayKey.init(value:))
        )
    }

    /// Every matched fix, to re-derive the day rows of `steps`' regions from
    /// (#170 eng A1); no fix flips and no evidence is saved.
    func backfillPlan(_ context: ModelContext, steps: [Int: RegionStep]) throws -> Plan {
        let matched = Self.ordered(try fetchPaged(context, predicate: #Predicate { $0.isMatched == true }))
        return Plan(
            kind: .backfill, context: context, snapshots: matched, unmatched: [], evidenceRows: [], steps: steps
        )
    }
}
