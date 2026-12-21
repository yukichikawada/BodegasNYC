import Foundation
import SwiftData

/// The Streets Walked store's change log (#274). SwiftData records every
/// save in Core Data's persistent history (the `ACHANGE` and `ATRANSACTION`
/// tables) and has no option to stop it. Nothing reads history (the trim's
/// own fetch only checks for what is left), no extension opens the store,
/// and contexts in one process merge saves without it. Left alone it was
/// most of the file.
///
/// Trimmed, never switched off: Core Data opens a store that has history
/// without tracking read-only. The delete touches the history tables only.
/// The store is incremental auto-vacuum, and Core Data's own post-save
/// maintenance hands the freed pages back to the file, part at once and the
/// rest over the next saves; nothing here vacuums.
///
/// A delete is one exclusive SQLite transaction, and a save on the main
/// context (the recorder's, Clear History's) waits for it, so a trim runs
/// in batches (`trimBatch`, `BatchSize`): each deletes at most 32
/// transactions, and fewer when the next is large. History comes in runs,
/// recorded fixes of one change each and a rebuild's pages of up to 5,000,
/// so a batch stays near 100,000 changes (about 0.1 s on a Mac); a single
/// larger transaction is a batch of its own.
///
/// Limit: the check for what is left (`trimBatch`) loads the next
/// transaction's changes in full; SwiftData has no fetch of transactions
/// alone. After Clear History on a store of about 300,000 fixes or more,
/// its one transaction is loaded once by the next trim: about 1 s and
/// 150 MB at 300,000 on a Mac, holding the matching actor (passes and
/// counts wait), never the main thread.
nonisolated enum WalkStoreHistory {
    /// History newer than this survives a trim: cheap insurance for any
    /// reader of recent changes the app might gain.
    static let window: TimeInterval = 86_400

    /// How often one process trims (`BlockMatchingActor.trimHistoryIfDue`).
    static let interval: TimeInterval = 86_400

    /// Transactions per batch. They hold from one change (a recorded fix)
    /// to 5,000 (a rebuild's page), 100,000 (an import) or one per fix
    /// (Clear History). After each batch the count is halved over `target`
    /// and doubled under half of it, within `range`, then cut to what
    /// `changeBudget` allows at the next transaction's size. It starts at
    /// one, so the first batch is the oldest transaction alone. `range`
    /// bounds what a batch can hold unseen: 32 pages of a rebuild that
    /// starts after a run of fixes are 160,000 changes.
    struct BatchSize: Sendable {
        var limit = 1
        var range: ClosedRange<Int> = 1 ... 32
        var target: Duration = .milliseconds(100)
        var changeBudget = 100_000

        mutating func adapt(to elapsed: Duration, nextChanges: Int) {
            if elapsed > target {
                limit = max(range.lowerBound, limit / 2)
            } else if elapsed < target / 2 {
                limit = min(range.upperBound, limit * 2)
            }
            limit = max(range.lowerBound, min(limit, changeBudget / max(1, nextChanges)))
        }
    }

    /// One trim's batches, its longest and their sum, for tests and
    /// measurements.
    struct TrimRun: Sendable {
        var batches = 0
        var longest: Duration = .zero
        var total: Duration = .zero
    }

    /// Deletes at most `limit` of the transactions recorded before
    /// `cutoff`; the next one's change count while some are left, else nil.
    static func trimBatch(in container: ModelContainer, before cutoff: Date, limit: Int) throws -> Int? {
        let context = ModelContext(container)
        var older = HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.timestamp < cutoff })
        older.fetchLimit = UInt64(limit)
        try context.deleteHistory(older)
        older.fetchLimit = 1
        return try context.fetchHistory(older).first?.changes.count
    }
}
