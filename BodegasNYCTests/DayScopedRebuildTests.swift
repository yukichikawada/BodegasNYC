//
//  DayScopedRebuildTests.swift
//  BodegasNYCTests
//
//  #251 PR B2 (eng E3): a late fix rebuilds only the walk days it can
//  change. For a late fix at every position of seeded mixed histories, the
//  rows after the late pass must be the rows of one pass over the whole
//  history, and the late pass must have rebuilt days, not regions.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct DayScopedRebuildTests {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures
    private typealias F = StreetFixtures

    /// The history with a walk in region 1 a day after it, as the newest fix (so no late fix is held).
    private static func history(seed: UInt64) -> [WalkedPointSnapshot] {
        var rng = SplitMix(state: seed &* 31_337)
        let history = X.history(&rng, days: 3, maxFixes: 90)
        let end = (history.last?.recordedAt.timeIntervalSince(F.baseDate) ?? 0) + 86_400
        return history + (0 ..< 4).map { D.fix(Double($0) * 14, 0, end + Double($0) * 10, .walking) }
    }

    private struct Outcome {
        var differences: [String]
        var scoped: [Set<WalkedDayKey>]
        var whole: Int
    }

    /// History without the fix at `late`, matched; then the fix, matched as a late fix (`wholeRebuild`: with
    /// every match state deleted first, so both regions rebuild whole from the same store, the reference).
    private static func lateRun(
        _ fixes: [WalkedPointSnapshot], late: Int, activity: VehicleActivity, pageSize: Int, wholeRebuild: Bool = false
    ) async throws -> (saved: X.Saved, outcome: Outcome) {
        let container = try makeInMemoryModelContainer()
        var early = fixes
        let fix = early.remove(at: late)
        try D.seed(early, in: container.mainContext)
        let actor = X.actor(container, activity: activity, pageSize: pageSize)
        _ = await actor.catchUp()
        let before = await actor.rebuildCount(regionID: 1) + actor.rebuildCount(regionID: 2)
        try D.seed([fix], in: container.mainContext)
        if wholeRebuild {
            // A relaunch, so the actor scans history for both regions again (they have no state now).
            try container.mainContext.delete(model: RegionMatchState.self)
            try container.mainContext.save()
            _ = await X.actor(container, activity: activity, pageSize: pageSize).catchUp()
            return (try X.saved(container), Outcome(differences: [], scoped: [], whole: 2))
        }
        _ = await actor.catchUp()
        let scoped = await actor.scopedRebuilds(regionID: 1) + actor.scopedRebuilds(regionID: 2)
        let after = await actor.rebuildCount(regionID: 1) + actor.rebuildCount(regionID: 2)
        return (try X.saved(container), Outcome(differences: [], scoped: scoped, whole: after - before - scoped.count))
    }

    /// The late run's differences from the same delivery rebuilt whole and, with marks saved, from one pass
    /// over the whole history (with CoreMotion answering, a fix after the late one keeps the evidence it got
    /// for its old leg, #170, so only the whole rebuild is the reference there).
    private static func compare(
        _ fixes: [WalkedPointSnapshot], late: Int, activity: VehicleActivity, onePass: X.Saved?, pageSize: Int
    ) async throws -> Outcome {
        var (saved, outcome) = try await lateRun(fixes, late: late, activity: activity, pageSize: pageSize)
        let (whole, _) = try await lateRun(fixes, late: late, activity: activity, pageSize: pageSize, wholeRebuild: true)
        outcome.differences = saved.differences(from: whole).map { "vs whole rebuild: " + $0 }
            + (onePass.map { saved.differences(from: $0).map { "vs one pass: " + $0 } } ?? [])
        return outcome
    }

    /// protects=eng E3's day-scoped rebuild: after a late fix at every position of three seeded histories
    /// (walks and drives in both regions crossing both zones' 4 a.m. boundaries, late-marked drive starts
    /// with waits of 60 and 120 s, freeway runs, fixes between the regions), with marks saved and with
    /// CoreMotion answering, both regions' rows of both modes, day metres, match states (stamp, version,
    /// estimate), every fix's evidence and every matched flag equal those of the same delivery with both
    /// regions rebuilt whole (and, with marks saved, those of one pass over the whole history); the late
    /// passes rebuild by days (none whole), some of them two or more days (a late fix whose legs reach the
    /// day before or after); fails_when=a day the late fix changes is not rebuilt, a block mask is not the
    /// OR over its days, an estimate or evidence differs, a region rebuilds whole, or a late fix stays
    /// unmatched; no_claim=made-up streets; the precondition that saved rows are one pass's (what the
    /// batching equivalence tests prove) is assumed, not tested here.
    @Test(arguments: [true, false])
    func aLateFixAnywhereEqualsAWholeRebuild(marked: Bool) async throws {
        var failures: [String] = []
        var scopedPasses = 0, multiDay = 0, whole = 0, cases = 0
        for seed: UInt64 in [1, 2, 3] {
            let history = Self.history(seed: seed)
            let fixes = marked ? history : D.marked(history, .unknown)
            let activity = marked ? VehicleActivity.unavailable : X.activity(for: history)
            let reference = try makeInMemoryModelContainer()
            try D.seed(fixes, in: reference.mainContext)
            _ = await X.actor(reference, activity: activity).catchUp()
            let onePass = marked ? try X.saved(reference) : nil
            for late in 0 ..< fixes.count - 1 {
                let outcome = try await Self.compare(fixes, late: late, activity: activity, onePass: onePass, pageSize: 5_000)
                failures += outcome.differences.map { "seed \(seed) late \(late): \($0)" }
                scopedPasses += outcome.scoped.count
                multiDay += outcome.scoped.filter { $0.count >= 2 }.count
                whole += outcome.whole
                cases += 1
            }
        }
        print("B2 day-scoped marked=\(marked): \(cases) late fixes, \(scopedPasses) day-scoped passes "
            + "(\(multiDay) of 2+ days), \(whole) whole rebuilds, \(failures.count) differences")
        for failure in failures.prefix(10) { print("B2 day-scoped: \(failure)") }
        #expect(failures.isEmpty)
        #expect(whole == 0)
        #expect(scopedPasses > cases / 2 && multiDay > 0)
    }

    /// protects=the same with pages of 4 fixes, so the late pass saves page by page (its regions' states
    /// deleted first, A7) over a seeded history; fails_when=a paged late pass differs from a whole rebuild;
    /// no_claim=one seed, every eighth position.
    @Test func aPagedLateFixEqualsAWholeRebuild() async throws {
        let history = Self.history(seed: 4)
        let fixes = D.marked(history, .unknown)
        let activity = X.activity(for: history)
        var failures: [String] = []
        for late in stride(from: 0, to: fixes.count - 1, by: 8) {
            let outcome = try await Self.compare(fixes, late: late, activity: activity, onePass: nil, pageSize: 4)
            failures += outcome.differences.map { "late \(late): \($0)" }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }
}
