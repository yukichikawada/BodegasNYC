//
//  DayScopedEvidenceTests.swift
//  BodegasNYCTests
//
//  #251 PR B2 QA findings 1 and 3: a day-scoped rebuild must equal a whole
//  rebuild of the same store when Motion & Fitness answers differently at
//  the late fix than when the rows were made (the pass saves evidence on
//  fixes outside the late fix's days), and when the late fix changes the
//  standing-still look-back of legs on the next walk day.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct DayScopedEvidenceTests {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures
    private typealias F = StreetFixtures

    enum Motion: CaseIterable, Sendable {
        /// Unavailable while the history was matched, answering at the late fix.
        case appears
        /// Answering while the history was matched, unavailable at the late fix.
        case goesAway
    }

    /// protects=QA finding 1 (`.appears`): with every fix's ride unknown, a history matched while Motion & Fitness
    /// was unavailable and then a late fix at every position matched with it answering (so the late pass saves
    /// evidence on fixes all over the covered span and legs there change kind: what `widenForEvidence` rebuilds),
    /// what the late pass saves and what the screens read equal the same store rebuilt whole. `.goesAway` (it
    /// answered while the history was matched, not at the late fix) protects only that a late pass with no
    /// activity reads the saved evidence as a whole rebuild does; it saves no new evidence, so it does not
    /// exercise the widening (it passes with `widenForEvidence` disabled). fails_when=a day whose legs the new
    /// evidence changes keeps its old rows, masks or metres, or evidence lands where a whole rebuild would not
    /// put it; no_claim=CoreMotion is stood in for by `RebuildFixtures.activity(for:)` over the whole history
    /// (on a phone it answers for 7 days); seed 1 at every position by default, seeds 2 and 3 too with
    /// `TEST_RUNNER_BODEGAS_PERF_TESTS=1`.
    @Test(arguments: Motion.allCases)
    func aLateFixWithMotionChangedEqualsAWholeRebuild(_ motion: Motion) async throws {
        var failures: [String] = []
        var cases = 0, whole = 0
        for seed: UInt64 in X.exhaustive ? [1, 2, 3] : [1] {
            let history = DayScopedRebuildTests.history(seed: seed)
            let fixes = D.marked(history, .unknown)
            let answers = X.activity(for: history)
            let (before, after) = motion == .appears ? (VehicleActivity.unavailable, answers) : (answers, .unavailable)
            for late in 0 ..< fixes.count - 1 {
                let outcome = try await LateFixRuns.compare(fixes, late: late, before: before, after: after)
                failures += outcome.differences.map { "seed \(seed) late \(late): \($0)" }
                whole += outcome.whole
                cases += 1
            }
        }
        print("B2 day-scoped motion \(motion): \(cases) late fixes, \(whole) whole rebuilds, \(failures.count) differences")
        for failure in failures.prefix(10) { print("B2 day-scoped motion: \(failure)") }
        #expect(failures.isEmpty)
    }

    /// Standing still in region 2 by street 20 from 3:55 to 4:04 a.m. (2 m steps every 20 s), then a walk in
    /// region 1 a day later. The late fix (3:59:30, 100 m away) breaks the standing-still look-back of every
    /// leg in the next five minutes, across 4 a.m. into the next walk day.
    private static let standing: [WalkedPointSnapshot] = {
        let start = RebuildFixtures.northDayStart - 300
        var fixes = (0 ..< 28).map { D.fix($0 % 2 == 0 ? 50 : 52, 80, start + Double($0) * 20, .walking) }
        fixes.append(D.fix(150, 80, RebuildFixtures.northDayStart - 30, .walking))
        return fixes.sorted(by: WalkedPointSnapshot.sortsBefore)
            + (0 ..< 4).map { D.fix(Double($0) * 14, 0, 86_400 + Double($0) * 10, .walking) }
    }()

    /// protects=QA finding 3, rule 3 of `daysChanged(byLate:)`: a late fix that changes the standing-still
    /// look-back of legs after it on its own walk day and across 4 a.m. on the next (and changes nothing
    /// else there) leaves rows equal to a whole rebuild, with both days rebuilt, and the next day's metres
    /// differ from what they were without it; fails_when=the legs within 300 s after a late fix are not
    /// rebuilt when they fall on another day; no_claim=one made-up stand; checked once to fail with rule 3
    /// removed (PR B2 report).
    @Test func aLateFixChangesStandingStillAcrossFourAM() async throws {
        let fixes = Self.standing
        let late = try #require(fixes.firstIndex { $0.coordinate == F.coordinate(x: 150, y: 80) })
        let outcome = try await LateFixRuns.compare(fixes, late: late, before: .unavailable, after: .unavailable)
        #expect(outcome.differences.isEmpty, "\(outcome.differences)")
        let zone = D.north.timeZone
        let lateDay = WalkedDayKey(date: fixes[late].recordedAt, in: zone)
        let nextDay = lateDay.advanced(by: 1, in: zone)
        #expect(outcome.scoped.contains { $0.isSuperset(of: [lateDay, nextDay]) }, "\(outcome.scoped)")

        // Without the late fix the next day's legs stand still (no metres); with it they count.
        let without = try makeInMemoryModelContainer()
        var early = fixes
        early.remove(at: late)
        try D.seed(early, in: without.mainContext)
        _ = await X.actor(without).catchUp()
        let with = try makeInMemoryModelContainer()
        try D.seed(fixes, in: with.mainContext)
        _ = await X.actor(with).catchUp()
        let key = [TravelMode.walking.rawValue, nextDay.value]
        let before = try D.rows(without, region: 2).days[key] ?? 0
        let after = try D.rows(with, region: 2).days[key] ?? 0
        #expect(after > before, "next day's metres \(before) -> \(after)")
    }

    /// protects=the bound on a day-scoped pass's one save (#251 PR B2, QA rounds 1 and 2): the save stays
    /// day-scoped and atomic while its new rows over every region are at most one chunk (`rebuildChunkSize`) and
    /// its evidence and flip writes at most one page (`historyPageSize`); one row or one write more and the pass
    /// rebuilds those regions whole instead (paged and chunked); each of the four outcomes equals the same
    /// delivery rebuilt whole; fails_when=the count leaves out a region, evidence or flips, counts updates or
    /// deletes, the fallback keeps the day-scoped rows, or the rebuild after it differs; no_claim=the bounds are
    /// exercised at sizes set to the pass's own counts (N and N - 1, found by a first run), not at the shipped
    /// 2,000 and 5,000; Motion & Fitness appearing at the late fix makes the new rows and the evidence.
    @Test func aDayScopedSaveOverOneChunkOrOnePageFallsBackToAWholeRebuild() async throws {
        let history = DayScopedRebuildTests.history(seed: 1)
        let fixes = D.marked(history, .unknown)
        let answers = X.activity(for: history)
        let late = fixes.count / 2
        func run(chunk: Int, page: Int) async throws -> LateFixRuns.Outcome {
            try await LateFixRuns.compare(
                fixes, late: late, before: .unavailable, after: answers, chunkSize: chunk, latePageSize: page
            )
        }
        let probe = try await run(chunk: 100_000, page: 100_000)
        let size = try #require(probe.sizes.first)
        let (inserts, writes) = (size[0], size[1])
        #expect(inserts >= 2 && writes >= 2 && probe.whole == 0 && !probe.scoped.isEmpty, "\(probe.sizes) \(probe.whole)")
        var lines: [String] = []
        for (name, chunk, page, scoped) in [
            ("rows at the bound", inserts, 100_000, true), ("rows over it", inserts - 1, 100_000, false),
            ("writes at the bound", 100_000, writes, true), ("writes over it", 100_000, writes - 1, false)
        ] {
            let outcome = try await run(chunk: chunk, page: page)
            #expect(outcome.differences.isEmpty, "\(name): \(outcome.differences)")
            if scoped {
                #expect(outcome.whole == 0 && outcome.scoped.count == probe.scoped.count, "\(name): stays day-scoped")
            } else {
                #expect(outcome.whole >= 1 && outcome.scoped.count < probe.scoped.count, "\(name): rebuilds whole")
            }
            lines.append("\(name): scoped \(outcome.scoped.count), whole \(outcome.whole)")
        }
        print("B2 day-scoped bound: \(inserts) new rows, \(writes) writes; " + lines.joined(separator: "; "))
    }
}
