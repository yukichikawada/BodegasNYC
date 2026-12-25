import Foundation
import os
import SwiftData

/// What a pass run while the app records in the background came to (#280 PR 4).
nonisolated enum BackgroundPassOutcome: Sendable {
    /// No new fix lies in any region.
    case nothingNew
    /// The work is more than the new fixes (a rebuild, a backfill, a region's
    /// first evaluation, a Clear History to finish). Nothing was saved, and
    /// the next open does it.
    case waitsForOpen
    /// Clear History landed during the pass; nothing it found was kept.
    case cancelled
    case failed
    /// The new fixes are matched. `new` are the milestones this pass earned,
    /// never the old ones (owner D1), and `snapshot` the record with them in.
    case matched(new: [EarnedMilestone], snapshot: MilestoneSnapshot)
}

// The background pass (#280 PR 4). It shares the queue, the stores and the
// generation with every other pass, so there is one writer of the masks and
// Clear History overtakes it as it does any other (owner D3).
//
// It loads the street files of the regions its new fixes fall in and no
// other. The foreground's `runPass()` always loads the catalog's first
// region, whose summary it returns, and every region with a match state:
// on the owner's phone that cost a drive in Los Angeles New York's file too,
// and took the pass over its memory bar.
extension BlockMatchingActor {
    /// Matches the new fixes and finds their milestones, when that is all
    /// there is to do.
    func backgroundPass() async -> BackgroundPassOutcome {
        await enqueue { await $0.runBackgroundPass() }
    }

    private func runBackgroundPass() async -> BackgroundPassOutcome {
        let startGeneration = generation
        let isCurrent: @Sendable () -> Bool = { self.generation == startGeneration }
        // No ledger is Milestones' first run, which dates the old ones.
        guard let ledger = milestones?.ledger, let record = await ledger.record(), !record.isClearing else {
            return .waitsForOpen
        }
        do {
            let regions = try regionsWithNewFixes()
            guard !regions.isEmpty else { return .nothingNew }
            let ids = Set(regions.map(\.id))
            guard ids.isSubset(of: record.evaluatedRegions) else { return .waitsForOpen }
            let stores = regions.compactMap { prepareStore(regionID: $0.id) }
            guard stores.count == regions.count else { return .failed }
            // A fix in a region left out stays unmatched. There is none, but
            // for one saved since the regions were read.
            let withheld = catalog.regions.filter { !ids.contains($0.id) }
            guard let plan = try WalkedBlockStore.plan(for: stores, withheld: withheld, seam: willCommit) else {
                return .nothingNew
            }
            guard plan.kind == .incremental else { return .waitsForOpen }
            guard try await run(plan, on: stores, generation: startGeneration) else { return .cancelled }
            let new = await findMilestones(in: ids, isCurrent: isCurrent)
            guard isCurrent(), let snapshot = await milestoneSnapshot() else { return .cancelled }
            return .matched(new: new, snapshot: snapshot)
        } catch {
            WalkRecorder.logger.error("background pass: \(error.localizedDescription, privacy: .public)")
            return .failed
        }
    }

    /// The regions an unmatched fix lies in, read from the fixes alone.
    private func regionsWithNewFixes() throws -> [Region] {
        let context = WalkedBlockStore.makeContext(container)
        return try catalog.regions.filter {
            try WalkedBlockStore.hasFix(in: $0.bounds, unmatchedOnly: true, context: context)
        }
    }
}
