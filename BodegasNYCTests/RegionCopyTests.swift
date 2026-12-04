//
//  RegionCopyTests.swift
//  BodegasNYCTests
//
//  The one-time copy of the four legacy Streets Walked models into the
//  region-keyed tables (#249 E1, A15), on the three real fixture stores, and
//  the rollback check (spec Rollback Plan, PR 1).
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct RegionCopyTests {
    private typealias F = StreetFixtures

    /// The three fixture stores, each written by an older schema.
    enum Fixture: String, CaseIterable, Sendable {
        /// 1.0.0: no day rows, day index version 0.
        case oneZeroZero = "streets-walked-1.0.0"
        /// main 6b96c40: day index version 1, no estimate, on the corner grid.
        case sixB96C40 = "streets-walked-6b96c40"
        /// main 1f0ff8a (#249 A10): day index version 2, an estimate day.
        case oneF0FF8A = "streets-walked-1f0ff8a"

        func grid() throws -> StreetGrid {
            self == .sixB96C40 ? StreetFixtures.cornerGrid(stamp: 1) : try StreetGrid.load(.newYorkCity)
        }

        /// The first pass after the copy: never a rebuild.
        var passAfterCopy: WalkedPassKind? {
            self == .oneF0FF8A ? nil : .backfill
        }
    }

    /// Every cached row as plain values, keyed without the region.
    struct Rows: Equatable {
        var blocks: [Int: Int] = [:]
        var dayBlocks: Set<[Int]> = []
        var days: [Int: Double] = [:]
        var state: [Int?]?
    }

    private nonisolated static let later = StreetFixtures.baseDate.addingTimeInterval(30 * 86_400)

    private static func copyFixture(_ fixture: Fixture) throws -> (directory: URL, store: URL) {
        let bundled = try #require(Bundle(for: FakeMotionProvider.self).url(forResource: fixture.rawValue, withExtension: "store"))
        let directory = URL.temporaryDirectory.appending(path: "RegionCopyTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = directory.appending(path: "streets-walked.store")
        try FileManager.default.copyItem(at: bundled, to: store)
        return (directory, store)
    }

    private static func open(_ url: URL, schema: [any PersistentModel.Type] = StreetsWalkedSchema.models) throws -> ModelContainer {
        try ModelContainer(for: Schema(schema), configurations: ModelConfiguration(url: url))
    }

    private static func legacyRows(_ container: ModelContainer) throws -> Rows {
        let context = ModelContext(container)
        var rows = Rows()
        for row in try context.fetch(FetchDescriptor<WalkedBlock>()) { rows.blocks[row.storedPhysicalID] = row.storedMask }
        for row in try context.fetch(FetchDescriptor<WalkedDayBlock>()) {
            rows.dayBlocks.insert([row.day, row.storedPhysicalID, row.storedMask])
        }
        for row in try context.fetch(FetchDescriptor<WalkedDay>()) { rows.days[row.day] = row.meters }
        rows.state = try context.fetch(FetchDescriptor<WalkedMatchState>()).first.map {
            [$0.datasetStamp, $0.dayIndexVersion, $0.estimatedThroughDay]
        }
        return rows
    }

    /// The region-keyed rows, every one of them region 1, walking.
    private static func regionRows(_ container: ModelContainer) throws -> Rows {
        let context = ModelContext(container)
        var rows = Rows()
        let walking = TravelMode.walking.rawValue
        for row in try context.fetch(FetchDescriptor<RegionBlock>()) {
            #expect(row.region == 1 && row.mode == walking)
            rows.blocks[row.storedPhysicalID] = row.storedMask
        }
        for row in try context.fetch(FetchDescriptor<RegionDayBlock>()) {
            #expect(row.region == 1 && row.mode == walking)
            rows.dayBlocks.insert([row.day, row.storedPhysicalID, row.storedMask])
        }
        for row in try context.fetch(FetchDescriptor<RegionDay>()) {
            #expect(row.region == 1 && row.mode == walking)
            rows.days[row.day] = row.meters
        }
        let states = try context.fetch(FetchDescriptor<RegionMatchState>())
        #expect(states.count <= 1 && states.allSatisfy { $0.region == 1 })
        rows.state = states.first.map { [$0.datasetStamp, $0.dayIndexVersion, $0.estimatedThroughDay] }
        return rows
    }

    private static func legacyCount(_ container: ModelContainer) throws -> Int {
        let context = ModelContext(container)
        return try context.fetchCount(FetchDescriptor<WalkedBlock>()) + context.fetchCount(FetchDescriptor<WalkedDayBlock>())
            + context.fetchCount(FetchDescriptor<WalkedDay>()) + context.fetchCount(FetchDescriptor<WalkedMatchState>())
    }

    private static func store(_ container: ModelContainer, _ fixture: Fixture) throws -> WalkedBlockStore {
        let now = Self.later
        return WalkedBlockStore(container: container, grid: try fixture.grid(), region: .newYorkCity, now: { now })
    }

    /// Runs passes until the cache is current; returns their kinds.
    private static func drain(_ store: WalkedBlockStore) throws -> [WalkedPassKind] {
        var kinds: [WalkedPassKind] = []
        while let plan = try store.plan(), kinds.count < 5 {
            #expect(try store.apply(plan, activity: .unavailable) { true })
            kinds.append(plan.kind)
        }
        return kinds
    }

    // MARK: A15

    /// protects=A15 on each real fixture store: the first launch copies every legacy block id and mask, day
    /// row, day's metres and the match state (stamp, day index version, `estimatedThroughDay`) into the
    /// region-keyed tables as region 1, walking; the legacy tables end empty; no rebuild pass follows (the
    /// version 2 store plans nothing at all, the older two only their pending backfill); fails_when=a row is
    /// lost, duplicated, changed or lands in another region or mode, the estimate or stamp is dropped (a
    /// rebuild would follow), or legacy rows survive the copy; no_claim=three small fixture stores stand in for
    /// real ones, and a store too large to copy in the launch budget is not covered.
    @Test(arguments: Fixture.allCases)
    func theCopyMovesEveryRowAsRegionOne(_ fixture: Fixture) throws {
        let (directory, url) = try Self.copyFixture(fixture)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = try Self.open(url)
        let legacy = try Self.legacyRows(container)
        #expect(!legacy.blocks.isEmpty && legacy.state != nil)
        if fixture == .oneF0FF8A {
            #expect(legacy.state == [1_792_226_103, 2, 20270115] && legacy.days.count == 3 && legacy.dayBlocks.count == 8)
        }

        let store = try Self.store(container, fixture)
        try store.copyLegacyRowsIfNeeded()
        #expect(store.legacyCopyCount == 1)
        #expect(try Self.regionRows(container) == legacy)
        #expect(try Self.legacyCount(container) == 0)

        let kinds = try Self.drain(store)
        #expect(kinds.first == fixture.passAfterCopy)
        #expect(!kinds.contains(.rebuild) && store.rebuildCount == 0)
        #expect(try Self.regionRows(container).blocks == legacy.blocks, "a backfill never touches the masks")
    }

    /// protects=A15's second launch: reopening the copied store from disk and running the store again writes
    /// nothing (no copy, no pass) and every region row reads as the first launch left it; fails_when=the copy
    /// runs again (and could clobber newer rows) or the copied state looks stale to the next launch;
    /// no_claim=that SwiftData itself writes nothing on open (only the store's own writes are counted).
    @Test(arguments: Fixture.allCases)
    func aSecondLaunchWritesNothing(_ fixture: Fixture) throws {
        let (directory, url) = try Self.copyFixture(fixture)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first: Rows
        do {
            let container = try Self.open(url)
            _ = try Self.drain(try Self.store(container, fixture))
            first = try Self.regionRows(container)
        }
        let reopened = try Self.open(url)
        let store = try Self.store(reopened, fixture)
        #expect(try store.plan() == nil)
        #expect(store.legacyCopyCount == 0 && store.rebuildCount == 0 && store.backfillCount == 0)
        #expect(try Self.regionRows(reopened) == first)
        #expect(try Self.legacyCount(reopened) == 0)
    }

    /// protects=A15's failed save: a copy whose save fails rolls back whole, so the legacy rows stay intact and
    /// readable and no region row is half written; until it succeeds the store throws on every read (the
    /// matcher reports `.failed`: "couldn't be counted", never an empty count); the next try copies and plans
    /// nothing; fails_when=a failed copy leaves legacy rows deleted or region rows inserted, or the store reads
    /// empty tables as zero; no_claim=the failure is injected right before `save()` (a throwing seam), not a
    /// real disk-full error, so SQLite's own atomicity is assumed, not shown.
    @Test func aFailedCopyLeavesTheLegacyRowsReadable() throws {
        let (directory, url) = try Self.copyFixture(.oneF0FF8A)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = try Self.open(url)
        let legacy = try Self.legacyRows(container)
        struct DiskFull: Error {}
        let store = try Self.store(container, .oneF0FF8A)
        store.beforeLegacyCopySave = { throw DiskFull() }
        #expect(throws: DiskFull.self) { try store.plan() }
        #expect(throws: DiskFull.self) { try store.summary() }
        #expect(throws: DiskFull.self) { try store.history() }
        #expect(try Self.legacyRows(container) == legacy)
        #expect(try Self.regionRows(container) == Rows())
        #expect(store.legacyCopyCount == 0)

        store.beforeLegacyCopySave = {}
        #expect(try store.plan() == nil)
        #expect(store.legacyCopyCount == 1 && store.rebuildCount == 0)
        #expect(try Self.regionRows(container) == legacy)
        #expect(try store.summary().walkedIDs == Set(legacy.blocks.keys.map(UInt32.init)))
    }

    /// protects=the user-facing result of the copy through the matcher: the first catch-up on the version 2
    /// store returns the same walked blocks and per-borough counts the legacy masks give, its walk days and
    /// metres, and the estimate day, with one copy and no rebuild; fails_when=the first count after the update
    /// differs from the last count before it; no_claim=the view model and screens (unchanged, UI tests).
    @Test func theMatcherShowsTheSameWalksAfterTheCopy() async throws {
        let (directory, url) = try Self.copyFixture(.oneF0FF8A)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = try Self.open(url)
        let legacy = try Self.legacyRows(container)
        let grid = try StreetGrid.load(.newYorkCity)
        let masks = Dictionary(uniqueKeysWithValues: legacy.blocks.map { (UInt32($0.key), UInt16($0.value)) })
        let expected = WalkedSummary(masks: masks, grid: grid, region: .newYorkCity)
        let actor = BlockMatchingActor(
            container: container, activityProvider: FakeMotionProvider(), loadGrid: { _ in grid }, onGridLoadFailure: { _ in }
        )
        guard case .updated(let summary, _) = await actor.catchUp() else {
            Issue.record("the first catch-up after the copy did not update")
            return
        }
        #expect(summary.walkedIDs == expected.walkedIDs && !summary.walkedIDs.isEmpty)
        #expect(summary.progress == expected.progress)
        #expect(await actor.legacyCopyCount == 1)
        #expect(await actor.rebuildCount == 0)
        #expect(await actor.backfillCount == 0)
        guard case .ready(let history) = await actor.history() else {
            Issue.record("history did not load after the copy")
            return
        }
        #expect(history.days.map(\.day.value) == [20270114, 20270115, 20270117])
        #expect(history.estimatedThroughDay?.value == 20270115)
    }

    /// protects=a revert to an older build and back: legacy rows written by the reverted build replace region
    /// 1's region-keyed rows in place (changed masks updated, rows the legacy tables lack deleted, the state
    /// overwritten), and another region's rows are untouched; fails_when=stale region 1 rows survive beside
    /// the newer legacy ones, a key is deleted and re-inserted in one save, or region 2 is touched;
    /// no_claim=the reverted build's own behaviour (the rollback test).
    @Test func legacyRowsReplaceRegionOneInPlace() throws {
        let container = try makeInMemoryModelContainer()
        let context = ModelContext(container)
        context.insert(RegionBlock(region: 1, mode: .walking, physicalID: 10, mask: 1))
        context.insert(RegionBlock(region: 1, mode: .walking, physicalID: 11, mask: 1))
        context.insert(RegionBlock(region: 2, mode: .walking, physicalID: 10, mask: 7))
        let day = WalkedDayKey(value: 20270115)
        context.insert(RegionDayBlock(region: 1, mode: .walking, day: day, physicalID: 11, mask: 1))
        context.insert(RegionDay(region: 1, mode: .walking, day: day, meters: 5))
        context.insert(RegionMatchState(region: 1, datasetStamp: 3, dayIndexVersion: 1, estimatedThroughDay: nil))
        context.insert(RegionMatchState(region: 2, datasetStamp: 9, dayIndexVersion: 2, estimatedThroughDay: 20270101))
        context.insert(WalkedBlock(physicalID: 10, mask: 1023))
        context.insert(WalkedBlock(physicalID: 12, mask: 511))
        context.insert(WalkedDayBlock(day: day, physicalID: 10, mask: 1023))
        context.insert(WalkedDay(day: day, meters: 80))
        let state = WalkedMatchState(datasetStamp: 4)
        state.dayIndexVersion = 2
        state.estimatedThroughDay = 20270110
        context.insert(state)
        try context.save()

        let copied = try #require(try WalkedBlockStore.copyLegacyRows(in: container))
        #expect(copied == WalkedBlockStore.LegacyCopy(blocks: 2, dayBlocks: 1, days: 1, states: 1))
        let after = ModelContext(container)
        let blocks = try after.fetch(FetchDescriptor<RegionBlock>()).map { [$0.region, $0.storedPhysicalID, $0.storedMask] }
        #expect(Set(blocks) == [[1, 10, 1023], [1, 12, 511], [2, 10, 7]])
        let dayBlocks = try after.fetch(FetchDescriptor<RegionDayBlock>()).map { [$0.region, $0.day, $0.storedPhysicalID, $0.storedMask] }
        #expect(dayBlocks == [[1, 20270115, 10, 1023]])
        #expect(try after.fetch(FetchDescriptor<RegionDay>()).map(\.meters) == [80])
        let states = try after.fetch(FetchDescriptor<RegionMatchState>()).map { [$0.region, $0.datasetStamp, $0.dayIndexVersion, $0.estimatedThroughDay] }
        #expect(Set(states) == [[1, 4, 2, 20270110], [2, 9, 2, 20270101]])
        #expect(try Self.legacyCount(container) == 0)
        #expect(try WalkedBlockStore.copyLegacyRows(in: container) == nil, "nothing left: writes nothing")
    }

    /// protects=an import committed before the copy has run still makes the next pass rebuild: the import
    /// deletes the legacy state too, so the copy brings the masks over with no stamp; fails_when=the copy
    /// carries a stamp the import meant to invalidate, so imported fixes older than the newest matched one are
    /// never matched; no_claim=region-scoped invalidation (PR 2, A8).
    @Test func anImportBeforeTheCopyStillRebuilds() async throws {
        let (directory, url) = try Self.copyFixture(.oneF0FF8A)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = try Self.open(url)
        // Newer than every fixture fix, so without the deleted stamp the next
        // pass would be incremental, not a rebuild.
        let fix = WalkHistoryFile.Fix(
            id: UUID(), latitude: 40.7549, longitude: -73.9840, recordedAt: F.baseDate.addingTimeInterval(10 * 86_400), ride: 0
        )
        let file = directory.appending(path: "import.mybodegas")
        try WalkHistoryFile.encode([fix], exportedAt: Self.later, appVersion: "1.3.0").write(to: file)
        let transfer = WalkHistoryTransfer(container: container)
        _ = try await transfer.inspect(file, request: 1, now: Self.later)
        guard case .committed(inserted: 1, _) = try await transfer.commit(1, shouldCommit: { true }) else {
            Issue.record("the import did not commit one fix")
            return
        }
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WalkedMatchState>()) == 0)

        let store = try Self.store(container, .oneF0FF8A)
        #expect(try store.plan()?.kind == .rebuild)
        #expect(store.legacyCopyCount == 1)
    }

    // MARK: Rollback (spec Rollback Plan, PR 1)

    /// protects=the Rollback Plan's question, answered by observation: a store written by this PR (copy done,
    /// legacy tables empty, region tables filled) opened with the pre-PR schema (the five legacy models only)
    /// opens, keeps every raw fix, and holds no legacy cache rows, so a reverted build would rebuild its
    /// blocks and days from history; fails_when=the pre-PR schema cannot open the store (a revert would drop
    /// Streets Walked) or raw history is lost; no_claim=the reverted build's own code is not run (its schema
    /// is, since the legacy models are unchanged), and its rebuild loses the saved estimate day.
    @Test func aStoreWrittenByThisBuildOpensWithThePrePRSchema() throws {
        let (directory, url) = try Self.copyFixture(.oneF0FF8A)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let container = try Self.open(url)
            _ = try Self.drain(try Self.store(container, .oneF0FF8A))
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<RegionBlock>()) == 6)
        }
        let reverted = try Self.open(url, schema: StreetsWalkedSchema.legacyModels)
        let context = ModelContext(reverted)
        #expect(try context.fetchCount(FetchDescriptor<WalkedPoint>()) == 60)
        #expect(try context.fetch(FetchDescriptor<WalkedPoint>()).allSatisfy(\.isMatched))
        #expect(try Self.legacyCount(reverted) == 0)
    }
}
