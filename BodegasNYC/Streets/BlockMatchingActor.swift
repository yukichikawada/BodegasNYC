import Foundation
import os
import SwiftData
import Synchronization

/// Runs every Streets Walked match pass and cache clear, one at a time
/// (#108 spec Implementation 4). Owns one `WalkedBlockStore` per region of
/// its catalog (#249), each on its region's `StreetGrid`, loaded off the
/// main actor the first time the region has work (`regionsWithWork`).
///
/// Every pass reads history once and routes each leg to the region whose
/// bounds hold both its fixes (`WalkedBlockStore.plan(for:)`), saving every
/// region's rows in one `save()`. The screens read one region, `region`
/// (`RegionCatalog.assumed` until PR 3 picks an active one).
///
/// Clear History deletes raw history and bumps `generation` from the main
/// actor at once (eng R9), then queues `clearCache()`. A pass checks the
/// generation after staging its writes, right before its single `save()`,
/// and drops its work if it changed. The check is an optimization, not the
/// guarantee: nothing here ever makes the main actor wait on a pass's save,
/// so a Clear can still land between the check and the save. That pass's
/// save then only touches state the Clear's queued `clearCache()` replaces
/// (masks and stamp), plus `isMatched` on fixes the Clear deleted, and the
/// cache clear runs after it, here, in order (#113 item 2).
actor BlockMatchingActor {
    /// Where a test seam runs inside a pass or a cache clear.
    nonisolated enum CommitPoint: Sendable {
        /// A pass has staged its writes; its generation check comes next.
        case beforeCheck
        /// A pass passed its check; its `save()` comes next.
        case beforeSave
        /// A cache clear is about to delete masks and the stamp.
        case clear
    }

    nonisolated enum Outcome: Sendable {
        /// The saved masks, current with history at the time of the pass.
        case updated(WalkedSummary, StreetGrid)
        /// Clear History landed during the pass; nothing was saved.
        case cancelled
        /// The street data did not load (eng R5); raw fixes keep recording.
        case unavailable
        /// SwiftData failed; the message is for the tracking-error banner.
        case failed(String)
    }

    private let container: ModelContainer
    /// Every region this actor matches (#249).
    nonisolated let catalog: RegionCatalog
    /// The region the screens read: `catchUp`, `history` and the rest
    /// answer for it. Always matched; the others only when they have work.
    nonisolated let region: Region
    private let loadGrid: @Sendable (Region) throws -> StreetGrid
    private let onGridLoadFailure: @Sendable (Error) -> Void
    private let activityProvider: any MotionActivityProviding
    private let willCommit: @Sendable (CommitPoint) throws -> Void
    private let generationLock = Mutex(0)
    /// Each region's grid load, once per process, success or failure.
    private var gridLoads: [Int: Result<StreetGrid, Error>] = [:]
    private var stores: [Int: WalkedBlockStore] = [:]
    /// Which areas have streets in each grid cell (#213 PR 2, eng R6), per
    /// region, built once when its grid loads.
    private var areaMasks: [Int: AreaCellMask] = [:]
    /// The last queued job: each new one waits for it, so passes and clears
    /// run strictly in the order they were asked for.
    private var tail: Task<Void, Never>?
    /// Rewind's day-ordered blocks for the last history version read (#220).
    private var rewindPrefix: WalkRewindPrefix?

    /// - Parameters:
    ///   - catalog: the regions to match; `region` is the assumed one when
    ///     the catalog holds it, else its first.
    ///   - onGridLoadFailure: `assertionFailure` by default, so a broken
    ///     bundle stops a DEBUG run; Release carries on without blocks.
    init(
        container: ModelContainer,
        catalog: RegionCatalog = .shipped,
        activityProvider: any MotionActivityProviding = CoreMotionActivityProvider(),
        // The process's one parse per region, shared with the Shared Walk sheet (#177).
        loadGrid: @escaping @Sendable (Region) throws -> StreetGrid = { try StreetGridLoader.shared.grid(for: $0.id) },
        onGridLoadFailure: @escaping @Sendable (Error) -> Void = { error in
            assertionFailure("the street file did not load: \(error)")
        },
        willCommit: @escaping @Sendable (CommitPoint) throws -> Void = { _ in }
    ) {
        precondition(!catalog.regions.isEmpty, "a catalog with no region")
        self.catalog = catalog
        region = catalog.region(id: RegionCatalog.assumed.id) ?? catalog.regions[0]
        self.willCommit = willCommit
        self.container = container
        self.activityProvider = activityProvider
        self.loadGrid = loadGrid
        self.onGridLoadFailure = onGridLoadFailure
    }

    nonisolated var generation: Int { generationLock.withLock { $0 } }

    /// Makes every pass in flight drop its work (Clear History). Never waits
    /// on a pass: the lock only guards the integer.
    nonisolated func invalidate() {
        generationLock.withLock { $0 += 1 }
    }

    /// Your Walks' history (#170), read after every queued pass.
    nonisolated enum HistoryOutcome: Sendable {
        case ready(WalkedHistory)
        /// The street data did not load (eng R5).
        case unavailable
        /// The day rows could not be read, or their backfill has not
        /// succeeded yet (eng A6); the next pass retries.
        case failed
    }

    /// The map button's scope lookup for `region` (#213 eng R6); `nil`
    /// until its grid loads. Read without queueing behind a pass.
    var areaMask: AreaCellMask? { areaMasks[region.id] }

    /// Full rebuilds saved so far in `region` (tests).
    var rebuildCount: Int { rebuildCount(regionID: region.id) }
    /// Day-row backfills saved so far in `region` (tests).
    var backfillCount: Int { stores[region.id]?.backfillCount ?? 0 }
    /// One-time copies of legacy rows saved so far (tests, #249 A15).
    var legacyCopyCount: Int { stores[region.id]?.legacyCopyCount ?? 0 }

    /// Full rebuilds saved so far in the region `regionID` (tests).
    func rebuildCount(regionID: Int) -> Int { stores[regionID]?.rebuildCount ?? 0 }

    /// Matches whatever history is unmatched, in every region with work,
    /// and returns `region`'s saved state.
    func catchUp() async -> Outcome {
        await enqueue { await $0.runPass() }
    }

    /// Deletes the masks and the stamp, after any pass already queued.
    func clearCache() async -> Outcome {
        await enqueue { await $0.runClear() }
    }

    /// The walk days, after any pass already queued (#170 spec rule 6). The
    /// first read loads every day row; later reads are in memory.
    func history() async -> HistoryOutcome {
        await history(regionID: region.id)
    }

    /// The walk days of the region `regionID`, keyed in its zone, after any
    /// pass already queued (#249: PR 3 reads the active region's). A region
    /// that has not been matched yet reads as empty.
    func history(regionID: Int) async -> HistoryOutcome {
        await enqueue { actor in
            guard let store = actor.prepareStore(regionID: regionID) else { return .unavailable }
            guard let history = try? store.history() else { return .failed }
            return .ready(history)
        }
    }

    /// The saved masks of the region `regionID`, after any pass already
    /// queued; runs no pass of its own (#249: PR 3 reads the active
    /// region's). `.unavailable` when its street file does not load.
    func summary(regionID: Int) async -> Outcome {
        await enqueue { actor in
            guard let store = actor.prepareStore(regionID: regionID) else { return .unavailable }
            do {
                return .updated(try store.summary(), store.grid)
            } catch {
                return .failed(error.localizedDescription)
            }
        }
    }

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

    /// One day's walked runs for its map, built here, off the main actor
    /// (eng A5). Empty when the day has none or the history is unavailable.
    func dayRuns(_ day: WalkedDayKey) async -> [WalkedRun] {
        await enqueue { actor in
            (try? actor.prepareStore(regionID: actor.region.id)?.dayRuns(day)) ?? []
        }
    }

    /// Rewind's layer for `day` (#220), built here, off the main actor, from
    /// the cached history: `base` holds the blocks walked before the day and
    /// `new` the day's new blocks. With `liveIDs` (today, design DS1) the
    /// two split the live set instead. The day-ordered prefix is rebuilt
    /// only when the history version moves (eng E1). Empty when the history
    /// is unavailable.
    func rewindRuns(through day: WalkedDayKey, liveIDs: Set<UInt32>? = nil) async -> WalkRewindLayer {
        await enqueue { actor in
            guard let store = actor.prepareStore(regionID: actor.region.id),
                  let history = try? store.history() else { return .empty(day) }
            if actor.rewindPrefix?.version != history.version {
                actor.rewindPrefix = WalkRewindPrefix(history: history)
            }
            return actor.rewindPrefix?.layer(through: day, liveIDs: liveIDs, grid: store.grid) ?? .empty(day)
        }
    }

    /// The Recap tab's layers for `month` of `history` (#221 eng E4), in one
    /// job: the blocks first walked before the month once, and each day's
    /// new blocks once, from the day-ordered prefix (shared with Rewind and
    /// rebuilt only when the version moves). Built from the history the tab
    /// was given, so its counts and its blocks agree. `nil` when the street
    /// data is unavailable.
    func recapLayers(month: WalkRecapMonth, history: WalkedHistory) async -> WalkRecapLayers? {
        await enqueue { actor in
            guard let grid = actor.prepareStore(regionID: actor.region.id)?.grid else { return nil }
            if actor.rewindPrefix?.version != history.version {
                actor.rewindPrefix = WalkRewindPrefix(history: history)
            }
            guard let prefix = actor.rewindPrefix else { return nil }
            return WalkRecapLayers.make(month: month, prefix: prefix, grid: grid)
        }
    }

    /// The runs for a shared walk's blocks (#177), built here, off the main
    /// actor, from the street grid. Empty when the grid is unavailable.
    func runs(for ids: Set<UInt32>) async -> [WalkedRun] {
        await enqueue { actor in
            guard let grid = actor.prepareStore(regionID: actor.region.id)?.grid else { return [] }
            return WalkedOverlay.runs(walkedIDs: ids, grid: grid)
        }
    }

    private func enqueue<T: Sendable>(_ job: @escaping @Sendable (isolated BlockMatchingActor) async -> T) async -> T {
        let previous = tail
        let task = Task { () -> T in
            await previous?.value
            return await job(self)
        }
        tail = Task { _ = await task.value }
        return await task.value
    }

    /// A backfill (#170 eng A1) runs first when a region's day rows are
    /// behind, then the unmatched fixes take a pass in the same job. A
    /// backfill that throws does not block the summary (A6): the pass goes
    /// on without it, history reports `.failed`, and the next pass retries.
    private func runPass() async -> Outcome {
        let startGeneration = generation
        guard let display = prepareStore(regionID: region.id) else { return .unavailable }
        let others = regionsWithWork()
        let stores = [display] + others.stores
        let current = { self.generation == startGeneration }
        do {
            var plan = try WalkedBlockStore.plan(for: stores)
            if let backfill = plan, backfill.kind == .backfill {
                do {
                    guard try await run(backfill, on: stores, others: nil, generation: startGeneration) else {
                        return .cancelled
                    }
                } catch {
                    WalkRecorder.logger.error("backfill: \(error.localizedDescription, privacy: .public)")
                }
                plan = try WalkedBlockStore.plan(for: stores, allowsBackfill: false)
            }
            guard let plan else {
                try WalkedBlockStore.saveNoFixes(others.noFixes, in: container, shouldCommit: current)
                return .updated(try display.summary(), display.grid)
            }
            let saved = try await run(plan, on: stores, others: others, generation: startGeneration)
            return saved ? .updated(try display.summary(), display.grid) : .cancelled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Queries the activity for `plan`, once for every region (none for a
    /// backfill, which judges legs by saved evidence and speed alone, eng
    /// A1), and applies it, with the states of the regions `others` has no
    /// store for.
    private func run(
        _ plan: WalkedBlockStore.Plan,
        on stores: [WalkedBlockStore],
        others: OtherRegions?,
        generation startGeneration: Int
    ) async throws -> Bool {
        var activity = VehicleActivity.unavailable
        if plan.kind != .backfill, let range = plan.range {
            activity = await activityProvider.vehicleActivity(from: range.start, to: range.end)
        }
        return try WalkedBlockStore.apply(
            plan,
            stores: stores,
            noFixes: others?.noFixes ?? [],
            elsewhere: others?.failed ?? [],
            activity: activity,
            seam: willCommit,
            shouldCommit: { generation == startGeneration }
        )
    }

    /// The regions besides `region`, as a pass found them.
    private struct OtherRegions {
        /// With work (`WalkedBlockStore.work(for:in:)`), loaded.
        var stores: [WalkedBlockStore] = []
        /// With work, but their street file did not load.
        var failed: [Region] = []
        /// Scanned for the first time and holding no fix.
        var noFixes: [Int] = []
    }

    /// The regions besides `region` that this pass must match (spec PR 2
    /// item 6), with their stores. A region with no work is not loaded, so
    /// history all in New York City never parses another region's file. A
    /// failed check skips the region: it never blocks `region`'s count.
    private func regionsWithWork() -> OtherRegions {
        var others = OtherRegions()
        for other in catalog.regions where other.id != region.id {
            let work: WalkedBlockStore.RegionWork
            do {
                work = try WalkedBlockStore.work(for: other, in: container)
            } catch {
                WalkRecorder.logger.error("region \(other.id): \(error.localizedDescription, privacy: .public)")
                continue
            }
            switch work {
            case .none: continue
            case .noFixes: others.noFixes.append(other.id)
            case .match:
                if let store = prepareStore(regionID: other.id) {
                    others.stores.append(store)
                } else {
                    others.failed.append(other)
                }
            }
        }
        return others
    }

    private func runClear() async -> Outcome {
        do {
            try willCommit(.clear)
            if let display = stores[region.id] {
                try display.clear()
                for store in stores.values where store !== display {
                    store.didClear()
                }
                return .updated(try display.summary(), display.grid)
            }
            try WalkedBlockStore.clearCache(in: container)
            for store in stores.values {
                store.didClear()
            }
            return .cancelled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// The store of the region `regionID`, loading its grid the first time.
    /// `nil` for a region outside the catalog, or when its file did not load
    /// or holds another region (the failure is reported once).
    private func prepareStore(regionID: Int) -> WalkedBlockStore? {
        if let store = stores[regionID] { return store }
        guard let region = catalog.region(id: regionID) else { return nil }
        if gridLoads[regionID] == nil {
            let load = loadGrid
            let result = Result { () throws -> StreetGrid in
                let grid = try load(region)
                guard grid.regionID == region.id else { throw StreetGrid.LoadError.regionMismatch(grid.regionID) }
                return grid
            }
            gridLoads[regionID] = result
            if case .failure(let error) = result { onGridLoadFailure(error) }
        }
        guard case .success(let grid) = gridLoads[regionID] else { return nil }
        let store = WalkedBlockStore(container: container, grid: grid, region: region)
        stores[regionID] = store
        // Once, with the grid (#213 eng R6): the map button's scope lookup,
        // and whether a coordinate has streets near it (#249 A7).
        areaMasks[regionID] = grid.areaMask(areas: region.areas)
        return store
    }
}
