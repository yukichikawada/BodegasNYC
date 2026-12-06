import Foundation
import SwiftData

// What a history pass writes, once every leg is matched (#251 PR B2, eng A7).
//
// - A pass that rebuilds no region whole (late fixes: regions rebuilt by
//   days, the others matched incrementally) never deletes a match state: it
//   writes its days' rows, masks, states, evidence and flips in one save, so
//   an interruption leaves the store as it was. When that save would
//   insert more new rows than one chunk (`rebuildChunkSize`, over every
//   region; updates in place and deletes do not count) or write more
//   evidence and flips than one page (`historyPageSize`), its day-scoped
//   regions are matched again whole instead (`ScopeTooLarge`) and it
//   saves as below.
// - A pass that rebuilds a region whole and has more to write than one page
//   (evidence and flips) or more rows than one chunk deletes the states of
//   the regions it rebuilds whole, then saves the evidence and flips page by
//   page and the rows in chunks, and writes the states last. The delete comes
//   after every leg is matched: it is the first save that makes saved data
//   disagree with a state. Fixes inside a region the pass does not rebuild
//   whole are written only in the last save, with that region's rows.
// - Anything else saves once.
nonisolated extension WalkedBlockStore {
    /// Day-scoped regions whose one save would be too large (#251 PR B2):
    /// more new rows than one chunk, or more evidence and flips than one
    /// page, over the whole save. The pass matches them again, whole.
    struct ScopeTooLarge: Error {
        let regionIDs: [Int]
    }

    static func write(
        _ stream: HistoryStream,
        plan: Plan,
        spans: [TimeSpan],
        seam: (BlockMatchingActor.CommitPoint) throws -> Void,
        shouldCommit: () -> Bool
    ) throws -> Bool {
        let context = plan.context
        let results = stream.finish()
        try checkSaveBound(results, writes: stream.writes, in: context)
        guard let first = results.first?.store else {
            return try finishSave(stream.writes, [], plan, seam, shouldCommit)
        }
        let whole = results.filter { $0.step.kind == .rebuild && $0.step.days == nil }
        let chunking = whole.filter { $0.store.rowCount($0.result) > $0.store.rebuildChunkSize }
        let early = stream.writes.filter { !$0.isDeferred }
        // With a region rebuilt whole, more writes than a page go by page, all but the deferred ones.
        let paged = !whole.isEmpty && stream.writes.count > first.historyPageSize
        if paged || !chunking.isEmpty {
            for result in whole {
                if let state = try result.store.fetchState(context) { context.delete(state) }
            }
            try seam(.historyPage(0))
            try context.save()
            WalkedPassProfile.mark("write: states deleted")
        }
        if paged {
            try writePages(early, spans: spans, store: first, seam: seam, shouldCommit: shouldCommit)
        }
        var chunked: [Int: ChunkedRebuild] = [:]
        for result in chunking {
            chunked[result.store.region.id] = try result.store.writeChunkedRebuild(
                result.result, in: context, chunkSize: result.store.rebuildChunkSize, seam: seam
            )
        }
        var staged: [(WalkedBlockStore, Staged)] = []
        for result in results {
            let (store, step) = (result.store, result.step)
            let estimate: WalkedDayKey? = switch (step.kind, step.days) {
            case (.rebuild, nil): stream.estimate(for: store.region.id)
            case (.rebuild, .some): try store.scopedEstimate(found: stream.found, cutoff: stream.cutoff, in: context)
            default: nil
            }
            staged.append((store, try store.stage(
                step, result: result.result, estimated: estimate, chunked: chunked[store.region.id], in: context
            )))
        }
        WalkedPassProfile.mark("write: rows staged")
        let last = paged ? stream.writes.filter(\.isDeferred) : stream.writes
        return try finishSave(last, staged, plan, seam, shouldCommit)
    }

    /// One day-scoped region's share of a last save.
    private struct ScopedSize {
        let store: WalkedBlockStore
        let inserts: Int
        let writes: Int
        /// Its bit in `PendingWrite.regions`.
        let bit: UInt8
    }

    /// The bound on the last save of a pass with day-scoped regions (QA
    /// rounds 1 to 3): their new rows over every such region at most one
    /// chunk, and the evidence and flips that save carries at most one page
    /// (writes of regions rebuilt whole are saved by page beforehand when
    /// there are more than a page of them, and then not counted). Over
    /// either, the day-scoped regions with the most to write rebuild whole
    /// instead, largest first, until the rest fit (`ScopeTooLarge`).
    private static func checkSaveBound(
        _ results: [SteppedResult], writes: [PendingWrite], in context: ModelContext
    ) throws {
        // Results are in the stepped order `PendingWrite.regions` numbers.
        var scoped: [ScopedSize] = []
        for (index, result) in results.enumerated() {
            guard result.step.kind == .rebuild, let days = result.step.days else { continue }
            let inserts = try result.store.modes.reduce(0) {
                $0 + (try result.store.scopedInserts(result.result[$1], days: days, mode: $1, in: context))
            }
            let bit: UInt8 = index < 8 ? 1 << UInt8(index) : 0
            let own = writes.filter { $0.regions & bit != 0 }.count
            scoped.append(ScopedSize(store: result.store, inserts: inserts, writes: own, bit: bit))
        }
        guard let bound = scoped.first?.store else { return }
        let chunk = bound.rebuildChunkSize, page = bound.historyPageSize
        let incremental = results.indices.filter { results[$0].step.kind == .incremental && $0 < 8 }
            .reduce(UInt8(0)) { $0 | 1 << UInt8($1) }
        let wholeAtFirst = results.contains { $0.step.kind == .rebuild && $0.step.days == nil }
        /// The last save's new rows and writes with `kept` day-scoped and the rest of `scoped` whole.
        func lastSave(_ kept: [ScopedSize]) -> (Int, Int) {
            let partial = kept.reduce(incremental) { $0 | $1.bit }
            let deferred = writes.filter { $0.regions & partial != 0 }.count
            let anyWhole = wholeAtFirst || kept.count < scoped.count
            let paged = anyWhole && writes.count > page
            return (kept.reduce(0) { $0 + $1.inserts }, paged ? deferred : writes.count)
        }
        let (inserts, total) = lastSave(scoped)
        for entry in scoped {
            entry.store.noteScopedSave(
                inserts: entry.inserts, writes: entry.writes, totalInserts: inserts, totalWrites: total
            )
        }
        guard inserts > chunk || total > page else { return }
        var kept = scoped.sorted {
            Double($0.inserts) / Double(chunk) + Double($0.writes) / Double(page)
                > Double($1.inserts) / Double(chunk) + Double($1.writes) / Double(page)
        }
        var whole: [Int] = []
        while !kept.isEmpty {
            let (rows, saved) = lastSave(kept)
            if rows <= chunk, saved <= page { break }
            whole.append(kept.removeFirst().store.region.id)
        }
        throw ScopeTooLarge(regionIDs: whole)
    }

    /// Stages `writes` in the plan's context and makes the pass's last save.
    private static func finishSave(
        _ writes: [PendingWrite],
        _ staged: [(WalkedBlockStore, Staged)],
        _ plan: Plan,
        _ seam: (BlockMatchingActor.CommitPoint) throws -> Void,
        _ shouldCommit: () -> Bool
    ) throws -> Bool {
        let context = plan.context
        try stage(writes, in: context)
        try seam(.beforeCheck)
        guard shouldCommit() else {
            context.rollback()
            return false
        }
        try seam(.beforeSave)
        try context.save()
        WalkedPassProfile.mark("save")
        for (store, step) in staged {
            store.didSave(step)
        }
        return true
    }

    /// Saves `writes` page by page, reading `spans` again in history order
    /// (the writes are in that order): a fix recorded or delivered since
    /// the pass read history is not among them and is left alone.
    private static func writePages(
        _ writes: [PendingWrite],
        spans: [TimeSpan],
        store: WalkedBlockStore,
        seam: (BlockMatchingActor.CommitPoint) throws -> Void,
        shouldCommit: () -> Bool
    ) throws {
        var next = 0
        var page = 0
        func sortsBefore(_ write: PendingWrite, _ fix: WalkedPointSnapshot) -> Bool {
            write.recordedAt != fix.recordedAt ? write.recordedAt < fix.recordedAt : write.id < fix.id
        }
        for span in spans {
            try readPages(span, pageSize: store.historyPageSize, context: { makeContext(store.container) }) {
                rows, snapshots, pageContext in
                var changed = false
                for (row, fix) in zip(rows, snapshots) {
                    while next < writes.count, sortsBefore(writes[next], fix) { next += 1 }
                    guard next < writes.count, writes[next].id == fix.id else { continue }
                    apply(writes[next], to: row)
                    changed = true
                    next += 1
                }
                guard changed else { return }
                page += 1
                try seam(.historyPage(page))
                guard shouldCommit() else { throw HistoryCancelled() }
                try pageContext.save()
                WalkedPassProfile.mark("write: page saved")
            }
        }
    }

    private static func apply(_ write: PendingWrite, to row: WalkedPoint) {
        if write.flips { row.isMatched = true }
        // Evidence already known is never overwritten (#170).
        if let ride = write.ride, row.ride == .unknown { row.ride = ride }
    }

    /// Stages `writes` (history order) on their rows in `context`, fetched
    /// by time in runs of at most 500 writes and one hour.
    private static func stage(_ writes: [PendingWrite], in context: ModelContext) throws {
        var start = 0
        while start < writes.count {
            var end = start + 1
            while end < writes.count, end - start < 500,
                  writes[end].recordedAt.timeIntervalSince(writes[start].recordedAt) <= 3_600 {
                end += 1
            }
            let low = writes[start].recordedAt, high = writes[end - 1].recordedAt
            let rows = try context.fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate {
                $0.recordedAt >= low && $0.recordedAt <= high
            }))
            let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for write in writes[start ..< end] {
                if let row = byID[write.id] { apply(write, to: row) }
            }
            start = end
        }
    }

    /// Adds to the step of every region this pass does not rebuild whole the
    /// days whose legs the activity now judges as a whole rebuild would but
    /// the saved rows may not (#251 PR B2, QA finding 1): a fix whose ride is
    /// unknown and whose leg's start the activity covers gets evidence from
    /// this pass (as a whole rebuild would save it), so the leg ending at it,
    /// and every leg whose late-start recovery reads that leg (ending from
    /// `recoveryWindowSeconds` before its start through it), may come out
    /// differently from when its day was matched. A region matched
    /// incrementally (or not at all) becomes day-scoped over those days and
    /// the days of its new fixes; past `maxScopedDays` it rebuilds whole.
    static func widenForEvidence(
        _ steps: inout [Int: RegionStep],
        stores: [WalkedBlockStore],
        scope: HistoryScope,
        activity: VehicleActivity,
        in context: ModelContext
    ) throws {
        let partial = stores.filter { steps[$0.region.id].map { $0.kind != .rebuild || $0.days != nil } ?? true }
            .map(\.region)
        guard !partial.isEmpty, let coverage = activity.coverage, let span = scope.span else { return }
        let start = max(coverage.start, span.start), end = min(coverage.end, span.end)
        guard start <= end else { return }
        let lookBack = start.addingTimeInterval(-BlockMatcher.recoveryWindowSeconds)
        let readStart = try time(ofFix: 1, before: lookBack, in: context) ?? lookBack
        let readEnd = min(span.end, try time(ofFixAfter: end, in: context) ?? end)
        let fixes = try snapshots(in: TimeSpan(start: readStart, end: readEnd), context: context)
        var added: [Int: Set<WalkedDayKey>] = [:]
        for index in fixes.indices.dropFirst() {
            let fix = fixes[index], previous = fixes[index - 1]
            guard fix.ride == .unknown, coverage.contains(previous.recordedAt) else { continue }
            let reach = previous.recordedAt.addingTimeInterval(-BlockMatcher.recoveryWindowSeconds)
            var earlier = index
            while earlier >= 0, fixes[earlier].recordedAt >= reach {
                for region in partial where region.bounds.contains(fixes[earlier].coordinate) {
                    let day = WalkedDayKey(date: fixes[earlier].recordedAt, in: region.timeZone)
                    added[region.id, default: []].insert(day)
                }
                earlier -= 1
            }
        }
        guard !added.isEmpty else { return }
        let tail = try scope.predecessor.map { predecessor in
            try snapshots(in: TimeSpan(start: predecessor.recordedAt, end: span.end), context: context)
                .filter { WalkedPointSnapshot.sortsBefore(predecessor, $0) }
        }
        for region in partial {
            guard let days = added[region.id] else { continue }
            var base: Set<WalkedDayKey>
            if let current = steps[region.id]?.days {
                base = current
            } else if let tail {
                base = Set(tail.filter { region.bounds.contains($0.coordinate) }
                    .map { WalkedDayKey(date: $0.recordedAt, in: region.timeZone) })
            } else {
                // No fix is matched yet: every fix is new.
                steps[region.id] = RegionStep(kind: .rebuild)
                continue
            }
            base.formUnion(days)
            steps[region.id] = base.count <= maxScopedDays
                ? RegionStep(kind: .rebuild, days: base) : RegionStep(kind: .rebuild)
        }
    }
}
