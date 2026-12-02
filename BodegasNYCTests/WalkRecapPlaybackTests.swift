//
//  WalkRecapPlaybackTests.swift
//  BodegasNYCTests
//
//  The Recap tab's transport (#221 eng E9, design DS4): one task on an
//  injected clock (`ManualClock`, from AddCompletionCoordinatorTests), steps from elapsed time, Play from the
//  end and from a paused middle, scrubbing, finishing on the totals, and
//  `recap_played` once per month per opening (eng E15).
//

import CoreLocation
import Foundation
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct WalkRecapPlaybackTests {
    /// Lets the playing task run until `condition` holds (or gives up).
    private func settle(_ condition: () -> Bool) async {
        for _ in 0 ..< 1_000 where !condition() {
            await Task.yield()
        }
    }

    /// Lets the playing task run until it is asleep on `clock`.
    private func asleep(_ clock: ManualClock) async {
        for _ in 0 ..< 1_000 where clock.sleeperCount == 0 {
            await Task.yield()
        }
    }

    /// protects=DS4 and E9: a month opens on its totals with the thumb at
    /// the end; Play from there starts at the start (step 0, "Before"); the
    /// step follows elapsed time at the timeline's pace (a 31-day month's
    /// step 1 from 0.27 s, step 4 at 1 s), a late wake jumping straight to
    /// the right step; finishing after 8 s leaves the thumb at the end,
    /// presents the totals and counts one finish; fails_when=Play replays
    /// from the last day, steps advance per tick instead of per elapsed
    /// time, a jump of the clock plays the skipped steps one by one, or the
    /// end does not settle on the totals; no_claim=wall-clock accuracy on a
    /// phone (the clock is the test's).
    @Test func playsFromTheStartAtTheTimelinesPaceAndSettlesOnTheTotals() async {
        let clock = ManualClock()
        let playback = WalkRecapPlayback(clock: clock)
        playback.show(WalkRecapTimeline(days: 31))
        #expect(playback.presentation == .totals && playback.stop == 31 && !playback.isPlaying)

        #expect(playback.play())
        #expect(playback.presentation == .stop(0) && playback.isPlaying)
        await asleep(clock)
        clock.advance(by: .milliseconds(270))
        await settle { playback.stop == 1 }
        #expect(playback.stop == 1)
        await asleep(clock)
        clock.advance(by: .milliseconds(730))
        await settle { playback.stop == 4 }
        #expect(playback.presentation == .stop(4), "a late wake lands on the elapsed step")

        await asleep(clock)
        clock.advance(by: .seconds(7))
        await settle { !playback.isPlaying }
        #expect(playback.presentation == .totals && playback.stop == 31)
        #expect(playback.finishCount == 1)
    }

    /// protects=DS4: Pause keeps the step and shows its own labels; Play
    /// resumes there, not at the start; a scrub pauses and moves; a step
    /// from the totals starts at the last day; Play from a thumb at the end
    /// (not the totals) starts at the start; fails_when=pause jumps to the
    /// totals, resume restarts, a scrub keeps playing, or stepping from the
    /// totals skips the last day; no_claim=the slider's own drag (the view).
    @Test func pauseResumeScrubAndStep() async {
        let clock = ManualClock()
        let playback = WalkRecapPlayback(clock: clock)
        playback.show(WalkRecapTimeline(days: 7))
        playback.play()
        await asleep(clock)
        clock.advance(by: .seconds(3))
        await settle { playback.stop == 3 }
        playback.pause()
        #expect(!playback.isPlaying && playback.presentation == .stop(3))
        #expect(clock.sleeperCount == 0, "the paused task kept sleeping")

        playback.play()
        #expect(playback.presentation == .stop(3), "resume starts where it paused")
        await asleep(clock)
        clock.advance(by: .seconds(1))
        await settle { playback.stop == 4 }
        #expect(playback.stop == 4)

        playback.scrub(to: 2)
        #expect(!playback.isPlaying && playback.presentation == .stop(2))
        playback.scrub(to: 99)
        #expect(playback.stop == 7 && !playback.showsTotals)
        playback.play()
        #expect(playback.presentation == .stop(0), "Play from the end starts at the start")
        playback.pause()

        playback.show(WalkRecapTimeline(days: 7))
        playback.step(by: -1)
        #expect(playback.presentation == .stop(6))
        playback.step(by: 5)
        #expect(playback.presentation == .stop(7))
    }

    /// protects=E15: Play records `recap_played` with `from_card` false the
    /// first time a month starts in a sheet opening and never again for that
    /// month, while another month records once; pausing records nothing;
    /// fails_when=every Play records, a pause records, or a second month is
    /// missed; no_claim=the card's `from_card` true (PR 3).
    @Test func recapPlayedOncePerMonthPerOpening() {
        var recorded: [Bool] = []
        let session = WalkRecapSession(
            snapshotter: UITestFixtures.FlatWalkSnapshotter(),
            loadLayers: { _, _ in nil },
            recordPlayed: { recorded.append($0) },
            clock: ManualClock()
        )
        session.playback.show(WalkRecapTimeline(days: 31))
        session.togglePlay(WalkRecapTests.october)
        #expect(session.playback.isPlaying)
        session.togglePlay(WalkRecapTests.october)
        #expect(!session.playback.isPlaying)
        session.togglePlay(WalkRecapTests.october)
        session.togglePlay(WalkRecapTests.october)
        #expect(recorded == [false])
        session.select(WalkRecapTests.november)
        session.togglePlay(WalkRecapTests.november)
        #expect(recorded == [false, false])
        session.playback.pause()
    }

    /// protects=E15's event: `recap_played` carries exactly `from_card`,
    /// and the view model sends it through `Telemetry`; fails_when=it
    /// carries a month, count or block, or nothing is sent;
    /// no_claim=the SDK's own properties.
    @Test func recapPlayedCarriesOnlyFromCard() throws {
        let event = TelemetryEvent.recapPlayed(fromCard: true)
        #expect(event.name == "recap_played" && event.properties == ["from_card": .bool(true)])

        let defaults = try #require(UserDefaults(suiteName: "WalkRecapPlaybackTests.\(UUID().uuidString)"))
        let sink = RecordingSink()
        let container = try makeInMemoryModelContainer()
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
            motion: FakeMotionProvider(),
            telemetry: Telemetry(sinks: [sink], userDefaults: defaults)
        )
        viewModel.recapPlayed(fromCard: false)
        #expect(sink.events == [.recapPlayed(fromCard: false)])
    }

    /// protects=a month change sets the transport to the new month's totals
    /// while a tab switch (the same month shown again) keeps the position;
    /// the current month's rollover (one more day) resets it;
    /// fails_when=returning to the tab loses the paused step, or a new month
    /// opens mid-way; no_claim=the view's calls (live QA).
    @Test func aTabSwitchKeepsThePositionAndAMonthChangeResetsIt() throws {
        let session = WalkRecapSession(
            snapshotter: UITestFixtures.FlatWalkSnapshotter(),
            loadLayers: { _, _ in nil },
            recordPlayed: { _ in },
            clock: ManualClock()
        )
        let history = WalkRecapTests.history()
        let october = WalkRecapMonth(month: WalkRecapTests.october, history: history, today: WalkRecapTests.nov5)
        session.show(october)
        session.playback.scrub(to: 9)
        session.show(october)
        #expect(session.playback.presentation == .stop(9))
        let november = WalkRecapMonth(month: WalkRecapTests.november, history: history, today: WalkRecapTests.nov5)
        session.show(november)
        #expect(session.playback.presentation == .totals && session.playback.stop == 5)
        session.playback.scrub(to: 2)
        let rolledOver = WalkRecapMonth(month: WalkRecapTests.november, history: history, today: WalkedDayKey(value: 20261106))
        session.show(rolledOver)
        #expect(session.playback.presentation == .totals && session.playback.stop == 6)
    }
}
