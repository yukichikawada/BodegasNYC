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
/// region's rows in one `save()`. The screens read the active region
/// (`ActiveRegion`) through the `regionID:` reads in
/// `BlockMatchingActor+Regions.swift`; every result carries its region, and
/// a summary its store's `runsVersion`, so the view model never mixes two
/// regions' results (eng A4).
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

    let container: ModelContainer
    /// Every region this actor matches (#249).
    nonisolated let catalog: RegionCatalog
    /// The catalog's first region (New York City): matched on every pass,
    /// the others only when they have work. The reads without a region id
    /// (`catchUp()`, `history()`, `areaMask`) answer for it.
    nonisolated let region: Region
    private let loadGrid: @Sendable (Region) throws -> StreetGrid
    private let onGridLoadFailure: @Sendable (Error) -> Void
    private let activityProvider: any MotionActivityProviding
    private let willCommit: @Sendable (CommitPoint) throws -> Void
    /// Inserts per save of a chunked rebuild, for every store (tests).
    private let rebuildChunkSize: Int
    /// Fixes per page of a history pass, for every store (tests).
    private let historyPageSize: Int
    private let generationLock = Mutex(0)
    /// Each region's grid load, once per process, success or failure.
    private var gridLoads: [Int: Result<StreetGrid, Error>] = [:]
    var stores: [Int: WalkedBlockStore] = [:]
    /// Which areas have streets in each grid cell (#213 PR 2, eng R6), per
    /// region, built once when its grid loads.
    var areaMasks: [Int: AreaCellMask] = [:]
    /// The last queued job: each new one waits for it, so passes and clears
    /// run strictly in the order they were asked for.
    private var tail: Task<Void, Never>?
    /// Rewind's day-ordered blocks for the last history version read (#220),
    /// per region: each region's store counts its own versions, so a prefix
    /// is identified by (region, version), never the version alone (A4).
    var rewindPrefixes: [Int: WalkRewindPrefix] = [:]
    /// The regions whose history this launch has scanned once for a fix in
    /// their bounds (`WalkedBlockStore.hasWork`).
    private var scannedRegions = Set<Int>()
    /// Scans of history for a region with no state, so far (tests).
    private(set) var historyScans = 0

    /// - Parameters:
    ///   - catalog: the regions to match; `region` is its first.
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
        willCommit: @escaping @Sendable (CommitPoint) throws -> Void = { _ in },
        rebuildChunkSize: Int = WalkedBlockStore.rebuildChunkSize,
        historyPageSize: Int = WalkedBlockStore.pageSize
    ) {
        precondition(!catalog.regions.isEmpty, "a catalog with no region")
        self.rebuildChunkSize = rebuildChunkSize
        self.historyPageSize = historyPageSize
        self.catalog = catalog
        region = catalog.firstRun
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

    /// The days of each rebuild of some days saved so far in the region
    /// `regionID` (#251 PR B2, tests).
    func scopedRebuilds(regionID: Int) -> [Set<WalkedDayKey>] { stores[regionID]?.scopedRebuilds ?? [] }

    /// Each day-scoped save's sizes in `regionID`, as counted before
    /// saving: [region's new rows, region's writes, last save's new rows,
    /// last save's writes] (tests).
    func scopedSaveSizes(regionID: Int) -> [[Int]] { stores[regionID]?.scopedSaveSizes ?? [] }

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
            guard let history = try? store.history(mode: .walking) else { return .failed }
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
        await dayRuns(day, regionID: region.id)
    }

    /// Rewind's layer for `day` (#220), built here, off the main actor, from
    /// the cached history: `base` holds the blocks walked before the day and
    /// `new` the day's new blocks. With `liveIDs` (today, design DS1) the
    /// two split the live set instead. The day-ordered prefix is rebuilt
    /// only when the history version moves (eng E1). Empty when the history
    /// is unavailable.
    func rewindRuns(through day: WalkedDayKey, liveIDs: Set<UInt32>? = nil) async -> WalkRewindLayer {
        await rewindRuns(through: day, liveIDs: liveIDs, regionID: region.id)
    }

    /// The Recap tab's layers for `month` of `history` (#221 eng E4), in one
    /// job: the blocks first walked before the month once, and each day's
    /// new blocks once, from the day-ordered prefix (shared with Rewind and
    /// rebuilt only when the version moves). Built from the history the tab
    /// was given, so its counts and its blocks agree. `nil` when the street
    /// data is unavailable.
    func recapLayers(month: WalkRecapMonth, history: WalkedHistory) async -> WalkRecapLayers? {
        await recapLayers(month: month, history: history, regionID: region.id)
    }

    /// The runs for a shared walk's blocks (#177), built here, off the main
    /// actor, from the street grid. Empty when the grid is unavailable.
    func runs(for ids: Set<UInt32>) async -> [WalkedRun] {
        await runs(for: ids, regionID: region.id)
    }

    func enqueue<T: Sendable>(_ job: @escaping @Sendable (isolated BlockMatchingActor) async -> T) async -> T {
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
    func runPass() async -> Outcome {
        let startGeneration = generation
        guard let display = prepareStore(regionID: region.id) else { return .unavailable }
        let (others, withheld) = regionsWithWork()
        let stores = [display] + others
        do {
            var plan = try WalkedBlockStore.plan(for: stores, withheld: withheld, seam: willCommit)
            if let backfill = plan, backfill.kind == .backfill {
                do {
                    guard try await run(backfill, on: stores, generation: startGeneration) else { return .cancelled }
                } catch {
                    WalkRecorder.logger.error("backfill: \(error.localizedDescription, privacy: .public)")
                }
                plan = try WalkedBlockStore.plan(
                    for: stores, withheld: withheld, allowsBackfill: false, seam: willCommit
                )
            }
            // A history pass that finds fixes saved into its span while it ran is planned again (#251 PR B2);
            // after three tries the fixes wait for the next pass, and nothing of this one is saved.
            for _ in 0 ..< 3 {
                guard let current = plan else {
                    return .updated(try display.summary(), display.grid)
                }
                do {
                    let saved = try await run(current, on: stores, generation: startGeneration)
                    return saved ? .updated(try display.summary(), display.grid) : .cancelled
                } catch is WalkedBlockStore.HistoryChanged {
                    plan = try WalkedBlockStore.plan(
                        for: stores, withheld: withheld, allowsBackfill: false, seam: willCommit
                    )
                }
            }
            return .updated(try display.summary(), display.grid)
        } catch {
            // A history pass that failed after saving pages (#251 PR B2) can
            // leave a region with no state and no unmatched fix: scan again,
            // so the next pass still finds its history.
            scannedRegions.removeAll()
            return .failed(error.localizedDescription)
        }
    }

    /// Queries the activity for `plan`, once for every region (none for a
    /// backfill, which judges legs by saved evidence and speed alone, eng
    /// A1), and applies it.
    private func run(
        _ plan: WalkedBlockStore.Plan,
        on stores: [WalkedBlockStore],
        generation startGeneration: Int
    ) async throws -> Bool {
        var activity = VehicleActivity.unavailable
        if plan.kind != .backfill, let range = plan.range {
            activity = await activityProvider.vehicleActivity(from: range.start, to: range.end)
        }
        return try WalkedBlockStore.apply(
            plan,
            stores: stores,
            activity: activity,
            seam: willCommit,
            shouldCommit: { generation == startGeneration }
        )
    }

    /// The regions besides `region` that this pass must match (spec PR 2
    /// item 6, `WalkedBlockStore.hasWork`), loaded, and the catalog's
    /// regions it will not match (`withheld`: no work, a failed check, or a
    /// street file that did not load), whose fixes the pass leaves
    /// unmatched. A region with no work is not loaded, so history all in
    /// New York City never parses another region's file. The scan of all
    /// history for a region with no state runs once per launch
    /// (`scannedRegions`). A failed check never blocks `region`'s count.
    private func regionsWithWork() -> (stores: [WalkedBlockStore], withheld: [Region]) {
        var stores: [WalkedBlockStore] = []
        var withheld: [Region] = []
        for other in catalog.regions where other.id != region.id {
            let scanning = !scannedRegions.contains(other.id)
            do {
                let hasWork = try WalkedBlockStore.hasWork(other, scanningHistory: scanning, in: container)
                if scanning {
                    scannedRegions.insert(other.id)
                    historyScans += 1
                }
                if hasWork, let store = prepareStore(regionID: other.id) {
                    stores.append(store)
                    continue
                }
            } catch {
                WalkRecorder.logger.error("region \(other.id): \(error.localizedDescription, privacy: .public)")
            }
            withheld.append(other)
        }
        return (stores, withheld)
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
    func prepareStore(regionID: Int) -> WalkedBlockStore? {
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
        store.rebuildChunkSize = rebuildChunkSize
        store.historyPageSize = historyPageSize
        stores[regionID] = store
        // Once, with the grid (#213 eng R6): the map button's scope lookup,
        // and whether a coordinate has streets near it (#249 A7), over the
        // counted areas only (#251 PR A: a county street credits nothing).
        areaMasks[regionID] = grid.areaMask(areas: region.countedAreas)
        return store
    }
}
