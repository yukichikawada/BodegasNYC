//
//  LateFixReference.swift
//  BodegasNYCTests
//
//  `WalkedBlockStore.daysChanged(byLate:)` as it was on `main` before #290
//  (736731a), copied unchanged: every late fix looks up its own neighbours,
//  stepping past the other late fixes a timestamp at a time. The oracle the
//  linear version is held to; quadratic, so only for small histories.
//

import Foundation
import SwiftData

@testable import BodegasNYC

nonisolated enum LateFixReference {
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
               fix.recordedAt.timeIntervalSince(last.recordedAt) <= WalkedBlockStore.lateClusterSeconds {
                clusters[clusters.count - 1].append(fix)
            } else {
                clusters.append([fix])
            }
        }
        guard clusters.count <= WalkedBlockStore.maxLateClusters else {
            return Dictionary(uniqueKeysWithValues: regions.map { ($0.id, nil) })
        }
        var ends: [(Region, WalkedPointSnapshot)] = []
        for cluster in clusters {
            ends += try changedLegEnds(cluster, lateIDs: lateIDs, regions: regions, in: context)
        }
        var days: [Int: Set<WalkedDayKey>] = [:]
        for (region, fix) in ends {
            days[region.id, default: []].insert(WalkedDayKey(date: fix.recordedAt, in: region.timeZone))
        }
        return days.mapValues { $0.count > WalkedBlockStore.maxScopedDays ? nil : $0 }
    }

    /// The end fixes of the legs one cluster of late fixes can change (rules
    /// 1 to 4 above), each with the region holding it that the leg may
    /// count in.
    private static func changedLegEnds(
        _ cluster: [WalkedPointSnapshot],
        lateIDs: Set<UUID>,
        regions: [Region],
        in context: ModelContext
    ) throws -> [(Region, WalkedPointSnapshot)] {
        guard let first = cluster.first, let last = cluster.last else { return [] }
        let around = WalkedBlockStore.TimeSpan(
            start: first.recordedAt.addingTimeInterval(-WalkedBlockStore.lateClusterSeconds),
            end: last.recordedAt.addingTimeInterval(BlockMatcher.dwellWindowSeconds)
        )
        let sequence = try WalkedBlockStore.snapshots(in: around, context: context)
        func holding(_ fix: WalkedPointSnapshot) -> [Region] { regions.filter { $0.bounds.contains(fix.coordinate) } }
        var out: [(Region, WalkedPointSnapshot)] = []
        for fix in cluster {
            guard let index = sequence.firstIndex(where: { $0.id == fix.id }) else { continue }
            // 1. The leg ending at the late fix.
            out += holding(fix).map { ($0, fix) }
            // 3. Legs ending within the standing-still window after it.
            let windowEnd = fix.recordedAt.addingTimeInterval(BlockMatcher.dwellWindowSeconds)
            for after in sequence[(index + 1)...] where after.recordedAt <= windowEnd {
                out += holding(after).map { ($0, after) }
            }
            let before = try neighbour(of: index, in: sequence, forward: false, lateIDs: lateIDs, context: context)
            let next = try neighbour(of: index, in: sequence, forward: true, lateIDs: lateIDs, context: context)
            // 2. The leg ending at the next fix.
            if let next {
                for region in holding(next) {
                    let fromBefore = before.map { region.bounds.contains($0.coordinate) } ?? false
                    if fromBefore || region.bounds.contains(fix.coordinate) { out.append((region, next)) }
                }
            }
            // 4. Legs whose recovery reads ahead through the gap the late fix splits.
            if let before {
                let reach = WalkedBlockStore.TimeSpan(
                    start: before.recordedAt.addingTimeInterval(-BlockMatcher.recoveryWindowSeconds),
                    end: before.recordedAt
                )
                let inSequence = reach.start >= around.start
                for earlier in try inSequence ? sequence : WalkedBlockStore.snapshots(in: reach, context: context)
                where earlier.recordedAt >= reach.start && !WalkedPointSnapshot.sortsBefore(before, earlier) {
                    out += holding(earlier).map { ($0, earlier) }
                }
            }
        }
        return out
    }

    /// The nearest fix before (or after, `forward`) the late fix at `index`
    /// of `sequence` that is not late, looked up past `sequence` when it
    /// holds none; `nil` when history has none.
    private static func neighbour(
        of index: Int,
        in sequence: [WalkedPointSnapshot],
        forward: Bool,
        lateIDs: Set<UUID>,
        context: ModelContext
    ) throws -> WalkedPointSnapshot? {
        let candidates = forward ? Array(sequence[(index + 1)...]) : Array(sequence[..<index].reversed())
        if let found = candidates.first(where: { !lateIDs.contains($0.id) }) { return found }
        // Past the sequence: whole timestamps at a time, nearest first.
        let fix = sequence[index]
        var edge = forward ? (sequence.last ?? fix).recordedAt : (sequence.first ?? fix).recordedAt
        while true {
            let bound = edge
            var descriptor = FetchDescriptor<WalkedPoint>(
                predicate: forward ? #Predicate { $0.recordedAt > bound } : #Predicate { $0.recordedAt < bound },
                sortBy: [SortDescriptor(\.recordedAt, order: forward ? .forward : .reverse)]
            )
            descriptor.fetchLimit = 1
            guard let time = try context.fetch(descriptor).first?.recordedAt else { return nil }
            let group = WalkedBlockStore.ordered(
                try context.fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate { $0.recordedAt == time }))
            )
            let ordered = forward ? group : group.reversed()
            if let found = ordered.first(where: { !lateIDs.contains($0.id) }) { return found }
            edge = time
        }
    }
}
