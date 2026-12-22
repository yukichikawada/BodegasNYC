//
//  MilestoneClearTests.swift
//  BodegasNYCTests
//
//  Clear History and the milestones (#280 owner D3, acceptance criterion 5),
//  through the view model that runs it, and the ledger's own rules.
//

import CoreLocation
import Foundation
import SwiftData
import Synchronization
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneClearTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures

    private func makeViewModel(
        _ container: ModelContainer,
        _ engine: MilestoneEngine,
        willCommit: @escaping @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { _ in }
    ) throws -> StreetsWalkedViewModel {
        let defaults = try #require(UserDefaults(suiteName: "MilestoneClearTests.\(UUID().uuidString)"))
        return StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(),
            modelContainer: container,
            recorder: WalkRecorder(
                modelContainer: container,
                userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access },
                backend: FakeWalkBackend(),
                now: { Date() }
            ),
            userDefaults: defaults,
            motion: FakeMotionProvider(),
            matcher: M.actor(container, engine, willCommit: willCommit),
            firstCountRetryDelay: .zero
        )
    }

    /// Whether the ledger's file was there each time a context saved.
    private final class SaveWatch: Sendable {
        private let seen = Mutex<[Bool]>([])
        var ledgerWasThere: [Bool] { seen.withLock { $0 } }
        func note(_ isThere: Bool) { seen.withLock { $0.append(isThere) } }
    }

    /// protects=D3's order and AC 5: the ledger file is gone before the
    /// save that deletes the fixes, no ledger is left after, "next up" is
    /// back at zero, and a walk after the clear is earned again as new with
    /// no reveal; fails_when=a crash between the two could leave milestones
    /// without the walks behind them, the reveal survives, or nothing can be
    /// earned after a clear; no_claim=a real crash.
    @Test func clearRemovesTheLedgerBeforeAnyFix() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let viewModel = try makeViewModel(container, bench.engine())
        await viewModel.refreshWalkedBlocks()
        #expect(try bench.saved().reveal == .pending)

        let watch = SaveWatch()
        let token = NotificationCenter.default.addObserver(
            forName: ModelContext.willSave, object: container.mainContext, queue: nil
        ) { _ in watch.note(bench.fileExists) }
        try await viewModel.clearHistory(at: M.noon(4))
        NotificationCenter.default.removeObserver(token)
        #expect(watch.ledgerWasThere == [false])
        #expect(!bench.fileExists)
        let next = await viewModel.matcher.nextMilestones(regionID: 1)
        #expect(next.first?.id == "coverage.1.all.1" && next.allSatisfy { $0.current == 0 })

        try F.seed(M.walk300(4), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        let record = try bench.saved()
        #expect(Set(record.entries.map(\.id)) == M.oneBlock)
        #expect(record.entries.allSatisfy { !$0.seen && $0.day == M.key(4) })
        #expect(record.reveal == .none)
    }

    /// protects=D3 and E1's race, made deterministic: a detection holds its
    /// results, about to write, when Clear History runs; nothing of the
    /// deleted walk is written, then or later, the clear never waited on it,
    /// and only the fixes after the tap are earned again; fails_when=the
    /// held results reach the file after the clear, or a post-tap walk is
    /// not earned; no_claim=every other interleaving (the ledger refuses
    /// writes from before the delete until the queued clear, tested below).
    @Test func aClearDuringADetectionLeavesNothingOfDeletedHistory() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(4) + M.walk300(5), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let park = PassPark(at: .milestones)
        let viewModel = try makeViewModel(container, bench.engine()) { park.hook($0) }
        let refresh = Task { await viewModel.refreshWalkedBlocks() }
        while !park.isParked { await Task.yield() }

        let generation = viewModel.matcher.generation
        let clear = Task { try await viewModel.clearHistory(at: M.noon(5).addingTimeInterval(-3_600)) }
        while viewModel.matcher.generation == generation { await Task.yield() }
        #expect(park.isParked)
        #expect(!bench.fileExists)
        park.release()
        try await clear.value
        await refresh.value
        while viewModel.isRefreshing { await Task.yield() }

        #expect(!park.timedOut)
        let entries = try bench.entries()
        #expect(Set(entries.keys) == M.oneBlock)
        #expect(entries.values.allSatisfy { $0.day == M.key(5) })
        #expect(Set(bench.told) == M.oneBlock && bench.told.count == M.oneBlock.count)
    }

    // MARK: The ledger alone

    private func found(_ id: String, day: Int, isOld: Bool = false) throws -> MilestoneChanges.Found {
        let entry = MilestoneEntry(
            id: id, earnedDay: M.key(day).value, recordedAt: M.noon(day), seen: isOld, celebrated: isOld
        )
        return .init(milestone: try #require(MilestoneCatalog.milestone(id: id)), entry: entry, isOld: isOld)
    }

    /// protects=between `beginClear` and `finishClear` the ledger refuses
    /// every write, whatever its generation check says, and a second clear
    /// under way keeps it closed; fails_when=a pass started after the clear
    /// began writes milestones from fixes about to be deleted;
    /// no_claim=the view model's calls (above).
    @Test func theLedgerIsClosedWhileAClearIsUnderWay() async throws {
        let bench = MilestoneBench(now: M.noon(1))
        let ledger = bench.ledger()
        let changes = MilestoneChanges(found: [try found("first.walked", day: 1)])
        _ = await ledger.open(regionsWithMasks: [], isCurrent: { true })
        try await ledger.beginClear()
        try await ledger.beginClear()
        #expect(await ledger.open(regionsWithMasks: [], isCurrent: { true }) == nil)
        #expect(await !ledger.commit(changes, isCurrent: { true }))
        await ledger.finishClear()
        #expect(await ledger.open(regionsWithMasks: [], isCurrent: { true }) == nil)
        #expect(!bench.fileExists)
        await ledger.finishClear()
        #expect(await ledger.open(regionsWithMasks: [], isCurrent: { true }) != nil)
        #expect(await ledger.commit(changes, isCurrent: { true }))
        #expect(try bench.saved().entries.map(\.id) == ["first.walked"])
        #expect(bench.told == ["first.walked"])
    }

    /// protects=a ledger that cannot be removed stops the clear: the call
    /// throws, the fixes and the milestones are both still there, and later
    /// passes still write; fails_when=history is deleted under milestones
    /// that stay, or the ledger is left closed; no_claim=what the screen
    /// says then.
    @Test func aLedgerThatCannotBeRemovedKeepsTheHistory() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(1))
        let viewModel = try makeViewModel(container, bench.engine())
        await viewModel.refreshWalkedBlocks()
        let folder = bench.url.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        await #expect(throws: (any Error).self) { try await viewModel.clearHistory(at: M.noon(4)) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<WalkedPoint>()) == M.walk100(1).count)
        #expect(Set(try bench.entries().keys) == M.oneBlock)
        try F.seed(M.walk300(2), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        #expect(try bench.entries()["coverage.1.1.25"] != nil)
    }

    /// protects=design DS7: seen and celebrated are two facts, kept on disk:
    /// closing a card marks its milestones seen and leaves a big one's
    /// celebration to play once; small ones and old ones have none to play;
    /// the reveal is shown once; fails_when=seeing spends the celebration, or
    /// a relaunch forgets either; no_claim=the screens that call these.
    @Test func seenAndCelebratedAreKeptApart() async throws {
        let bench = MilestoneBench(now: M.noon(3))
        let ledger = bench.ledger()
        _ = await ledger.open(regionsWithMasks: [], isCurrent: { true })
        await ledger.commit(MilestoneChanges(found: [
            try found("coverage.1.1.25", day: 1, isOld: true), try found("coverage.1.1.5", day: 3),
            try found("coverage.1.1.50", day: 3), try found("blocks.1.1000", day: 2)
        ]), isCurrent: { true })
        var record = try bench.saved()
        #expect(record.earned().map(\.id) == ["coverage.1.1.50", "coverage.1.1.5", "blocks.1.1000", "coverage.1.1.25"])
        #expect(record.unseen().map(\.id) == ["coverage.1.1.50", "coverage.1.1.5", "blocks.1.1000"])
        #expect(record.uncelebrated().map(\.id) == ["coverage.1.1.50", "blocks.1.1000"])

        await ledger.markSeen(["coverage.1.1.50", "coverage.1.1.5"])
        await ledger.markCelebrated("blocks.1.1000")
        await ledger.markRevealShown()
        let writes = await ledger.writeCount
        await ledger.markRevealShown()
        await ledger.markSeen(["coverage.1.1.5", "no.such"])
        #expect(await ledger.writeCount == writes)
        record = try bench.saved()
        #expect(record.unseen().isEmpty)
        #expect(record.uncelebrated().map(\.id) == ["coverage.1.1.50"])
        #expect(record.reveal == .shown)
        #expect(await bench.ledger().record() == record)
    }

    /// protects=E3's file: beside the store, and in a folder of its own for a
    /// store in memory (so UI-test fixtures never share one); fails_when=two
    /// in-memory stores share a ledger, or the app's leaves the store's
    /// folder; no_claim=the protection class, which the simulator does not
    /// enforce.
    @Test func theFileIsBesideTheStore() throws {
        let folder = URL.temporaryDirectory.appending(path: "MilestoneStore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let onDisk = try ModelContainer(
            for: Schema(StreetsWalkedSchema.models),
            configurations: ModelConfiguration(url: folder.appending(path: "default.store"))
        )
        let beside = MilestoneEngine.ledgerURL(besideStoreOf: onDisk)
        #expect(beside.standardizedFileURL.path == folder.appending(path: "milestones.json").standardizedFileURL.path)
        let first = MilestoneEngine.ledgerURL(besideStoreOf: try makeInMemoryModelContainer())
        let second = MilestoneEngine.ledgerURL(besideStoreOf: try makeInMemoryModelContainer())
        #expect(first != second)
    }

    /// protects=telemetry: one `milestone_earned` per new milestone with its
    /// family and size only, and one error of type and code for an unreadable
    /// ledger; fails_when=an id, place or tier reaches a sink; no_claim=the
    /// vendors' own properties.
    @Test func telemetryCarriesFamilyAndSizeOnly() throws {
        let (telemetry, sink) = makeRecordingTelemetry()
        let ids = ["coverage.1.1.10", "miles.2.10", "freeway.2.405", "freeway.2.405.north", "first.walked"]
        telemetry.report(.earned(ids.compactMap { MilestoneCatalog.milestone(id: $0) }))
        #expect(sink.events.map(\.name) == Array(repeating: "milestone_earned", count: 5))
        #expect(sink.events.map { $0.properties["family"] } == [
            .string("coverage"), .string("miles"), .string("freeway"), .string("freeway_direction"), .string("first")
        ])
        #expect(sink.events.map { $0.properties["size"] } == [
            .string("big"), .string("small"), .string("big"), .string("big"), .string("small")
        ])
        #expect(sink.events.allSatisfy { Set($0.properties.keys) == ["family", "size"] })
        telemetry.report(.unreadable(CocoaError(.propertyListReadCorrupt)))
        #expect(sink.reports.map(\.context) == ["milestones.ledger"])
    }
}
