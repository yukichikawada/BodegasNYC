//
//  DrivingStoreTests.swift
//  BodegasNYCTests
//
//  Driving through the actor and the store (#251 PR B): both modes written
//  per region, New York's walking only and its saved stamp unchanged, the
//  stamp's matcher version (eng A6), old history, Clear History, the
//  per-mode summary with freeway routes, and the walking-only readers.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct DrivingStoreTests {
    private typealias D = DrivingFixtures
    private typealias R = RegionFixtures
    private typealias F = StreetFixtures

    /// Region 2: street 20 (x 0 to 100) and street 21 (x 100 to 280) along y = 80, and freeway 30 of route
    /// 405 along y = 200 (x 0 to 280); the fixture region ends at x = 300.
    private static func northGrid(stamp: UInt32 = 2) -> StreetGrid {
        StreetGrid(datasetStamp: stamp, regionID: 2, segments: [
            F.segment(20, [(0, 80), (100, 80)], area: D.bothModes),
            F.segment(21, [(100, 80), (280, 80)], area: D.bothModes),
            StreetGrid.Segment(
                physicalID: 30, areaCode: D.bothModes.code, roadClass: StreetGrid.freewayClass,
                coordinates: [F.coordinate(x: 0, y: 200), F.coordinate(x: 280, y: 200)]
            )
        ], routes: [StreetGrid.Route(id: 405, name: "I-405", physicalIDs: [30])])
    }

    /// Region 2 as a build before #251 PR B saw it: walking only.
    private static let walkingOnlyNorth = Region(
        id: 2, name: "North", shortName: "NO", timeZone: D.north.timeZone, bounds: D.north.bounds,
        center: D.north.center, span: 0.2, distanceStyle: .miles, streetFile: "north",
        areas: [Area(code: 1, name: "North", shortName: "NO", modes: [.walking])]
    )
    private static let olderCatalog = RegionCatalog(regions: [R.south, walkingOnlyNorth])

    private static func actor(
        _ container: ModelContainer, catalog: RegionCatalog = D.catalog, northStamp: UInt32 = 2
    ) -> BlockMatchingActor {
        D.actor(container, catalog: catalog, south: R.southGrid(), north: northGrid(stamp: northStamp))
    }

    /// A walk along street 20 (1.4 m/s, marked walking) at `start`.
    private static func walk(start: TimeInterval) -> [WalkedPointSnapshot] {
        D.drive(y: 80, from: 0, to: 100, spacing: 10, speed: 1.4, startTime: start, ride: .walking)
    }

    /// A drive along streets 20 and 21 (15 m/s, a fix every 30 m, automotive) at `start`.
    private static func streetDrive(start: TimeInterval) -> [WalkedPointSnapshot] {
        D.drive(y: 80, from: 0, to: 280, spacing: 30, speed: 15, startTime: start)
    }

    // MARK: Both modes in one region

    /// protects=#251 PR B items 2, 6 and 9 (eng A1, A2): one store writes a walk as mode 0 rows and a drive as
    /// mode 1 rows of region 2 in one pass; a block walked and driven reads as both (walked 1, driven 2, either
    /// 2 over the area's two street blocks); a walk along the freeway credits nothing, a drive along it at 29
    /// m/s credits it in mode 1 and the route reads 280 of 280 m driven, while no area count includes it;
    /// region 2's driven metres are the drive's street metres; fails_when=a mode's rows are missing or mixed,
    /// a walk credits a freeway, a freeway counts in an area, or the summary counts a block twice;
    /// no_claim=made-up streets; real ones are `DrivingMatcherTests`'.
    @Test func aWalkAndADriveWriteBothModesAndReadAsBoth() async throws {
        let container = try makeInMemoryModelContainer()
        // Trips over 20 minutes apart, so no leg joins two of them.
        let freewayWalk = D.marked(F.walk(from: (0, 200), to: (100, 200), startTime: 4_000), .walking)
        let freewayDrive = D.drive(y: 200, from: 0, to: 280, spacing: 45, speed: 29, startTime: 6_000)
        try D.seed(Self.walk(start: 0) + Self.streetDrive(start: 2_000) + freewayWalk + freewayDrive, in: container.mainContext)
        let actor = Self.actor(container)
        _ = await actor.catchUp()
        let rows = try D.rows(container, region: 2)
        #expect(rows.walked(.walking) == [20])
        #expect(rows.blocks(.walking)[30] == nil, "a walk never credits a freeway")
        #expect(rows.walked(.driving) == [20, 21, 30])
        #expect(abs(rows.meters(.driving) - 560) < 2, "\(rows.days)")
        #expect(abs(rows.meters(.walking) - 100) < 2, "the walk's street metres, the freeway walk's none")
        let summary = try #require(R.summary(await actor.summary(regionID: 2)))
        #expect(summary.walkedIDs == [20] && summary.drivenIDs == [20, 21, 30])
        #expect(summary.modeCounts == [AreaModeCounts(area: D.bothModes, walked: 1, driven: 2, either: 2, total: 2)])
        #expect(summary.progress == [AreaProgress(area: D.bothModes, walked: 1, total: 2)])
        // #251 PR C adds the driven tenths' metres; a whole driven block's equal its length.
        var route = RouteProgress(routeID: 405, name: "I-405", drivenMeters: summary.routes[0].totalMeters,
                                  totalMeters: summary.routes[0].totalMeters)
        route.drivenTenthMeters = summary.routes[0].drivenTenthMeters
        #expect(summary.routes == [route])
        #expect(abs(route.drivenTenthMeters - route.totalMeters) < 1)
        #expect(abs(summary.routes[0].totalMeters - 280) < 1)
    }

    /// protects=#251 AC 10's New York half and PR B item 9: a drive in New York City (automotive, 15 m/s)
    /// credits nothing there, in either mode, and region 1's saved stamp is the file's stamp alone (version 0,
    /// eng A6), the value every earlier build saved, so New York never rebuilds on update; fails_when=New York
    /// credits a drive or writes a mode 1 row, or its stamp changes; no_claim=the fixture region stands in for
    /// New York City (its catalog entry has no driving area: `SegmentFilter.driving(in: .newYorkCity)` is nil).
    @Test func aDriveInNewYorkCreditsNothingAndItsStampIsUnchanged() async throws {
        let container = try makeInMemoryModelContainer()
        try D.seed(D.drive(y: 0, from: 0, to: 100, spacing: 30, speed: 15, startTime: 0), in: container.mainContext)
        _ = await Self.actor(container).catchUp()
        let rows = try D.rows(container, region: 1)
        #expect(rows.blocks.isEmpty && rows.dayBlocks.isEmpty && rows.meters(.walking) == 0 && rows.meters(.driving) == 0)
        #expect(rows.state?[0] == 1)
        #expect(SegmentFilter.driving(in: .newYorkCity) == nil && BlockMatcher.DrivingFilters(region: .newYorkCity) == nil)
        let store = WalkedBlockStore(container: container, grid: F.cornerGrid(stamp: 0x77D7_ECC2), region: .newYorkCity)
        #expect(store.savedStamp == 0x77D7_ECC2 && store.modes == [.walking])
    }

    // MARK: The stamp's matcher version (eng A6) and old history

    /// protects=eng A6 and #251 AC 13: history matched by a build before PR B (region 2 walking only, its
    /// state saving the file's stamp alone) holds automotive-marked fixes; the first pass of this build
    /// rebuilds region 2 once (its stamp now carries the matcher version), credits the old drive as driven and
    /// keeps the
    /// walk's rows, and leaves region 1 row for row as it was, with no rebuild; a second launch rebuilds
    /// nothing; going back to the older build rebuilds region 2 walking only (its stamp differs again) and
    /// leaves the mode 1 rows in the store, unread; fails_when=New York rebuilds on update, a version bump does
    /// not rebuild, old automotive fixes are not credited, or an older build's rebuild deletes mode 1 rows;
    /// no_claim=an older build is stood in for by a walking-only catalog on this build's code.
    @Test func theMatcherVersionRebuildsDrivingRegionsOnceAndOnlyThem() async throws {
        let container = try makeInMemoryModelContainer()
        try D.seed(F.walk(from: (0, 0), to: (100, 0)) + Self.walk(start: 500) + Self.streetDrive(start: 2_000), in: container.mainContext)
        _ = await Self.actor(container, catalog: Self.olderCatalog).catchUp()
        let southBefore = try D.rows(container, region: 1)
        let northBefore = try D.rows(container, region: 2)
        #expect(northBefore.state?[0] == 2 && northBefore.blocks(.driving).isEmpty && northBefore.walked(.walking) == [20])

        let updated = Self.actor(container)
        _ = await updated.catchUp()
        #expect(await updated.rebuildCount(regionID: 2) == 1)
        #expect(await updated.rebuildCount(regionID: 1) == 0)
        let north = try D.rows(container, region: 2)
        #expect(north.state?[0] == 2 | WalkedBlockStore.drivingMatcherVersion << 32)
        #expect(north.walked(.driving) == [20, 21] && north.blocks(.walking) == northBefore.blocks(.walking))
        #expect(try D.rows(container, region: 1) == southBefore)

        let relaunched = Self.actor(container)
        _ = await relaunched.catchUp()
        #expect(await relaunched.rebuildCount(regionID: 2) == 0)

        let reverted = Self.actor(container, catalog: Self.olderCatalog)
        _ = await reverted.catchUp()
        #expect(await reverted.rebuildCount(regionID: 2) == 1)
        let back = try D.rows(container, region: 2)
        #expect(back.state?[0] == 2 && back.blocks(.walking) == northBefore.blocks(.walking))
        #expect(back.blocks(.driving) == north.blocks(.driving), "mode 1 rows stay, unread")
    }

    /// protects=#278 AC 3: a store a 1.4.0 build saved (region 2's stamp carrying matcher version 1, with a
    /// driven tenth on freeway 30 that only crossing it set) rebuilds region 2 once on the first pass of this
    /// build, which drops that tenth and saves version 2, and leaves New York (region 1, version 0) row for row
    /// with no rebuild; a second launch rebuilds nothing; fails_when=the version is not bumped, New York
    /// rebuilds, or stale driven rows survive the update; no_claim=the stale tenth is written by hand, standing
    /// in for what the matcher before #278 saved.
    @Test func aStoreFromMatcherVersionOneRebuildsDrivingRegionsOnce() async throws {
        #expect(WalkedBlockStore.drivingMatcherVersion == 2)
        let container = try makeInMemoryModelContainer()
        try D.seed(Self.walk(start: 0) + Self.streetDrive(start: 2_000), in: container.mainContext)
        _ = await Self.actor(container).catchUp()
        let south = try D.rows(container, region: 1)
        let current = try D.rows(container, region: 2)
        // What 1.4.0 left: its stamp, and a tenth of the freeway the drive is far from here.
        let context = ModelContext(container)
        let states = try context.fetch(FetchDescriptor<RegionMatchState>(predicate: #Predicate { $0.region == 2 }))
        let state = try #require(states.first)
        state.datasetStamp = 2 | 1 << 32
        context.insert(RegionBlock(region: 2, mode: .driving, physicalID: 30, mask: 1 << 4))
        try context.save()
        #expect(try D.rows(container, region: 2).blocks(.driving)[30] == 1 << 4)

        let updated = Self.actor(container)
        _ = await updated.catchUp()
        #expect(await updated.rebuildCount(regionID: 2) == 1)
        #expect(await updated.rebuildCount(regionID: 1) == 0)
        let rebuilt = try D.rows(container, region: 2)
        #expect(rebuilt.state?[0] == 2 | 2 << 32)
        #expect(D.same(rebuilt, current), "the rebuild leaves the rows this build makes, without the stale tenth")
        #expect(try D.rows(container, region: 1) == south)

        let relaunched = Self.actor(container)
        _ = await relaunched.catchUp()
        #expect(await relaunched.rebuildCount(regionID: 2) == 0)
    }

    /// protects=#251 PR B item 6 (Clear History deletes both modes): after a walk and a drive, Clear History
    /// leaves region 2 with no row of either mode and no state, and the summary empty; fails_when=driven rows
    /// survive a clear; no_claim=the raw-history delete is the view model's (unchanged).
    @Test func clearHistoryDeletesBothModes() async throws {
        let container = try makeInMemoryModelContainer()
        try D.seed(Self.walk(start: 0) + Self.streetDrive(start: 2_000), in: container.mainContext)
        let actor = Self.actor(container)
        _ = await actor.catchUp()
        _ = await actor.summary(regionID: 2)
        #expect(try !D.rows(container, region: 2).blocks(.driving).isEmpty)
        _ = await actor.clearCache()
        #expect(try D.rows(container, region: 2) == D.ModeRows())
        let summary = try #require(R.summary(await actor.summary(regionID: 2)))
        #expect(summary.walkedIDs.isEmpty && summary.drivenIDs.isEmpty)
    }

    // MARK: Walking-only readers (A14)

    /// The walking-only readers of `regionID`'s history in `container`, version set aside.
    private struct Readers: Equatable {
        var days: [WalkedDaySummary]
        var cumulative: [WalkedHistory.CumulativePoint]
        var estimate: WalkedDayKey?
        var rewind: WalkRewind?
        var recap: WalkRecapMonth
        var share: SharedWalk
        var link: SharedWalkLink.Encoded
        var progress: WalkProgress
        var dayRuns: [WalkedRun]
        var rewindLayer: WalkRewindLayer
        var recapRuns: [[WalkedRun]]
    }

    private static func readers(_ actor: BlockMatchingActor, day: WalkedDayKey) async throws -> Readers {
        guard case .ready(var history) = await actor.histories(showing: 2)[2] else { throw CocoaError(.featureUnsupported) }
        let summary = try #require(R.summary(await actor.summary(regionID: 2)))
        history.version = 0
        let today = day.advancedNumerically(by: 1)
        let month = WalkRecapMonth(month: RecapMonth(day), history: history, today: today)
        let share = history.shareSummary(from: day, to: day, regionID: 2)
        let layers = try #require(await actor.recapLayers(month: month, history: history, regionID: 2))
        let rewind = await actor.rewindRuns(through: day, liveIDs: nil, regionID: 2)
        return Readers(
            days: history.days, cumulative: history.cumulative, estimate: history.estimatedThroughDay,
            rewind: WalkRewind(history: history, today: today), recap: month, share: share,
            link: SharedWalkLink.encode(share, catalog: D.catalog),
            progress: WalkProgress(history: history, citywideWalked: summary.citywide.walked, today: today),
            dayRuns: await actor.dayRuns(day, regionID: 2), rewindLayer: rewind,
            recapRuns: [layers.before, layers.framed] + layers.days
        )
    }

    /// protects=#251 AC 11 (PR B item 8, eng A14): in region 2 with a walk and a drive on the same day, the
    /// calendar's days and cumulative line, Rewind (its range and its layer), the recap month and its layers,
    /// a shared walk and its link, the Progress chart (and the bars, which read its per-day counts) and the
    /// day map equal those of the same store with the drive's fixes removed; and the drive did write mode 1
    /// rows; fails_when=a drive's blocks, metres or day reach any walking reader; no_claim=the rendered
    /// screens and the recap video (they draw from these values); made-up streets.
    @Test func walkingReadersIgnoreADriveOnTheSameDay() async throws {
        let walk = Self.walk(start: 0)
        let drive = Self.streetDrive(start: 3_600)
        let day = WalkedDayKey(date: walk[0].recordedAt, in: D.north.timeZone)
        #expect(day == WalkedDayKey(date: drive.last!.recordedAt, in: D.north.timeZone))

        let both = try makeInMemoryModelContainer()
        try D.seed(walk + drive, in: both.mainContext)
        let withDrive = Self.actor(both)
        _ = await withDrive.catchUp()
        #expect(try !D.rows(both, region: 2).blocks(.driving).isEmpty, "control: the drive is credited")

        let alone = try makeInMemoryModelContainer()
        try D.seed(walk, in: alone.mainContext)
        let walkOnly = Self.actor(alone)
        _ = await walkOnly.catchUp()

        let expected = try await Self.readers(walkOnly, day: day)
        #expect(!expected.share.blockIDs.isEmpty && expected.share.meters > 0, "control: the walk is shared")
        #expect(try await Self.readers(withDrive, day: day) == expected)
    }
}
