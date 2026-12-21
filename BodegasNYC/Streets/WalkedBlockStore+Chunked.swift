import Foundation
import SwiftData

// A rebuild saved in chunks (#251 eng A7), the saved stamp with a matcher
// version (A6), and the incremental hold-back (A4).
//
// One SwiftData save inserting N rows into a table with a `#Unique` key costs
// about N squared (#255), while saves of 2,000 inserts cost the same however
// many rows the table holds (measured for #251 PR B: about 0.24 s per chunk
// from 0 to 200,000 rows on the simulator). So a rebuild with more rows than
// one chunk saves them in chunks before the pass's own save: its match state
// goes first, so an interruption anywhere leaves the region without a state
// and the next pass rebuilds it to the same rows; the pass's last save writes
// the state, the flips and every other region's step. A smaller rebuild, and
// every incremental pass, keeps the single save.
nonisolated extension WalkedBlockStore {
    /// Inserts per save in a chunked rebuild.
    static let rebuildChunkSize = 2_000
    /// The matcher version of a region with a driving area (A6): 1 from
    /// #251 PR B, 2 from #278 (a driven sample checks its leg's direction).
    /// A bump rebuilds such regions once, through the stamp.
    static let drivingMatcherVersion = 2

    /// The value saved in `RegionMatchState.datasetStamp` (A6): the street
    /// file's stamp, with the matcher version above its 32 bits. Version 0
    /// (no driving area: New York City) leaves the value the file's stamp,
    /// as every build before saved it, so such a region does not rebuild on
    /// update; a region with driving does, once.
    var savedStamp: Int {
        Int(grid.datasetStamp) | (driving == nil ? 0 : Self.drivingMatcherVersion << 32)
    }

    /// What a chunked rebuild saved, for the pass to mirror once it saves.
    struct ChunkedRebuild {
        let masks: [TravelMode: MaskWrite]
        let days: [TravelMode: DayWrite]
    }

    /// The rows a rebuild to `result` leaves in this region: every mode's
    /// blocks, day blocks and days.
    func rowCount(_ result: BlockMatcher.MatchResult) -> Int {
        modes.reduce(0) { total, mode in
            let days = result[mode].days
            return total + result[mode].masks.count + days.count + days.values.reduce(0) { $0 + $1.masks.count }
        }
    }

    /// A row a chunk inserts.
    private enum PendingRow {
        case block(TravelMode, UInt32, UInt16)
        case dayBlock(TravelMode, WalkedDayKey, UInt32, UInt16)
        case day(TravelMode, WalkedDayKey, Double)
    }

    /// Saves a rebuild of this region to `result`, before the pass's own
    /// save: first the match state's delete (from `context`, the pass's, so
    /// its later fetch finds none and inserts the new one), then the rows
    /// kept in place updated and the rest deleted, then the new rows in
    /// chunks of `chunkSize` inserts, each save from a context of its own so
    /// nothing stays registered. `seam` runs before each row save
    /// (`.rebuildChunk(0)` for the updates and deletes, then 1, 2, ...).
    func writeChunkedRebuild(
        _ result: BlockMatcher.MatchResult,
        in context: ModelContext,
        chunkSize: Int,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void
    ) throws -> ChunkedRebuild {
        if let state = try fetchState(context) {
            context.delete(state)
            try context.save()
        }
        let rows = Self.makeContext(container)
        var inserts: [PendingRow] = []
        for mode in modes {
            inserts += try stageInPlace(result[mode], mode: mode, in: rows)
        }
        try seam(.rebuildChunk(0))
        try rows.save()
        WalkedPassProfile.mark("rows: kept rows updated")
        var chunk = 1
        for start in stride(from: 0, to: inserts.count, by: max(1, chunkSize)) {
            // Each chunk's objects go when its save is done, not when the pass ends (#251 PR B2).
            try autoreleasepool {
                let chunkContext = Self.makeContext(container)
                for row in inserts[start ..< min(start + max(1, chunkSize), inserts.count)] {
                    switch row {
                    case let .block(mode, id, mask):
                        chunkContext.insert(RegionBlock(region: region.id, mode: mode, physicalID: id, mask: mask))
                    case let .dayBlock(mode, day, id, mask):
                        chunkContext.insert(
                            RegionDayBlock(region: region.id, mode: mode, day: day, physicalID: id, mask: mask)
                        )
                    case let .day(mode, day, meters):
                        chunkContext.insert(RegionDay(region: region.id, mode: mode, day: day, meters: meters))
                    }
                }
                try seam(.rebuildChunk(chunk))
                try chunkContext.save()
            }
            WalkedPassProfile.mark("rows: chunk save")
            chunk += 1
        }
        return ChunkedRebuild(
            masks: Dictionary(uniqueKeysWithValues: modes.map { ($0, MaskWrite.replaced(result[$0].masks)) }),
            days: Dictionary(uniqueKeysWithValues: modes.map { ($0, DayWrite.replaced(result[$0].days)) })
        )
    }

    /// Stages, in `context`, the updates and deletes that bring `mode`'s
    /// saved rows to `result` (a row that stays keeps its object), and
    /// returns the rows still to insert.
    private func stageInPlace(
        _ result: BlockMatcher.ModeResult,
        mode: TravelMode,
        in context: ModelContext
    ) throws -> [PendingRow] {
        var masks = result.masks
        for block in try fetchBlocks(context, mode: mode) {
            if let mask = masks.removeValue(forKey: block.physicalID) {
                if block.mask != mask { block.mask = mask }
            } else {
                context.delete(block)
            }
        }
        var dayMasks = result.days.mapValues(\.masks)
        for row in try fetchDayBlocks(context, mode: mode) {
            if let mask = dayMasks[row.dayKey]?.removeValue(forKey: row.physicalID) {
                if row.mask != mask { row.mask = mask }
            } else {
                context.delete(row)
            }
        }
        var meters = result.days.mapValues(\.meters)
        for row in try fetchDays(context, mode: mode) {
            if let value = meters.removeValue(forKey: row.dayKey) {
                if row.meters != value { row.meters = value }
            } else {
                context.delete(row)
            }
        }
        var inserts: [PendingRow] = masks.map { .block(mode, $0.key, $0.value) }
        for (day, byID) in dayMasks {
            inserts += byID.map { .dayBlock(mode, day, $0.key, $0.value) }
        }
        inserts += meters.map { .day(mode, $0.key, $0.value) }
        return inserts
    }

    /// Where a pass stops forming legs (A4): the first fix of the pass's new
    /// tail (`plan.holdableFrom` on) inside a region of `stores` with
    /// driving whose leg is marked walking and faster than 7 m/s, and whose
    /// late-start recovery the fixes read cannot settle yet: no automotive
    /// leg already recovers it, it ends within 120 s of the plan's newest
    /// fix, and no gap over 60 s lies between it and that fix. A later
    /// automotive leg could still make it driven, so it and every fix after
    /// it stay unmatched for the next pass to read again. Once recovered, or
    /// past the window, or cut off by a gap, it is settled and goes through.
    /// `nil` when nothing is held. Every kind of pass holds: a rebuild that
    /// flipped such a fix would leave it unrecoverable by the next pass.
    static func holdBack(_ plan: Plan, stores: [WalkedBlockStore], activity: VehicleActivity) -> Int? {
        let regions = stores.filter { $0.driving != nil }.map(\.region)
        let points = plan.snapshots
        guard !regions.isEmpty, let from = plan.holdableFrom, let newest = points.last,
              max(1, from) < points.count else { return nil }
        let rides = [RideEvidence.unknown] + (1 ..< points.count).map {
            BlockMatcher.effectiveRide(from: points[$0 - 1], to: points[$0], activity: activity)
        }
        let recovered = BlockMatcher.recoveredLegs(points, rides: rides)
        // Whether no gap over 60 s lies between the fix at an index and the newest.
        var unbroken = [Bool](repeating: true, count: points.count)
        for index in stride(from: points.count - 2, through: 0, by: -1) {
            let gap = points[index + 1].recordedAt.timeIntervalSince(points[index].recordedAt)
            unbroken[index] = unbroken[index + 1] && gap <= BlockMatcher.recoveryMaxGapSeconds
        }
        for index in max(1, from) ..< points.count where !recovered[index] && unbroken[index] {
            let end = points[index]
            guard newest.recordedAt.timeIntervalSince(end.recordedAt) <= BlockMatcher.recoveryWindowSeconds,
                  regions.contains(where: { $0.bounds.contains(end.coordinate) }) else { continue }
            let start = points[index - 1]
            let meters = BlockMatcher.distance(start.coordinate, end.coordinate)
            let seconds = end.recordedAt.timeIntervalSince(start.recordedAt)
            if BlockMatcher.isFastWalkingMarked(rides[index], meters: meters, seconds: seconds) { return index }
        }
        return nil
    }
}
