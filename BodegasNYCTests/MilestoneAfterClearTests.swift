//
//  MilestoneAfterClearTests.swift
//  BodegasNYCTests
//
//  What is found after a Clear History (#280): walks made before the next
//  pass, and a clear that failed or was killed part way.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneAfterClearTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures

    private func deleteFixes(_ container: ModelContainer) throws {
        try container.mainContext.delete(model: WalkedPoint.self)
        try container.mainContext.save()
    }

    /// protects=a first run is dated at the clear: with a clear on day 4, no
    /// pass after it, a walk on day 5 and the next open on day 6, that walk's
    /// milestones are new and unseen, told once, with no reveal;
    /// fails_when=the first run waits for the next pass, so the walk is old
    /// and says nothing; no_claim=what records a walk in the background.
    @Test func aWalkBetweenTheClearAndTheNextOpenIsNew() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk300(1), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let viewModel = try M.viewModel(container, bench.engine())
        await viewModel.refreshWalkedBlocks()
        try await viewModel.clearHistory(at: M.noon(4))
        #expect(try bench.saved() == MilestoneRecord(firstRanAt: M.noon(4)))

        try F.seed(M.walk100(5), in: container.mainContext)
        bench.setNow(M.noon(6))
        _ = await M.actor(container, bench.engine()).catchUp()
        let record = try bench.saved()
        #expect(Set(record.entries.map(\.id)) == M.oneBlock)
        #expect(record.entries.allSatisfy { $0.day == M.key(5) && !$0.seen && !$0.celebrated })
        #expect(record.reveal == .none)
        #expect(Set(bench.told) == M.oneBlock && bench.told.count == M.oneBlock.count)
    }

    /// protects=a cache clear that fails leaves nothing to find: the masks of
    /// the deleted walk are cleared before the next pass, so a walk the same
    /// day earns one block's milestones, not two, and while the clear keeps
    /// failing nothing is found; fails_when=leftovers are found again, which
    /// on the first run's own day would be as new; no_claim=why a store
    /// refuses a save.
    @Test(arguments: [1, 2])
    func aFailedCacheClearIsFinishedBeforeAnythingIsFound(failures: Int) async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(4), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let commits = FailingCommits(failures: failures, at: .clear)
        let viewModel = try M.viewModel(container, bench.engine()) { try commits.attempt($0) }
        await viewModel.refreshWalkedBlocks()
        let told = bench.told.count
        try await viewModel.clearHistory(at: M.noon(4).addingTimeInterval(3_600))
        #expect(try bench.saved().entries.isEmpty && bench.saved().isClearing)

        let later = M.noon(4).timeIntervalSince(F.baseDate) + 7_200
        try F.seed(F.walk(from: (0, 80), to: (100, 80), startTime: later), in: container.mainContext)
        for pass in 1 ... failures {
            await viewModel.refreshWalkedBlocks()
            #expect(try bench.saved().isClearing == (pass < failures))
            if pass < failures { #expect(try bench.saved().entries.isEmpty) }
        }
        #expect(commits.attempts == failures + 1)
        let entries = try bench.entries()
        #expect(Set(entries.keys) == M.oneBlock && entries.values.allSatisfy { !$0.seen })
        #expect(bench.told.count == told + M.oneBlock.count)
        #expect(viewModel.walkedBlockIDs == [300])
    }

    /// protects=a kill inside Clear History, before or after the fixes'
    /// delete, stood in for by the ledger's half of it alone: at the next
    /// launch deleted walks are not found, and walks the delete never reached
    /// are matched again and found; fails_when=a deleted walk's masks earn,
    /// or the surviving history loses its blocks; no_claim=a real kill.
    @Test(arguments: [true, false])
    func aKilledClearIsFinishedByTheNextLaunch(afterTheDelete: Bool) async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let engine = bench.engine()
        _ = await M.actor(container, engine).catchUp()
        try await engine.ledger.beginClear()
        if afterTheDelete { try deleteFixes(container) }
        try F.seed(M.walk300(4), in: container.mainContext)

        let outcome = await M.actor(container, bench.engine()).catchUp()
        let entries = try bench.entries()
        #expect(try !bench.saved().isClearing)
        if afterTheDelete {
            #expect(RegionFixtures.summary(outcome)?.walkedIDs == [300])
            #expect(Set(entries.keys) == M.oneBlock)
            #expect(entries.values.allSatisfy { $0.day == M.key(4) && !$0.seen })
        } else {
            #expect(RegionFixtures.summary(outcome)?.walkedIDs == [100, 300])
            #expect(entries["first.walked"]?.day == M.key(2) && entries["first.walked"]?.seen == true)
            #expect(entries["coverage.1.1.25"]?.day == M.key(4) && entries["coverage.1.1.25"]?.seen == false)
        }
    }

    /// protects=a delete that fails keeps the history: the clear throws, one
    /// error is reported, and the next pass finds the walks' milestones
    /// again, with their days; fails_when=the ledger stays closed or marked
    /// for good, or the failure is silent; no_claim=their seen flags, which
    /// are gone.
    @Test func aFailedDeleteFindsTheMilestonesAgain() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(2), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let (telemetry, sink) = makeRecordingTelemetry()
        let viewModel = try M.viewModel(container, bench.engine(), telemetry: telemetry)
        await viewModel.refreshWalkedBlocks()
        await #expect(throws: CocoaError.self) {
            try await viewModel.clearingMilestones { throw CocoaError(.fileWriteOutOfSpace) }
        }
        #expect(sink.reports.map(\.context) == ["streets_walked.clear_history"])
        await viewModel.refreshWalkedBlocks()
        let entries = try bench.entries()
        #expect(Set(entries.keys) == M.oneBlock && entries.values.allSatisfy { $0.day == M.key(2) })
        #expect(viewModel.walkedBlockIDs == [100])
    }
    // MARK: A second region

    /// Region 2's saved blocks and metres: block 20 walked once is 100 m.
    private func north(_ container: ModelContainer) throws -> (walked: Set<Int>, meters: Double) {
        let rows = try RegionFixtures.rows(container, region: 2)
        return (rows.walkedIDs, rows.days.values.reduce(0, +))
    }

    private func northWalk(_ start: Date) -> [WalkedPointSnapshot] {
        F.walk(from: (0, 80), to: (100, 80), startTime: start.timeIntervalSince(F.baseDate))
    }

    /// protects=a failed delete keeps every region's history, not only the
    /// one matched on every pass: in the same process the next pass rebuilds
    /// region 2's blocks and metres and finds its milestones again;
    /// fails_when=clearing the cache leaves region 2 marked as scanned this
    /// launch, so its matched fixes are not looked for until a relaunch;
    /// no_claim=why a delete fails.
    @Test func aFailedDeleteKeepsASecondRegion() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(northWalk(M.noon(2)), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let engine = bench.engine()
        let viewModel = try M.viewModel(container, engine, matcher: M.twoRegionActor(container, engine))
        await viewModel.refreshWalkedBlocks()
        let ids = Set(try bench.entries().keys)
        #expect(try north(container).walked == [20] && ids.contains("coverage.2.all.100"))

        await #expect(throws: CocoaError.self) {
            try await viewModel.clearingMilestones { throw CocoaError(.fileWriteOutOfSpace) }
        }
        await viewModel.refreshWalkedBlocks()
        #expect(try !bench.saved().isClearing)
        let after = try north(container)
        #expect(after.walked == [20] && abs(after.meters - 100) < 1, "\(after)")
        #expect(Set(try bench.entries().keys) == ids)
        #expect(try bench.entries().values.allSatisfy { $0.day == M.key(2) })
    }

    /// protects=a walk in region 2 after a clear survives a cache clear that
    /// fails twice: the pass between marks its fixes matched, and the pass
    /// that clears the cache matches them again, without the deleted walk of
    /// the same day (100 m, not 200), and finds its milestones as new;
    /// fails_when=matched fixes of a region without state are not scanned for
    /// again after the cache clear, or the deleted walk's metres stay;
    /// no_claim=why a store refuses a save.
    @Test func aWalkInASecondRegionSurvivesACacheClearThatFailsTwice() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(northWalk(M.noon(4)), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let engine = bench.engine()
        let commits = FailingCommits(failures: 2, at: .clear)
        let matcher = M.twoRegionActor(container, engine) { try commits.attempt($0) }
        let viewModel = try M.viewModel(container, engine, matcher: matcher)
        await viewModel.refreshWalkedBlocks()
        try await viewModel.clearHistory(at: M.noon(4).addingTimeInterval(3_600))

        try F.seed(northWalk(M.noon(4).addingTimeInterval(7_200)), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        #expect(try bench.saved().isClearing && bench.saved().entries.isEmpty)
        let unmatched = FetchDescriptor<WalkedPoint>(predicate: #Predicate { !$0.isMatched })
        #expect(try ModelContext(container).fetchCount(unmatched) == 0)

        await viewModel.refreshWalkedBlocks()
        #expect(commits.attempts == 3)
        #expect(try !bench.saved().isClearing)
        let after = try north(container)
        #expect(after.walked == [20] && abs(after.meters - 100) < 1, "\(after)")
        let entries = try bench.entries()
        #expect(entries["coverage.2.all.100"] != nil)
        #expect(entries.values.allSatisfy { $0.day == M.key(4) && !$0.seen })
    }
}
