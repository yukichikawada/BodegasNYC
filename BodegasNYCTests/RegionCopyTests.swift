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

    /// Every table of the store as plain values: raw fixes (every stored
    /// field), legacy rows and region rows.
    struct Everything: Equatable {
        var points: Set<[String]>
        var legacy: Rows
        var region: Rows
    }

    private static func everything(_ container: ModelContainer) throws -> Everything {
        let points = try ModelContext(container).fetch(FetchDescriptor<WalkedPoint>()).map {
            [
                $0.id.uuidString, "\($0.latitude)", "\($0.longitude)", "\($0.recordedAt.timeIntervalSinceReferenceDate)",
                "\($0.isMatched)", "\($0.storedRide)", $0.importBatch?.uuidString ?? "-"
            ]
        }
        return Everything(points: Set(points), legacy: try legacyRows(container), region: try regionRows(container))
    }

    /// protects=A15's second launch: after the first launch's copy and passes, a second launch on the store
    /// reopened from disk leaves every table as it found it: every raw fix field, the (empty) legacy tables
    /// and every region row read back equal from another fresh reopen, and it plans nothing. `legacyCopyCount
    /// == 0` is only a secondary check: it cannot tell a skipped copy from one that ran and found nothing,
    /// so the row comparison is what shows the no-op; fails_when=the copy or a pass writes anything on the
    /// second launch (a stamp, a version, an estimate, a fix flag) or the copied state looks stale;
    /// no_claim=SQLite's own housekeeping on open (WAL, metadata) is not compared, only table contents.
    @Test(arguments: Fixture.allCases)
    func aSecondLaunchWritesNothing(_ fixture: Fixture) throws {
        let (directory, url) = try Self.copyFixture(fixture)
        defer { try? FileManager.default.removeItem(at: directory) }
        let afterFirst: Everything
        do {
            let container = try Self.open(url)
            _ = try Self.drain(try Self.store(container, fixture))
        }
        do {
            afterFirst = try Self.everything(try Self.open(url))
        }
        #expect(afterFirst.legacy == Rows() && !afterFirst.region.blocks.isEmpty)
        do {
            let second = try Self.open(url)
            let store = try Self.store(second, fixture)
            #expect(try store.plan() == nil)
            _ = try store.summary()
            _ = try store.history(mode: .walking)
            #expect(store.legacyCopyCount == 0 && store.rebuildCount == 0 && store.backfillCount == 0)
        }
        #expect(try Self.everything(try Self.open(url)) == afterFirst)
    }

    /// protects=A15's failed save, on disk: a copy whose save fails rolls back whole, so the store file,
    /// reopened in a new container, still holds every legacy row exactly as before and no region row; until a
    /// copy succeeds the store throws on every read (the matcher reports `.failed`: "couldn't be counted",
    /// never an empty count); a copy on the reopened store then succeeds, and a further reopen reads the
    /// region rows equal to the old legacy rows and the legacy tables empty; fails_when=a failed copy reaches
    /// the file (legacy rows deleted or region rows inserted), or the store reads empty tables as zero;
    /// no_claim=the failure is a throw injected right before `save()`, not a real disk error inside `save()`,
    /// so SQLite's atomicity within one save is assumed, not shown.
    @Test func aFailedCopyLeavesTheLegacyRowsReadable() throws {
        let (directory, url) = try Self.copyFixture(.oneF0FF8A)
        defer { try? FileManager.default.removeItem(at: directory) }
        struct DiskFull: Error {}
        let before: Everything
        do {
            let container = try Self.open(url)
            before = try Self.everything(container)
            let store = try Self.store(container, .oneF0FF8A)
            store.beforeLegacyCopySave = { throw DiskFull() }
            #expect(throws: DiskFull.self) { try store.plan() }
            #expect(throws: DiskFull.self) { try store.summary() }
            #expect(throws: DiskFull.self) { try store.history(mode: .walking) }
            #expect(store.legacyCopyCount == 0)
        }
        #expect(!before.legacy.blocks.isEmpty && before.region == Rows())

        do {
            let reopened = try Self.open(url)
            #expect(try Self.everything(reopened) == before)
            let store = try Self.store(reopened, .oneF0FF8A)
            #expect(try store.plan() == nil)
            #expect(store.legacyCopyCount == 1 && store.rebuildCount == 0)
            #expect(try store.summary().walkedIDs == Set(before.legacy.blocks.keys.map(UInt32.init)))
        }
        let after = try Self.everything(try Self.open(url))
        #expect(after.region == before.legacy && after.legacy == Rows() && after.points == before.points)
    }

    /// protects=Clear History before the first copy, both paths (the static `clearCache` the matcher runs
    /// with no store yet, and `store.clear()`): the store file, reopened, holds no legacy and no region cache
    /// row, raw fixes are left to the caller, and no later copy brings a cleared row back (the copy finds
    /// nothing; a new store copies nothing); fails_when=Clear misses the legacy tables, so the next launch's
    /// copy resurrects cleared blocks, days or the stamp; no_claim=the view model's Clear ordering
    /// (StreetsWalkedViewModelTests).
    @Test(arguments: [false, true])
    func clearHistoryBeforeTheCopyLeavesNothingToCopy(_ throughStore: Bool) throws {
        let (directory, url) = try Self.copyFixture(.oneF0FF8A)
        defer { try? FileManager.default.removeItem(at: directory) }
        let points: Set<[String]>
        do {
            let container = try Self.open(url)
            points = try Self.everything(container).points
            #expect(try Self.legacyCount(container) > 0)
            if throughStore {
                try Self.store(container, .oneF0FF8A).clear()
            } else {
                try WalkedBlockStore.clearCache(in: container)
            }
        }
        do {
            let reopened = try Self.open(url)
            #expect(try Self.everything(reopened) == Everything(points: points, legacy: Rows(), region: Rows()))
            #expect(try WalkedBlockStore.copyLegacyRows(in: reopened) == nil)
            let store = try Self.store(reopened, .oneF0FF8A)
            try store.copyLegacyRowsIfNeeded()
            #expect(store.legacyCopyCount == 0)
        }
        #expect(try Self.everything(try Self.open(url)) == Everything(points: points, legacy: Rows(), region: Rows()))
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
