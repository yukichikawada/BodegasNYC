//
//  DayScopedRebuildTests.swift
//  BodegasNYCTests
//
//  #251 PR B2 (eng E3): a late fix rebuilds only the walk days it can
//  change. For a late fix at every position of seeded mixed histories, what
//  the late pass saves, and what the screens then read, must be what the
//  same store gives when both regions rebuild whole; and the late pass must
//  have rebuilt days, not regions (`LateFixRuns`).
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
    static func history(seed: UInt64) -> [WalkedPointSnapshot] {
        var rng = SplitMix(state: seed &* 31_337)
        let history = X.withFeatures(X.history(&rng, days: 3, maxFixes: 40))
        let end = (history.last?.recordedAt.timeIntervalSince(F.baseDate) ?? 0) + 86_400
        return history + (0 ..< 4).map { D.fix(Double($0) * 14, 0, end + Double($0) * 10, .walking) }
    }

    /// protects=eng E3's day-scoped rebuild: after a late fix at every position of three seeded histories
    /// (generated walks, drives, freeway runs and other rides crossing both zones' 4 a.m. boundaries, then
    /// `RebuildFixtures.withFeatures`: walking-marked drive starts with waits of 59, exactly 60 and 61 s and
    /// automotive starts exactly 120 and 121 s after them, region 2 walks a piece gap of exactly 60 and of 61 s
    /// apart, a fix between the regions), with marks saved and with
    /// CoreMotion answering, both regions' rows of both modes, day metres, match states (stamp, version,
    /// estimate), every fix's evidence and every matched flag equal those of the same delivery with both
    /// regions rebuilt whole (and, with marks saved, those of one pass over the whole history), and so do
    /// region 2's summary (mode counts, freeway routes, the three map layers) and walked and driven days as
    /// the running actor reads them, its `runsVersion` moving exactly when the layers change; the late
    /// passes rebuild by days (none whole), some of them two or more days; fails_when=a day the late fix
    /// changes is not rebuilt, a block mask is not the OR over its days, an estimate or evidence differs, the
    /// in-memory summary or days are not patched as saved, or a region rebuilds whole; no_claim=made-up
    /// streets; the precondition that saved rows are one pass's (what the batching equivalence tests prove)
    /// is assumed, not tested here; seed 1 at every position by default, seeds 2 and 3 too with
    /// `TEST_RUNNER_BODEGAS_PERF_TESTS=1`.
    @Test(arguments: [true, false])
    func aLateFixAnywhereEqualsAWholeRebuild(marked: Bool) async throws {
        var failures: [String] = []
        var scopedPasses = 0, multiDay = 0, whole = 0, cases = 0
        for seed: UInt64 in X.exhaustive ? [1, 2, 3] : [1] {
            let history = Self.history(seed: seed)
            let fixes = marked ? history : D.marked(history, .unknown)
            let activity = marked ? VehicleActivity.unavailable : X.activity(for: history)
            let reference = try makeInMemoryModelContainer()
            try D.seed(fixes, in: reference.mainContext)
            _ = await X.actor(reference, activity: activity).catchUp()
            let onePass = marked ? try X.saved(reference) : nil
            let outcomes = try await inParallel(0 ..< fixes.count - 1) { late in
                try await LateFixRuns.compare(
                    fixes, late: late, before: activity, after: activity, onePass: onePass
                )
            }
            for (late, outcome) in outcomes.enumerated() {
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

    /// protects=the same with pages of 4 fixes (the late pass reads many pages; it still saves once and
    /// deletes no state); fails_when=a paged late pass differs from a whole rebuild; no_claim=one seed, every
    /// eighth position (every fourth with `TEST_RUNNER_BODEGAS_PERF_TESTS=1`).
    @Test func aPagedLateFixEqualsAWholeRebuild() async throws {
        let history = Self.history(seed: 4)
        let fixes = D.marked(history, .unknown)
        let activity = X.activity(for: history)
        let positions = Array(stride(from: 0, to: fixes.count - 1, by: X.exhaustive ? 4 : 8))
        let failures = try await inParallel(positions) { late in
            try await LateFixRuns.compare(fixes, late: late, before: activity, after: activity, pageSize: 4)
                .differences.map { "late \(late): \($0)" }
        }.flatMap(\.self)
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }
}
