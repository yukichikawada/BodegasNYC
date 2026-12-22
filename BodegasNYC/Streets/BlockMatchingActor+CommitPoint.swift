import Foundation

// The seams a pass or a cache clear runs (`BlockMatchingActor.willCommit`),
// for tests; moved out of `BlockMatchingActor.swift` to keep it under 400
// lines (#251 PR B2).
extension BlockMatchingActor {
    /// Where a test seam runs inside a pass or a cache clear.
    nonisolated enum CommitPoint: Sendable, Equatable {
        /// A chunked rebuild (#251 eng A7) is about to save its rows: 0 the
        /// updates and deletes, then each chunk of inserts from 1. The
        /// region's match state is already deleted.
        case rebuildChunk(Int)
        /// A history pass of more than one page (#251 PR B2) is about to
        /// save: 0 the deletion of the states of the regions it rebuilds,
        /// then each page's ride evidence and flips from 1.
        case historyPage(Int)
        /// A history pass has read page n of history (from 1), before it
        /// matches it; nothing is written yet (tests deliver fixes here).
        case historyRead(Int)
        /// Planning has read the late fixes and not yet the rest (tests).
        case planning
        /// A history pass has read and matched everything and is about to
        /// count the unmatched fixes again (`HistoryScope.unmatchedCount`).
        case historyRecount
        /// A pass has staged its writes; its generation check comes next.
        case beforeCheck
        /// A pass passed its check; its `save()` comes next.
        case beforeSave
        /// A saved pass has found milestones and is about to write them (#280).
        case milestones
        /// A cache clear is about to delete masks and the stamp.
        case clear
    }
}
