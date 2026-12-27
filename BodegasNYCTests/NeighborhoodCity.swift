//
//  NeighborhoodCity.swift
//  BodegasNYCTests
//
//  New York City's own streets with chosen neighborhoods walked, for the
//  Neighborhoods screen's pictures and timings (#297 PR 2). Made up: no walk
//  of anyone's.
//

import SwiftUI
import UIKit

@testable import BodegasNYC

@MainActor
struct NeighborhoodCity {
    let all: Neighborhoods
    let blocks: NeighborhoodBlocks
    let grid: StreetGrid
    let summary: WalkedSummary
    let input: NeighborhoodsInput
    let streets: NeighborhoodStreets

    /// `share` is how much of a neighborhood is walked, from its first block
    /// in the file on; `tiers` are its kept ones.
    init?(share: (String) -> Double, tiers: (String) -> [String]) throws {
        let region = Region.newYorkCity
        let grid = try StreetGridLoader.shared.grid(for: region.id)
        guard let all = region.neighborhoods, let blocks = NeighborhoodBlocks(all, grid: grid) else { return nil }
        let ids = zip(all.all, blocks.segments(in: grid)).flatMap { neighborhood, segments in
            segments.prefix(Int((Double(segments.count) * share(neighborhood.code)).rounded()))
                .map { grid.physicalIDs[Int($0)] }
        }
        let summary = WalkedSummary(
            masks: Dictionary(ids.map { ($0, UInt16(1_023)) }) { first, _ in first }, driven: [:], grid: grid,
            region: region
        )
        let earned = all.all.enumerated().flatMap { index, neighborhood in
            tiers(neighborhood.code).map {
                NeighborhoodFixtures.earned(NeighborhoodFixtures.id($0, neighborhood.code), 20261001 + index % 28)
            }
        }
        let measures = MilestoneMeasures(summary: summary, neighborhoods: blocks, grid: grid, region: region)
        self.all = all
        self.blocks = blocks
        self.grid = grid
        self.summary = summary
        input = NeighborhoodsInput(
            region: region, snapshot: MilestoneSnapshot(earned: earned, regions: [1: .init(measures: measures)]),
            phase: .counted, all: all
        )
        streets = NeighborhoodStreets(blocks, grid: grid, summary: summary, days: nil)
    }

    /// One whose count is in, with nothing left to load.
    func viewModel() throws -> StreetsWalkedViewModel {
        let viewModel = try MilestoneFixtures.viewModel(
            try makeInMemoryModelContainer(), MilestoneBench(now: Date()).engine()
        )
        viewModel.milestoneRecord.snapshot = input.snapshot
        viewModel.milestoneRecord.neighborhoods = NeighborhoodsRecord(
            all: all, outlines: NeighborhoodOutlines(all), streets: streets
        )
        var count = RegionCount()
        count.apply(summary)
        count.hasCounted = true
        count.state = .ready
        viewModel.regionCounts[1] = count
        return viewModel
    }
}
