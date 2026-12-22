import Foundation
import SwiftData

// The reads by region (#249 PR 3, eng A4): every one names its region, and
// loads that region's street file here, off the main actor, the first time
// it is asked (spec PR 2 item 6: the map on a region, or a link for it, is a
// reason to load it).
extension BlockMatchingActor {
    /// One pass's results for the screens: each region's saved state after
    /// it. Keyed by region id; a summary's `runsVersion` is its region's own
    /// count, so (region, revision) identifies it (A4).
    typealias RegionOutcomes = [Int: Outcome]

    /// Matches whatever history is unmatched, in every region with work
    /// (as `catchUp()`), then returns the saved state of `regionID` (loaded
    /// for its totals even with nothing to match, design DS4.3) and of every
    /// other region already loaded. A cancelled or failed pass is every
    /// region's answer; a street file that does not load is only its own.
    /// Then queues the change log trim when one is due (#274).
    func catchUp(showing regionID: Int) async -> RegionOutcomes {
        let outcomes = await enqueue { actor in
            let pass = await actor.runPassFindingMilestones(showing: regionID)
            var outcomes: RegionOutcomes = [actor.region.id: pass]
            if case .cancelled = pass { return outcomes.merging(actor.otherIDs(regionID)) { old, _ in old } }
            if case .failed = pass { return outcomes.merging(actor.otherIDs(regionID, pass)) { old, _ in old } }
            for id in Set(actor.stores.keys).union([regionID]) where id != actor.region.id {
                outcomes[id] = actor.savedSummary(regionID: id)
            }
            return outcomes
        }
        trimHistoryIfDue()
        return outcomes
    }

    /// The map button's scope lookup for the region `regionID` (#213 eng
    /// R6); `nil` until its grid loads.
    func areaMask(regionID: Int) -> AreaCellMask? { areaMasks[regionID] }

    /// Whether Streets Walked counts blocks at `coordinate` (#249 A7): a
    /// region's bounds hold it and its cell, or one of the 8 around it,
    /// holds one of that region's streets (`AreaCellMask.hasStreet(near:)`).
    /// Loads that region's street file the first time (spec PR 2 item 6:
    /// the current location is a reason to load it). Not on any screen yet.
    func isAvailable(at coordinate: Coordinate) async -> Bool {
        await enqueue { actor in
            guard let region = actor.catalog.region(containing: coordinate),
                  actor.prepareStore(regionID: region.id) != nil,
                  let mask = actor.areaMasks[region.id]
            else { return false }
            return mask.hasStreet(near: coordinate)
        }
    }

    /// The walk days of `regionID` and of every other region already loaded
    /// (#249 design DS2: Your Walks is one calendar for every region), after
    /// any pass already queued. A region that has not been matched reads as
    /// empty.
    func histories(showing regionID: Int) async -> [Int: HistoryOutcome] {
        await enqueue { actor in
            var outcomes: [Int: HistoryOutcome] = [:]
            for id in Set(actor.stores.keys).union([regionID]) {
                guard let store = actor.prepareStore(regionID: id) else {
                    outcomes[id] = .unavailable
                    continue
                }
                guard let history = try? store.history(mode: .walking) else {
                    outcomes[id] = .failed
                    continue
                }
                outcomes[id] = .ready(history)
            }
            return outcomes
        }
    }

    /// One day's walked runs in `regionID`, for its map (eng A5).
    func dayRuns(_ day: WalkedDayKey, regionID: Int) async -> [WalkedRun] {
        await enqueue { actor in
            (try? actor.prepareStore(regionID: regionID)?.dayRuns(day, mode: .walking)) ?? []
        }
    }

    /// Rewind's layer for `day` in `regionID` (#220), from that region's
    /// day-ordered prefix, rebuilt only when that region's version moves.
    func rewindRuns(through day: WalkedDayKey, liveIDs: Set<UInt32>?, regionID: Int) async -> WalkRewindLayer {
        await enqueue { actor in
            guard let store = actor.prepareStore(regionID: regionID),
                  let history = try? store.history(mode: .walking) else { return .empty(day) }
            let prefix = actor.rewindPrefix(regionID: regionID, history: history)
            return prefix.layer(through: day, liveIDs: liveIDs, grid: store.grid)
        }
    }

    /// The Recap tab's layers for `month` of `history`, walked in
    /// `regionID` (#221 eng E4).
    func recapLayers(month: WalkRecapMonth, history: WalkedHistory, regionID: Int) async -> WalkRecapLayers? {
        await enqueue { actor in
            guard let grid = actor.prepareStore(regionID: regionID)?.grid else { return nil }
            let prefix = actor.rewindPrefix(regionID: regionID, history: history)
            return WalkRecapLayers.make(month: month, prefix: prefix, grid: grid)
        }
    }

    /// The runs for a shared walk's blocks in `regionID` (#177; a link is a
    /// grid-load trigger for its region, A5). Empty when the region is
    /// unknown or its grid is unavailable.
    func runs(for ids: Set<UInt32>, regionID: Int) async -> [WalkedRun] {
        await enqueue { actor in
            guard let grid = actor.prepareStore(regionID: regionID)?.grid else { return [] }
            return WalkedOverlay.runs(walkedIDs: ids, grid: grid)
        }
    }

    /// The regions among `regionIDs`, in the order they were first walked on
    /// `day` (design DS2: a day walked in two regions shows both, in the
    /// order walked): by each region's earliest fix inside its bounds during
    /// its own walk day. A region with no such fix goes last, by id.
    func walkOrder(of regionIDs: [Int], on day: WalkedDayKey) async -> [Int] {
        await enqueue { actor in
            let context = WalkedBlockStore.makeContext(actor.container)
            let firsts = regionIDs.map { id -> (id: Int, first: Date?) in
                guard let region = actor.catalog.region(id: id) else { return (id, nil) }
                return (id, try? Self.firstFix(on: day, in: region, context: context))
            }
            return firsts.sorted { lhs, rhs in
                switch (lhs.first, rhs.first) {
                case let (left?, right?): left == right ? lhs.id < rhs.id : left < right
                case (.some, nil): true
                case (nil, .some): false
                case (nil, nil): lhs.id < rhs.id
                }
            }.map(\.id)
        }
    }

    private static func firstFix(on day: WalkedDayKey, in region: Region, context: ModelContext) throws -> Date? {
        let interval = day.interval(in: region.timeZone)
        let (start, end) = (interval.start, interval.end)
        let bounds = region.bounds
        let (south, north) = (bounds.minLatitude, bounds.maxLatitude)
        let (west, east) = (bounds.minLongitude, bounds.maxLongitude)
        var query = FetchDescriptor<WalkedPoint>(
            predicate: #Predicate {
                $0.recordedAt >= start && $0.recordedAt < end
                    && $0.latitude >= south && $0.latitude <= north
                    && $0.longitude >= west && $0.longitude <= east
            },
            sortBy: [SortDescriptor(\.recordedAt)]
        )
        query.fetchLimit = 1
        return try context.fetch(query).first?.recordedAt
    }

    private func rewindPrefix(regionID: Int, history: WalkedHistory) -> WalkRewindPrefix {
        if let kept = rewindPrefixes[regionID], kept.version == history.version { return kept }
        let prefix = WalkRewindPrefix(history: history)
        rewindPrefixes[regionID] = prefix
        return prefix
    }

    private func savedSummary(regionID: Int) -> Outcome {
        guard let store = prepareStore(regionID: regionID) else { return .unavailable }
        do {
            return .updated(try store.summary(), store.grid)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// `outcome` for `regionID` and every loaded region but the first.
    private func otherIDs(_ regionID: Int, _ outcome: Outcome = .cancelled) -> RegionOutcomes {
        var outcomes: RegionOutcomes = [:]
        for id in Set(stores.keys).union([regionID]) where id != region.id {
            outcomes[id] = outcome
        }
        return outcomes
    }
}
