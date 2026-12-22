//
//  MilestoneScenePerformanceTests.swift
//  BodegasNYCTests
//
//  How long lights on waits for its blocks at worst (#280 PR 3, design DS3):
//  the scene of the Bay Area's total, the largest bundled region, from an
//  actor that has loaded nothing, over 100,000 made-up day rows (20,000
//  blocks walked on 500 days, five a block). Prints one `MILESTONE-SCENE`
//  line per read with its time, and the footprint left after.
//
//  Opt-in (`TEST_RUNNER_BODEGAS_MILESTONE_SCENE_TESTS=1`): it writes the rows
//  first, which takes most of the run.
//
//  protects=the measurement, and that a cold read fits the screen's 5 s cap
//  even in Debug; fails_when=the read is slower, or its region stays loaded;
//  no_claim=a phone's time (Debug parses the street file far slower).
//

import Foundation
import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class MilestoneScenePerformanceTests: XCTestCase {
    func testTheLargestRegionFromCold() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BODEGAS_MILESTONE_SCENE_TESTS"] == "1",
            "set TEST_RUNNER_BODEGAS_MILESTONE_SCENE_TESTS=1 to measure"
        )
        let folder = URL.temporaryDirectory.appending(path: "milestone-scene-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try ModelContainer(
            for: Schema(StreetsWalkedSchema.models),
            configurations: ModelConfiguration(url: folder.appending(path: "walks.store"))
        )
        let region = Region.bayArea
        try Self.writeRows(container, region: region)

        let share = try XCTUnwrap(MilestoneCatalog.milestone(id: "coverage.\(region.id).all.10"))
        for read in 1 ... 3 {
            // A cold actor and a fresh parse of the street file each time.
            let actor = BlockMatchingActor(container: container, loadGrid: { try StreetGrid.load($0) })
            let before = PeakFootprint.footprint()
            let start = ContinuousClock.now
            let scene = await actor.milestoneScene(for: share)
            let elapsed = ContinuousClock.now - start
            let left = (PeakFootprint.footprint() - before) / 1_048_576
            print("MILESTONE-SCENE read \(read): \(elapsed), \(scene?.lines.count ?? 0) lines, \(left) MB left after")
            XCTAssertNotNil(scene)
            XCTAssertLessThan(elapsed, .seconds(MilestonePlayback.longestDrawingWait))
            let isLoaded = await actor.enqueue { !$0.stores.isEmpty }
            XCTAssertFalse(isLoaded)

            // With the region loaded, as after any pass there.
            _ = await actor.enqueue { $0.prepareStore(regionID: region.id) != nil }
            let warmStart = ContinuousClock.now
            _ = await actor.milestoneScene(for: share)
            print("MILESTONE-SCENE read \(read), region loaded: \(ContinuousClock.now - warmStart)")
        }
    }

    private static func writeRows(_ container: ModelContainer, region: Region) throws {
        let grid = try StreetGrid.load(region)
        let streets = (0 ..< grid.segmentCount).filter { grid.roadClass(for: $0) == StreetGrid.streetClass }
        let step = streets.count / 20_000
        let ids = stride(from: 0, to: step * 20_000, by: step).map { grid.physicalIDs[streets[$0]] }
        let first = WalkedDayKey(value: 20250601)
        let days = (0 ..< 500).map { first.advanced(by: $0, in: region.timeZone) }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        for (position, id) in ids.enumerated() {
            context.insert(RegionBlock(region: region.id, mode: .walking, physicalID: id, mask: 1_023))
            for turn in 0 ..< 5 {
                context.insert(RegionDayBlock(
                    region: region.id, mode: .walking, day: days[(position / 40 + turn * 97) % 500],
                    physicalID: id, mask: 1_023
                ))
            }
            if position % 2_000 == 1_999 { try context.save() }
        }
        context.insert(RegionMatchState(
            region: region.id, datasetStamp: Int(grid.datasetStamp),
            dayIndexVersion: WalkedBlockStore.dayIndexVersion, estimatedThroughDay: nil
        ))
        try context.save()
    }
}
