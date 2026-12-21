//
//  WalkStoreHistoryTests.swift
//  BodegasNYCTests
//
//  #274: the Streets Walked store's change log (SwiftData's persistent
//  history) is trimmed to `WalkStoreHistory.window`, through the matching
//  actor, after the first foreground pass of a launch and then daily. The
//  stores here are on disk, as the app's is.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct WalkStoreHistoryTests {
    private typealias F = StreetFixtures
    private typealias R = RegionFixtures

    /// Every row of every Streets Walked model, as text, table by table.
    struct Rows: Equatable {
        let tables: [String: [String]]

        init(_ container: ModelContainer) throws {
            let context = ModelContext(container)
            func rows<T: PersistentModel>(_ type: T.Type, _ row: (T) -> String) throws -> (String, [String]) {
                (String(describing: type), try context.fetch(FetchDescriptor<T>()).map(row).sorted())
            }
            tables = Dictionary(uniqueKeysWithValues: [
                try rows(WalkedPoint.self) {
                    "\($0.id) \($0.latitude) \($0.longitude) \($0.recordedAt.timeIntervalSinceReferenceDate) "
                        + "\($0.isMatched) \($0.storedRide) \($0.importBatch?.uuidString ?? "-")"
                },
                try rows(RegionBlock.self) { "\($0.region) \($0.mode) \($0.storedPhysicalID) \($0.storedMask)" },
                try rows(RegionDayBlock.self) {
                    "\($0.region) \($0.mode) \($0.day) \($0.storedPhysicalID) \($0.storedMask)"
                },
                try rows(RegionDay.self) { "\($0.region) \($0.mode) \($0.day) \($0.meters)" },
                try rows(RegionMatchState.self) {
                    "\($0.region) \($0.datasetStamp) \($0.dayIndexVersion) \($0.estimatedThroughDay ?? -1)"
                },
                try rows(WalkedBlock.self) { "\($0.storedPhysicalID) \($0.storedMask)" },
                try rows(WalkedDayBlock.self) { "\($0.day) \($0.storedPhysicalID) \($0.storedMask)" },
                try rows(WalkedDay.self) { "\($0.day) \($0.meters)" },
                try rows(WalkedMatchState.self) {
                    "\($0.datasetStamp) \($0.dayIndexVersion) \($0.estimatedThroughDay ?? -1)"
                }
            ])
        }
    }

    /// A fresh on-disk store in its own folder, deleted with the folder.
    final class DiskStore {
        let directory = URL.temporaryDirectory.appending(path: "WalkStoreHistory-\(UUID().uuidString)")
        var url: URL { directory.appending(path: "walks.store") }

        init() throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: directory) }

        /// A new container on the file, as a launch opens it.
        func open() throws -> ModelContainer {
            try ModelContainer(for: Schema(StreetsWalkedSchema.models), configurations: ModelConfiguration(url: url))
        }
    }

    static func history(_ container: ModelContainer) throws -> [DefaultHistoryTransaction] {
        try ModelContext(container).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())
    }

    /// Matched walks in region 1 (the corner grid) from a real pass, saved
    /// over several transactions; with `legacyRows`, a row of each legacy
    /// model too (a later pass would copy those into the region tables).
    private static func seedMatchedStore(_ container: ModelContainer, legacyRows: Bool) async throws {
        try F.seed(F.walk(from: (0, 0), to: (100, 0)), in: ModelContext(container))
        try F.seed(F.walk(from: (0, 80), to: (100, 80), startTime: 86_400), in: ModelContext(container))
        let actor = R.shippedActor(container, loader: R.countingLoader())
        guard case .updated = await actor.catchUp() else {
            Issue.record("the seeding pass did not save")
            return
        }
        guard legacyRows else { return }
        let context = ModelContext(container)
        context.insert(WalkedBlock(physicalID: 100, mask: 0x3FF))
        context.insert(WalkedDayBlock(day: WalkedDayKey(value: 20_270_115), physicalID: 100, mask: 0x3FF))
        context.insert(WalkedDay(day: WalkedDayKey(value: 20_270_115), meters: 81.5))
        context.insert(WalkedMatchState(datasetStamp: 7))
        try context.save()
    }

    /// protects=#274's window: a trim through the actor deletes every transaction recorded before `now`
    /// minus `WalkStoreHistory.window` and keeps every one after it, and every fix, block, day and state row
    /// (the region tables and the legacy ones) is the same before and after; fails_when=the trim keeps old
    /// history, deletes history inside the window, or changes any row; no_claim=real ages (transactions here
    /// are milliseconds apart, so `now` is moved instead), or SQLite page reuse (the opt-in real-store test).
    @Test func aTrimDeletesHistoryOlderThanTheWindowAndNoRows() async throws {
        let disk = try DiskStore()
        let container = try disk.open()
        try await Self.seedMatchedStore(container, legacyRows: true)
        let older = try Self.history(container).count
        #expect(older >= 4, "the seeds, the pass and the legacy rows each saved")
        try await Task.sleep(for: .milliseconds(50))
        let cutoff = Date()
        try await Task.sleep(for: .milliseconds(50))
        let recent = ModelContext(container)
        let late = F.baseDate.addingTimeInterval(200_000)
        recent.insert(WalkedPoint(latitude: 40.751, longitude: -73.99, recordedAt: late))
        try recent.save()
        let rows = try Rows(container)
        #expect(rows.tables["RegionBlock"]?.isEmpty == false && rows.tables["RegionDay"]?.isEmpty == false)

        let actor = R.shippedActor(container, loader: R.countingLoader())
        let trim = try #require(await actor.trimHistoryIfDue(now: cutoff.addingTimeInterval(WalkStoreHistory.window)))
        _ = await trim.value

        let kept = try Self.history(container)
        #expect(kept.count == 1, "only the save after the cutoff")
        #expect(kept.allSatisfy { $0.timestamp >= cutoff })
        #expect(try Rows(container) == rows)
    }

    /// protects=#274's safety: a store with history keeps tracking after a trim of all of it, so it is never
    /// forced read-only (Core Data's rule for a store with history opened without tracking); reopened as the
    /// next launch opens it, it saves a new walk, a pass matches it, and no earlier row or tenth is lost;
    /// fails_when=the reopened store refuses the save, loses a row, or the new fix stays unmatched;
    /// no_claim=a device's file system, or the owner's real store (the opt-in real-store test).
    @Test func aTrimmedStoreReopensWritable() async throws {
        let disk = try DiskStore()
        var before: Rows
        do {
            let container = try disk.open()
            try await Self.seedMatchedStore(container, legacyRows: false)
            before = try Rows(container)
            let actor = R.shippedActor(container, loader: R.countingLoader())
            _ = await actor.trimHistoryIfDue(now: Date().addingTimeInterval(WalkStoreHistory.window + 60))?.value
            #expect(try Self.history(container).isEmpty)
        }

        let reopened = try disk.open()
        #expect(try Rows(reopened) == before)
        let context = ModelContext(reopened)
        let late = F.walk(from: (100, 0), to: (100, 80), startTime: 172_800)
        try F.seed(late, in: context)
        let actor = R.shippedActor(reopened, loader: R.countingLoader())
        guard case .updated = await actor.catchUp() else {
            Issue.record("the pass after the trim did not save")
            return
        }
        let points = try ModelContext(reopened).fetch(FetchDescriptor<WalkedPoint>())
        #expect(points.count == before.tables["WalkedPoint"]!.count + late.count)
        #expect(points.filter { !$0.isMatched }.isEmpty)
        #expect(try Self.history(reopened).isEmpty == false, "history is still tracked")
        // The third day's rows are new and block 201 gains tenths; nothing earlier is lost.
        let after = try Rows(reopened)
        for table in ["WalkedPoint", "RegionDayBlock", "RegionDay"] {
            #expect(Set(before.tables[table]!).isSubset(of: Set(after.tables[table]!)), "\(table)")
        }
        #expect(after.tables["RegionDay"]!.count == before.tables["RegionDay"]!.count + 1, "the third day")
        let (old, new) = (Self.masks(before), Self.masks(after))
        let keepsTenths = old.allSatisfy { id, mask in (new[id] ?? 0) & mask == mask }
        #expect(keepsTenths, "every block keeps its tenths")
        #expect(new[201] != old[201], "the late walk adds tenths to block 201")
    }

    /// Region 1's walking masks by block id, from `RegionBlock` rows.
    private static func masks(_ rows: Rows) -> [Int: Int] {
        var masks: [Int: Int] = [:]
        for row in rows.tables["RegionBlock"] ?? [] {
            let fields = row.split(separator: " ").compactMap { Int($0) }
            if fields[0] == 1, fields[1] == 0 { masks[fields[2]] = fields[3] }
        }
        return masks
    }

    /// protects=#274 QA: a batch's size adapts to its time and to the next transaction's size: halved over
    /// the target, doubled under half of it, within its range, then cut to the change budget at the next
    /// transaction's size; fails_when=the size moves the wrong way, leaves its range, or ignores the next
    /// transaction; no_claim=the times themselves (the scale test).
    @Test func aBatchSizeAdaptsToItsTimeAndTheNextTransaction() {
        var size = WalkStoreHistory.BatchSize()
        let start = size.limit
        size.adapt(to: .milliseconds(10), nextChanges: 1)
        #expect(size.limit == start * 2)
        size.adapt(to: .milliseconds(70), nextChanges: 1)
        #expect(size.limit == start * 2, "between half the target and the target: kept")
        size.adapt(to: .milliseconds(300), nextChanges: 1)
        #expect(size.limit == start)
        for _ in 0 ..< 20 { size.adapt(to: .milliseconds(1), nextChanges: 1) }
        #expect(size.limit == size.range.upperBound)
        size.adapt(to: .milliseconds(1), nextChanges: 5_000)
        #expect(size.limit == size.changeBudget / 5_000, "a rebuild's page next: the budget's worth")
        size.adapt(to: .milliseconds(1), nextChanges: 300_000)
        #expect(size.limit == 1, "a transaction over the budget goes alone")
        for _ in 0 ..< 20 { size.adapt(to: .seconds(1), nextChanges: 1) }
        #expect(size.limit == size.range.lowerBound)
    }

    /// protects=#274's schedule: the first foreground pass of a launch (`catchUp(showing:)`) queues a trim,
    /// later passes within `WalkStoreHistory.interval` do not, and a pass a day later does again;
    /// `catchUp()` (tests, no screen) never does; fails_when=passes trim every time, never, or the interval
    /// is not honoured; no_claim=the trim's own effect (the two tests above).
    @Test func theFirstPassOfALaunchQueuesOneTrimADay() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(F.walk(from: (0, 0), to: (100, 0)), in: container.mainContext)
        let actor = R.shippedActor(container, loader: R.countingLoader())
        _ = await actor.catchUp()
        #expect(await actor.historyTrimmedAt == nil)

        _ = await actor.catchUp(showing: 1)
        let first = try #require(await actor.historyTrimmedAt)
        _ = await actor.catchUp(showing: 1)
        #expect(await actor.historyTrimmedAt == first)

        #expect(await actor.trimHistoryIfDue(now: first.addingTimeInterval(WalkStoreHistory.interval - 1)) == nil)
        let later = first.addingTimeInterval(WalkStoreHistory.interval)
        let trim = try #require(await actor.trimHistoryIfDue(now: later))
        _ = await trim.value
        #expect(await actor.historyTrimmedAt == later)
    }
}
