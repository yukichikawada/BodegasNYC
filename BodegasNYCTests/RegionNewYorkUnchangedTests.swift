//
//  RegionNewYorkUnchangedTests.swift
//  BodegasNYCTests
//
//  New York City must not change when Lancaster joins the catalog (#249
//  PR 2, AC 11 and point 1 of the brief): on the three real fixture stores,
//  a launch with the two-region catalog leaves region 1 exactly as a launch
//  with New York City alone does, rebuilds nothing, and never parses
//  Lancaster's file.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct RegionNewYorkUnchangedTests {
    private typealias R = RegionFixtures
    typealias Fixture = RegionCopyTests.Fixture

    private static func copy(_ fixture: Fixture) throws -> (directory: URL, store: URL) {
        let bundled = try #require(Bundle(for: FakeMotionProvider.self).url(forResource: fixture.rawValue, withExtension: "store"))
        let directory = URL.temporaryDirectory.appending(path: "RegionNewYorkUnchanged-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = directory.appending(path: "streets-walked.store")
        try FileManager.default.copyItem(at: bundled, to: store)
        return (directory, store)
    }

    private static func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: Schema(StreetsWalkedSchema.models), configurations: ModelConfiguration(url: url))
    }

    /// The legacy rows as `RegionFixtures.Rows` (what `main` wrote).
    private static func legacy(_ container: ModelContainer) throws -> R.Rows {
        let context = ModelContext(container)
        var rows = R.Rows()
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

    private struct Launch {
        var rows: R.Rows
        var summary: WalkedSummary?
        var rebuilds: Int
        var backfills: Int
        var history: [WalkedDayKey]
    }

    /// One launch: a pass, then the screens' reads.
    private static func launch(_ container: ModelContainer, catalog: RegionCatalog, grid: StreetGrid, loader: StreetGridLoader) async throws -> Launch {
        let actor = BlockMatchingActor(
            container: container,
            catalog: catalog,
            activityProvider: FakeMotionProvider(),
            loadGrid: { region in region.id == 1 ? grid : try loader.grid(for: region.id) },
            onGridLoadFailure: { _ in }
        )
        let summary = R.summary(await actor.catchUp())
        var days: [WalkedDayKey] = []
        if case .ready(let history) = await actor.history() { days = history.days.map(\.day) }
        return Launch(
            rows: try R.rows(container, region: 1),
            summary: summary,
            rebuilds: await actor.rebuildCount,
            backfills: await actor.backfillCount,
            history: days
        )
    }

    /// protects=point 1 of the brief and AC 11 on the three real fixture stores (1.0.0, 6b96c40 and main
    /// 1f0ff8a): a launch with New York City and Lancaster in the catalog gives region 1 the same block rows,
    /// day rows, metres, match state (stamp, day index version, estimate), summary and Your Walks days as a
    /// launch with New York City alone, rebuilds nothing (the older two run only the backfill they owe), never
    /// parses Lancaster's file, and a second launch changes no region 1 row; main's store ends with exactly
    /// the rows `main` wrote; fails_when=adding a region rebuilds New York, changes one of its rows, its
    /// estimate or its days, or loads Lancaster for a New York-only history; no_claim=the one-region launch
    /// is this build with a one-region catalog, not `main`'s binary (only the 1f0ff8a store compares against
    /// rows `main` itself wrote); three small stores stand in for real ones.
    @Test(arguments: Fixture.allCases)
    func newYorkIsUnchangedByTheSecondRegion(_ fixture: Fixture) async throws {
        let (oneDirectory, oneURL) = try Self.copy(fixture)
        let (twoDirectory, twoURL) = try Self.copy(fixture)
        defer {
            try? FileManager.default.removeItem(at: oneDirectory)
            try? FileManager.default.removeItem(at: twoDirectory)
        }
        let grid = try fixture.grid()
        let written = try Self.legacy(try Self.open(twoURL))
        let loader = StreetGridLoader(load: StreetGridLoader.bundled)

        let alone = try await Self.launch(
            try Self.open(oneURL), catalog: RegionCatalog(regions: [.newYorkCity]), grid: grid, loader: loader
        )
        let twoContainer = try Self.open(twoURL)
        let both = try await Self.launch(twoContainer, catalog: .shipped, grid: grid, loader: loader)

        #expect(both.rows == alone.rows)
        #expect(both.summary?.walkedIDs == alone.summary?.walkedIDs && both.summary?.progress == alone.summary?.progress)
        #expect(both.history == alone.history && !both.history.isEmpty)
        #expect(both.rebuilds == 0 && alone.rebuilds == 0)
        #expect(both.backfills == alone.backfills)
        #expect(both.rows.blocks == written.blocks, "no pass touches the masks")
        if fixture == .oneF0FF8A {
            #expect(both.rows == written, "main's own rows, state included")
        }
        #expect(loader.loads(for: 2) == 0)

        let second = try await Self.launch(try Self.open(twoURL), catalog: .shipped, grid: grid, loader: loader)
        #expect(second.rows == both.rows && second.rebuilds == 0 && second.backfills == 0)
        #expect(loader.loads(for: 2) == 0)
        withExtendedLifetime(twoContainer) {}
    }
}
