import Foundation
import Observation

/// The Recap tab's transport (#221 design DS4, eng E9): the step on show,
/// whether the totals are presented, and playing.
///
/// One `Task` on an injected `Clock` plays a month: the step comes from the
/// elapsed time through the month's `WalkRecapTimeline`, never from
/// counting ticks, so a late wake skips to the right step and the tab keeps
/// the video's pace, min(8, N + 1) s. It sleeps until the next step's
/// instant, so a 31-day month wakes four times a second, whatever the power
/// mode. Play from the end (or from the totals) starts at the start; from a
/// paused middle it resumes there. Pausing, a scrub and a step keep the
/// position and present the step's own labels; finishing leaves the thumb
/// at the end and presents the totals. Nothing is remembered between sheet
/// openings.
@MainActor
@Observable
final class WalkRecapPlayback {
    private(set) var timeline = WalkRecapTimeline(days: 1)
    /// The step on show, 0 (before the month) to N.
    private(set) var stop = 1
    /// The totals are presented (DS4): on opening, after a month change and
    /// when playback finishes. The map is the last step's, all plain.
    private(set) var showsTotals = true
    private(set) var isPlaying = false
    /// Bumped each time playback runs to the end, for the one announcement
    /// of the totals (DS7).
    private(set) var finishCount = 0

    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private var task: Task<Void, Never>?

    init(clock: any Clock<Duration> = ContinuousClock()) {
        self.clock = clock
    }

    var presentation: WalkRecapPresentation { showsTotals ? .totals : .stop(stop) }

    /// A month is shown: its totals, the thumb at the end, paused.
    func show(_ timeline: WalkRecapTimeline) {
        stopTask()
        self.timeline = timeline
        stop = timeline.days
        showsTotals = true
    }

    /// Starts playing; returns `false` when it was already playing.
    @discardableResult
    func play() -> Bool {
        guard !isPlaying else { return false }
        if showsTotals || stop >= timeline.days { stop = 0 }
        showsTotals = false
        isPlaying = true
        let start = stop
        let clock = clock
        task = Task { [weak self] in
            await self?.run(from: start, clock: clock)
        }
        return true
    }

    /// Pauses where it is; the step's own labels stay.
    func pause() {
        guard isPlaying else { return }
        stopTask()
    }

    /// The slider moved (DS4): pauses, and shows `stop`'s own labels.
    func scrub(to stop: Int) {
        stopTask()
        showsTotals = false
        self.stop = min(max(stop, 0), timeline.days)
    }

    /// VoiceOver's adjustable action (DS7): one step, pausing. From the
    /// totals it steps from the last day.
    func step(by steps: Int) {
        scrub(to: (showsTotals ? timeline.days : stop) + steps)
    }

    /// Waits for the playing task (tests).
    func waitForPlayback() async {
        await task?.value
    }

    private func stopTask() {
        task?.cancel()
        task = nil
        isPlaying = false
    }

    private func run<C: Clock>(from start: Int, clock: C) async where C.Duration == Duration {
        let timeline = timeline
        let begin = clock.now
        let startFrame = timeline.firstFrame(of: start)
        while !Task.isCancelled {
            let frame = startFrame + WalkRecapTimeline.frame(at: begin.duration(to: clock.now))
            guard frame < timeline.playFrames else {
                finish()
                return
            }
            let current = timeline.stop(atFrame: frame)
            if stop != current { stop = current }
            let next = timeline.firstFrame(of: current + 1)
            let wake = begin.advanced(by: WalkRecapTimeline.time(ofFrame: next - startFrame))
            do {
                try await clock.sleep(until: wake, tolerance: nil)
            } catch {
                return
            }
        }
    }

    private func finish() {
        task = nil
        isPlaying = false
        stop = timeline.days
        showsTotals = true
        finishCount += 1
    }
}
