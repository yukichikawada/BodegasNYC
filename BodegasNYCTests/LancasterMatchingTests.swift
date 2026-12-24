//
//  LancasterMatchingTests.swift
//  BodegasNYCTests
//
//  Lancaster, California as region 2 (#249 PR 2) on the real
//  `la-county-streets.bin`: a made-up walk along ten of its blocks (AC 7),
//  its days in Pacific time (AC 8), the retroactive pass (AC 9), New York
//  City to Lancaster (AC 10), lazy loading (AC 11) and a Lancaster-only
//  import (A8). New York City is the corner fixture grid, so these runs stay
//  fast; `RegionNewYorkUnchangedTests` uses the real NYC stores.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct LancasterMatchingTests {
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// Parsed once for this process: about 2 s in a Debug build (#311).
    private static func lancasterGrid() throws -> StreetGrid { try StreetGridLoader.shared.grid(for: 2) }

    /// 2027-02-10 03:30 in Los Angeles (PST, UTC-8): 06:30 in New York.
    private static let pacificEarlyMorning: Date = {
        var components = DateComponents(year: 2027, month: 2, day: 10, hour: 3, minute: 30)
        components.timeZone = TimeZone(identifier: "America/Los_Angeles")
        return Calendar(identifier: .gregorian).date(from: components)!
    }()

    /// protects=AC 7: a walk along the centrelines of ten consecutive real Lancaster blocks (1,436 m at 1.4
    /// m/s, a fix every 5 s) leaves exactly those ten walked in region 2 and no block row at all in region
    /// 1, with the day's metres within 1% of the street's length; fails_when=a block of the ten is missed, a
    /// neighbouring block (a cross street at one of the 11 junctions) is walked, or anything is written to
    /// New York City; no_claim=fixes are generated on the centreline, so nothing is proven about real GPS drift
    /// or whether the 60 m and 6-of-10 rules suit long suburban blocks (`lancasterLongAndShortBlocks`).
    @Test func aWalkAlongTenLancasterBlocksCreditsExactlyThose() async throws {
        let grid = try Self.lancasterGrid()
        let walk = R.centrelineWalk(R.lancasterStreet, grid: grid, start: F.baseDate)
        #expect(walk.count > 200)
        let container = try makeInMemoryModelContainer()
        try F.seed(walk, in: container.mainContext)
        let actor = R.shippedActor(container, loader: R.countingLoader())
        _ = await actor.catchUp()

        let lancaster = try R.rows(container, region: 2)
        #expect(lancaster.walkedIDs == Set(R.lancasterStreet.map(Int.init)))
        #expect(try R.rows(container, region: 1).blocks.isEmpty)
        let meters = lancaster.days.values.reduce(0, +)
        #expect(abs(meters - 1_436) < 15, "\(meters) m")
        let touched = lancaster.blocks.filter { !R.lancasterStreet.contains(UInt32($0.key)) }
        print("AC 7 neighbours touched, tenths:", touched.mapValues { UInt16($0).nonzeroBitCount })
        guard case .updated(let summary, _) = await actor.summary(regionID: 2) else {
            Issue.record("no Lancaster summary")
            return
        }
        #expect(summary.walkedIDs == Set(R.lancasterStreet))
        // 8,112 Lancaster street blocks since #251 PR A folded short connectors (8,484 before); the county
        // area walks since #251 PR B (eng E1), so it has its own row, with nothing walked in it.
        #expect(summary.progress == [
            AreaProgress(area: .lancaster, walked: 10, total: 8_112),
            AreaProgress(area: .losAngelesCounty, walked: 0, total: 275_723)
        ])
    }

    /// protects=AC 8 through the store: a Lancaster walk starting at 03:30 Pacific is saved under the
    /// previous walk day in region 2, and a New York walk at the same instant (06:30 Eastern) under New York's
    /// own day in region 1, in the same pass, never merged; fails_when=a region keys its days in the other's
    /// zone, or both regions' days land in one row; no_claim=the 4 a.m. rule itself (`WalkedDayKeyTests`).
    @Test func lancasterDaysAreKeyedInPacificTime() async throws {
        let start = Self.pacificEarlyMorning
        let container = try makeInMemoryModelContainer()
        let offset = start.timeIntervalSince(F.baseDate)
        try F.seed(F.walk(from: (0, 12), to: (100, 12), startTime: offset), in: container.mainContext)
        let lancaster = R.centrelineWalk(Array(R.lancasterStreet.prefix(2)), grid: try Self.lancasterGrid(), start: start.addingTimeInterval(600))
        try F.seed(lancaster, in: container.mainContext)
        _ = await R.shippedActor(container, loader: R.countingLoader()).catchUp()

        #expect(try R.rows(container, region: 2).days.keys.sorted() == [2027_02_09])
        #expect(try R.rows(container, region: 1).days.keys.sorted() == [2027_02_10])
        #expect(WalkedDayKey(date: start, in: .newYork).value == 2027_02_10)
    }

    /// protects=AC 9 / spec item 5: a store whose Lancaster fixes were recorded and flipped to matched by a
    /// build without Lancaster (simulated by a New York City-only catalog) has no region 2 state, so the
    /// first pass after the update rebuilds region 2 from every fix in its bounds and credits the walk, while
    /// region 1's rows are row-for-row unchanged and region 1 does not rebuild; a second pass writes nothing;
    /// fails_when=region 2 stays empty (fixes chosen by `isMatched`), region 1 rows change or rebuild, or the
    /// pass repeats; no_claim=generated fixes stand in for a real pre-update history, and the older build is
    /// this code with a one-region catalog, not main's binary (whose matcher found no street near Lancaster
    /// fixes either).
    @Test func lancasterFixesFromBeforeTheUpdateAreCreditedOnce() async throws {
        let grid = try Self.lancasterGrid()
        let container = try makeInMemoryModelContainer()
        try F.seed(F.walk(from: (0, 12), to: (200, 12)), in: container.mainContext)
        try F.seed(R.centrelineWalk(R.lancasterStreet, grid: grid, start: F.baseDate.addingTimeInterval(86_400)), in: container.mainContext)
        try F.seed(F.walk(from: (0, 68), to: (100, 68), startTime: 2 * 86_400), in: container.mainContext)
        let before = BlockMatchingActor(
            container: container,
            catalog: RegionCatalog(regions: [.newYorkCity]),
            activityProvider: FakeMotionProvider(),
            loadGrid: { _ in F.cornerGrid() },
            onGridLoadFailure: { _ in }
        )
        _ = await before.catchUp()
        let newYork = try R.rows(container, region: 1)
        #expect(!newYork.blocks.isEmpty && newYork.days.count == 2)
        #expect(try R.rows(container, region: 2) == R.Rows())
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>(predicate: #Predicate { !$0.isMatched })) == 0)

        let loader = R.countingLoader()
        let updated = R.shippedActor(container, loader: loader)
        _ = await updated.catchUp()
        #expect(try R.rows(container, region: 2).walkedIDs == Set(R.lancasterStreet.map(Int.init)))
        #expect(try R.rows(container, region: 1) == newYork)
        #expect(await updated.rebuildCount(regionID: 1) == 0)
        #expect(await updated.rebuildCount(regionID: 2) == 1)
        let afterFirst = try R.rows(container, region: 2)
        _ = await updated.catchUp()
        #expect(await updated.rebuildCount(regionID: 2) == 1)
        #expect(try R.rows(container, region: 2) == afterFirst && R.rows(container, region: 1) == newYork)
        #expect(loader.loads(for: 2) == 1)
    }

    /// protects=AC 10 on the real pair: a fix in New York City followed 5 s later by one in Lancaster adds
    /// no block and no metres in either region; fails_when=either region is credited; no_claim=the leg is
    /// also far over 60 m, so the routing rule is what `RegionMatchingTests` proves on 10 m-apart regions.
    @Test func aLegFromNewYorkToLancasterCreditsNeither() async throws {
        let grid = try Self.lancasterGrid()
        let lancaster = R.centrelineWalk(Array(R.lancasterStreet.prefix(1)), grid: grid, start: F.baseDate.addingTimeInterval(5))
        let container = try makeInMemoryModelContainer()
        try F.seed([R.fix(50, 0, 0), lancaster[0]], in: container.mainContext)
        _ = await R.shippedActor(container, loader: R.countingLoader()).catchUp()
        for region in [1, 2] {
            let rows = try R.rows(container, region: region)
            #expect(rows.blocks.isEmpty && rows.days.values.allSatisfy { $0 == 0 }, "region \(region)")
        }
    }

    /// protects=AC 11 and spec item 6: a store whose fixes are all in New York City never parses Lancaster's
    /// file, across two launches, and writes nothing for Lancaster; each launch scans history for a fix in
    /// Lancaster's bounds once, not on every pass; a later fix in Lancaster is a reason to load it (one
    /// parse) and is credited; the current location in Lancaster (`isAvailable(at:)`) is a reason to load it
    /// too; fails_when=the Lancaster grid loads for a New York-only history, a row is written for Lancaster,
    /// the scan repeats on every pass, or a new Lancaster fix is never matched; no_claim=that the one scan is
    /// fast on a large store (`RegionRetroactivePassPerformanceTests.testBoundsScanOfAHundredThousandFixes`).
    @Test func newYorkOnlyHistoryNeverLoadsLancaster() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(F.walk(from: (0, 12), to: (100, 12)), in: container.mainContext)
        let loader = R.countingLoader()
        _ = await R.shippedActor(container, loader: loader).catchUp()
        let relaunched = R.shippedActor(container, loader: loader)
        _ = await relaunched.catchUp()
        _ = await relaunched.catchUp()
        // One scan per other region per launch: Lancaster's and, since #252 PR B, the Bay Area's.
        #expect(await relaunched.historyScans == 2)
        #expect(loader.loads(for: 2) == 0 && loader.loads(for: 1) == 1)
        // #252 PR B: nor the Bay Area's.
        #expect(loader.loads(for: 3) == 0)
        #expect(try R.rows(container, region: 2) == R.Rows())

        let walk = R.centrelineWalk(Array(R.lancasterStreet.prefix(1)), grid: try Self.lancasterGrid(), start: F.baseDate.addingTimeInterval(86_400))
        try F.seed(walk, in: container.mainContext)
        _ = await relaunched.catchUp()
        #expect(loader.loads(for: 2) == 1)
        #expect(try R.rows(container, region: 2).walkedIDs == [Int(R.lancasterStreet[0])])

        let other = R.countingLoader()
        let fresh = R.shippedActor(try makeInMemoryModelContainer(), loader: other)
        #expect(await fresh.isAvailable(at: walk[3].coordinate))
        #expect(other.loads(for: 2) == 1)
    }

    /// protects=A8: an import of Lancaster-only fixes (older than every New York fix, so they arrive late)
    /// deletes only Lancaster's match state; New York City's rows and saved estimate day are unchanged and it
    /// does not rebuild, while Lancaster rebuilds and credits the walk; fails_when=the import deletes every
    /// region's state (New York would rebuild and re-derive its estimate), or a late fix in one region rebuilds
    /// another; no_claim=the stores are driven directly with a pinned clock instead of through the actor.
    @Test func aLancasterOnlyImportLeavesNewYorkUnchanged() async throws {
        let now = F.baseDate.addingTimeInterval(60 * 86_400)
        let grid = try Self.lancasterGrid()
        let container = try makeInMemoryModelContainer()
        try F.seed(F.walk(from: (0, 12), to: (200, 12), startTime: 30 * 86_400), in: container.mainContext)
        let stores = [
            WalkedBlockStore(container: container, grid: F.cornerGrid(), region: .newYorkCity, now: { now }),
            WalkedBlockStore(container: container, grid: grid, region: .lancaster, now: { now })
        ]
        func drain() throws {
            var passes = 0
            while let plan = try WalkedBlockStore.plan(for: stores), passes < 4 {
                #expect(try WalkedBlockStore.apply(plan, stores: stores, activity: .unavailable) { true })
                passes += 1
            }
        }
        try drain()
        let newYork = try R.rows(container, region: 1)
        #expect(newYork.state?[2] != nil, "an estimate day to keep")
        #expect(stores[0].rebuildCount == 1)

        let directory = URL.temporaryDirectory.appending(path: "LancasterImport-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let walk = R.centrelineWalk(R.lancasterStreet, grid: grid, start: F.baseDate.addingTimeInterval(10 * 86_400))
        let fixes = walk.map {
            WalkHistoryFile.Fix(id: $0.id, latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude, recordedAt: $0.recordedAt, ride: 0)
        }
        let url = directory.appending(path: "Lancaster.mybodegas")
        try WalkHistoryFile.encode(fixes, exportedAt: now, appVersion: "test").write(to: url)
        let transfer = WalkHistoryTransfer(container: container)
        _ = try await transfer.inspect(url, request: 1, now: now)
        guard case .committed(let inserted, _) = try await transfer.commit(1, shouldCommit: { true }) else {
            Issue.record("the import did not commit")
            return
        }
        #expect(inserted == walk.count)
        #expect(try R.rows(container, region: 1) == newYork, "the import kept New York's state")
        #expect(try R.rows(container, region: 2).state == nil)

        try drain()
        #expect(try R.rows(container, region: 1) == newYork)
        #expect(stores[0].rebuildCount == 1, "New York did not rebuild")
        #expect(stores[1].rebuildCount == 2)
        #expect(try R.rows(container, region: 2).walkedIDs == Set(R.lancasterStreet.map(Int.init)))
    }
}
