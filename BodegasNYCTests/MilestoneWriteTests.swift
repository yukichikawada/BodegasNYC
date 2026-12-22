//
//  MilestoneWriteTests.swift
//  BodegasNYCTests
//
//  What a pass writes to the milestones ledger and when (#280 acceptance
//  criterion 8, eng E1, E3), over an in-memory store.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneWriteTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures

    /// protects=AC 8: a second evaluation with nothing new, in the same
    /// process or the next, writes nothing; fails_when=a pass rewrites the
    /// file; no_claim=the walk store's own writes.
    @Test func aSecondEvaluationWritesNothing() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(2))
        let engine = bench.engine()
        let actor = M.actor(container, engine)
        _ = await actor.catchUp()
        let writes = await engine.ledger.writeCount
        #expect(writes == 2) // the first run, then what the pass found
        _ = await actor.catchUp()
        _ = await actor.catchUp(showing: 1)
        #expect(await engine.ledger.writeCount == writes)

        let relaunched = bench.engine()
        _ = await M.actor(container, relaunched).catchUp()
        #expect(await relaunched.ledger.writeCount == 0)
    }

    /// protects=E1 without the view model: a Clear History's generation bump
    /// that lands once a detection has its results in hand stops them being
    /// written, and they are found again by the next pass if the fixes are
    /// still there; fails_when=a detection writes after the bump, or loses
    /// milestones for good; no_claim=the whole Clear (`MilestoneClearTests`).
    @Test func aBumpDuringDetectionWritesNothing() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(2))
        let hook = CommitHook(at: .milestones)
        let actor = M.actor(container, bench.engine()) { try hook.fire($0) }
        hook.setOnce { actor.invalidate() }
        _ = await actor.catchUp()
        #expect(hook.fired == 1)
        #expect(try bench.saved().entries.isEmpty)
        #expect(bench.told.isEmpty)
        _ = await actor.catchUp()
        #expect(Set(try bench.entries().keys) == M.oneBlock)
    }

    /// protects=the review's failure table: a ledger that cannot be written
    /// changes nothing in memory and tells nothing, the pass itself still
    /// counts, and the next pass records it all; fails_when=an unwritten
    /// milestone is announced or lost; no_claim=a full disk itself (a folder
    /// without write permission stands in).
    @Test func aFailedWriteIsRetriedByTheNextPass() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(2))
        let engine = bench.engine()
        let actor = M.actor(container, engine)
        _ = await actor.catchUp()
        let folder = bench.url.deletingLastPathComponent().path
        try F.seed(M.walk100(2), in: container.mainContext)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        let outcome = await actor.catchUp()
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(RegionFixtures.summary(outcome)?.walkedIDs == [100])
        #expect(await engine.ledger.record()?.entries.isEmpty == true)
        #expect(bench.told.isEmpty)

        _ = await actor.catchUp()
        #expect(Set(try bench.entries().keys) == M.oneBlock)
        #expect(Set(bench.told) == M.oneBlock)
    }

    /// protects=E3: an unreadable file counts as none: one report, then the
    /// history recorded as old with its dates, and a readable file after;
    /// fails_when=it stops detection, celebrates history, or reports on every
    /// pass; no_claim=what damaged the file.
    @Test func anUnreadableFileStartsAgainAsOld() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(6))
        try bench.writeRaw(Data("{\"entries\":".utf8))
        let actor = M.actor(container, bench.engine())
        _ = await actor.catchUp()
        _ = await actor.catchUp()
        #expect(bench.unreadableCount == 1)
        let entries = try bench.entries()
        #expect(Set(entries.keys) == M.oneBlock)
        #expect(entries.values.allSatisfy { $0.seen && $0.day == M.key(2) })
        #expect(bench.told.isEmpty)
    }

    /// protects=a ledger the system refuses to read (as before the first
    /// unlock) is not taken for a missing one: nothing is written over it,
    /// one report, and the same process reads it whole once it can;
    /// fails_when=a refused read starts an empty ledger, losing what only the
    /// file knows; no_claim=data protection itself (a file without read
    /// permission stands in).
    @Test func aFileThatCannotBeReadYetIsNotReplaced() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(2))
        _ = await M.actor(container, bench.engine()).catchUp()
        let before = try bench.saved()
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: bench.url.path)
        let actor = M.actor(container, bench.engine())
        _ = await actor.catchUp()
        _ = await actor.catchUp()
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: bench.url.path)
        #expect(bench.unreadableCount == 1)
        #expect(try bench.saved() == before)
        try F.seed(M.walk300(3), in: container.mainContext)
        _ = await actor.catchUp()
        #expect(try bench.saved().entries.starts(with: before.entries))
        #expect(try bench.entries()["coverage.1.1.25"] != nil)
    }

    /// protects=E3: an entry whose id this build does not know stays in the
    /// file through a pass that adds others, and is not among the earned
    /// ones a screen reads; fails_when=it is dropped or shown; no_claim=a
    /// newer file version's other fields.
    @Test func anUnknownIDIsKeptAndNotShown() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(2))
        var record = MilestoneRecord(firstRanAt: M.noon(0))
        let unknown = MilestoneEntry(id: "coverage.1.1.33", earnedDay: M.key(1).value, recordedAt: M.noon(1))
        record.entries = [unknown]
        try bench.write(record)
        try F.seed(M.walk100(2), in: container.mainContext)
        _ = await M.actor(container, bench.engine()).catchUp()
        let saved = try bench.saved()
        #expect(saved.entries.first == unknown)
        #expect(saved.entries.count == M.oneBlock.count + 1)
        #expect(Set(saved.earned().map(\.id)) == M.oneBlock)
    }
}
