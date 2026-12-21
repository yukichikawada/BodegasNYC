import Foundation
import SwiftData

/// The Streets Walked store's change log (#274). SwiftData records every
/// save in Core Data's persistent history (the `ACHANGE` and `ATRANSACTION`
/// tables) and has no option to stop it. Nothing reads it: the app has no
/// history fetch and no extension opens the store, and contexts in one
/// process merge saves without it. Left alone it was most of the file.
///
/// Trimmed, never switched off: Core Data opens a store that has history
/// without tracking read-only. The delete touches the history tables only.
/// The store is incremental auto-vacuum, and Core Data's own post-save
/// maintenance hands the freed pages back to the file, part at once and the
/// rest over the next saves; nothing here vacuums.
///
/// A delete is one exclusive SQLite transaction, and a save on the main
/// context (the recorder's, Clear History's) waits for it, so a trim runs
/// in batches (`trimBatch`) sized to `BatchSize.target`.
nonisolated enum WalkStoreHistory {
    /// History newer than this survives a trim: cheap insurance for any
    /// reader of recent changes the app might gain.
    static let window: TimeInterval = 86_400

    /// How often one process trims (`BlockMatchingActor.trimHistoryIfDue`).
    static let interval: TimeInterval = 86_400

    /// Transactions per batch. They hold from one change (a recorded fix)
    /// to thousands (a rebuild's page) or 100,000 (an import), so the count
    /// adapts to each batch's time: halved over `target`, doubled under
    /// half of it. It starts at one, so the first batch is never more than
    /// the oldest transaction.
    struct BatchSize: Sendable {
        var limit = 1
        var range: ClosedRange<Int> = 1 ... 4_096
        var target: Duration = .milliseconds(100)

        mutating func adapt(to elapsed: Duration) {
            if elapsed > target {
                limit = max(range.lowerBound, limit / 2)
            } else if elapsed < target / 2 {
                limit = min(range.upperBound, limit * 2)
            }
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
    /// `cutoff`; true while some are left.
    static func trimBatch(in container: ModelContainer, before cutoff: Date, limit: Int) throws -> Bool {
        let context = ModelContext(container)
        var older = HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.timestamp < cutoff })
        older.fetchLimit = UInt64(limit)
        try context.deleteHistory(older)
        older.fetchLimit = 1
        return try !context.fetchHistory(older).isEmpty
    }
}
