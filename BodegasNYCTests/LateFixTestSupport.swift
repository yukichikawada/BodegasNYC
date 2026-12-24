//
//  LateFixTestSupport.swift
//  BodegasNYCTests
//
//  The late-fix harness of the #251 PR B2 day-scoped tests: a history
//  matched without one of its fixes, then that fix delivered late, compared
//  with the same delivery after which both regions rebuild whole (their
//  states deleted, a relaunch). Compared: everything a pass saves
//  (`RebuildFixtures.Saved`), and what the screens read from the actor
//  that ran the late pass, against a fresh actor over the whole rebuild:
//  region 2's summary (counts per mode, freeway routes, the three map
//  layers) and its walked and driven day histories.
//

import Foundation
import SwiftData

@testable import BodegasNYC

enum LateFixRuns {
    typealias D = DrivingFixtures
    typealias X = RebuildFixtures

    /// A summary's content as PR C's screens read it, without object identities.
    struct SummaryContent: Equatable {
        var walked: Set<UInt32>
        var driven: Set<UInt32>
        var counts: [[Int]]
        var routes: [[Double]]
        var layers: [[UInt32]]

        init(_ summary: WalkedSummary) {
            walked = summary.walkedIDs
            driven = summary.drivenIDs
            counts = summary.modeCounts.map { [Int($0.area.code), $0.walked, $0.driven, $0.either, $0.total] }
            routes = summary.routes.map { [Double($0.routeID), $0.drivenMeters, $0.drivenTenthMeters, $0.totalMeters] }
            let runs = summary.modeRuns.map { [$0.walkedOnly, $0.drivenOnly, $0.both] } ?? [summary.runIndex]
            layers = runs.map { $0.runs.map(\.id).sorted() }
        }
    }

    /// What the screens read from an actor for region 2.
    struct Read: Equatable {
        var summary: SummaryContent?
        var walkedDays: [WalkedDaySummary]
        var drivenDays: [WalkedDaySummary]
        var estimate: WalkedDayKey?
    }

    static func read(_ actor: BlockMatchingActor) async -> (Read, WalkedSummary?) {
        let summary = RegionFixtures.summary(await actor.summary(regionID: 2))
        var walked: WalkedHistory?
        if case .ready(let history) = await actor.history(regionID: 2) { walked = history }
        let driven = await actor.drivenHistories(showing: 2)[2]
        return (Read(
            summary: summary.map(SummaryContent.init), walkedDays: walked?.days ?? [], drivenDays: driven?.days ?? [],
            estimate: walked?.estimatedThroughDay
        ), summary)
    }

    struct Outcome {
        var differences: [String] = []
        var scoped: [Set<WalkedDayKey>] = []
        var whole = 0
        /// Each day-scoped save's sizes as counted, kept or not, by region: [the region's new rows, its
        /// writes, the last save's new rows, its writes].
        var sizes: [Int: [[Int]]] = [:]
        /// Day-scoped and whole rebuilds of the late pass, by region.
        var scopedIn: [Int: Int] = [:]
        var wholeIn: [Int: Int] = [:]

        /// The last save's [new rows, writes] as the first count saw them.
        var lastSave: [Int]? { sizes.values.compactMap(\.first).first.map { [$0[2], $0[3]] } }
    }

    /// `fixes` without the one at `late`, matched with `before`; then that fix, matched with `after` as a late
    /// fix, compared with the same delivery rebuilt whole. With `onePass`, also compared with it.
    static func compare(
        _ fixes: [WalkedPointSnapshot], late: Int, before: VehicleActivity, after: VehicleActivity,
        onePass: X.Saved? = nil, pageSize: Int = WalkedBlockStore.pageSize,
        chunkSize: Int = WalkedBlockStore.rebuildChunkSize, latePageSize: Int? = nil, lateNorthStamp: UInt32 = 2
    ) async throws -> Outcome {
        var early = fixes
        let fix = early.remove(at: late)

        let container = try makeInMemoryModelContainer()
        let context = ModelContext(container)
        try D.seed(early, in: context)
        let first = X.actor(container, activity: before, pageSize: pageSize)
        _ = await first.catchUp()
        let actor = X.actor(
            container, northStamp: lateNorthStamp, activity: after, pageSize: latePageSize ?? pageSize, chunkSize: chunkSize
        )
        _ = await actor.summary(regionID: 2) // Loaded as a running app has it, so the late pass mirrors into it.
        _ = await actor.history(regionID: 2)
        _ = await actor.drivenHistories(showing: 2)
        let (_, loaded) = await read(actor)
        try D.seed([fix], in: context)
        _ = await actor.catchUp()
        let scoped = await actor.scopedRebuilds(regionID: 1) + actor.scopedRebuilds(regionID: 2)
        let whole = await actor.rebuildCount(regionID: 1) + actor.rebuildCount(regionID: 2) - scoped.count
        let (live, liveSummary) = await read(actor)
        let saved = try X.saved(container)

        let reference = try makeInMemoryModelContainer()
        let referenceContext = ModelContext(reference)
        try D.seed(early, in: referenceContext)
        _ = await X.actor(reference, activity: before, pageSize: pageSize).catchUp()
        try D.seed([fix], in: referenceContext)
        try referenceContext.delete(model: RegionMatchState.self)
        try referenceContext.save()
        _ = await X.actor(reference, northStamp: lateNorthStamp, activity: after, pageSize: pageSize).catchUp()
        let (expected, _) = await read(X.actor(reference, northStamp: lateNorthStamp, activity: after, pageSize: pageSize))

        var outcome = Outcome(scoped: scoped, whole: whole)
        for id in [1, 2] {
            outcome.sizes[id] = await actor.scopedSaveSizes(regionID: id)
            outcome.scopedIn[id] = await actor.scopedRebuilds(regionID: id).count
            outcome.wholeIn[id] = await actor.rebuildCount(regionID: id) - (outcome.scopedIn[id] ?? 0)
        }
        outcome.differences = saved.differences(from: try X.saved(reference)).map { "vs whole rebuild: " + $0 }
            + (onePass.map { saved.differences(from: $0).map { "vs one pass: " + $0 } } ?? [])
        if live.summary != expected.summary { outcome.differences.append("summary") }
        if live.walkedDays != expected.walkedDays || live.estimate != expected.estimate {
            outcome.differences.append("walked days")
        }
        if live.drivenDays != expected.drivenDays { outcome.differences.append("driven days") }
        // The map's layers are redrawn exactly when they change (PR C's `runsVersion`).
        if let loaded, let liveSummary {
            let runsChanged = layers(loaded) != layers(liveSummary)
            if runsChanged != (loaded.runsVersion != liveSummary.runsVersion) {
                outcome.differences.append("runsVersion moved \(!runsChanged ? "without" : "not with") the runs")
            }
        }
        return outcome
    }

    private static func layers(_ summary: WalkedSummary) -> [[UInt32]] { SummaryContent(summary).layers }
}
