import Foundation
import os
import SwiftData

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
        MilestoneEngine(ledger: MilestoneLedger(url: ledgerURL(besideStoreOf: container), notify: { notice in
            Task { @MainActor in telemetry.report(notice) }
        }))
    }

    static func ledgerURL(besideStoreOf container: ModelContainer) -> URL {
        let folder = if let store = container.configurations.first, !store.isStoredInMemoryOnly {
            store.url.deletingLastPathComponent()
        } else {
            URL.temporaryDirectory.appending(path: "milestones-\(UUID().uuidString)", directoryHint: .isDirectory)
        }
        return folder.appending(path: "milestones.json")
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
