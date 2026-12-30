import Foundation
import os
import SwiftData

/// What Your Blocks' Milestones section and the screens it opens are drawn
/// from (#280 PR 2).
struct MilestoneRecordState {
    /// The last read, kept across openings as the counts are; `nil` before
    /// the first one and after Clear History.
    var snapshot: MilestoneSnapshot?
    /// Your Blocks is on screen: read again after each pass then.
    var isOpen = false
    /// What the Neighborhoods screen draws (#297 PR 2, `+Neighborhoods.swift`).
    var neighborhoods = NeighborhoodsRecord()
    /// What the trophy case draws (#323, `+TrophyCase.swift`).
    var places = PlacesRecord()
}

// The record (#280 PR 2). Reading marks nothing seen or celebrated: showing
// Your Blocks or the trophy case is not opening a milestone (design DS7).
extension StreetsWalkedViewModel {
    /// The Milestones section and every row, beside the counts in `yourBlocks`.
    var milestones: MilestonesContent {
        guard matcher.milestones != nil else { return .hidden }
        return MilestonesContent(
            snapshot: milestoneRecord.snapshot,
            yourBlocks: yourBlocks,
            failedRegions: Set(regionCounts.keys.filter { countFailure(ofRegion: $0) != nil }),
            catalog: matcher.catalog
        )
    }

    /// Your Blocks' line for a region whose count cannot show; its milestones
    /// hide with it.
    func countFailure(ofRegion id: Int) -> AppCopy.YourBlocks? {
        regionCounts[id].flatMap { count in
            YourBlocksSheet.failureLine(YourBlocksContent.phase(
                countState: count.state, hasCounted: count.hasCounted, progress: count.progress
            ))
        }
    }

    /// Your Blocks opened: what is known now, without waiting for the pass
    /// its opening asked for; that one reads again when it lands.
    func yourBlocksOpenedForMilestones() {
        milestoneRecord.isOpen = true
        Task { await readMilestones() }
    }

    /// After a pass, for the open sheet, put on screen with its counts, and
    /// for the map's medal (#280 PR 3, #307).
    func milestonesAfterPass() async -> MilestoneSnapshot? {
        milestoneRecord.isOpen || milestoneOffer.isEnabled ? await matcher.milestoneSnapshot() : nil
    }

    /// Clear History emptied the ledger: nothing of the old one stays up.
    func milestonesDidClear() async {
        milestoneRecord.snapshot = nil
        milestoneRecord.neighborhoods.streets = nil
        milestoneRecord.places.streets = [:]
        milestoneOffer.offer = nil
        notifications?.historyDidClear()
        if milestoneRecord.isOpen { await readMilestones() }
    }

    /// Dropped when a Clear History overtakes it.
    func readMilestones() async {
        let generation = matcher.generation
        guard let snapshot = await matcher.milestoneSnapshot(), matcher.generation == generation else { return }
        land(snapshot)
    }
}

// Milestones (#280) at the app's edge: where the ledger lives, what it tells
// telemetry, and its place in Clear History.
extension StreetsWalkedViewModel {
    /// Runs `deleteHistory` with the milestones already emptied and closed to
    /// writes (owner D3): a crash in between leaves history with no
    /// milestones, never the reverse. `clearCache()` opens them again. The
    /// emptying is the ledger's own, not queued behind a pass, because Clear
    /// History never waits on one (#113).
    ///
    /// If the delete fails, the next pass clears the cache and rebuilds every
    /// region from the fixes there still are (`finishInterruptedClear`), and
    /// finds their milestones again. Either failure is logged and reported once here; the
    /// screen says nothing.
    func clearingMilestones(_ deleteHistory: () throws -> Void) async throws {
        let ledger = matcher.milestones?.ledger
        do {
            try await ledger?.beginClear()
            do {
                try deleteHistory()
            } catch {
                await ledger?.finishClear(cacheIsClear: false)
                throw error
            }
        } catch {
            WalkRecorder.logger.error("clear history: \(error.localizedDescription, privacy: .public)")
            telemetry.record(error, context: "streets_walked.clear_history")
            throw error
        }
    }
}

extension MilestoneEngine {
    /// The app's: `milestones.json` beside `container`'s store in
    /// Application Support, reporting to `telemetry`. A store in memory (UI
    /// test fixtures) gets a file of its own in the temporary directory, so
    /// one never dates its milestones against another's history.
    static func live(besideStoreOf container: ModelContainer, telemetry: Telemetry) -> MilestoneEngine {
        let ledger = MilestoneLedger(url: ledgerURL(besideStoreOf: container), notify: { notice in
            Task { @MainActor in telemetry.report(notice) }
        })
        var engine = MilestoneEngine(ledger: ledger)
        #if DEBUG
        if UITestFixtures.hidesNeighborhoods {
            engine.neighborhoods = { _, _ in nil }
            engine.listsNeighborhoods = false
        }
        #endif
        return engine
    }

    static func ledgerURL(besideStoreOf container: ModelContainer) -> URL {
        #if DEBUG
        if let kept = UITestFixtures.milestoneLedgerURL { return kept }
        #endif
        let folder = container.storeFolder
            ?? URL.temporaryDirectory.appending(path: "milestones-\(UUID().uuidString)", directoryHint: .isDirectory)
        return folder.appending(path: "milestones.json")
    }
}

nonisolated extension ModelContainer {
    /// The folder the store's file is in, for the files kept beside it (the
    /// milestones, the recorder's journal); `nil` for a store in memory.
    var storeFolder: URL? {
        guard let store = configurations.first, !store.isStoredInMemoryOnly else { return nil }
        return store.url.deletingLastPathComponent()
    }
}

extension Telemetry {
    /// One `milestone_earned` per new milestone; an unreadable ledger is one
    /// error (type and code only).
    func report(_ notice: MilestoneNotice) {
        switch notice {
        case .earned(let milestones):
            for milestone in milestones {
                capture(.milestoneEarned(family: milestone.family, size: milestone.size))
            }
        case .unreadable(let error):
            record(error, context: "milestones.ledger")
        }
    }
}
