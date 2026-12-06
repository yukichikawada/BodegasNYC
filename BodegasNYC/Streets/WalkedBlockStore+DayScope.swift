import Foundation
import SwiftData

// A rebuild of some walk days only (#251 PR B2, eng E3): the days a late fix
// can change. Their day rows are replaced with the days' legs matched anew;
// each block those days touch (before or after) gets the mask a whole
// rebuild would give it, the OR of its masks over every day; the state gets
// the estimate a whole rebuild would record. Every other row stays as saved,
// which equals a whole rebuild's as long as the saved rows are what one pass
// over history gives (the batching equivalence the incremental passes keep,
// #108, #256, eng A4).
nonisolated extension WalkedBlockStore {
    /// Replaces `days`' rows of `mode` with `result` (their legs alone) and
    /// brings the masks of the blocks they touch to the OR over every day.
    /// A block whose bits in these days only grew gets its saved mask ORed
    /// with them (the saved mask already holds every other day's bits); one
    /// that lost a bit is recomputed from its other days' rows.
    func writeDayScoped(
        _ result: BlockMatcher.ModeResult,
        days: Set<WalkedDayKey>,
        mode: TravelMode,
        in context: ModelContext
    ) throws -> (MaskWrite, DayWrite) {
        let dayValues = days.map(\.value)
        var remaining = result.days.mapValues(\.masks)
        var before: [UInt32: UInt16] = [:]
        for row in try fetchDayBlocks(context, mode: mode, days: dayValues) {
            before[row.physicalID, default: 0] |= row.mask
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
        var meters = result.days.mapValues(\.meters)
        for row in try fetchDays(context, mode: mode, days: dayValues) {
            if let value = meters.removeValue(forKey: row.dayKey) {
                if row.meters != value { row.meters = value }
            } else {
                context.delete(row)
            }
        }
        for (day, value) in meters {
            context.insert(RegionDay(region: region.id, mode: mode, day: day, meters: value))
        }
        var after: [UInt32: UInt16] = [:]
        for delta in result.days.values {
            after.merge(delta.masks) { $0 | $1 }
        }
        let masks = try scopedMasks(before: before, after: after, days: days, mode: mode, in: context)
        return (masks, .replacedDays(days, result.days))
    }

    /// The masks of the blocks `days` touch, before (`before`, their saved
    /// bits in those days) and after (`after`), written as a whole rebuild
    /// would leave them.
    private func scopedMasks(
        before: [UInt32: UInt16],
        after: [UInt32: UInt16],
        days: Set<WalkedDayKey>,
        mode: TravelMode,
        in context: ModelContext
    ) throws -> MaskWrite {
        let touched = Set(before.keys).union(after.keys)
        guard !touched.isEmpty else { return .patched(changed: [:], removed: []) }
        let regionID = region.id, modeValue = mode.rawValue
        let lost = touched.filter { (before[$0] ?? 0) & ~(after[$0] ?? 0) != 0 }
        // Blocks that lost a bit: the OR of their other days' saved rows.
        var others: [UInt32: UInt16] = [:]
        for batch in Self.batches(of: lost.map(Int.init)) {
            for row in try context.fetch(FetchDescriptor<RegionDayBlock>(predicate: #Predicate {
                $0.region == regionID && $0.mode == modeValue && batch.contains($0.storedPhysicalID)
            })) where !days.contains(row.dayKey) {
                others[row.physicalID, default: 0] |= row.mask
            }
        }
        var changed: [UInt32: UInt16] = [:]
        var removed: Set<UInt32> = []
        var missing = touched
        for batch in Self.batches(of: touched.map(Int.init)) {
            for block in try context.fetch(FetchDescriptor<RegionBlock>(predicate: #Predicate {
                $0.region == regionID && $0.mode == modeValue && batch.contains($0.storedPhysicalID)
            })) {
                let id = block.physicalID
                missing.remove(id)
                let mask = lost.contains(id) ? (others[id] ?? 0) | (after[id] ?? 0) : block.mask | (after[id] ?? 0)
                if mask == 0 {
                    context.delete(block)
                    removed.insert(id)
                } else if mask != block.mask {
                    block.mask = mask
                    changed[id] = mask
                }
            }
        }
        for id in missing {
            // No saved mask: the block has no other day (or the rows are not a rebuild's); its days' bits.
            let mask = (others[id] ?? 0) | (after[id] ?? 0)
            guard mask != 0 else { continue }
            context.insert(RegionBlock(region: region.id, mode: mode, physicalID: id, mask: mask))
            changed[id] = mask
        }
        return .patched(changed: changed, removed: removed)
    }

    /// The rows `writeDayScoped` would insert for `result`: its day block
    /// rows, day rows and block masks that have no saved row yet.
    func scopedInserts(
        _ result: BlockMatcher.ModeResult,
        days: Set<WalkedDayKey>,
        mode: TravelMode,
        in context: ModelContext
    ) throws -> Int {
        let dayValues = days.map(\.value)
        struct Key: Hashable { let day: Int, id: UInt32 }
        let savedDayBlocks = Set(try fetchDayBlocks(context, mode: mode, days: dayValues).map {
            Key(day: $0.day, id: $0.physicalID)
        })
        let savedDays = Set(try fetchDays(context, mode: mode, days: dayValues).map(\.day))
        var count = 0
        var touched = Set<UInt32>()
        for (day, delta) in result.days {
            if !savedDays.contains(day.value) { count += 1 }
            for id in delta.masks.keys {
                touched.insert(id)
                if !savedDayBlocks.contains(Key(day: day.value, id: id)) { count += 1 }
            }
        }
        let regionID = region.id, modeValue = mode.rawValue
        var saved = 0
        for batch in Self.batches(of: touched.map(Int.init)) {
            saved += try context.fetchCount(FetchDescriptor<RegionBlock>(predicate: #Predicate {
                $0.region == regionID && $0.mode == modeValue && batch.contains($0.storedPhysicalID)
            }))
        }
        return count + touched.count - saved
    }

    static func batches(of ids: [Int], size: Int = 1_000) -> [[Int]] {
        stride(from: 0, to: ids.count, by: size).map { Array(ids[$0 ..< min($0 + size, ids.count)]) }
    }

    /// The estimate a whole rebuild of this region would record
    /// (`WalkedEstimate.throughDay` over the region's fixes), read from the
    /// store instead of all history: the newer of its newest imported fix
    /// and its newest unknown fix older than `cutoff` with no evidence
    /// `found` by this pass, neither being its first fix.
    func scopedEstimate(found: [UUID: RideEvidence], cutoff: Date, in context: ModelContext) throws -> WalkedDayKey? {
        let bounds = region.bounds
        let south = bounds.minLatitude, north = bounds.maxLatitude
        let west = bounds.minLongitude, east = bounds.maxLongitude
        let imported = RideEvidence.imported.rawValue, unknown = RideEvidence.unknown.rawValue
        let firstFix = try Self.extreme(newest: false, in: context, accept: { _ in true }, predicate: {
            #Predicate<WalkedPoint> {
                $0.latitude >= south && $0.latitude <= north && $0.longitude >= west && $0.longitude <= east
            }
        })
        guard let firstFix else { return nil }
        let newestImported = try Self.extreme(newest: true, in: context, accept: { $0.id != firstFix.id }, predicate: {
            #Predicate<WalkedPoint> {
                $0.storedRide == imported
                    && $0.latitude >= south && $0.latitude <= north && $0.longitude >= west && $0.longitude <= east
            }
        })
        let newestUnknown = try Self.extreme(
            newest: true, in: context, accept: { $0.id != firstFix.id && found[$0.id] == nil }, predicate: {
            #Predicate<WalkedPoint> {
                $0.storedRide == unknown && $0.recordedAt < cutoff
                    && $0.latitude >= south && $0.latitude <= north && $0.longitude >= west && $0.longitude <= east
            }
        })
        let newest = [newestImported, newestUnknown].compactMap { $0 }.max(by: WalkedPointSnapshot.sortsBefore)
        return newest.map { WalkedDayKey(date: $0.recordedAt, in: region.timeZone) }
    }

    /// The newest (or oldest) fix in history order that `predicate` and
    /// `accept` both admit, read a timestamp at a time from that end.
    private static func extreme(
        newest: Bool,
        in context: ModelContext,
        accept: (WalkedPointSnapshot) -> Bool,
        predicate: () -> Predicate<WalkedPoint>
    ) throws -> WalkedPointSnapshot? {
        var descriptor = FetchDescriptor<WalkedPoint>(
            predicate: predicate(), sortBy: [SortDescriptor(\.recordedAt, order: newest ? .reverse : .forward)]
        )
        var limit = 256
        var offset = 0
        while true {
            descriptor.fetchLimit = limit
            descriptor.fetchOffset = offset
            let page = try context.fetch(descriptor)
            let isLast = page.count < limit
            // Whole timestamps only, unless the page is the last one.
            let complete = isLast ? page : page.filter { $0.recordedAt != page.last?.recordedAt }
            if complete.isEmpty, !isLast {
                limit *= 2 // One timestamp fills the page.
                continue
            }
            let fixes = ordered(complete)
            if let hit = newest ? fixes.last(where: accept) : fixes.first(where: accept) { return hit }
            if isLast { return nil }
            offset += complete.count
        }
    }
}
