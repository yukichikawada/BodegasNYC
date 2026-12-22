//
//  MilestoneCardTests.swift
//  BodegasNYCTests
//
//  The map's milestone card (#280 PR 3, design DS6, DS7, DS11, owner D1): its
//  row in the bottom slot, what it says, when it takes its one turn, and what
//  tapping, closing and celebrating write to the ledger, across relaunches.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneCardTests {
    private typealias Card = MapBottomCard
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures

    private static func earned(
        _ id: String, _ day: Int = 20261203, seen: Bool = false, celebrated: Bool = false
    ) throws -> EarnedMilestone {
        EarnedMilestone(
            milestone: try #require(MilestoneCatalog.milestone(id: id)),
            entry: MilestoneEntry(
                id: id, earnedDay: day, recordedAt: Date(timeIntervalSince1970: 0), seen: seen, celebrated: celebrated
            )
        )
    }

    private static func offer(_ ids: [String], reveal: MilestoneRecord.Reveal = .none) throws -> MilestoneOffer? {
        MilestoneOffer(MilestoneSnapshot(earned: try ids.map { try earned($0) }, reveal: reveal))
    }

    /// Waits for a mark's own task to reach the file.
    private func until(_ condition: () throws -> Bool) async throws {
        for _ in 0 ..< 500 {
            if try condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("the ledger never changed")
    }

    // MARK: Rank

    /// protects=DS6's row: under the recorder card and the first add, over
    /// every bodega empty state, the tip, the streets banner, the recap offer
    /// and "Zoom in"; fails_when=any of those changes place with it;
    /// no_claim=what `MapScreenView` feeds in (the UI test).
    @Test func theCardRanksUnderTheRecorderAndOverTheRest() throws {
        let offer = try #require(try Self.offer(["coverage.1.1.10"]))
        let recap = RecapOffer(month: WalkRecapTests.october, history: WalkRecapTests.history())
        for state in [Card.EmptyState.loadFailed, .noneNearby, .noBodegas, .noFilterMatches, nil] {
            #expect(Card.select(
                isPlacing: false, firstAdd: nil, milestone: offer, emptyState: state, addTip: true, streets: true,
                recapOffer: recap, zoomInForBlocks: true
            ) == .milestone(offer))
        }
        #expect(Card.select(
            isPlacing: false, firstAdd: nil, recorder: .needsAlways, milestone: offer, emptyState: nil,
            addTip: false, streets: false
        ) == .recorder(.needsAlways))
        let first = Card.FirstAdd(hasCat: false)
        #expect(Card.select(
            isPlacing: false, firstAdd: first, milestone: offer, emptyState: nil, addTip: false, streets: false
        ) == .firstAdd(first))
    }

    /// protects=DS6's hold-backs: nothing during placement, and during the
    /// first add's sequence and Rewind the slot is as it would be without the
    /// card; fails_when=it slips into one of them; no_claim=their timing.
    @Test func theCardIsHeldBack() throws {
        let offer = try #require(try Self.offer(["coverage.1.1.10"]))
        #expect(Card.select(
            isPlacing: true, firstAdd: nil, milestone: offer, emptyState: nil, addTip: false, streets: false
        ) == nil)
        #expect(Card.select(
            isPlacing: false, firstAdd: nil, milestone: offer, emptyState: .loadFailed, addTip: false,
            streets: false, isFirstAddActive: true
        ) == .emptyState(.loadFailed))
        #expect(Card.select(
            isPlacing: false, firstAdd: nil, milestone: offer, emptyState: nil, addTip: false, streets: false,
            isRewindOpen: true
        ) == nil)
    }

    /// protects=the other UI suites: the card is off under the fixtures
    /// unless asked for, and on in the app; fails_when=either flips.
    @Test func theCardIsOffUnderTheFixtures() {
        #expect(MilestoneOfferState.isEnabled(arguments: []))
        #expect(!MilestoneOfferState.isEnabled(arguments: ["-UITestFixtures"]))
        #expect(MilestoneOfferState.isEnabled(arguments: ["-UITestFixtures", "-UITestMilestoneCard", "area"]))
    }

    // MARK: Words

    /// protects=DS6 and DS13's forms: one by name with its count, several as
    /// a number, the old ones as a total that never says "new" or "just", and
    /// nothing with nothing unseen; fails_when=a form or its button is wrong.
    @Test func whatTheCardSays() throws {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 930, total: 9_300)
        var snapshot = MilestoneSnapshot(
            earned: [try Self.earned("coverage.1.1.10"), try Self.earned("first.walked", seen: true)],
            regions: [1: .init(measures: measures)]
        )
        let one = try #require(MilestoneOffer(snapshot))
        #expect(one.title() == "Ten percent of Manhattan." && one.message == "930 of 9,300 blocks.")
        #expect(one.action == .seeIt && one.ids == ["coverage.1.1.10"])

        let several = try #require(try Self.offer(["coverage.1.1.5", "blocks.1.500", "first.counted.1.3"]))
        #expect(several.title() == "Three new milestones." && several.message == nil && several.action == .seeThem)

        snapshot.reveal = .pending
        let reveal = try #require(MilestoneOffer(snapshot))
        #expect(reveal.title() == "Two milestones so far." && reveal.isReveal && reveal.ids.isEmpty)

        snapshot = MilestoneSnapshot(earned: [try Self.earned("coverage.1.1.10", seen: true)], reveal: .shown)
        #expect(MilestoneOffer(snapshot) == nil)
    }

    // MARK: Turns

    /// protects="at most one card per open": a card on screen takes on
    /// nothing found later, once acted on nothing follows until the next
    /// open, and one never on screen spends nothing; fails_when=a second card
    /// comes in one open, or a held-back card costs the turn.
    @Test func oneCardPerOpen() throws {
        var state = MilestoneOfferState(isEnabled: true)
        let first = MilestoneSnapshot(earned: [try Self.earned("blocks.1.500")])
        let both = MilestoneSnapshot(earned: [try Self.earned("coverage.1.1.10"), try Self.earned("blocks.1.500")])
        state.update(from: first)
        state.update(from: both)
        #expect(state.offer?.kind == .several(2), "one not on screen yet folds the next in")

        state = MilestoneOfferState(isEnabled: true)
        state.update(from: first)
        state.isShown = true
        state.update(from: both)
        #expect(state.offer?.ids == ["blocks.1.500"])
        state.spend()
        state.update(from: both)
        #expect(state.offer == nil)
        state.isTurnSpent = false
        state.update(from: MilestoneSnapshot(
            earned: [try Self.earned("coverage.1.1.10"), try Self.earned("blocks.1.500", seen: true)]
        ))
        #expect(state.offer?.ids == ["coverage.1.1.10"])
    }

    /// protects=DS7: the card for one opened from the list meanwhile goes;
    /// fails_when=it stays up for something already seen.
    @Test func aCardGoesWhenItsMilestoneIsSeenElsewhere() throws {
        var state = MilestoneOfferState(isEnabled: true)
        state.update(from: MilestoneSnapshot(earned: [try Self.earned("blocks.1.500")]))
        state.isShown = true
        state.update(from: MilestoneSnapshot(earned: [try Self.earned("blocks.1.500", seen: true)]))
        #expect(state.offer == nil && state.isTurnSpent)
    }

    /// protects=a card under a finger: left on screen when the app went to the background, it is the same card on
    /// return whatever was found meanwhile, and what was found waits for the next open after it; fails_when=a pass on
    /// return changes its words, or the new one is lost.
    @Test func aCardOnScreenStaysAcrossTheBackground() async throws {
        let container = try makeInMemoryModelContainer()
        let viewModel = try M.viewModel(container, MilestoneBench(now: M.noon(0)).engine())
        let first = MilestoneSnapshot(earned: [try Self.earned("blocks.1.500")])
        let both = MilestoneSnapshot(earned: [try Self.earned("coverage.1.1.10"), try Self.earned("blocks.1.500")])
        viewModel.land(first)
        let card = try #require(viewModel.milestoneOffer.offer)
        viewModel.milestoneCardDidShow(card)
        viewModel.milestoneOpenDidEnd()
        viewModel.land(both)
        #expect(viewModel.milestoneOffer.offer == card)
        viewModel.milestoneCardActedOn(card)
        viewModel.milestoneOpenDidEnd()
        viewModel.land(both)
        #expect(viewModel.milestoneOffer.offer != nil)
    }

    // MARK: The ledger, across launches

    /// protects=DS2 and DS7 end to end: a pass offers the card, showing it
    /// and Your Blocks marks nothing, closing it marks everything seen and
    /// nothing celebrated, a big one then still celebrates from the list,
    /// playing it is kept, and after a relaunch there is no card and no
    /// second celebration; fails_when=any mark is missing, early or lost.
    @Test func seenAndCelebratedAreTwoMarks() async throws {
        let container = try makeInMemoryModelContainer()
        let bench = MilestoneBench(now: M.noon(0))
        var said: [String] = []
        let viewModel = try M.viewModel(container, bench.engine(), announce: { said.append($0) })
        viewModel.sceneActivityChanged(isActive: true)
        await viewModel.refreshWalkedBlocks()
        try F.seed(M.walk100(1), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        let offer = try #require(viewModel.milestoneOffer.offer)
        #expect(offer.ids == M.oneBlock && offer.kind == .several(M.oneBlock.count))

        viewModel.milestoneCardDidShow(offer)
        viewModel.milestoneCardDidShow(offer)
        #expect(said.filter { $0.hasSuffix("new milestones.") } == ["Nine new milestones."])
        viewModel.yourBlocksDidOpen()
        await viewModel.refreshWalkedBlocks()
        #expect(try bench.saved().entries.allSatisfy { !$0.seen && !$0.celebrated })

        viewModel.milestoneCardActedOn(offer)
        #expect(viewModel.milestoneOffer.offer == nil)
        try await until { try bench.saved().entries.allSatisfy(\.seen) }
        #expect(try bench.saved().entries.allSatisfy { !$0.celebrated })

        await viewModel.readMilestones()
        let row = try #require(viewModel.milestones.groups.flatMap(\.rows).first { $0.id == "1.1" }?.opens)
        let moment = try #require(viewModel.openMilestone(row))
        #expect(moment.id == "coverage.1.1.10" && moment.celebrates)
        viewModel.milestoneCelebrated(moment)
        try await until { try bench.entries()["coverage.1.1.10"]?.celebrated == true }
        #expect(try bench.saved().entries.count(where: \.celebrated) == 1)

        let relaunched = try M.viewModel(container, bench.engine())
        await relaunched.refreshWalkedBlocks()
        #expect(relaunched.milestoneOffer.offer == nil)
        let again = try #require(relaunched.milestones.groups.flatMap(\.rows).first { $0.id == "1.1" }?.opens)
        #expect(relaunched.openMilestone(again)?.celebrates == false)
    }

    /// protects=owner D1: what was earned before Milestones first ran is one
    /// card, once, and none of it celebrates; fails_when=the reveal returns
    /// after it was acted on, or an old one plays.
    @Test func theRevealShowsOnce() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(4))
        let viewModel = try M.viewModel(container, bench.engine())
        await viewModel.refreshWalkedBlocks()
        let offer = try #require(viewModel.milestoneOffer.offer)
        #expect(offer.kind == .reveal(M.oneBlock.count))
        let old = try #require(viewModel.milestoneRecord.snapshot?.earned.first { $0.id == "coverage.1.1.10" })
        #expect(viewModel.openMilestone(old)?.celebrates == false)
        viewModel.milestoneCardActedOn(offer)
        try await until { try bench.saved().reveal == .shown }

        let relaunched = try M.viewModel(container, bench.engine())
        await relaunched.refreshWalkedBlocks()
        #expect(relaunched.milestoneOffer.offer == nil)
    }

    /// protects=Clear History: the card goes with what it was about.
    @Test func clearHistoryTakesTheCard() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(1), in: container.mainContext)
        let viewModel = try M.viewModel(container, MilestoneBench(now: M.noon(4)).engine())
        await viewModel.refreshWalkedBlocks()
        #expect(viewModel.milestoneOffer.offer != nil)
        try await viewModel.clearHistory(at: M.noon(4))
        #expect(viewModel.milestoneOffer.offer == nil)
    }
}
