//
//  WalkStoreHistoryTests+Batches.swift
//  BodegasNYCTests
//
//  #274 QA: the trim's batches. It deletes in batches until nothing before
//  its cutoff is left, a job queued meanwhile runs between two batches, and
//  a batch is sized by the next transaction's changes as well as by time.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

extension WalkStoreHistoryTests {
    /// `count` fixes, one a save: a transaction each, as the recorder makes.
    static func saveSingleFixes(_ count: Int, in container: ModelContainer, from start: TimeInterval) throws {
        let context = ModelContext(container)
        for index in 0 ..< count {
            let recordedAt = StreetFixtures.baseDate.addingTimeInterval(start + Double(index) * 10)
            context.insert(WalkedPoint(latitude: 40.751, longitude: -73.99, recordedAt: recordedAt))
            try context.save()
        }
    }

    /// Transactions recorded before `cutoff` (from any actor).
    nonisolated static func historyCount(_ container: ModelContainer, before cutoff: Date) throws -> Int {
        try ModelContext(container).fetchHistory(
            HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.timestamp < cutoff })
        ).count
    }

    /// protects=#274 QA: a trim runs in batches (here two transactions each) until no transaction before its
    /// cutoff is left, then stops, keeps the later ones and leaves every row as it was; fails_when=a batch
    /// deletes past its limit, the loop stops with old history left or never stops; no_claim=the batch size
    /// on a real history (`BatchSize` adapts it by time; the scale test measures it).
    @Test(.timeLimit(.minutes(1))) func aTrimDeletesInBatchesUntilNoneIsLeft() async throws {
        let disk = try DiskStore()
        let container = try disk.open()
        try Self.saveSingleFixes(13, in: container, from: 0)
        try await Task.sleep(for: .milliseconds(50))
        let cutoff = Date()
        try await Task.sleep(for: .milliseconds(50))
        try Self.saveSingleFixes(2, in: container, from: 1_000)
        let rows = try Rows(container)
        #expect(try Self.historyCount(container, before: cutoff) == 13)

        let actor = RegionFixtures.shippedActor(container, loader: RegionFixtures.countingLoader())
        let fixed = WalkStoreHistory.BatchSize(limit: 2, range: 2 ... 2)
        let now = cutoff.addingTimeInterval(WalkStoreHistory.window)
        let trim = try #require(await actor.trimHistoryIfDue(now: now, batches: fixed))
        let run = await trim.value

        #expect(run.batches == 7, "13 transactions, two a batch")
        #expect(try Self.historyCount(container, before: cutoff) == 0)
        #expect(try Self.history(container).count == 2, "the later saves are kept")
        #expect(try Rows(container) == rows)
    }

    /// protects=#274 QA: the trim is one queued job per batch, so a job queued while it runs (a pass, a
    /// history read) runs before its last batch, not after the whole trim; fails_when=the trim runs as one
    /// job, or its batches jump the queue; no_claim=how long a batch holds the store's write lock against
    /// the main context's saves (the scale test).
    @Test(.timeLimit(.minutes(1))) func aJobQueuedDuringATrimRunsBeforeItsLastBatch() async throws {
        let disk = try DiskStore()
        let container = try disk.open()
        let total = 200
        try Self.saveSingleFixes(total, in: container, from: 0)
        try await Task.sleep(for: .milliseconds(50))
        let cutoff = Date()

        let actor = RegionFixtures.shippedActor(container, loader: RegionFixtures.countingLoader())
        let one = WalkStoreHistory.BatchSize(limit: 1, range: 1 ... 1)
        let now = cutoff.addingTimeInterval(WalkStoreHistory.window)
        let trim = try #require(await actor.trimHistoryIfDue(now: now, batches: one))
        // Queued once the first batch has run, so the job lands between batches.
        while try Self.historyCount(container, before: cutoff) == total { try await Task.sleep(for: .milliseconds(2)) }
        let leftWhenQueued = await actor.enqueue { actor in
            (try? Self.historyCount(actor.container, before: cutoff)) ?? -1
        }
        let run = await trim.value

        #expect(0 < leftWhenQueued && leftWhenQueued < total, "the job ran between two batches")
        #expect(run.batches == total)
        #expect(try Self.historyCount(container, before: cutoff) == 0)
    }

    /// Changes in the transactions recorded before `cutoff`.
    static func changeCount(_ container: ModelContainer, before cutoff: Date) throws -> Int {
        try ModelContext(container).fetchHistory(
            HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.timestamp < cutoff })
        ).reduce(0) { $0 + $1.changes.count }
    }

    /// protects=#274 QA round 2: a batch is sized by the next transaction's changes as well as by time, so a
    /// run of one-change transactions (the recorder's) that grows the batch never lets it swallow a run of
    /// large ones behind it (a rebuild's pages): a batch that starts at a large transaction stays within the
    /// change budget, and none holds more than `range` transactions of the largest size; fails_when=the next
    /// transaction's size is ignored (a batch starting at a 50-change one deletes 4 of them, 200 changes) or
    /// the range is not honoured; no_claim=times (an injected budget of 100 changes stands in for 100,000).
    @Test(.timeLimit(.minutes(1))) func aBatchNeverSwallowsARunOfLargeTransactions() async throws {
        let disk = try DiskStore()
        let container = try disk.open()
        try Self.saveSingleFixes(40, in: container, from: 0)
        let pages = ModelContext(container)
        for page in 0 ..< 10 {
            for index in 0 ..< 50 {
                let recordedAt = StreetFixtures.baseDate.addingTimeInterval(10_000 + Double(page * 50 + index))
                pages.insert(WalkedPoint(latitude: 40.752, longitude: -73.99, recordedAt: recordedAt))
            }
            try pages.save()
        }
        try Self.saveSingleFixes(10, in: container, from: 20_000)
        try await Task.sleep(for: .milliseconds(50))
        let cutoff = Date()
        #expect(try Self.changeCount(container, before: cutoff) == 40 + 500 + 10)

        // A target no batch reaches, so time only ever doubles the size: the budget and range must hold it.
        var size = WalkStoreHistory.BatchSize(limit: 1, range: 1 ... 4, target: .seconds(60), changeBudget: 100)
        var next: Int? = 1 // the oldest transaction is a recorded fix
        var left = try Self.changeCount(container, before: cutoff)
        var batches: [(first: Int, deleted: Int)] = []
        while let first = next, batches.count < 1_000 {
            next = try WalkStoreHistory.trimBatch(in: container, before: cutoff, limit: size.limit)
            let now = try Self.changeCount(container, before: cutoff)
            batches.append((first, left - now))
            left = now
            if let next { size.adapt(to: .zero, nextChanges: next) }
        }

        #expect(left == 0)
        #expect(batches.allSatisfy { $0.deleted <= 4 * 50 }, "\(batches)")
        let startingLarge = batches.filter { $0.first == 50 }
        #expect(!startingLarge.isEmpty)
        #expect(startingLarge.allSatisfy { $0.deleted <= 100 }, "\(startingLarge)")
    }
}
