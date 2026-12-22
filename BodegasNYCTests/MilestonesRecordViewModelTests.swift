//
//  MilestonesRecordViewModelTests.swift
//  BodegasNYCTests
//
//  The record through the view model and the matching actor (#280 PR 2):
//  when it is read, what Clear History leaves, and what reading must not do.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestonesRecordViewModelTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures

    /// Opens Your Blocks and waits for the pass its opening asks for.
    private func open(_ viewModel: StreetsWalkedViewModel) async {
        viewModel.yourBlocksDidOpen()
        await viewModel.refreshWalkedBlocks()
    }

    /// protects=DS7 and the sheet's reads: opening Your Blocks shows what a
    /// pass earned, a walk while it is open is there after its pass, and the
    /// ledger's file is byte for byte what the passes wrote, with the new
    /// milestones still unseen and uncelebrated; fails_when=showing the
    /// record marks anything, or an open sheet keeps the old record;
    /// no_claim=the bottom card (PR 3).
    @Test func showingTheRecordMarksNothing() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(0))
        let viewModel = try M.viewModel(container, bench.engine())
        await open(viewModel)
        #expect(viewModel.milestones.state == .empty(line: "Nothing yet. One percent of New York City is 1 block."))

        try F.seed(M.walk100(1), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.milestones.state == .earned)
        #expect(viewModel.milestones.latest.map(\.title).contains("Reached ten percent of Manhattan."))
        let written = try Data(contentsOf: bench.url)

        viewModel.yourBlocksDidClose()
        await open(viewModel)
        _ = viewModel.milestones.groups
        #expect(try Data(contentsOf: bench.url) == written)
        let entries = try bench.saved().entries
        #expect(!entries.isEmpty && entries.allSatisfy { !$0.seen && !$0.celebrated })
    }

    /// protects=DS9 after Clear History: the open record is the empty state
    /// at once, with every place at zero; fails_when=a cleared milestone or
    /// number stays up; no_claim=the ledger's own clear (`MilestoneClearTests`).
    @Test func clearHistoryLeavesTheEmptyState() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1), in: container.mainContext)
        let viewModel = try M.viewModel(container, MilestoneBench(now: M.noon(4)).engine())
        await open(viewModel)
        #expect(viewModel.milestones.state == .earned)
        try await viewModel.clearHistory(at: M.noon(4))
        let content = viewModel.milestones
        #expect(content.state == .empty(line: "Nothing yet. One percent of New York City is 1 block."))
        #expect(content.groups.flatMap(\.rows).allSatisfy { !$0.tiers.contains(true) && $0.date == nil })
    }

    /// protects=the empty state in a region that has no walk: the pass that
    /// first shows it judges it, so its places and "next up" are there at
    /// once, and a region nobody asked for still does not load;
    /// fails_when=the region on screen waits for a second pass, or every
    /// region loads; no_claim=the parse's cost.
    @Test func theRegionOnScreenIsJudgedInItsFirstPass() async throws {
        let bench = MilestoneBench(now: M.noon(0))
        let shown = M.twoRegionActor(try makeInMemoryModelContainer(), bench.engine())
        _ = await shown.catchUp(showing: 2)
        #expect(await shown.milestoneSnapshot()?.regions[2]?.next.first?.id == "coverage.2.all.1")
        let hidden = M.twoRegionActor(try makeInMemoryModelContainer(), MilestoneBench(now: M.noon(0)).engine())
        _ = await hidden.catchUp(showing: 1)
        #expect(await hidden.milestoneSnapshot()?.regions.keys.sorted() == [1])
    }

    /// protects=a view model with no engine shows no section;
    /// fails_when="—" stays for good; no_claim=anything else.
    @Test func noEngineNoSection() throws {
        let container = try makeInMemoryModelContainer()
        let viewModel = try M.viewModel(
            container, MilestoneBench(now: M.noon(0)).engine(), matcher: M.actor(container, nil)
        )
        #expect(viewModel.milestones == .hidden)
    }
}
