//
//  RecapOfferTests.swift
//  BodegasNYCTests
//
//  The month-end card (#221 PR 3, eng E12, design D3, D4, DS6): which month
//  is offered and when, the fresh read after a month end the process lived
//  through, retiring on Play Recap, Close and opening Recap at the month,
//  never returning after, the next month replacing it, and the stored value
//  written before anything else. The real view model over an in-memory
//  store and the fixture corner grid, with the card's clock pinned through
//  `recapOffer.clock` and a scratch `UserDefaults` suite standing in for the
//  app's. A second view model over the same suite stands in for a relaunch.
//

import CoreLocation
import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct RecapOfferTests {
    private typealias F = StreetFixtures
    private typealias K = WalkedDayKeyTests

    private static let september = RecapMonth(year: 2026, month: 9)
    private static let october = RecapMonth(year: 2026, month: 10)
    private static let november = RecapMonth(year: 2026, month: 11)

    /// Block 100 on September 20 (new).
    private static let sep20 = K.walk((0, 12), (100, 12), at: K.newYork(2026, 9, 20, 12))
    /// Block 300 on October 10 (new).
    private static let oct10 = K.walk((0, 68), (100, 68), at: K.newYork(2026, 10, 10, 12))
    /// Block 100 again on October 12 (no new block).
    private static let oct12Repeat = K.walk((0, 12), (100, 12), at: K.newYork(2026, 10, 12, 12))
    /// Block 400 at 11 p.m. on October 31 (new, October's walk day).
    private static let oct31Late = K.walk((100, 12), (200, 12), at: K.newYork(2026, 10, 31, 23))
    /// Block 300 again at 2 a.m. on November 1: still October's walk day.
    private static let nov1Early = K.walk((0, 68), (100, 68), at: K.newYork(2026, 11, 1, 2))
    /// Block 400 on November 12 (new).
    private static let nov12 = K.walk((100, 12), (200, 12), at: K.newYork(2026, 11, 12, 12))

    private struct Harness {
        let viewModel: StreetsWalkedViewModel
        let container: ModelContainer
        let defaults: UserDefaults
        let clock: Clock

        /// Moves the card's clock; nothing is re-evaluated until the scene
        /// becomes active or a read lands.
        final class Clock {
            var now: Date
            init(_ now: Date) { self.now = now }
        }
    }

    /// The view model with `fixes` seeded and counted (one pass, whose
    /// history read lands), the card's clock at `now`. `defaults` shares a
    /// suite with an earlier harness to stand in for a relaunch.
    private func makeHarness(
        now: Date,
        fixes: [WalkedPointSnapshot],
        defaults: UserDefaults? = nil,
        beforeFirstPass: (StreetsWalkedViewModel, Harness.Clock) -> Void = { _, _ in }
    ) async throws -> Harness {
        let container = try makeInMemoryModelContainer()
        let scratch = UserDefaults(suiteName: "RecapOfferTests.\(UUID().uuidString)")
        let defaults = try #require(defaults ?? scratch)
        let motion = FakeMotionProvider()
        let viewModel = StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(),
            modelContainer: container,
            recorder: WalkRecorder(
                modelContainer: container,
                userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access },
                backend: FakeWalkBackend(),
                now: { Date() }
            ),
            userDefaults: defaults,
            motion: motion,
            matcher: BlockMatchingActor(
                container: container,
                activityProvider: motion,
                loadGrid: { _ in F.cornerGrid() },
                onGridLoadFailure: { _ in }
            ),
            firstCountRetryDelay: .zero
        )
        let clock = Harness.Clock(now)
        viewModel.recapOffer.isEnabled = true
        viewModel.recapOffer.clock = { clock.now }
        // The launch's scene activation, as `MapScreenView` does it.
        viewModel.evaluateRecapOffer()
        beforeFirstPass(viewModel, clock)
        if !fixes.isEmpty {
            try F.seed(fixes, in: container.mainContext)
            await viewModel.refreshWalkedBlocks()
        }
        return Harness(viewModel: viewModel, container: container, defaults: defaults, clock: clock)
    }

    private func stored(_ harness: Harness) -> String? {
        harness.defaults.string(forKey: RecapOfferState.retiredMonthDefaultsKey)
    }

    // MARK: Eligibility (E12, D3, DS6)

    /// protects=E12 and DS6: on the first launch of this version (nothing
    /// stored) the card offers the last finished month, October on November
    /// 5, with its real counts (October 10 and October 31's 11 p.m. walk,
    /// two days and two new blocks; 2 a.m. on November 1 is October's walk
    /// day, a repeat), and never September, which also has an unretired new
    /// block; fails_when=an older finished month is offered, the current
    /// month is offered, the counts include another month's blocks or miss
    /// the 4 a.m. tail, or a first launch offers nothing;
    /// no_claim=the card's look (simulator captures).
    @Test func offersOnlyTheLastFinishedMonth() async throws {
        let harness = try await makeHarness(
            now: K.newYork(2026, 11, 5, 12),
            fixes: Self.sep20 + Self.oct10 + Self.oct31Late + Self.nov1Early + Self.nov12
        )
        #expect(stored(harness) == nil)
        let offer = try #require(harness.viewModel.recapCardOffer)
        #expect(offer.month == Self.october)
        #expect(offer.daysWalked == 2 && offer.newBlocks == 2)
    }

    /// protects=design D3: a finished month with walked days and no new
    /// block, and a finished month with no walked day, are never offered;
    /// fails_when=a repeat-only month is offered, or a month with nothing
    /// walked is; no_claim=the Recap tab's still for that month (PR 1).
    @Test func aMonthWithoutANewBlockIsNeverOffered() async throws {
        let repeats = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: Self.sep20 + Self.oct12Repeat)
        #expect(repeats.viewModel.walksHistory?.walkedDays.count == 2)
        #expect(repeats.viewModel.recapCardOffer == nil)

        let nothing = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: Self.sep20)
        #expect(nothing.viewModel.walksHistory?.walkedDays.count == 1)
        #expect(nothing.viewModel.recapCardOffer == nil)

        let history = try #require(repeats.viewModel.walksHistory)
        #expect(RecapOffer(month: Self.october, history: history) == nil)
    }

    /// protects=E12's 4 a.m. New York boundary: at 3:59:59 a.m. on November
    /// 1 the walk day is still October 31, so the last finished month is
    /// September; at 4:00 it is October; fails_when=the month turns at
    /// midnight, or in the phone's own time zone; no_claim=daylight saving
    /// (`WalkedDayKeyTests`).
    @Test func theMonthTurnsAtFourAmNewYorkTime() async throws {
        #expect(RecapOffer.lastFinishedMonth(now: K.newYork(2026, 11, 1, 3, 59, 59)) == Self.september)
        #expect(RecapOffer.lastFinishedMonth(now: K.newYork(2026, 11, 1, 4)) == Self.october)
        #expect(RecapOffer.lastFinishedMonth(now: K.newYork(2027, 1, 1, 4)) == RecapMonth(year: 2026, month: 12))

        let harness = try await makeHarness(now: K.newYork(2026, 11, 1, 3, 59, 59), fixes: Self.sep20 + Self.oct10)
        #expect(harness.viewModel.recapCardOffer?.month == Self.september)
    }

    // MARK: The fresh read (E12)

    /// protects=E12: background recording keeps the process alive across
    /// the month end; the scene coming forward after it hides the card
    /// judged on the old read, and the pass that follows makes exactly one
    /// fresh history read, so the card counts October 31's late walk (two
    /// new blocks, not one); later passes read no more; fails_when=the card
    /// for the new month is judged on the history read before the month
    /// ended, it keeps offering the old month, or every pass re-reads;
    /// no_claim=that iOS keeps the process alive (a device check); the
    /// scene activation is called here as `MapScreenView` calls it.
    @Test func aMonthEndThatTheProcessLivedThroughReadsTheHistoryAgain() async throws {
        let harness = try await makeHarness(now: K.newYork(2026, 10, 31, 20), fixes: Self.sep20 + Self.oct10)
        let viewModel = harness.viewModel
        #expect(viewModel.recapCardOffer?.month == Self.september)
        var reads = 0
        let matcher = viewModel.matcher
        viewModel.recapOffer.readHistory = {
            reads += 1
            return await matcher.history()
        }

        // The evening's walk is recorded and matched, with no sheet open: no
        // history read follows a pass.
        try F.seed(Self.oct31Late, in: harness.container.mainContext)
        await viewModel.refreshWalkedBlocks()
        #expect(reads == 0)
        #expect(viewModel.walksHistory?.walkedDays.count == 2)

        // November 2: the scene comes forward. The old read is stale.
        harness.clock.now = K.newYork(2026, 11, 2, 9)
        viewModel.evaluateRecapOffer()
        #expect(viewModel.recapCardOffer == nil)

        await viewModel.refreshWalkedBlocks()
        #expect(reads == 1)
        let offer = try #require(viewModel.recapCardOffer)
        #expect(offer.month == Self.october && offer.newBlocks == 2 && offer.daysWalked == 2)

        await viewModel.refreshWalkedBlocks()
        viewModel.evaluateRecapOffer()
        await viewModel.refreshWalkedBlocks()
        #expect(reads == 1)
    }

    /// protects=E12 when the fresh read fails: no card is judged on the
    /// stale read, the failed read is not retried every pass, and the next
    /// history read that lands (Your Walks opening) offers the month;
    /// fails_when=a failed read leaves the old month's card or the stale
    /// counts up, reads repeat each pass, or a later read never offers it;
    /// no_claim=why a read fails (a stub returns `.failed`).
    @Test func aFailedFreshReadOffersNothingUntilAReadLands() async throws {
        let harness = try await makeHarness(now: K.newYork(2026, 10, 31, 20), fixes: Self.sep20 + Self.oct10)
        let viewModel = harness.viewModel
        #expect(viewModel.recapCardOffer?.month == Self.september)
        var reads = 0
        viewModel.recapOffer.readHistory = {
            reads += 1
            return .failed
        }
        try F.seed(Self.oct31Late, in: harness.container.mainContext)
        harness.clock.now = K.newYork(2026, 11, 2, 9)
        viewModel.evaluateRecapOffer()
        await viewModel.refreshWalkedBlocks()
        #expect(reads == 1)
        #expect(viewModel.recapCardOffer == nil)
        await viewModel.refreshWalkedBlocks()
        #expect(reads == 1 && viewModel.recapCardOffer == nil)

        await viewModel.loadWalksHistory()
        let offer = try #require(viewModel.recapCardOffer)
        #expect(offer.month == Self.october && offer.newBlocks == 2)
    }

    /// protects=E12's freshness is stamped at the read's start: a read that
    /// starts at 3:59:30 a.m. on November 1 (September the last finished
    /// month) and lands after 4:00 does not count for October, so October
    /// waits for one more read, which then offers it with all its walks;
    /// fails_when=a read begun before the month ended judges the new month;
    /// no_claim=how long real reads take (the stub moves the clock).
    @Test func aReadThatSpansFourAmIsNotFreshForTheNewMonth() async throws {
        var reads = 0
        let harness = try await makeHarness(
            now: K.newYork(2026, 11, 1, 3, 59, 30),
            fixes: Self.sep20 + Self.oct10
        ) { viewModel, clock in
            let matcher = viewModel.matcher
            viewModel.recapOffer.readHistory = {
                reads += 1
                let outcome = await matcher.history()
                clock.now = K.newYork(2026, 11, 1, 4, 5)
                return outcome
            }
        }
        let viewModel = harness.viewModel
        #expect(reads == 1)
        #expect(viewModel.recapOffer.finishedMonth == Self.october)
        #expect(viewModel.recapCardOffer == nil)

        await viewModel.refreshWalkedBlocks()
        #expect(reads == 2)
        #expect(viewModel.recapCardOffer?.month == Self.october)
    }

    /// protects=finding 2 of QA: the map's body reads a kept offer; the
    /// month's counts are built once per finished month and history
    /// version, not on every read, and rebuilt when the history changes;
    /// fails_when=each read rebuilds the month, or a new history version
    /// keeps the old counts; no_claim=render counts in SwiftUI.
    @Test func theOfferIsBuiltOncePerHistoryVersion() async throws {
        let harness = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: Self.sep20 + Self.oct10)
        let viewModel = harness.viewModel
        let cache = viewModel.recapOffer.cache
        for _ in 0 ..< 5 { _ = viewModel.recapCardOffer }
        #expect(cache.builds == 1 && viewModel.recapCardOffer?.newBlocks == 1)

        try F.seed(Self.oct31Late, in: harness.container.mainContext)
        await viewModel.refreshWalkedBlocks()
        await viewModel.loadWalksHistory()
        #expect(viewModel.recapCardOffer?.newBlocks == 2)
        _ = viewModel.recapCardOffer
        #expect(cache.builds == 2)
    }

    // MARK: Lifetime (D4)

    /// protects=D4 and E12: Play Recap writes the month (`yyyy-MM`) before
    /// it opens anything, opens at that month, and the card is gone and
    /// never returns, on a later open or a relaunch; fails_when=the sheet
    /// opens before the month is stored, it opens at another month, or the
    /// card comes back; no_claim=the sheet itself (UI test).
    @Test func playRecapStoresTheMonthFirstAndRetiresTheCard() async throws {
        let fixes = Self.sep20 + Self.oct10
        let harness = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: fixes)
        let offer = try #require(harness.viewModel.recapCardOffer)
        var opened: [RecapMonth] = []
        var storedAtOpen: String?
        harness.viewModel.playRecapOffer(offer) { month in
            storedAtOpen = stored(harness)
            opened.append(month)
        }
        #expect(storedAtOpen == "2026-10")
        #expect(opened == [Self.october])
        #expect(harness.viewModel.recapCardOffer == nil)

        harness.viewModel.evaluateRecapOffer()
        await harness.viewModel.refreshWalkedBlocks()
        #expect(harness.viewModel.recapCardOffer == nil)

        let relaunch = try await makeHarness(now: K.newYork(2026, 11, 20, 12), fixes: fixes, defaults: harness.defaults)
        #expect(relaunch.viewModel.walksHistory != nil)
        #expect(relaunch.viewModel.recapCardOffer == nil)
    }

    /// protects=D4: the card returns on later opens while untouched, and
    /// Close retires it for good: stored, gone now and after a relaunch;
    /// fails_when=showing the card once consumes it, Close stores nothing,
    /// or the card returns; no_claim=the close button's look.
    @Test func theCardReturnsUntilClosedAndNeverAfter() async throws {
        let fixes = Self.sep20 + Self.oct10
        let harness = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: fixes)
        #expect(harness.viewModel.recapCardOffer?.month == Self.october)

        let later = try await makeHarness(now: K.newYork(2026, 11, 9, 12), fixes: fixes, defaults: harness.defaults)
        let offer = try #require(later.viewModel.recapCardOffer)
        #expect(offer.month == Self.october)

        later.viewModel.closeRecapOffer(offer)
        #expect(stored(later) == "2026-10")
        #expect(later.viewModel.recapCardOffer == nil)

        let relaunch = try await makeHarness(now: K.newYork(2026, 11, 30, 12), fixes: fixes, defaults: harness.defaults)
        #expect(relaunch.viewModel.walksHistory != nil)
        #expect(relaunch.viewModel.recapCardOffer == nil)
    }

    /// protects=D4: opening the Recap tab at the last finished month
    /// yourself retires its card; showing another month does not;
    /// fails_when=the card stays after the person watched the month, or
    /// browsing an older month retires the new one; no_claim=that the tab
    /// reports what it shows (`YourWalksSheet` wiring, UI test).
    @Test func openingRecapAtTheMonthRetiresTheCard() async throws {
        let harness = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: Self.sep20 + Self.oct10 + Self.nov12)
        harness.viewModel.recapMonthShown(Self.september)
        harness.viewModel.recapMonthShown(Self.november)
        #expect(stored(harness) == nil)
        #expect(harness.viewModel.recapCardOffer?.month == Self.october)

        harness.viewModel.recapMonthShown(Self.october)
        #expect(stored(harness) == "2026-10")
        #expect(harness.viewModel.recapCardOffer == nil)
    }

    /// protects=D4's "the next month's end replaces it": a stored October
    /// does not hold back November once November has ended, and the next
    /// retirement replaces the stored value; fails_when=one retirement
    /// silences every later month, or the card offers the retired month
    /// again; no_claim=none beyond protects.
    @Test func theNextMonthsEndReplacesIt() async throws {
        let fixes = Self.sep20 + Self.oct10 + Self.nov12
        let october = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: fixes)
        october.viewModel.closeRecapOffer(try #require(october.viewModel.recapCardOffer))

        let december = try await makeHarness(now: K.newYork(2026, 12, 2, 12), fixes: fixes, defaults: october.defaults)
        let offer = try #require(december.viewModel.recapCardOffer)
        #expect(offer.month == Self.november && offer.daysWalked == 1 && offer.newBlocks == 1)
        december.viewModel.closeRecapOffer(offer)
        #expect(stored(december) == "2026-11")
    }

    /// protects=the UI-test gate: with the card off (`-UITestFixtures`
    /// without `-UITestRecapCard`) nothing is offered and opening Recap
    /// stores nothing, so the UI tests that assert on the bottom slot and
    /// the pinned device's defaults are untouched; fails_when=a disabled
    /// card shows or writes; no_claim=the launch-argument parsing (UI test).
    @Test func aDisabledCardShowsAndStoresNothing() async throws {
        let harness = try await makeHarness(now: K.newYork(2026, 11, 5, 12), fixes: Self.sep20 + Self.oct10)
        harness.viewModel.recapOffer.isEnabled = false
        #expect(harness.viewModel.recapCardOffer == nil)
        harness.viewModel.recapMonthShown(Self.october)
        #expect(stored(harness) == nil)
    }

    /// protects=the stored value's form: `yyyy-MM` round-trips and anything
    /// else reads as nothing stored; fails_when=a malformed value hides
    /// every card or crashes; no_claim=none beyond protects.
    @Test func theStoredMonthParses() {
        #expect(RecapMonth(storedValue: "2026-10") == Self.october)
        #expect(RecapMonth(storedValue: Self.october.description) == Self.october)
        for bad in ["", "2026-13", "2026-1", "26-10", "2026/10", "October", "2026-10-01"] {
            #expect(RecapMonth(storedValue: bad) == nil, "\(bad)")
        }
    }
}
