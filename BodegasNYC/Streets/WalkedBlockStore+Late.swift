import Foundation
import SwiftData

// Which walk days a late fix can change (#251 PR B2, eng E3). A late fix (an
// unmatched fix that sorts before the newest matched one) used to rebuild
// every region it could touch from all history. A leg's result depends only
// on fixes near it, so the late fix L, with P the fix before it and N the
// one after it in history (neither late), can change only:
//
// 1. the leg ending at L;
// 2. the leg ending at N (it started at P and now starts at L), for a region
//    holding N and P or L;
// 3. the legs ending within `BlockMatcher.dwellWindowSeconds` after L, whose
//    standing-still look-back now reads L (#192);
// 4. the legs ending from `recoveryWindowSeconds` before P through P, whose
//    late-start recovery reads ahead through the P-N gap (eng A3): a fix
//    can recover only legs ending at most that long before the automotive
//    leg it reaches, and that leg starts at P or later.
//
// Each of those legs belongs to its end fix's day in the region holding it,
// so a region rebuilds only those days (`dayScopedRebuild`). A region with
// more than `maxScopedDays` such days, or a pass with more than
// `maxLateClusters` clusters of late fixes, rebuilds whole as before.
//
// An import older than a walk the phone already holds makes every fix of the
// file late, so the work here must stay linear in the late fixes (#290): P
// and N are found for all of them in one sweep each way (`neighbours`),
// never by stepping past the other late fixes from each one.
nonisolated extension WalkedBlockStore {
    /// More changed days than this in one region rebuild it whole.
    static let maxScopedDays = 31
    /// Late fixes this far apart or closer are looked up together.
    static let lateClusterSeconds = BlockMatcher.dwellWindowSeconds + BlockMatcher.recoveryWindowSeconds
    /// More clusters of late fixes than this rebuild every region they
    /// reach whole (each cluster costs a few lookups).
    static let maxLateClusters = 1_000

    /// The days of each region in `regions` that `late` can change, by
    /// region id; `nil` for a region whose changed days pass
    /// `maxScopedDays` (or every region, past `maxLateClusters`). A region
    /// with no changed day is absent. `late` is in history order.
    static func daysChanged(
        byLate late: [WalkedPointSnapshot],
        regions: [Region],
        in context: ModelContext
    ) throws -> [Int: Set<WalkedDayKey>?] {
        guard !late.isEmpty else { return [:] }
        let lateIDs = Set(late.map(\.id))
        var clusters: [[WalkedPointSnapshot]] = []
        for fix in late {
            if let last = clusters.last?.last,
               fix.recordedAt.timeIntervalSince(last.recordedAt) <= lateClusterSeconds {
                clusters[clusters.count - 1].append(fix)
            } else {
                clusters.append([fix])
            }
        }
        guard clusters.count <= maxLateClusters else {
            return Dictionary(uniqueKeysWithValues: regions.map { ($0.id, nil) })
        }
        let sequences = try clusters.compactMap { cluster -> LateSequence? in
            guard let first = cluster.first, let last = cluster.last else { return nil }
            let around = TimeSpan(
                start: first.recordedAt.addingTimeInterval(-lateClusterSeconds),
                end: last.recordedAt.addingTimeInterval(BlockMatcher.dwellWindowSeconds)
            )
            return LateSequence(around: around, fixes: try snapshots(in: around, context: context))
        }
        let around = Neighbours(
            before: try neighbours(in: sequences, forward: false, lateIDs: lateIDs, context: context),
            next: try neighbours(in: sequences, forward: true, lateIDs: lateIDs, context: context)
        )
        var changed = ChangedDays(regions: regions)
        for sequence in sequences {
            try addChangedLegEnds(sequence, around: around, lateIDs: lateIDs, to: &changed, in: context)
        }
        return changed.days.mapValues { $0.count > maxScopedDays ? nil : $0 }
    }

    /// The fixes around one cluster of late fixes, late or not, in history order.
    private struct LateSequence {
        let around: TimeSpan
        let fixes: [WalkedPointSnapshot]
    }

    /// P and N of every late fix, by its id; no entry when history has none.
    private struct Neighbours {
        let before: [UUID: WalkedPointSnapshot]
        let next: [UUID: WalkedPointSnapshot]
    }

    /// The days of the leg ends found so far, by region id.
    private struct ChangedDays {
        let regions: [Region]
        var days: [Int: Set<WalkedDayKey>] = [:]
        private var added: Set<UUID> = []

        init(regions: [Region]) { self.regions = regions }

        /// The leg ending at `fix`, in every region holding it.
        mutating func add(_ fix: WalkedPointSnapshot) {
            guard added.insert(fix.id).inserted else { return }
            for region in regions where region.bounds.contains(fix.coordinate) { add(fix, in: region) }
        }

        /// The leg ending at `next`, the fix after `late`, in every region
        /// holding `next` and either `before` (where the leg started) or
        /// `late` (where it starts now).
        mutating func add(
            next: WalkedPointSnapshot, after late: WalkedPointSnapshot, before: WalkedPointSnapshot?
        ) {
            for region in regions where region.bounds.contains(next.coordinate) {
                let fromBefore = before.map { region.bounds.contains($0.coordinate) } ?? false
                if fromBefore || region.bounds.contains(late.coordinate) { add(next, in: region) }
            }
        }

        mutating func add(_ fix: WalkedPointSnapshot, in region: Region) {
            days[region.id, default: []].insert(WalkedDayKey(date: fix.recordedAt, in: region.timeZone))
        }
    }

    /// Adds the end fixes of the legs the late fixes of one sequence can
    /// change (rules 1 to 4 above), each in the regions holding it that the
    /// leg may count in.
    private static func addChangedLegEnds(
        _ sequence: LateSequence,
        around: Neighbours,
        lateIDs: Set<UUID>,
        to changed: inout ChangedDays,
        in context: ModelContext
    ) throws {
        let fixes = sequence.fixes
        // The end of the standing-still window after the newest late fix so far.
        var windowEnd: Date?
        // The newest fix so far that is not late: P of the late fixes up to the next one.
        var beforeIndex: Int?
        // The P whose recovery reach is added: late fixes in a row share it.
        var reachedID: UUID?
        for (index, fix) in fixes.enumerated() {
            // 3. Legs ending within the standing-still window after a late fix.
            if let windowEnd, fix.recordedAt <= windowEnd { changed.add(fix) }
            guard lateIDs.contains(fix.id) else {
                beforeIndex = index
                continue
            }
            // 1. The leg ending at the late fix.
            changed.add(fix)
            windowEnd = fix.recordedAt.addingTimeInterval(BlockMatcher.dwellWindowSeconds)
            let before = around.before[fix.id]
            // 2. The leg ending at the next fix.
            if let next = around.next[fix.id] { changed.add(next: next, after: fix, before: before) }
            // 4. Legs whose recovery reads ahead through the gap the late fix splits.
            guard let before, before.id != reachedID else { continue }
            reachedID = before.id
            for earlier in try recoveryReach(of: before, at: beforeIndex, in: sequence, context: context) {
                changed.add(earlier)
            }
        }
    }

    /// The fixes from `recoveryWindowSeconds` before `before` through it:
    /// `sequence`'s, where `before` is at `index`, or the store's when the
    /// sequence does not reach back that far.
    private static func recoveryReach(
        of before: WalkedPointSnapshot,
        at index: Int?,
        in sequence: LateSequence,
        context: ModelContext
    ) throws -> [WalkedPointSnapshot] {
        let start = before.recordedAt.addingTimeInterval(-BlockMatcher.recoveryWindowSeconds)
        if let index, start >= sequence.around.start {
            // Backwards from `before` only: a long sequence is not read again for each P.
            return Array(sequence.fixes[...index].lazy.reversed().prefix { $0.recordedAt >= start })
        }
        return try snapshots(in: TimeSpan(start: start, end: before.recordedAt), context: context)
            .filter { !WalkedPointSnapshot.sortsBefore(before, $0) }
    }

    /// For every late fix of `sequences` (history order), by id: the nearest
    /// fix before (or after, `forward`) it that is not late; no entry when
    /// history has none. One sweep in the direction looked from, so each
    /// late fix takes the answer of the one next to it.
    private static func neighbours(
        in sequences: [LateSequence],
        forward: Bool,
        lateIDs: Set<UUID>,
        context: ModelContext
    ) throws -> [UUID: WalkedPointSnapshot] {
        // An inner `nil`: looked up, and history has none.
        var found: [UUID: WalkedPointSnapshot?] = [:]
        for sequence in forward ? sequences.reversed() : sequences {
            let fixes = forward ? sequence.fixes.reversed() : sequence.fixes
            guard let edge = fixes.first else { continue }
            var nearest = lateIDs.contains(edge.id)
                ? try neighbour(
                    past: edge.recordedAt, forward: forward, lateIDs: lateIDs, found: found, context: context
                ) : nil
            for fix in fixes {
                if lateIDs.contains(fix.id) {
                    found.updateValue(nearest, forKey: fix.id)
                } else {
                    nearest = fix
                }
            }
        }
        return found.compactMapValues { $0 }
    }

    /// The nearest fix past the timestamp `edge` that is not late, read a
    /// whole timestamp at a time. The first late fix met is in a sequence
    /// already swept, so its answer (`found`) is this one's too.
    private static func neighbour(
        past edge: Date,
        forward: Bool,
        lateIDs: Set<UUID>,
        found: [UUID: WalkedPointSnapshot?],
        context: ModelContext
    ) throws -> WalkedPointSnapshot? {
        var edge = edge
        while let time = try forward
            ? time(ofFixAfter: edge, in: context) : time(ofFix: 1, before: edge, in: context) {
            let group = try snapshots(in: TimeSpan(start: time, end: time), context: context)
            for fix in forward ? group : group.reversed() {
                guard lateIDs.contains(fix.id) else { return fix }
                if let known = found[fix.id] { return known }
            }
            edge = time
        }
        return nil
    }
}
