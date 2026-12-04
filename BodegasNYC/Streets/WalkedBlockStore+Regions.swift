import Foundation
import SwiftData

// Which regions a pass must match (#249 spec PR 2 items 5 and 6): a region's
// street file is loaded only when history holds a fix inside its bounds.
nonisolated extension WalkedBlockStore {
    /// The dataset stamp of a match state that records a check, not a match:
    /// history held no fix inside the region's bounds when it was saved, so
    /// the region's street file was never read. No street file has this
    /// stamp, so the region rebuilds from its bounds once it has work.
    static let noFixesStamp = 0

    /// What a pass must do about a region other than the one the screens
    /// read, decided without its street file.
    enum RegionWork: Equatable {
        /// Match it: load its street file and give it a step.
        case match
        /// Nothing until a fix arrives inside its bounds.
        case none
        /// Nothing, and history has been scanned for the first time and
        /// holds no fix inside its bounds: the pass saves a
        /// `noFixesStamp` state with its own writes (`apply`), so the scan
        /// is not repeated.
        case noFixes
    }

    /// Whether a pass must match `region` (spec PR 2 item 6):
    ///
    /// - it has a match state from a pass (its rows need the stamp check,
    ///   a backfill, and every later fix);
    /// - an unmatched fix lies inside its bounds (`isMatched` is indexed);
    /// - it has no match state at all and a fix of any age lies inside its
    ///   bounds: history from before the region existed (the retroactive
    ///   pass, spec item 5), or an import that dropped the state (A8).
    ///
    /// The last check scans the fixes, so it runs once: when it finds none
    /// the pass saves a `noFixesStamp` state, and from then on a fix that
    /// arrives in the region is unmatched, which the second check sees.
    /// Clear History deletes every state, so the scan runs once after it.
    static func work(for region: Region, in container: ModelContainer) throws -> RegionWork {
        let context = makeContext(container)
        let id = region.id
        var stateQuery = FetchDescriptor<RegionMatchState>(predicate: #Predicate { $0.region == id })
        stateQuery.fetchLimit = 1
        let state = try context.fetch(stateQuery).first
        if let state, state.datasetStamp != noFixesStamp { return .match }
        if try hasFix(in: region.bounds, unmatchedOnly: true, context: context) { return .match }
        guard state == nil else { return .none }
        return try hasFix(in: region.bounds, unmatchedOnly: false, context: context) ? .match : .noFixes
    }

    /// Whether a fix (an unmatched one, with `unmatchedOnly`) lies inside
    /// `bounds`, edges included. Counted in the store, one row at most.
    static func hasFix(in bounds: RegionBounds, unmatchedOnly: Bool, context: ModelContext) throws -> Bool {
        let south = bounds.minLatitude, north = bounds.maxLatitude
        let west = bounds.minLongitude, east = bounds.maxLongitude
        let predicate: Predicate<WalkedPoint> = unmatchedOnly
            ? #Predicate {
                $0.isMatched == false && $0.latitude >= south && $0.latitude <= north
                    && $0.longitude >= west && $0.longitude <= east
            }
            : #Predicate {
                $0.latitude >= south && $0.latitude <= north && $0.longitude >= west && $0.longitude <= east
            }
        var descriptor = FetchDescriptor<WalkedPoint>(predicate: predicate)
        descriptor.fetchLimit = 1
        return try context.fetchCount(descriptor) > 0
    }

    /// Stages a `noFixesStamp` state for each of `regionIDs` that still has
    /// no state.
    static func stageNoFixes(_ regionIDs: [Int], in context: ModelContext) throws {
        guard !regionIDs.isEmpty else { return }
        let existing = Set(try context.fetch(FetchDescriptor<RegionMatchState>(predicate: #Predicate {
            regionIDs.contains($0.region)
        })).map(\.region))
        for id in regionIDs where !existing.contains(id) {
            context.insert(RegionMatchState(
                region: id, datasetStamp: noFixesStamp, dayIndexVersion: dayIndexVersion, estimatedThroughDay: nil
            ))
        }
    }

    /// Stages the state changes for the regions a pass has no store for:
    /// a `noFixesStamp` state for each of `noFixes`, and the deletion of
    /// the state of each of `elsewhere` (its street file did not load)
    /// whose bounds hold one of `flipped`, so that region rebuilds from its
    /// bounds once its file loads.
    static func stageOtherRegions(
        noFixes: [Int],
        elsewhere: [Region],
        flipped: [WalkedPoint],
        in context: ModelContext
    ) throws {
        try stageNoFixes(noFixes, in: context)
        let lost = elsewhere.filter { region in
            flipped.contains { region.bounds.contains(Coordinate(latitude: $0.latitude, longitude: $0.longitude)) }
        }.map(\.id)
        guard !lost.isEmpty else { return }
        let states = FetchDescriptor<RegionMatchState>(predicate: #Predicate { lost.contains($0.region) })
        for state in try context.fetch(states) {
            context.delete(state)
        }
    }

    /// Saves `noFixes`' states on their own, for a pass that found nothing
    /// to match; `shouldCommit` is asked right before the save.
    static func saveNoFixes(_ noFixes: [Int], in container: ModelContainer, shouldCommit: () -> Bool) throws {
        guard !noFixes.isEmpty else { return }
        let context = makeContext(container)
        try stageNoFixes(noFixes, in: context)
        guard shouldCommit() else { return }
        try context.save()
    }
}
