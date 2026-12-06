import Foundation
import SwiftData

// The store's rows (#249 E1): fetches scoped to its region and a mode each
// caller names (#251 eng A14), Clear
// History's delete, and the one-time copy of the rows written before
// regions.
nonisolated extension WalkedBlockStore {
    /// Deletes the masks, the day rows (#170) and the stamp of every region
    /// and mode, and any legacy rows the copy has not moved yet, in one save.
    static func clearCache(in container: ModelContainer) throws {
        let context = makeContext(container)
        try deleteAll(RegionBlock.self, in: context)
        try deleteAll(RegionDayBlock.self, in: context)
        try deleteAll(RegionDay.self, in: context)
        try deleteAll(RegionMatchState.self, in: context)
        try deleteLegacyRows(in: context)
        try context.save()
    }

    /// Stages a delete of every `model` row, one object at a time (a batch
    /// delete would commit apart from the rest of the save).
    static func deleteAll<Row: PersistentModel>(_ model: Row.Type, in context: ModelContext) throws {
        for row in try context.fetch(FetchDescriptor<Row>()) {
            context.delete(row)
        }
    }

    /// This region's masks of `mode`.
    func fetchBlocks(_ context: ModelContext, mode: TravelMode) throws -> [RegionBlock] {
        let regionID = region.id
        let modeValue = mode.rawValue
        return try context.fetch(FetchDescriptor<RegionBlock>(predicate: #Predicate {
            $0.region == regionID && $0.mode == modeValue
        }))
    }

    /// This region's day masks of `mode`, of every day or of `touched` only.
    func fetchDayBlocks(
        _ context: ModelContext,
        mode: TravelMode,
        days touched: [Int]? = nil
    ) throws -> [RegionDayBlock] {
        let regionID = region.id
        let modeValue = mode.rawValue
        if let touched {
            return try context.fetch(FetchDescriptor<RegionDayBlock>(predicate: #Predicate {
                $0.region == regionID && $0.mode == modeValue && touched.contains($0.day)
            }))
        }
        return try context.fetch(FetchDescriptor<RegionDayBlock>(predicate: #Predicate {
            $0.region == regionID && $0.mode == modeValue
        }))
    }

    /// This region's day distances of `mode`, of every day or of `touched`
    /// only.
    func fetchDays(_ context: ModelContext, mode: TravelMode, days touched: [Int]? = nil) throws -> [RegionDay] {
        let regionID = region.id
        let modeValue = mode.rawValue
        if let touched {
            return try context.fetch(FetchDescriptor<RegionDay>(predicate: #Predicate {
                $0.region == regionID && $0.mode == modeValue && touched.contains($0.day)
            }))
        }
        return try context.fetch(FetchDescriptor<RegionDay>(predicate: #Predicate {
            $0.region == regionID && $0.mode == modeValue
        }))
    }

    /// This region's match state, if it has one.
    func fetchState(_ context: ModelContext) throws -> RegionMatchState? {
        let regionID = region.id
        var descriptor = FetchDescriptor<RegionMatchState>(predicate: #Predicate { $0.region == regionID })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

// MARK: - The one-time copy (#249 E1, A15)

nonisolated extension WalkedBlockStore {
    /// How many legacy rows a copy moved, by model.
    struct LegacyCopy: Equatable, Sendable {
        var blocks = 0
        var dayBlocks = 0
        var days = 0
        var states = 0
    }

    /// Runs the copy until it has succeeded once in this process (or found
    /// nothing to move). A copy that throws leaves the flag down, so the
    /// next read tries again; until then the caller fails (`.failed`, the
    /// "couldn't be counted" line), never an empty count.
    func copyLegacyRowsIfNeeded() throws {
        guard !hasCopiedLegacyRows else { return }
        if try Self.copyLegacyRows(in: container, beforeSave: beforeLegacyCopySave) != nil {
            legacyCopyCount += 1
        }
        hasCopiedLegacyRows = true
    }

    /// Moves every row of the four legacy models into the region-keyed
    /// tables as region `RegionCatalog.legacyRegionID`, mode walking (dataset
    /// stamp, day index version and `estimatedThroughDay` as saved, so no
    /// rebuild or backfill follows from the copy itself), and deletes the
    /// legacy rows, all in one `save()`. `nil`, and nothing written, when
    /// there is no legacy row.
    ///
    /// Legacy rows are the truth for region 1: rows already in the new
    /// tables for it (only possible after a revert to an older build and
    /// back) are updated in place or deleted, never deleted and re-inserted
    /// under the same key in one save. Each delete is staged on this
    /// context, no batch delete, so a failed save rolls everything back.
    static func copyLegacyRows(in container: ModelContainer, beforeSave: () throws -> Void = {}) throws -> LegacyCopy? {
        let context = makeContext(container)
        let blocks = try context.fetch(FetchDescriptor<WalkedBlock>())
        let dayBlocks = try context.fetch(FetchDescriptor<WalkedDayBlock>())
        let days = try context.fetch(FetchDescriptor<WalkedDay>())
        let states = try context.fetch(FetchDescriptor<WalkedMatchState>())
        guard !(blocks.isEmpty && dayBlocks.isEmpty && days.isEmpty && states.isEmpty) else { return nil }
        let region = RegionCatalog.legacyRegionID
        let mode = TravelMode.walking.rawValue
        do {
            try copyBlocks(blocks, region: region, mode: mode, in: context)
            try copyDayBlocks(dayBlocks, region: region, mode: mode, in: context)
            try copyDays(days, region: region, mode: mode, in: context)
            try copyState(states.first, region: region, in: context)
            for row in blocks { context.delete(row) }
            for row in dayBlocks { context.delete(row) }
            for row in days { context.delete(row) }
            for row in states { context.delete(row) }
            try beforeSave()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return LegacyCopy(blocks: blocks.count, dayBlocks: dayBlocks.count, days: days.count, states: states.count)
    }

    /// Stages a delete of every legacy row (Clear History before the copy).
    static func deleteLegacyRows(in context: ModelContext) throws {
        try deleteAll(WalkedBlock.self, in: context)
        try deleteAll(WalkedDayBlock.self, in: context)
        try deleteAll(WalkedDay.self, in: context)
        try deleteAll(WalkedMatchState.self, in: context)
    }

    private static func copyBlocks(_ legacy: [WalkedBlock], region: Int, mode: Int, in context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<RegionBlock>(predicate: #Predicate {
            $0.region == region && $0.mode == mode
        }))
        var byID = Dictionary(existing.map { ($0.storedPhysicalID, $0) }, uniquingKeysWith: { first, _ in first })
        for old in legacy {
            if let row = byID.removeValue(forKey: old.storedPhysicalID) {
                if row.storedMask != old.storedMask { row.storedMask = old.storedMask }
            } else {
                let row = RegionBlock(region: region, mode: .walking, physicalID: old.physicalID, mask: old.mask)
                row.storedMask = old.storedMask
                context.insert(row)
            }
        }
        for stale in byID.values { context.delete(stale) }
    }

    private static func copyDayBlocks(
        _ legacy: [WalkedDayBlock], region: Int, mode: Int, in context: ModelContext
    ) throws {
        let existing = try context.fetch(FetchDescriptor<RegionDayBlock>(predicate: #Predicate {
            $0.region == region && $0.mode == mode
        }))
        struct Key: Hashable { let day: Int, id: Int }
        var byKey = Dictionary(
            existing.map { (Key(day: $0.day, id: $0.storedPhysicalID), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for old in legacy {
            if let row = byKey.removeValue(forKey: Key(day: old.day, id: old.storedPhysicalID)) {
                if row.storedMask != old.storedMask { row.storedMask = old.storedMask }
            } else {
                let row = RegionDayBlock(
                    region: region, mode: .walking, day: old.dayKey, physicalID: old.physicalID, mask: old.mask
                )
                row.storedMask = old.storedMask
                context.insert(row)
            }
        }
        for stale in byKey.values { context.delete(stale) }
    }

    private static func copyDays(_ legacy: [WalkedDay], region: Int, mode: Int, in context: ModelContext) throws {
        let existing = try context.fetch(FetchDescriptor<RegionDay>(predicate: #Predicate {
            $0.region == region && $0.mode == mode
        }))
        var byDay = Dictionary(existing.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        for old in legacy {
            if let row = byDay.removeValue(forKey: old.day) {
                if row.meters != old.meters { row.meters = old.meters }
            } else {
                context.insert(RegionDay(region: region, mode: .walking, day: old.dayKey, meters: old.meters))
            }
        }
        for stale in byDay.values { context.delete(stale) }
    }

    /// The legacy state as saved, or no state when there was none (an
    /// import had just deleted it: the next pass must still rebuild).
    private static func copyState(_ legacy: WalkedMatchState?, region: Int, in context: ModelContext) throws {
        let existing = try context.fetch(
            FetchDescriptor<RegionMatchState>(predicate: #Predicate { $0.region == region })
        )
        guard let legacy else {
            for stale in existing { context.delete(stale) }
            return
        }
        if let row = existing.first {
            row.datasetStamp = legacy.datasetStamp
            row.dayIndexVersion = legacy.dayIndexVersion
            row.estimatedThroughDay = legacy.estimatedThroughDay
            for stale in existing.dropFirst() { context.delete(stale) }
        } else {
            context.insert(RegionMatchState(
                region: region,
                datasetStamp: legacy.datasetStamp,
                dayIndexVersion: legacy.dayIndexVersion,
                estimatedThroughDay: legacy.estimatedThroughDay
            ))
        }
    }
}
