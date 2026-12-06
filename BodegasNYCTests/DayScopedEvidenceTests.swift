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

    /// protects=QA finding 1: with every fix's ride unknown, a history matched while Motion & Fitness was
    /// unavailable and then a late fix at every position matched with it answering (so the late pass saves
    /// evidence on fixes all over the covered span and legs there change kind), and the other way round,
    /// what the late pass saves and what the screens read equal the same store rebuilt whole, over three
    /// seeds; fails_when=a day whose legs the new evidence changes keeps its old rows, masks or metres, or
    /// evidence lands where a whole rebuild would not put it; no_claim=CoreMotion is stood in for by
    /// `RebuildFixtures.activity(for:)` over the whole history; on a phone it answers for 7 days.
    @Test(arguments: Motion.allCases)
    func aLateFixWithMotionChangedEqualsAWholeRebuild(_ motion: Motion) async throws {
        var failures: [String] = []
        var cases = 0, whole = 0
        for seed: UInt64 in [1, 2, 3] {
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

    /// protects=the bound on a day-scoped pass's one save (#251 PR B2, after QA): a late fix whose day-scoped
    /// write would insert exactly as many new rows as one chunk (`rebuildChunkSize`) stays day-scoped and saves
    /// once; with the chunk one row smaller the same pass falls back to a whole rebuild of the region (saved
    /// in chunks); both equal the same delivery rebuilt whole; fails_when=the count includes updates or
    /// deletes, the fallback keeps the day-scoped rows, or the rebuild after the fallback differs;
    /// no_claim=the bound is exercised at a chunk size set to the pass's own count (N and N - 1, N found by a
    /// first run), not at the shipped 2,000; Motion & Fitness appearing at the late fix makes the new rows.
    @Test func aDayScopedSaveOverOneChunkFallsBackToAWholeRebuild() async throws {
        let history = DayScopedRebuildTests.history(seed: 1)
        let fixes = D.marked(history, .unknown)
        let answers = X.activity(for: history)
        let late = fixes.count / 2
        let probe = try await LateFixRuns.compare(fixes, late: late, before: .unavailable, after: answers, chunkSize: 100_000)
        let count = try #require(probe.inserts.max())
        #expect(count >= 2 && probe.whole == 0 && !probe.scoped.isEmpty, "\(probe.inserts) \(probe.whole)")

        let atBound = try await LateFixRuns.compare(fixes, late: late, before: .unavailable, after: answers, chunkSize: count)
        #expect(atBound.differences.isEmpty, "\(atBound.differences)")
        #expect(atBound.whole == 0 && atBound.scoped.count == probe.scoped.count, "at the bound it stays day-scoped")

        let over = try await LateFixRuns.compare(fixes, late: late, before: .unavailable, after: answers, chunkSize: count - 1)
        #expect(over.differences.isEmpty, "\(over.differences)")
        #expect(over.whole >= 1 && over.scoped.count < probe.scoped.count, "over the bound it rebuilds whole")
        print("B2 day-scoped bound: \(count) new rows; at the bound scoped \(atBound.scoped.count), over it whole \(over.whole)")
    }
}
