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
nonisolated enum WalkStoreHistory {
    /// History newer than this survives a trim: cheap insurance for any
    /// reader of recent changes the app might gain.
    static let window: TimeInterval = 86_400

    /// How often one process trims (`BlockMatchingActor.trimHistoryIfDue`).
    static let interval: TimeInterval = 86_400

    /// Deletes the change history recorded before `cutoff`.
    static func trim(in container: ModelContainer, before cutoff: Date) throws {
        try ModelContext(container).deleteHistory(
            HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.timestamp < cutoff })
        )
    }
}
