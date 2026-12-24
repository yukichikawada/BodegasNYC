//
//  MilestoneCardTests.swift
//  BodegasNYCTests
//
//  The map's milestone medal (#280 PR 3, design DS6, DS7, DS11, owner D1; a
//  medal and not a card since #307): its row in the bottom slot, what it says, when it takes its one turn, and what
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

    /// protects=DS6's row as #307 D5 amends it: under the recorder card, the
    /// first add and "Couldn't reach the map.", over every other bodega empty
    /// state, the tip, the streets banner, the recap offer and "Zoom in";
    /// fails_when=any of those changes place with it, or Retry waits behind it;
    /// no_claim=what `MapScreenView` feeds in (the UI test).
    @Test func theCardRanksUnderTheRecorderAndOverTheRest() throws {
        let offer = try #require(try Self.offer(["coverage.1.1.10"]))
        let recap = RecapOffer(month: WalkRecapTests.october, history: WalkRecapTests.history())
        for state in [Card.EmptyState.noneNearby, .noneOnBlock, .noBodegas, .noFilterMatches, nil] {
            #expect(Card.select(
                isPlacing: false, firstAdd: nil, milestone: offer, emptyState: state, addTip: true, streets: true,
                recapOffer: recap, zoomInForBlocks: true
            ) == .milestone(offer))
        }
        #expect(Card.select(
            isPlacing: false, firstAdd: nil, milestone: offer, emptyState: .loadFailed, addTip: true, streets: true
        ) == .emptyState(.loadFailed))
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
    /// nothing with nothing unseen; fails_when=a form or what it marks is wrong;
    /// no_claim=how it is drawn (`MilestoneMapMedalTests`, recordings).
    @Test func whatTheCardSays() throws {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 930, total: 9_300)
        var snapshot = MilestoneSnapshot(
            earned: [try Self.earned("coverage.1.1.10"), try Self.earned("first.walked", seen: true)],
            regions: [1: .init(measures: measures)]
        )
        let one = try #require(MilestoneOffer(snapshot))
        #expect(one.title() == "Ten percent of Manhattan." && one.message == "930 of 9,300 blocks.")
        #expect(one.ids == ["coverage.1.1.10"])

        let several = try #require(try Self.offer(["coverage.1.1.5", "blocks.1.500", "first.counted.1.3"]))
        #expect(several.title() == "Three new milestones." && several.message == nil)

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

    /// protects=#307 O1: the slot's medal is the one the map shows, and once shown a new snapshot leaves it as it is;
    /// fails_when=the show hook reads another case of the slot, so the medal is never frozen and changes under a
    /// finger; no_claim=that the layer calls it before the drop (the UI tests see the medal, which is up only then).
    @Test func aMedalOnTheMapTakesOnNothingMore() throws {
        let viewModel = try M.viewModel(makeInMemoryModelContainer(), MilestoneBench(now: M.noon(0)).engine())
        viewModel.land(MilestoneSnapshot(earned: [try Self.earned("blocks.1.500")]))
        func onTheMap() -> MilestoneOffer? {
            MapScreenView.medalOffer(in: .select(isPlacing: false, card: Card.select(
                isPlacing: false, firstAdd: nil, milestone: viewModel.milestoneOffer.offer, emptyState: nil,
                addTip: true, streets: false
            )))
        }
        let medal = try #require(onTheMap())
        viewModel.milestoneCardDidShow(medal)
        viewModel.land(MilestoneSnapshot(
            earned: [try Self.earned("coverage.1.1.10"), try Self.earned("blocks.1.500")]
        ))
        #expect(onTheMap() == medal && medal.ids == ["blocks.1.500"])
    }

    /// protects=#307 DS7 and D3: a medal lands once, stays landed while another occupant has the slot, so it returns
    /// with a fade and no haptic, and the next one, after a tap or after Clear History, lands anew; fails_when=a
    /// return drops again, or a later medal never drops; no_claim=the motion and the haptic themselves.
    @Test func aMedalLandsOnce() async throws {
        let viewModel = try M.viewModel(makeInMemoryModelContainer(), MilestoneBench(now: M.noon(0)).engine())
        let snapshot = MilestoneSnapshot(earned: [try Self.earned("blocks.1.500")])
        viewModel.land(snapshot)
        let medal = try #require(viewModel.milestoneOffer.offer)
        viewModel.milestoneMedalDidLand(medal)
        #expect(!viewModel.milestoneOffer.hasLanded, "it landed before it was shown")
        viewModel.milestoneCardDidShow(medal)
        viewModel.milestoneMedalDidLand(medal)
        viewModel.land(snapshot)
        #expect(viewModel.milestoneOffer.hasLanded && !viewModel.milestoneOffer.isTurnSpent)

        await viewModel.milestonesDidClear()
        viewModel.land(snapshot)
        #expect(viewModel.milestoneOffer.offer == medal)
        #expect(!viewModel.milestoneOffer.isShown && !viewModel.milestoneOffer.hasLanded)
        viewModel.milestoneCardDidShow(medal)
        viewModel.milestoneMedalDidLand(medal)
        viewModel.milestoneCardActedOn(medal)
        #expect(!viewModel.milestoneOffer.hasLanded)
    }

    // MARK: The tap and the flick

    /// A view model that has walked `M.walk100(1)` and shows its medal: the
    /// new ones, or the reveal's.
    private func shown(_ bench: MilestoneBench, reveal: Bool) async throws -> (StreetsWalkedViewModel, MilestoneOffer) {
        let container = try makeInMemoryModelContainer()
        let viewModel = try M.viewModel(container, bench.engine())
        if !reveal { await viewModel.refreshWalkedBlocks() }
        try F.seed(M.walk100(1), in: container.mainContext)
        await viewModel.refreshWalkedBlocks()
        let offer = try #require(viewModel.milestoneOffer.offer)
        #expect(offer.isReveal == reveal)
        viewModel.milestoneCardDidShow(offer)
        return (viewModel, offer)
    }

    /// protects=a tap is never spent for nothing: with something over the map it is refused, marks nothing and leaves
    /// the medal; taken, it marks at once, and what it opens waits out anything that comes over the map meanwhile and
    /// is handed over once; fails_when=a refused tap marks a milestone or spends the once-ever reveal, or a taken one
    /// opens nothing or twice; no_claim=what counts as in front (`MapScreenView.isMapInFront`), and that the layer
    /// asks again when the map is back (its `task(id:)`).
    @Test(arguments: [false, true])
    func aTapOpensOrDoesNothing(reveal: Bool) async throws {
        let bench = MilestoneBench(now: M.noon(reveal ? 4 : 0))
        let (viewModel, offer) = try await shown(bench, reveal: reveal)
        let before = try bench.saved()

        #expect(!viewModel.milestoneMedalTapped(offer, isMapInFront: false))
        #expect(viewModel.milestoneOffer.offer == offer && viewModel.milestoneOffer.isShown)
        #expect(viewModel.milestoneOffer.opening == nil && !viewModel.milestoneOffer.isTurnSpent)
        // Any mark would have its own task: let one run, then read the file.
        try await Task.sleep(for: .milliseconds(100))
        await viewModel.readMilestones()
        #expect(try bench.saved().reveal == before.reveal && bench.saved().entries == before.entries)
        #expect(viewModel.milestoneOffer.offer == offer)

        #expect(viewModel.milestoneMedalTapped(offer, isMapInFront: true))
        #expect(viewModel.milestoneOffer.offer == nil)
        #expect(!viewModel.milestoneMedalTapped(offer, isMapInFront: true), "a second tap was taken")
        try await until { try reveal ? bench.saved().reveal == .shown : bench.saved().entries.allSatisfy(\.seen) }
        await viewModel.readMilestones()
        #expect(viewModel.takeMilestoneToOpen(isMapInFront: false) == nil)
        #expect(viewModel.takeMilestoneToOpen(isMapInFront: true) == offer)
        #expect(viewModel.takeMilestoneToOpen(isMapInFront: true) == nil)
    }

    /// protects=criterion 14: what VoiceOver's Dismiss, its escape and a committed flick all call marks the new ones
    /// seen, or the reveal shown, takes the medal and opens nothing, now or later; fails_when=a dismissed one is
    /// offered again, celebrates, or opens a screen; no_claim=that the three are wired to it (`MilestoneMapMedal`'s
    /// one `onDismiss`; the UI test flicks, VoiceOver is checked by hand).
    @Test(arguments: [false, true])
    func dismissingMarksAndOpensNothing(reveal: Bool) async throws {
        let bench = MilestoneBench(now: M.noon(reveal ? 4 : 0))
        let (viewModel, offer) = try await shown(bench, reveal: reveal)
        viewModel.milestoneCardActedOn(offer)
        #expect(viewModel.milestoneOffer.offer == nil && viewModel.milestoneOffer.opening == nil)
        #expect(viewModel.takeMilestoneToOpen(isMapInFront: true) == nil)
        try await until { try reveal ? bench.saved().reveal == .shown : bench.saved().entries.allSatisfy(\.seen) }
        #expect(try bench.saved().entries.allSatisfy { reveal || !$0.celebrated })
        viewModel.milestoneOpenDidEnd()
        await viewModel.readMilestones()
        #expect(viewModel.milestoneOffer.offer == nil)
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
