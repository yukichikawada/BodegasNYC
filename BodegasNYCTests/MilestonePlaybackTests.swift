//
//  MilestonePlaybackTests.swift
//  BodegasNYCTests
//
//  When a milestone's celebration plays and when it counts as seen (#280
//  PR 3, design DS2, DS3, DS9), on a clock the test moves: `Stage` answers
//  every wait at once and can leave the app, finish the drawing, or tap at a
//  chosen second.
//

import Foundation
import Testing

@testable import BodegasNYC

@Suite
@MainActor
struct MilestonePlaybackTests {
    @MainActor
    private final class Stage {
        var clock = 0.0
        var isActive = true
        var landings = 0
        var marks: [Double] = []
        /// What happens once the clock reaches a second.
        var events: [(at: Double, run: (MilestonePlayback) -> Void)] = []
        private(set) var playback: MilestonePlayback!

        init(celebrates: Bool = true, hasLights: Bool = true, drawing: MilestonePlayback.Load = .ready) {
            playback = MilestonePlayback(
                celebrates: celebrates, hasLights: hasLights,
                isActive: { [unowned self] in isActive },
                now: { [unowned self] in Date(timeIntervalSince1970: clock) },
                sleep: { [unowned self] in pass($0) }
            )
            playback.drawing = drawing
            playback.map = drawing
            playback.onLanding = { [unowned self] in landings += 1 }
            playback.onPlayed = { [unowned self] in marks.append(clock) }
        }

        private func pass(_ seconds: Double) -> Bool {
            clock += seconds
            while let event = events.first, event.at <= clock {
                events.removeFirst()
                event.run(playback)
            }
            return true
        }

        var startedAt: Double? {
            if case .playing(let since) = playback.phase { since.timeIntervalSince1970 } else { nil }
        }
    }

    /// protects=the mark: one play, seen when it comes to rest and not
    /// before, once; fails_when=it is marked early, twice, or plays again.
    @Test func aPlayIsSeenWhenItComesToRest() async {
        let stage = Stage()
        await stage.playback.play(isStill: false)
        #expect(stage.marks.count == 1 && abs((stage.marks.first ?? 0) - MilestoneMotion(hasLights: true).rest) < 0.001)
        #expect(stage.playback.phase == .atRest && stage.landings == 1)
        await stage.playback.play(isStill: false)
        #expect(stage.marks.count == 1 && stage.landings == 1)
    }

    /// protects=the QA repro: left a second in, with timers still running
    /// behind (a recording), nothing is seen and nothing plays on; back in
    /// front it plays from the start and is seen then; fails_when=leaving
    /// counts as played, or the return opens at rest or midway.
    @Test func leavingStopsThePlayAndReturningStartsItOver() async {
        for second in [0.02, 1, 3.5, 4.6] {
            let stage = Stage()
            stage.events = [(second, { _ in stage.isActive = false })]
            await stage.playback.play(isStill: false)
            #expect(stage.playback.phase == .waiting && stage.marks.isEmpty, "left at \(second)")
            await stage.playback.play(isStill: false)
            #expect(stage.playback.phase == .waiting && stage.marks.isEmpty, "it plays while away")
            stage.isActive = true
            let back = stage.clock
            await stage.playback.play(isStill: false)
            #expect(stage.playback.phase == .atRest)
            #expect(stage.marks.count == 1 && stage.marks[0] - back > 4.6, "left at \(second)")
        }
    }

    /// protects=what was seen stays seen: leaving in the last seconds, after
    /// the words are in, returns at rest; fails_when=it plays twice.
    @Test func leavingAfterItWasSeenReturnsAtRest() async {
        let stage = Stage()
        stage.events = [(6, { _ in stage.isActive = false })]
        await stage.playback.play(isStill: false)
        #expect(stage.playback.phase == .atRest && stage.marks.count == 1)
    }

    /// protects=a tap: it ends a play under way and counts, and before the
    /// start there is nothing to skip; fails_when=a tap on the holding state
    /// spends the celebration, or a skipped one lands or is marked twice.
    @Test func aTapEndsAPlayUnderWay() async {
        let waiting = Stage(drawing: .loading)
        waiting.playback.finish()
        #expect(waiting.playback.phase == .waiting && waiting.marks.isEmpty)

        let stage = Stage()
        stage.events = [(1, { $0.finish() })]
        await stage.playback.play(isStill: false)
        #expect(stage.playback.phase == .atRest && stage.marks.count == 1 && stage.landings == 0)
    }

    /// protects=lights on is not lost to a slow read, and the map gets its own wait after the blocks: blocks at 3 s
    /// and the map at 4.2 start the play at 4.2, lit; fails_when=it starts on a blank panel, starts without the
    /// blocks, or marks while it holds.
    @Test func thePlayWaitsForTheBlocksAndThenTheMap() async {
        let stage = Stage(drawing: .loading)
        var start: Double?
        stage.events = [
            (2.9, { #expect($0.phase == .waiting && stage.marks.isEmpty) }),
            (3, { $0.drawing = .ready }),
            (4.1, { #expect($0.phase == .waiting) }),
            (4.2, { $0.map = .ready }),
            (4.5, { _ in start = stage.startedAt })
        ]
        await stage.playback.play(isStill: false)
        #expect(stage.playback.motion.hasLights && stage.marks.count == 1)
        #expect(start.map { abs($0 - 4.2) < 0.11 } == true)
    }

    /// protects=the caps and failed reads: with no blocks the medal plays alone and counts, and with no map the
    /// play goes on; a freeway waits the same way; fails_when=the screen holds for good, or a failed read waits.
    @Test func aPlayGoesOnWithoutWhatCannotBeRead() async {
        typealias Load = MilestonePlayback.Load
        let cases: [(drawing: Load, map: Load, held: Double)] = [
            (.loading, .loading, 5), (.none, .loading, 0), (.ready, .loading, 2), (.ready, .none, 0)
        ]
        for hasLights in [true, false] {
            for item in cases {
                let stage = Stage(hasLights: hasLights, drawing: item.drawing)
                stage.playback.map = item.map
                await stage.playback.play(isStill: false)
                let motion = MilestoneMotion(hasLights: hasLights && item.drawing == .ready)
                #expect(stage.playback.motion == motion && stage.marks.count == 1 && stage.landings == 1)
                #expect(abs((stage.marks.first ?? 0) - item.held - motion.rest) < 0.11, "\(item) \(hasLights)")
            }
        }
    }

    /// protects=DS12: an iPhone in landscape plays the medal only; turned there while the blocks light up, the
    /// medal comes at once and the play counts once; turned after, or back to portrait, it goes on as it is;
    /// fails_when=the counter runs in landscape, or a turn restarts or doubles the medal.
    @Test func landscapePlaysTheMedalOnly() async {
        let medal = MilestoneMotion(), lights = MilestoneMotion(hasLights: true)
        let landscape = Stage()
        landscape.playback.isCompact = true
        landscape.events = [(1, { $0.isCompact = false })]
        await landscape.playback.play(isStill: false)
        #expect(landscape.playback.motion == medal && abs((landscape.marks.first ?? 0) - medal.rest) < 0.001)

        for (turn, seen) in [(1.0, 1 + medal.rest), (3.5, lights.rest)] {
            let stage = Stage()
            stage.events = [(turn, { $0.isCompact = true })]
            await stage.playback.play(isStill: false)
            #expect(stage.marks.count == 1 && stage.landings == 1)
            #expect(abs((stage.marks.first ?? 0) - seen) < 0.11, "turned at \(turn): \(stage.marks)")
        }
    }

    /// protects=Reduce Motion, VoiceOver and a second opening: still at once,
    /// one landing and one mark the first time, neither after.
    @Test func theStillVersion() async {
        let stage = Stage(drawing: .loading)
        await stage.playback.play(isStill: true)
        #expect(stage.playback.phase == .atRest && stage.marks == [0] && stage.landings == 1)
        let again = Stage(celebrates: false)
        #expect(again.playback.phase == .atRest)
        await again.playback.play(isStill: false)
        #expect(again.marks.isEmpty && again.landings == 0)
    }
}
