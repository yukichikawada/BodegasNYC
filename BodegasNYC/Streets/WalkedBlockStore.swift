import Foundation
import SwiftData

/// The three kinds of match pass.
nonisolated enum WalkedPassKind: Equatable {
    /// Unmatched fixes after the newest matched one, ORed into the masks.
    case incremental
    /// Every mask recomputed from all history.
    case rebuild
    /// The per-day rows built once from matched history, each day mask
    /// clamped to its block's saved mask; the masks are not touched (#170
    /// eng A1).
    case backfill
}

/// The synchronous core of a match pass (#108 spec Implementation 4, eng
/// R4/R8): reads history from the store, decides incremental or rebuild,
/// writes masks, `isMatched` flips and the dataset stamp in one `save()`
/// (a rebuild with more rows than one chunk saves its rows first, in
/// chunks, #251 eng A7: `WalkedBlockStore+Chunked.swift`).
///
/// Not thread-safe; `BlockMatchingActor` owns one instance per region and
/// runs every pass on itself. Each pass uses a fresh `ModelContext`, so a
/// 100,000-fix rebuild does not stay registered after it saves.
///
/// One store serves one region (#249): it reads and writes only that
/// region's rows of the region-keyed tables, of each mode the region has
/// (#251: walking, and driving where an area drives), keys days in its zone
/// and counts its areas. A pass over several regions plans and saves once
/// for all of them (`WalkedBlockStore+Pass.swift`); each store stages its
/// region's step (`stage`). Before anything else it reads, a store moves
/// the rows written before regions into the tables, once, as New York
/// City's (`copyLegacyRowsIfNeeded`), whichever region's store it is.
nonisolated final class WalkedBlockStore {
    /// History is read oldest first in pages of this many fixes (eng R4).
    static let pageSize = 5_000
    /// The per-day rows' version (#170): a store whose state is behind it
    /// backfills them once. A fix that changes how day rows are derived
    /// bumps it to rebuild them from `WalkedPoint`. 2: street meters and
    /// standing still (#192).
    static let dayIndexVersion = 2

    let container: ModelContainer
    let grid: StreetGrid
    /// The region `grid` is for: its rows, zone and areas.
    let region: Region
    /// The blocks a walk may snap to (#251 eng A1): street blocks of the
    /// region's walking areas.
    let walkingFilter: SegmentFilter
    /// The blocks a drive may snap to (#251 eng A1, A5); `nil` for a region
    /// with no driving area, which forms no driven leg and writes no mode 1
    /// row. There is no store-wide mode (eng A14): every read and write
    /// names its mode.
    let driving: BlockMatcher.DrivingFilters?
    /// The modes this store writes, in `TravelMode` order.
    let modes: [TravelMode]
    /// The clock `WalkedEstimate` reads (tests pin it).
    let now: @Sendable () -> Date
    /// The saved day rows of each mode, loaded once for the first
    /// `history(mode:)` and kept current from each saved pass's day delta
    /// from then on (eng A3); `nil` until then.
    var days: [TravelMode: WalkedDayRows]?
    /// Each walk day's metres, for milestones (`walkedDayMeters`, #280).
    var dayMeters: [WalkedDayKey: Double]?
    /// Whether the saved day rows are at `dayIndexVersion`; `nil` until read.
    var isDayIndexCurrent: Bool?
    /// The history of each mode's `days`, until they change.
    var cachedHistory: [TravelMode: WalkedHistory] = [:]
    /// Advanced whenever the day rows held in memory change.
    var historyVersion = 0
    /// Backfill passes saved so far (tests: a 1.0.0 store backfills once).
    private(set) var backfillCount = 0
    /// The saved masks, read in full once for the first `summary()` and
    /// mirrored after every successful save from then on, per mode; `nil`
    /// until then. A pass never reads it: an incremental pass merges into
    /// the rows it fetches, so its cost follows its fixes, not the walked
    /// history (#113 item 4).
    private var masks: [TravelMode: [UInt32: UInt16]]?
    /// The summary of `masks`, until they change.
    private var cachedSummary: WalkedSummary?
    /// The last summary handed out, which the next one reconciles with.
    private var lastSummary = WalkedSummary.empty
    /// Full rebuilds saved so far (for tests: a stamp change rebuilds once);
    /// a rebuild of some days counts too.
    private(set) var rebuildCount = 0
    /// The days of each rebuild of some days saved so far (#251 PR B2, tests).
    private(set) var scopedRebuilds: [Set<WalkedDayKey>] = []
    /// Each day-scoped save's size as counted before saving, kept or not:
    /// this region's new rows and evidence-plus-flip writes, and the last
    /// save's over every region (#251 PR B2, tests: the save bound).
    private(set) var scopedSaveSizes: [[Int]] = []

    func noteScopedSave(inserts: Int, writes: Int, totalInserts: Int, totalWrites: Int) {
        scopedSaveSizes.append([inserts, writes, totalInserts, totalWrites])
    }
    /// `RegionBlock` rows fetched so far (for tests: an incremental pass
    /// fetches only the rows of the blocks it touches).
    private(set) var blockRowsFetched = 0
    /// Whether the legacy rows are known to be moved (or there were none);
    /// set once a copy check finds nothing left or a copy saves.
    var hasCopiedLegacyRows = false
    /// Copies that saved rows (tests: a second launch writes nothing).
    var legacyCopyCount = 0
    /// Runs right before the copy's `save()` (tests make it throw).
    var beforeLegacyCopySave: () throws -> Void = {}
    /// Inserts per save of a chunked rebuild (#251 eng A7); tests lower it
    /// so a small history saves in several chunks.
    var rebuildChunkSize = WalkedBlockStore.rebuildChunkSize
    /// Fixes a history pass reads (and, past one page, saves) at a time
    /// (#251 PR B2); tests lower it so a small history takes several pages.
    var historyPageSize = WalkedBlockStore.pageSize

    init(
        container: ModelContainer,
        grid: StreetGrid,
        region: Region,
        now: @escaping @Sendable () -> Date = { AppClock.now() }
    ) {
        precondition(grid.regionID == region.id, "grid of region \(grid.regionID) for region \(region.id)")
        self.container = container
        self.grid = grid
        self.region = region
        walkingFilter = .walking(in: region)
        driving = BlockMatcher.DrivingFilters(region: region)
        modes = driving == nil ? [.walking] : [.walking, .driving]
        self.now = now
    }

    /// What one region's step staged, mirrored in memory once the pass saves.
    struct Staged {
        let kind: WalkedPassKind
        /// A rebuild of these days only (#251 PR B2): the masks it wrote
        /// are a patch, not every mask.
        var scope: Set<WalkedDayKey>?
        var isScoped: Bool { scope != nil }
        let masks: [TravelMode: MaskWrite]
        let days: [TravelMode: DayWrite]
        let estimatedThroughDay: WalkedDayKey?
    }

    /// This region's share of `plan` (#249 A2, A11; #251 eng A2): the legs
    /// of the plan's one history-ordered stream whose two fixes are both in
    /// this region's bounds, walked and driven. A rebuild step forms legs
    /// over the whole stream, so it selects its fixes by bounds, never by
    /// `isMatched`. Legs end before `plan.legEndLimit` (eng A4).
    func match(_ step: RegionStep, of plan: Plan, activity: VehicleActivity) -> BlockMatcher.MatchResult {
        BlockMatcher.matchByDay(
            plan.snapshots,
            grid: grid,
            activity: activity,
            firstLegEnd: step.firstLegEnd,
            legEndLimit: plan.legEndLimit,
            timeZone: region.timeZone,
            inRegion: plan.snapshots.map { region.bounds.contains($0.coordinate) },
            filter: walkingFilter,
            driving: driving
        )
    }

    /// Stages `result`, this region's share of `plan`, in this region's
    /// rows of every mode it has, and its state. A rebuild whose rows
    /// `writeChunkedRebuild` already saved (`chunked`) stages its state only.
    func stage(
        _ step: RegionStep,
        result: BlockMatcher.MatchResult,
        of plan: Plan,
        evidence: [UUID: RideEvidence],
        chunked: ChunkedRebuild? = nil
    ) throws -> Staged {
        // Rebuilds and backfills re-derive old days (eng E2) from this
        // region's fixes; an incremental step leaves the saved value alone.
        let mine = plan.snapshots.filter { region.bounds.contains($0.coordinate) }
        let estimated = estimatedThroughDay(step, points: mine, found: evidence)
        return try stage(step, result: result, estimated: estimated, chunked: chunked, in: plan.context)
    }

    /// `stage` with the estimate already worked out (a history pass works
    /// it out as it reads, #251 PR B2). A rebuild of some days
    /// (`step.days`) replaces those days' rows and patches the masks they
    /// touch (`writeDayScoped`).
    func stage(
        _ step: RegionStep,
        result: BlockMatcher.MatchResult,
        estimated: WalkedDayKey?,
        chunked: ChunkedRebuild?,
        in context: ModelContext
    ) throws -> Staged {
        var masks: [TravelMode: MaskWrite] = chunked?.masks ?? [:]
        var days: [TravelMode: DayWrite] = chunked?.days ?? [:]
        if chunked == nil {
            for mode in modes {
                if step.kind == .rebuild, let scope = step.days {
                    (masks[mode], days[mode]) = try writeDayScoped(result[mode], days: scope, mode: mode, in: context)
                    continue
                }
                masks[mode] = switch step.kind {
                case .rebuild: try writeRebuild(result[mode].masks, mode: mode, in: context)
                case .incremental: try writeIncrement(result[mode].masks, mode: mode, in: context)
                case .backfill: .merged([:]) // The totals stay as saved (eng A1).
                }
                days[mode] = try stageDays(step.kind, result[mode].days, mode: mode, in: context)
            }
        }
        try stageState(step.kind, estimatedThroughDay: estimated, in: context)
        return Staged(
            kind: step.kind, scope: step.days, masks: masks, days: days, estimatedThroughDay: estimated
        )
    }

    /// Mirrors a saved step in memory.
    func didSave(_ staged: Staged) {
        if staged.kind == .rebuild { rebuildCount += 1 }
        if let scope = staged.scope { scopedRebuilds.append(scope) }
        if staged.kind == .backfill { backfillCount += 1 }
        // A rebuild replaces every mode's masks: known in full from here on.
        if staged.kind == .rebuild, !staged.isScoped, masks == nil { masks = [:] }
        for (mode, written) in staged.masks {
            didSave(written, mode: mode)
        }
        didSave(staged.days, estimatedThroughDay: staged.estimatedThroughDay)
    }

    /// Mirrors a saved pass's masks of `mode` in memory (once they are
    /// loaded; before that the next `summary()` reads them from disk).
    private func didSave(_ written: MaskWrite, mode: TravelMode) {
        switch written {
        case .replaced(let all):
            if all != masks?[mode] { cachedSummary = nil }
            masks?[mode] = all
        case .merged(let changed):
            guard !changed.isEmpty else { break }
            cachedSummary = nil
            masks?[mode, default: [:]].merge(changed) { $1 }
        case let .patched(changed, removed):
            guard !changed.isEmpty || !removed.isEmpty else { break }
            cachedSummary = nil
            masks?[mode, default: [:]].merge(changed) { $1 }
            for id in removed { masks?[mode]?[id] = nil }
        }
    }

    /// What a pass staged, applied to `masks` only once it saves.
    enum MaskWrite {
        /// Every mask (a rebuild).
        case replaced([UInt32: UInt16])
        /// The masks whose value changed, merged values (an incremental pass).
        case merged([UInt32: UInt16])
        /// The masks a rebuild of some days set and removed (#251 PR B2).
        case patched(changed: [UInt32: UInt16], removed: Set<UInt32>)
    }

    /// Replaces every mask with `delta`. Rows are updated in place or
    /// deleted, never deleted and re-inserted under the same unique id in
    /// one save.
    private func writeRebuild(
        _ delta: [UInt32: UInt16],
        mode: TravelMode,
        in context: ModelContext
    ) throws -> MaskWrite {
        var remaining = delta
        let rows = try fetchBlocks(context, mode: mode)
        blockRowsFetched += rows.count
        for block in rows {
            if let mask = remaining.removeValue(forKey: block.physicalID) {
                if block.mask != mask { block.mask = mask }
            } else {
                context.delete(block)
            }
        }
        for (physicalID, mask) in remaining {
            context.insert(RegionBlock(region: region.id, mode: mode, physicalID: physicalID, mask: mask))
        }
        return .replaced(delta)
    }

    /// ORs `delta` into the saved masks. Fetches only the rows of the
    /// blocks `delta` touches (the merge base is what is on disk, never a
    /// copy that might be stale), writes only rows that change, and returns
    /// those.
    private func writeIncrement(
        _ delta: [UInt32: UInt16],
        mode: TravelMode,
        in context: ModelContext
    ) throws -> MaskWrite {
        guard !delta.isEmpty else { return .merged([:]) }
        var remaining = delta
        let keys = delta.keys.map(Int.init)
        let regionID = region.id
        let modeValue = mode.rawValue
        let rows = try context.fetch(FetchDescriptor<RegionBlock>(predicate: #Predicate {
            $0.region == regionID && $0.mode == modeValue && keys.contains($0.storedPhysicalID)
        }))
        blockRowsFetched += rows.count
        var changed: [UInt32: UInt16] = [:]
        for block in rows {
            guard let bits = remaining.removeValue(forKey: block.physicalID) else { continue }
            let merged = block.mask | bits
            if merged != block.mask {
                block.mask = merged
                changed[block.physicalID] = merged
            }
        }
        for (physicalID, mask) in remaining {
            context.insert(RegionBlock(region: region.id, mode: mode, physicalID: physicalID, mask: mask))
            changed[physicalID] = mask
        }
        return .merged(changed)
    }

    /// The saved masks as walked blocks, counts and runs. Built once per
    /// mask change and reconciled with the last one here, off the main
    /// actor: unchanged runs keep their `MKPolyline` objects and the same
    /// `runsVersion`, so a catch-up that found nothing new costs the view
    /// model an integer compare and the map nothing.
    func summary() throws -> WalkedSummary {
        if let cachedSummary { return cachedSummary }
        let loaded = try loadMasks()
        let fresh = WalkedSummary(
            masks: loaded[.walking] ?? [:],
            driven: loaded[.driving] ?? [:],
            grid: grid,
            region: region
        ).reconciled(with: lastSummary)
        cachedSummary = fresh
        lastSummary = fresh
        return fresh
    }

    /// Deletes every mask and the stamp (Clear History). Raw history is the
    /// caller's: it deletes `WalkedPoint`s up to the tap itself (eng R9).
    func clear() throws {
        try Self.clearCache(in: container)
        didClear()
    }

    /// Clear History in memory, for a store whose rows another region's
    /// `clear()` deleted (one save clears every region, #249).
    func didClear() {
        masks = Dictionary(uniqueKeysWithValues: modes.map { ($0, [UInt32: UInt16]()) })
        cachedSummary = nil
        hasCopiedLegacyRows = true
        clearDays()
    }

    // MARK: Helpers

    /// Stages `evidence` on the rows it names. Evidence already known is
    /// never overwritten: it was read while CoreMotion still remembered the
    /// leg, and a late fix that splits the leg leaves it true (#170).
    static func saveEvidence(_ evidence: [UUID: RideEvidence], on rows: [WalkedPoint]) {
        guard !evidence.isEmpty else { return }
        for point in rows where point.ride == .unknown {
            if let known = evidence[point.id] { point.ride = known }
        }
    }

    /// The saved masks of every mode this store writes. A region with no
    /// match state reads as empty (#251 eng A7): rows without a state are
    /// what an interrupted chunked rebuild leaves, never a result to show.
    func loadMasks() throws -> [TravelMode: [UInt32: UInt16]] {
        if let masks { return masks }
        try copyLegacyRowsIfNeeded()
        let context = Self.makeContext(container)
        var loaded = Dictionary(uniqueKeysWithValues: modes.map { ($0, [UInt32: UInt16]()) })
        if try fetchState(context) != nil {
            for mode in modes {
                let rows = try fetchBlocks(context, mode: mode)
                blockRowsFetched += rows.count
                for block in rows {
                    loaded[mode, default: [:]][block.physicalID] = block.mask
                }
            }
        }
        masks = loaded
        return loaded
    }
}
