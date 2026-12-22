import Foundation
import SwiftData

/// The per-day rows as `WalkedBlockStore` holds them in memory (#170 eng A3).
nonisolated struct WalkedDayRows: Sendable, Equatable {
    var masks: [WalkedDayKey: [UInt32: UInt16]] = [:]
    var meters: [WalkedDayKey: Double] = [:]
    var estimatedThroughDay: WalkedDayKey?

    init(
        masks: [WalkedDayKey: [UInt32: UInt16]] = [:],
        meters: [WalkedDayKey: Double] = [:],
        estimatedThroughDay: WalkedDayKey? = nil
    ) {
        self.masks = masks
        self.meters = meters
        self.estimatedThroughDay = estimatedThroughDay
    }

    init(_ days: [WalkedDayKey: BlockMatcher.DayDelta], estimatedThroughDay: WalkedDayKey?) {
        for (day, delta) in days {
            if !delta.masks.isEmpty { masks[day] = delta.masks }
            meters[day] = delta.meters
        }
        self.estimatedThroughDay = estimatedThroughDay
    }

    /// A rebuild of `scope`'s days: their rows become `rows`, and the
    /// estimate the rebuild recorded.
    mutating func replace(
        _ scope: Set<WalkedDayKey>,
        with rows: [WalkedDayKey: BlockMatcher.DayDelta],
        estimatedThroughDay: WalkedDayKey?
    ) {
        for day in scope {
            masks[day] = nil
            meters[day] = nil
        }
        for (day, delta) in rows {
            if !delta.masks.isEmpty { masks[day] = delta.masks }
            meters[day] = delta.meters
        }
        self.estimatedThroughDay = estimatedThroughDay
    }

    /// An incremental pass's delta: masks ORed, meters added.
    mutating func merge(_ days: [WalkedDayKey: BlockMatcher.DayDelta]) {
        for (day, delta) in days {
            if !delta.masks.isEmpty { masks[day, default: [:]].merge(delta.masks) { $0 | $1 } }
            meters[day, default: 0] += delta.meters
        }
    }
}

// Day rows (#170): written in the pass's one `save()` beside the masks, and
// read back as `WalkedHistory` for Your Walks.
nonisolated extension WalkedBlockStore {
    /// What a pass staged in the day rows, applied in memory once it saves.
    enum DayWrite {
        /// Every day row (a rebuild or backfill).
        case replaced([WalkedDayKey: BlockMatcher.DayDelta])
        /// An incremental pass's per-day delta.
        case merged([WalkedDayKey: BlockMatcher.DayDelta])
        /// A rebuild of some days (#251 PR B2): those days' rows, every
        /// other day as it was.
        case replacedDays(Set<WalkedDayKey>, [WalkedDayKey: BlockMatcher.DayDelta])
    }

    /// Stages a pass's day rows: a rebuild replaces them, an incremental
    /// pass merges into them, and a backfill replaces them clamped to the
    /// saved masks (eng A1).
    func stageDays(
        _ kind: WalkedPassKind,
        _ days: [WalkedDayKey: BlockMatcher.DayDelta],
        mode: TravelMode,
        in context: ModelContext
    ) throws -> DayWrite {
        switch kind {
        case .rebuild: try writeDays(replacingWith: days, mode: mode, in: context)
        case .incremental: try writeDayIncrement(days, mode: mode, in: context)
        case .backfill:
            try writeDays(replacingWith: clampedToSavedMasks(days, mode: mode, in: context), mode: mode, in: context)
        }
    }

    /// The estimate a step records (eng E2): none for an incremental step,
    /// which leaves the saved value alone; a rebuild judges by CoreMotion's
    /// 7 days, a backfill (no CoreMotion) by every unknown leg, unless it
    /// re-derives day rows that already existed: then the saved estimate
    /// stands (#192 eng E4). `points` are this region's fixes in history
    /// order (#249): a day elsewhere never moves this region's estimate.
    func estimatedThroughDay(
        _ step: RegionStep,
        points: [WalkedPointSnapshot],
        found evidence: [UUID: RideEvidence]
    ) -> WalkedDayKey? {
        guard step.kind != .incremental else { return nil }
        if step.kind == .backfill, step.keepsSavedEstimate { return step.savedEstimate }
        return WalkedEstimate.throughDay(
            points,
            found: evidence,
            now: now(),
            window: WalkedEstimate.askableWindow(for: step.kind),
            in: region.timeZone
        )
    }

    /// Stages the match state: the saved stamp (`savedStamp`), and after a
    /// rebuild or backfill the day index version and the estimate (eng E2).
    func stageState(_ kind: WalkedPassKind, estimatedThroughDay: WalkedDayKey?, in context: ModelContext) throws {
        let state = try fetchState(context) ?? {
            let inserted = RegionMatchState(
                region: region.id, datasetStamp: savedStamp, dayIndexVersion: 0, estimatedThroughDay: nil
            )
            context.insert(inserted)
            return inserted
        }()
        state.datasetStamp = savedStamp
        guard kind != .incremental else { return }
        state.dayIndexVersion = Self.dayIndexVersion
        state.estimatedThroughDay = estimatedThroughDay?.value
    }

    /// Replaces every day row with `days`, updating rows in place or
    /// deleting them, never deleting and re-inserting one key in one save.
    func writeDays(
        replacingWith days: [WalkedDayKey: BlockMatcher.DayDelta],
        mode: TravelMode,
        in context: ModelContext
    ) throws -> DayWrite {
        var remaining = days.mapValues(\.masks)
        for row in try fetchDayBlocks(context, mode: mode) {
            if let mask = remaining[row.dayKey]?.removeValue(forKey: row.physicalID) {
                if row.mask != mask { row.mask = mask }
            } else {
                context.delete(row)
            }
        }
        for (day, masks) in remaining {
            for (physicalID, mask) in masks {
                context.insert(
                    RegionDayBlock(region: region.id, mode: mode, day: day, physicalID: physicalID, mask: mask)
                )
            }
        }
        var meters = days.mapValues(\.meters)
        for row in try fetchDays(context, mode: mode) {
            if let value = meters.removeValue(forKey: row.dayKey) {
                if row.meters != value { row.meters = value }
            } else {
                context.delete(row)
            }
        }
        for (day, value) in meters {
            context.insert(RegionDay(region: region.id, mode: mode, day: day, meters: value))
        }
        return .replaced(days)
    }

    /// ORs an incremental pass's day masks into the rows of the days it
    /// touches (usually one) and adds its meters. Fetches only those days.
    func writeDayIncrement(
        _ days: [WalkedDayKey: BlockMatcher.DayDelta],
        mode: TravelMode,
        in context: ModelContext
    ) throws -> DayWrite {
        guard !days.isEmpty else { return .merged([:]) }
        let touched = days.keys.map(\.value)
        var remaining = days.mapValues(\.masks)
        let rows = try fetchDayBlocks(context, mode: mode, days: touched)
        for row in rows {
            guard let bits = remaining[row.dayKey]?.removeValue(forKey: row.physicalID) else { continue }
            let merged = row.mask | bits
            if merged != row.mask { row.mask = merged }
        }
        for (day, masks) in remaining {
            for (physicalID, mask) in masks {
                context.insert(
                    RegionDayBlock(region: region.id, mode: mode, day: day, physicalID: physicalID, mask: mask)
                )
            }
        }
        var meters = days.mapValues(\.meters)
        for row in try fetchDays(context, mode: mode, days: touched) {
            if let added = meters.removeValue(forKey: row.dayKey) { row.meters += added }
        }
        for (day, value) in meters {
            context.insert(RegionDay(region: region.id, mode: mode, day: day, meters: value))
        }
        return .merged(days)
    }

    /// The backfill's clamp (eng A1): each day mask ANDed with its block's
    /// saved mask, so no day row claims a tenth the totals do not, and the
    /// totals stay byte for byte what they were. A day left with no bits
    /// keeps its distance.
    func clampedToSavedMasks(
        _ days: [WalkedDayKey: BlockMatcher.DayDelta],
        mode: TravelMode,
        in context: ModelContext
    ) throws -> [WalkedDayKey: BlockMatcher.DayDelta] {
        var saved: [UInt32: UInt16] = [:]
        for block in try fetchBlocks(context, mode: mode) {
            saved[block.physicalID] = block.mask
        }
        return days.mapValues { delta in
            var clamped = delta
            clamped.masks = [:]
            for (physicalID, mask) in delta.masks {
                let kept = mask & (saved[physicalID] ?? 0)
                if kept != 0 { clamped.masks[physicalID] = kept }
            }
            return clamped
        }
    }

    /// Mirrors a saved pass's day rows of each mode in memory. A rebuild or
    /// backfill replaces them (and the estimate); an incremental pass
    /// merges its delta. `historyVersion` advances when anything changed.
    func didSave(_ writes: [TravelMode: DayWrite], estimatedThroughDay: WalkedDayKey?) {
        mirrorDayMeters(writes[.walking])
        var changed = false
        for (mode, write) in writes.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            switch write {
            case .replaced(let all):
                if days == nil { days = [:] }
                days?[mode] = WalkedDayRows(all, estimatedThroughDay: estimatedThroughDay)
                isDayIndexCurrent = true
                changed = true
            case .merged(let delta):
                guard !delta.isEmpty else { continue }
                days?[mode, default: WalkedDayRows()].merge(delta)
                changed = true
            case let .replacedDays(scope, rows):
                // Mirrored only once the day rows are read (else the next read has them).
                guard days != nil else { continue }
                days?[mode, default: WalkedDayRows()]
                    .replace(scope, with: rows, estimatedThroughDay: estimatedThroughDay)
                changed = true
            }
        }
        guard changed else { return }
        historyVersion += 1
        cachedHistory = [:]
    }

    /// Clear History: no day rows, and the index counts as current (an
    /// empty store has nothing to backfill).
    func clearDays() {
        days = Dictionary(uniqueKeysWithValues: modes.map { ($0, WalkedDayRows()) })
        dayMeters = [:]
        isDayIndexCurrent = true
        historyVersion += 1
        cachedHistory = [:]
    }

    /// The days of `mode` (#251 eng A14: every reader names it; Your Walks,
    /// Rewind, the recap, Share a Walk, the Progress chart and the bars read
    /// `.walking`), or `nil` while the day rows are not at
    /// `dayIndexVersion` (a backfill that failed, eng A6). Reads every day
    /// row once, then stays current from each pass in memory. A mode the
    /// region does not have reads as no day.
    func history(mode: TravelMode) throws -> WalkedHistory? {
        if let kept = cachedHistory[mode] { return kept }
        if days == nil {
            guard let loaded = try loadDays() else { return nil }
            days = loaded
            historyVersion += 1
        }
        guard isDayIndexCurrent == true, let days else { return nil }
        let rows = days[mode] ?? WalkedDayRows()
        let built = WalkedHistory.build(
            dayMasks: rows.masks,
            dayMeters: rows.meters,
            grid: grid,
            estimatedThroughDay: rows.estimatedThroughDay,
            version: historyVersion
        )
        cachedHistory[mode] = built
        return built
    }

    /// The runs of `mode` of one day, for its map (eng A5).
    func dayRuns(_ day: WalkedDayKey, mode: TravelMode) throws -> [WalkedRun] {
        guard let summary = try history(mode: mode)?.summary(for: day) else { return [] }
        return WalkedOverlay.runs(walkedIDs: summary.walkedIDs, grid: grid)
    }

    /// Every mode's saved day rows.
    func loadDays() throws -> [TravelMode: WalkedDayRows]? {
        try copyLegacyRowsIfNeeded()
        let context = Self.makeContext(container)
        guard let state = try fetchState(context) else {
            // Nothing matched yet, just cleared, or a chunked rebuild that
            // did not finish (#251 eng A7): no rows to read.
            isDayIndexCurrent = true
            return Dictionary(uniqueKeysWithValues: modes.map { ($0, WalkedDayRows()) })
        }
        guard state.dayIndexVersion == Self.dayIndexVersion else {
            isDayIndexCurrent = false
            return nil
        }
        isDayIndexCurrent = true
        var all: [TravelMode: WalkedDayRows] = [:]
        for mode in modes {
            var rows = WalkedDayRows(estimatedThroughDay: state.estimatedThroughDay.map(WalkedDayKey.init(value:)))
            for row in try fetchDayBlocks(context, mode: mode) {
                rows.masks[row.dayKey, default: [:]][row.physicalID] = row.mask
            }
            for day in try fetchDays(context, mode: mode) {
                rows.meters[day.dayKey] = day.meters
            }
            all[mode] = rows
        }
        return all
    }
}
