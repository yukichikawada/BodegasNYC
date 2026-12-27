//
//  NeighborhoodStreetsTests.swift
//  BodegasNYCTests
//
//  What the badges are drawn from (#297 PR 2, eng E6): the matching actor's
//  hand-over over the corner grid, and the picture made from it.
//

import CoreGraphics
import Foundation
import SwiftData
import SwiftUI
import Synchronization
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct NeighborhoodStreetsTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures
    private typealias N = NeighborhoodFixtures

    private static func container(_ walks: [WalkedPointSnapshot]) throws -> ModelContainer {
        let container = try makeInMemoryModelContainer()
        try F.seed(walks, in: ModelContext(container))
        return container
    }

    /// protects=E6 and the brief's "must not rebuild": the hand-over comes from what the last pass left, reads no
    /// sidecar and no street file again, is the same until the walked set changes, and has each neighborhood's walked
    /// and unwalked streets; fails_when=opening the screen loads or parses again, a new walk is not in the next one, or
    /// a street is in both sets; no_claim=its time (`NeighborhoodPerformanceTests`).
    @Test func theHandOverIsMadeOncePerCount() async throws {
        let container = try Self.container(M.walk100(0))
        let bench = MilestoneBench(now: M.noon(9))
        let reads = Mutex(0)
        var engine = N.engine(bench)
        engine.neighborhoods = { _, _ in
            reads.withLock { $0 += 1 }
            return N.corner
        }
        let loads = Mutex(0)
        let actor = BlockMatchingActor(
            container: container, activityProvider: FakeMotionProvider(),
            loadGrid: { _ in
                loads.withLock { $0 += 1 }
                return F.cornerGrid()
            },
            onGridLoadFailure: { _ in }, milestones: engine
        )
        #expect(await actor.neighborhoodStreets(regionID: 1) == nil, "nothing is counted yet")
        _ = await actor.catchUp(showing: 1)
        let first = try #require(await actor.neighborhoodStreets(regionID: 1))
        let again = try #require(await actor.neighborhoodStreets(regionID: 1))
        #expect(first.runsVersion == again.runsVersion)
        #expect(first.lines(of: [N.village], walked: true).count == 1)
        #expect(first.lines(of: [N.village], walked: false).count == 3)
        #expect(first.lines(of: ["XX0000"], walked: true).isEmpty)

        try F.seed(M.walk300(2), in: ModelContext(container))
        _ = await actor.catchUp(showing: 1)
        let next = try #require(await actor.neighborhoodStreets(regionID: 1))
        #expect(next.runsVersion != first.runsVersion)
        #expect(next.lines(of: [N.village], walked: true).count == 2)
        #expect(reads.withLock { $0 } == 1 && loads.withLock { $0 } == 1)
    }

    /// protects=DS4's "most recent progress": the day is the last one a block there was walked for the first time;
    /// fails_when=walking the same block again counts as progress, or the first day is kept; no_claim=its order on the
    /// screen (`NeighborhoodsScreenTests`).
    @Test func latestIsTheFirstWalkOfABlock() async throws {
        let actor = M.actor(
            try Self.container(M.walk100(0) + M.walk300(3) + M.walk100(6)), N.engine(MilestoneBench(now: M.noon(9)))
        )
        _ = await actor.catchUp(showing: 1)
        let streets = try #require(await actor.neighborhoodStreets(regionID: 1))
        #expect(streets.latest == [N.village: M.key(3)])
    }

    /// protects=criterion 7 through the view model: with a sidecar that is refused there is no row and nothing to draw;
    /// with one, the row counts and the names and streets arrive, and Clear History takes the streets away;
    /// fails_when=a refused sidecar has a row, or a cleared walk is still drawn; no_claim=the sheet (UI tests).
    @Test func theViewModelsPart() async throws {
        for neighborhoods in [N.corner, nil] {
            let container = try Self.container(M.walk100(0))
            let viewModel = try M.viewModel(container, N.engine(MilestoneBench(now: M.noon(9)), neighborhoods))
            viewModel.yourBlocksDidOpen()
            await viewModel.refreshWalkedBlocks()
            await viewModel.loadNeighborhoods()
            let record = viewModel.milestoneRecord.neighborhoods
            #expect(record.all?.all.count == 197)
            #expect(viewModel.neighborhoodsRow?.value == (neighborhoods == nil ? nil : "1 of 1 started"))
            #expect((record.streets == nil) == (neighborhoods == nil))
            try await viewModel.clearHistory(at: Date(timeIntervalSince1970: 4_000_000_000))
            #expect(viewModel.milestoneRecord.neighborhoods.streets?.lines(of: [N.village], walked: true).isEmpty != false)
        }
    }

    /// protects=DS4: streets kept from an earlier count do not settle the order; the last count's do, and so does having
    /// waited; fails_when=the sheet opened again orders by the old streets, or never lists anything when the new ones do
    /// not come; no_claim=that the wait is a second, and how the screen comes up (`NeighborhoodsUITests`).
    @Test func oldStreetsDoNotSettleTheOrder() async throws {
        let container = try Self.container(M.walk100(0))
        let viewModel = try M.viewModel(container, N.engine(MilestoneBench(now: M.noon(9))))
        #expect(viewModel.neighborhoodsAreSettled(hasWaited: false)) // no numbers: nothing to order
        viewModel.yourBlocksDidOpen()
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.milestoneRecord.neighborhoods.streets == nil)
        #expect(!viewModel.neighborhoodsAreSettled(hasWaited: false))
        await viewModel.loadNeighborhoods()
        #expect(viewModel.neighborhoodsAreSettled(hasWaited: false))

        try F.seed(M.walk300(2), in: ModelContext(container))
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.milestoneRecord.neighborhoods.streets?.latest == [N.village: M.key(0)])
        #expect(!viewModel.neighborhoodsAreSettled(hasWaited: false))
        #expect(viewModel.neighborhoodsAreSettled(hasWaited: true))
        await viewModel.loadNeighborhoods()
        #expect(viewModel.milestoneRecord.neighborhoods.streets?.latest == [N.village: M.key(2)])
        #expect(viewModel.neighborhoodsAreSettled(hasWaited: false))
    }

    /// protects=the streets are asked for again once there are some: a count whose milestones were not judged (the ledger
    /// could not be written) has none, and the next pass judges them without a new count; fails_when=what the screens'
    /// task runs on is the same before and after, so an open screen never gets its streets; no_claim=that SwiftUI runs
    /// the task again.
    @Test func streetsJudgedAfterTheirCountAreAskedFor() async throws {
        let bench = MilestoneBench(now: M.noon(9))
        let folder = bench.url.deletingLastPathComponent()
        try Data().write(to: folder) // a file where the ledger's folder goes
        let viewModel = try M.viewModel(try Self.container(M.walk100(0)), N.engine(bench))
        viewModel.yourBlocksDidOpen()
        await viewModel.refreshWalkedBlocks()
        await viewModel.loadNeighborhoods()
        let counted = viewModel.neighborhoodsLoad
        #expect(counted.version != nil && viewModel.milestoneRecord.neighborhoods.streets == nil)

        try FileManager.default.removeItem(at: folder)
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.neighborhoodsLoad.version == counted.version)
        #expect(viewModel.neighborhoodsLoad != counted)
        await viewModel.loadNeighborhoods()
        #expect(viewModel.milestoneRecord.neighborhoods.streets?.latest == [N.village: M.key(0)])
    }

    /// protects=what is drawn: the picture has ink where the walked street runs and nowhere else, the same key gives the
    /// kept one, and with nothing to fit there is none, so the outline stands alone; fails_when=the picture is empty,
    /// upside down, or has the unwalked streets in it; no_claim=its colour and widths by eye (captures).
    @Test func thePicture() async throws {
        // The village's square is 40.5 to 40.75 north; a street along its northern edge.
        let north = [Coordinate(latitude: 40.72, longitude: -74.2), Coordinate(latitude: 40.72, longitude: -74.05)]
        let south = [Coordinate(latitude: 40.53, longitude: -74.2), Coordinate(latitude: 40.53, longitude: -74.05)]
        let grid = StreetGrid(regionID: 1, segments: [
            StreetGrid.Segment(physicalID: 1, areaCode: 1, coordinates: north),
            StreetGrid.Segment(physicalID: 2, areaCode: 1, coordinates: south)
        ])
        let blocks = try #require(NeighborhoodBlocks(N.neighborhoods([N.village: [1, 2]], grid: grid), grid: grid))
        let summary = WalkedSummary(masks: [1: M.full], driven: [:], grid: grid, region: .newYorkCity)
        let streets = NeighborhoodStreets(blocks, grid: grid, summary: summary, days: nil)
        let key = NeighborhoodPicture.Key(
            codes: [N.village], runsVersion: -7, isWalked: true, style: .whole, size: CGSize(width: 60, height: 60),
            lineWidth: 2, scale: 1
        )
        let image = try #require(await NeighborhoodPicture.make(key, outline: ProjectedOutline(rings: [N.square]), streets: streets))
        #expect(NeighborhoodPicture.cached(key) === image)
        let rows = try Self.inkedRows(image)
        #expect(!rows.isEmpty && rows.allSatisfy { $0 < image.height / 2 }, "ink on rows \(rows)")
        #expect(await NeighborhoodPicture.make(
            NeighborhoodPicture.Key(
                codes: [], runsVersion: -7, isWalked: true, style: .whole, size: key.size, lineWidth: 2, scale: 1
            ), outline: ProjectedOutline([]), streets: streets
        ) == nil)
    }

    /// The rows of `image`, from the top, with any ink.
    private static func inkedRows(_ image: CGImage) throws -> [Int] {
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (0 ..< height).filter { row in (0 ..< width).contains { pixels[(row * width + $0) * 4 + 3] > 0 } }
    }
}
