//
//  RecapCardTests.swift
//  BodegasNYCTests
//
//  The month-end card on the map (#221 PR 3, eng E12, E13, E15, design DS6):
//  its row in the bottom slot's precedence and its gates (`MapBottomCard.
//  select`), the first add's whole sequence as the gate (`AddCompletion
//  Coordinator`), Play Recap's play-once intent in the Recap tab
//  (`WalkRecapSession`) and the card's words. Pure functions, a manual
//  clock, stubbed layers and the flat snapshot stand-in; no views.
//

import Foundation
import MapKit
import Observation
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct RecapCardTests {
    private typealias Card = MapBottomCard
    private typealias R = WalkRecapTests

    private static let offer = RecapOffer(month: R.october, history: R.history())!
    private static let firstAdd = MapBottomCard.FirstAdd(hasCat: false)

    // MARK: Precedence and gates (E12)

    /// protects=E12's row: the card sits under the streets banner and over
    /// "Zoom in to see your blocks.", under every other card, and placement
    /// hides it; fails_when=the card covers a bodega banner, the tip, a
    /// recorder problem, the first-add card or the streets banner, or loses
    /// to the zoom-in title; no_claim=what `MapScreenView` feeds in (the UI
    /// test and simulator captures).
    @Test func theCardRanksBetweenTheStreetsBannerAndZoomIn() {
        let offer = Self.offer
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false,
                            recapOffer: offer, zoomInForBlocks: true) == .recapOffer(offer))
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false,
                            recapOffer: offer) == .recapOffer(offer))
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: true,
                            recapOffer: offer, zoomInForBlocks: true) == .emptyState(.noStreets))
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: true, streets: false,
                            recapOffer: offer) == .addTip)
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: .loadFailed, addTip: false, streets: false,
                            recapOffer: offer) == .emptyState(.loadFailed))
        #expect(Card.select(isPlacing: false, firstAdd: nil, recorder: .needsAlways, emptyState: nil, addTip: false,
                            streets: false, recapOffer: offer) == .recorder(.needsAlways))
        #expect(Card.select(isPlacing: false, firstAdd: Self.firstAdd, emptyState: nil, addTip: false, streets: false,
                            recapOffer: offer) == .firstAdd(Self.firstAdd))
        #expect(Card.select(isPlacing: true, firstAdd: nil, emptyState: nil, addTip: false, streets: false,
                            recapOffer: offer) == nil)
    }

    /// protects=E12's gates: the card is held back while the first add's
    /// sequence runs (its card not yet up) and while Rewind is open, the
    /// zoom-in title or nothing showing instead, and the slot gives Rewind
    /// its card; fails_when=the offer slips in during the first add's
    /// camera move or under Rewind; no_claim=the sequence's own timing (the
    /// next test).
    @Test func theCardIsHeldBackDuringTheFirstAddAndRewind() {
        let offer = Self.offer
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false,
                            recapOffer: offer, isFirstAddActive: true) == nil)
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false,
                            recapOffer: offer, isFirstAddActive: true, zoomInForBlocks: true)
                == .emptyState(.zoomInForBlocks))
        #expect(Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false,
                            recapOffer: offer, isRewindOpen: true) == nil)
        let card = Card.select(isPlacing: false, firstAdd: nil, emptyState: nil, addTip: false, streets: false,
                               recapOffer: offer)
        #expect(BrowseMotion.BottomSlot.select(isPlacing: false, isRewindOpen: true, card: card) == .rewind)
        #expect(BrowseMotion.BottomSlot.select(isPlacing: true, card: card) == .placing)
    }

    /// protects=E12's first-add gate: the sequence is active from the first
    /// add's submit (the camera move, before any card), through the drop and
    /// the card, until the card is dismissed, and a later add is no
    /// sequence; fails_when=the gate is only the card (nil during the camera
    /// move), it ends before the card goes, or every add holds the card
    /// back; no_claim=MapKit's settle (the fallback stands in).
    @Test func theFirstAddsSequenceRunsUntilItsCardIsDismissed() async throws {
        let defaults = try #require(UserDefaults(suiteName: "RecapCardTests.\(UUID().uuidString)"))
        let clock = ManualClock()
        let coordinator = AddCompletionCoordinator(
            firstRunState: FirstRunState(userDefaults: defaults),
            insert: { _ in },
            moveCamera: { _ in },
            setHighlighted: { _ in },
            isVoiceOverRunning: { false },
            announce: { _ in },
            clock: clock
        )
        #expect(!coordinator.isFirstAddSequenceActive)
        coordinator.bodegaWasSubmitted(try makeTestBodega(name: "First"))
        #expect(coordinator.firstAddCard == nil && coordinator.isFirstAddSequenceActive)

        await advance(clock, by: AddCompletionCoordinator.settleFallback)
        #expect(coordinator.firstAddCard == nil && coordinator.isFirstAddSequenceActive)
        await advance(clock, by: AddCompletionCoordinator.cardDelay)
        #expect(coordinator.firstAddCard != nil && coordinator.isFirstAddSequenceActive)
        await advance(clock, by: AddCompletionCoordinator.clearDelay)
        #expect(coordinator.dropState == .none && coordinator.isFirstAddSequenceActive)
        coordinator.dismissFirstAddCard()
        #expect(!coordinator.isFirstAddSequenceActive)

        coordinator.bodegaWasSubmitted(try makeTestBodega(name: "Second"))
        #expect(coordinator.dropState != .none && !coordinator.isFirstAddSequenceActive)
    }

    /// protects=QA finding 1: a view that read the gate while it was false
    /// is told when the first add is submitted (the camera move, before any
    /// card), and one that read it while true is told when the card is
    /// dismissed; fails_when=the gate's change is not observable at either
    /// edge, so a recap card on screen stays up through the first add's
    /// camera move and drop; no_claim=SwiftUI's own re-render (Observation
    /// is what drives it).
    @Test func theFirstAddGateIsObservedAtBothEdges() async throws {
        let defaults = try #require(UserDefaults(suiteName: "RecapCardTests.\(UUID().uuidString)"))
        let clock = ManualClock()
        let coordinator = AddCompletionCoordinator(
            firstRunState: FirstRunState(userDefaults: defaults),
            insert: { _ in },
            moveCamera: { _ in },
            setHighlighted: { _ in },
            isVoiceOverRunning: { false },
            announce: { _ in },
            clock: clock
        )
        let started = Fired()
        withObservationTracking { _ = coordinator.isFirstAddSequenceActive } onChange: { started.count += 1 }
        coordinator.bodegaWasSubmitted(try makeTestBodega(name: "First"))
        #expect(started.count == 1 && coordinator.firstAddCard == nil && coordinator.isFirstAddSequenceActive)

        await advance(clock, by: AddCompletionCoordinator.settleFallback)
        await advance(clock, by: AddCompletionCoordinator.cardDelay)
        await advance(clock, by: AddCompletionCoordinator.clearDelay)
        let ended = Fired()
        withObservationTracking { _ = coordinator.isFirstAddSequenceActive } onChange: { ended.count += 1 }
        #expect(coordinator.isFirstAddSequenceActive)
        coordinator.dismissFirstAddCard()
        #expect(ended.count == 1 && !coordinator.isFirstAddSequenceActive)
    }

    private final class Fired: @unchecked Sendable {
        var count = 0
    }

    private func advance(_ clock: ManualClock, by duration: Duration) async {
        for _ in 0 ..< 200 where clock.sleeperCount == 0 { await Task.yield() }
        clock.advance(by: duration)
        for _ in 0 ..< 50 { await Task.yield() }
    }

    // MARK: Play Recap plays (DS6, E13, E15)

    private static let history = R.history()
    private static let october = WalkRecapMonth(month: R.october, history: history, today: R.nov5)
    private static let november = WalkRecapMonth(month: R.november, history: history, today: R.nov5)

    private struct FailingSnapshotter: WalkMapSnapshotting {
        struct Failure: Error {}
        func snapshot(region: MKCoordinateRegion, size: CGSize) async throws -> WalkMapSnapshot { throw Failure() }
    }

    private final class Played {
        var fromCard: [Bool] = []
    }

    private static func session(
        fromCard: Bool,
        voiceOver: Bool = false,
        snapshotter: any WalkMapSnapshotting = UITestFixtures.FlatWalkSnapshotter(),
        played: Played
    ) -> WalkRecapSession {
        WalkRecapSession(
            opening: R.october,
            snapshotter: snapshotter,
            loadLayers: { month, history in
                WalkRecapLayers.make(month: month, prefix: WalkRewindPrefix(history: history), grid: StreetFixtures.cornerGrid())
            },
            recordPlayed: { played.fromCard.append($0) },
            fromCard: fromCard,
            isVoiceOverRunning: { voiceOver },
            clock: ManualClock(),
            snapshotTimeout: .seconds(2)
        )
    }

    private static func request(_ month: WalkRecapMonth) -> WalkRecapRequest {
        WalkRecapRequest(month: month, historyVersion: history.version, userID: nil)
    }

    /// Makes `month`'s picture and returns its phase, as the view would see it.
    private static func make(_ session: WalkRecapSession, _ month: WalkRecapMonth) async -> WalkRecapState.Phase {
        session.show(month)
        let request = request(month)
        await session.make(request, month: month, history: history, bodegas: .signedOut)
        return session.state.phase(for: request)
    }

    /// protects=DS6 and E15: a sheet opened by Play Recap plays the card's
    /// month from the start as soon as its picture is ready, once, and
    /// `recap_played` carries `from_card` true; while the picture is making
    /// nothing plays; fails_when=it waits for a tap, plays before the
    /// picture is ready, starts mid-month or on the totals, plays twice, or
    /// sends `from_card` false; no_claim=the drawn frames (renderer tests)
    /// and the sheet's presentation (UI test).
    @Test func playRecapPlaysOnceFromTheStartWhenThePictureIsReady() async {
        let played = Played()
        let session = Self.session(fromCard: true, played: played)
        session.show(Self.october)
        #expect(session.autoplayIfReady(Self.october, phase: .making) == .none)
        #expect(!session.playback.isPlaying && session.autoplay == R.october)

        let phase = await Self.make(session, Self.october)
        #expect(phase == .ready)
        #expect(session.autoplayIfReady(Self.october, phase: phase) == .played)
        #expect(session.playback.isPlaying && session.playback.presentation == .stop(0))
        #expect(played.fromCard == [true])

        session.playback.pause()
        #expect(session.autoplayIfReady(Self.october, phase: phase) == .none)
        #expect(!session.playback.isPlaying && played.fromCard == [true])
    }

    /// protects=DS6: a failed picture drops the intent, so Retry's picture
    /// lands paused on the totals; fails_when=Retry starts playing;
    /// no_claim=the failure line (PR 1's session tests).
    @Test func aFailureDropsTheIntentAndRetryLandsPaused() async {
        let played = Played()
        let session = Self.session(fromCard: true, snapshotter: FailingSnapshotter(), played: played)
        let phase = await Self.make(session, Self.october)
        #expect(phase == .failed)
        #expect(session.autoplayIfReady(Self.october, phase: phase) == .none)
        #expect(session.autoplay == nil)
        #expect(session.autoplayIfReady(Self.october, phase: .ready) == .none)
        #expect(!session.playback.isPlaying && session.playback.presentation == .totals && played.fromCard.isEmpty)
    }

    /// protects=DS6: a month change (a chevron) or leaving the tab drops the
    /// intent, and a month other than the card's never autoplays;
    /// fails_when=the intent survives to play another month, or plays when
    /// the person comes back to the tab; no_claim=the view's onDisappear
    /// wiring (simulator).
    @Test func aMonthChangeOrLeavingTheTabDropsTheIntent() {
        let played = Played()
        let chevron = Self.session(fromCard: true, played: played)
        chevron.select(R.november)
        #expect(chevron.autoplay == nil)
        #expect(chevron.autoplayIfReady(Self.october, phase: .ready) == .none)

        let other = Self.session(fromCard: true, played: played)
        #expect(other.autoplayIfReady(Self.november, phase: .ready) == .none)
        #expect(other.autoplay == nil && !other.playback.isPlaying)

        let left = Self.session(fromCard: true, played: played)
        left.dropAutoplay()
        #expect(left.autoplayIfReady(Self.october, phase: .ready) == .none)
        #expect(played.fromCard.isEmpty)
    }

    /// protects=DS6 and QA finding 3: switching Your Walks away from Recap
    /// drops Play Recap's intent even when Recap never drew its view (a
    /// history state when the sheet opened), so coming back does not
    /// autoplay; switching to Recap keeps it; fails_when=the intent
    /// survives a tab change; no_claim=the sheet's `onChange` wiring.
    @Test func leavingRecapForAnotherTabDropsTheIntent() {
        let played = Played()
        let session = Self.session(fromCard: true, played: played)
        YourWalksSheet.tabDidChange(to: .recap, recap: session)
        #expect(session.autoplay == R.october)
        YourWalksSheet.tabDidChange(to: .calendar, recap: session)
        #expect(session.autoplay == nil)
        #expect(session.autoplayIfReady(Self.october, phase: .ready) == .none && played.fromCard.isEmpty)

        let progress = Self.session(fromCard: true, played: played)
        YourWalksSheet.tabDidChange(to: .progress, recap: progress)
        #expect(progress.autoplay == nil)
    }

    /// protects=the UI-test gate's argument parsing: on without the
    /// fixtures, off under `-UITestFixtures`, on again with
    /// `-UITestRecapCard`; fails_when=the card shows in the fixture suites
    /// that assert on the bottom slot, or never in its own UI test, or a
    /// Release-like launch hides it; no_claim=DEBUG only (the fixtures do
    /// not exist in Release, where the function returns true).
    @Test func theUITestGateParsesItsArguments() {
        #expect(RecapOfferState.isEnabled(arguments: ["app"]))
        #expect(RecapOfferState.isEnabled(arguments: ["app", "-UITestRecapCard"]))
        #expect(!RecapOfferState.isEnabled(arguments: ["app", "-UITestFixtures", "-UITestWalkedDays"]))
        #expect(RecapOfferState.isEnabled(arguments: ["app", "-UITestFixtures", "-UITestRecapCard"]))
        #expect(RecapOfferState.isEnabledByDefault)
    }

    /// protects=DS6 under VoiceOver: nothing plays; the tab stays on the
    /// totals and asks for focus on the Day element; a play the person then
    /// starts still counts as from the card; fails_when=playback starts
    /// under VoiceOver, focus is not asked for, or `from_card` is false for
    /// the card's own sheet; no_claim=that VoiceOver lands on Day (owner
    /// device check).
    @Test func underVoiceOverItOpensOnTheTotalsAndFocusesDay() async {
        let played = Played()
        let session = Self.session(fromCard: true, voiceOver: true, played: played)
        let phase = await Self.make(session, Self.october)
        #expect(session.autoplayIfReady(Self.october, phase: phase) == .focusDay)
        #expect(!session.playback.isPlaying && session.playback.presentation == .totals && played.fromCard.isEmpty)
        #expect(session.autoplayIfReady(Self.october, phase: phase) == .none)

        session.togglePlay(R.october)
        #expect(played.fromCard == [true])
    }

    /// protects=E15: a sheet not opened by the card never autoplays and its
    /// plays send `from_card` false; fails_when=every Recap opening plays,
    /// or a play from the top bar counts as the card's; no_claim=none
    /// beyond protects.
    @Test func withoutTheCardNothingAutoplays() async {
        let played = Played()
        let session = Self.session(fromCard: false, played: played)
        let phase = await Self.make(session, Self.october)
        #expect(session.autoplayIfReady(Self.october, phase: phase) == .none)
        #expect(!session.playback.isPlaying)
        session.togglePlay(R.october)
        #expect(played.fromCard == [false])
    }

    // MARK: Words (DS6, D6)

    /// protects=D6 and DS6: the title names the month ("October is in."),
    /// the body the month's real numbers with singulars ("22 days walked,
    /// 312 new blocks. Watch the month fill in.", "1 day walked, 1 new
    /// block."), the action is "Play Recap", and the card built from an
    /// offer reads its own counts; every string keeps the voice rules;
    /// fails_when=a count is plural at one, the body drops a number, or a
    /// string gains "!", "we" or the app's name; no_claim=layout at AX5
    /// (simulator capture).
    @Test func theCardsWords() {
        #expect(AppCopy.recapCardTitle(R.october).text == "October is in.")
        #expect(AppCopy.recapCardTitle(RecapMonth(year: 2027, month: 1)).text == "January is in.")
        #expect(AppCopy.recapCardBody(daysWalked: 22, newBlocks: 312).text
                == "22 days walked, 312 new blocks. Watch the month fill in.")
        #expect(AppCopy.recapCardBody(daysWalked: 1, newBlocks: 1).text == "1 day walked, 1 new block. Watch the month fill in.")
        #expect(AppCopy.recapCardBody(daysWalked: 30, newBlocks: 1_204).text
                == "30 days walked, 1,204 new blocks. Watch the month fill in.")
        #expect(AppCopy.RecapCard.allCases.map(\.copy) == [CopyString(kind: .label, text: "Play Recap")])

        // R.history's October: Oct 3, 14 and 20 walked; 200, 201 and 300 new.
        #expect(Self.offer.daysWalked == 3 && Self.offer.newBlocks == 3)

        let shipped = AppCopy.RecapCard.allCases.map(\.copy)
            + [AppCopy.recapCardTitle(R.october), AppCopy.recapCardTitle(RecapMonth(year: 2026, month: 9))]
            + [(1, 1), (2, 5), (31, 1_204)].map { AppCopy.recapCardBody(daysWalked: $0.0, newBlocks: $0.1) }
        for copy in shipped {
            for rule in VoiceRule.allCases {
                #expect(rule.passes(copy), "\(rule) fails for \"\(copy.text)\"")
            }
        }
    }
}
