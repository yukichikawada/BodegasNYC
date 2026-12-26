import Foundation

// The recorder's journal (#317): what it hands over, and when. Nothing here
// changes which fixes are saved, and nothing waits on the disk but
// `clearJournal()`. Nothing is written while the recording intent is off:
// someone who never turned recording on has no journal at all.
extension WalkRecorder {
    /// Hands one line over, after the process's `launch` line if that is
    /// still owed; nothing without a journal or with the intent off.
    func note(_ event: RecorderJournal.Event) {
        writeLaunch()
        guard isEnabled else { return }
        journal?.log(event, at: now())
    }

    /// The process launched: its first line now, or once recording is
    /// turned on.
    func appDidLaunch(_ launch: RecorderJournal.Launch) {
        unwrittenLaunch = launch
        writeLaunch()
        if !isEnabled { journal?.prune(at: now()) }
    }

    private func writeLaunch() {
        guard isEnabled, let launch = unwrittenLaunch else { return }
        unwrittenLaunch = nil
        journal?.log(.launch(launch), at: now())
    }

    /// The app's own events. The process may not run again after going to the
    /// background or terminating, so what was counted goes first. With the
    /// intent off none is written, but a journal from before still ages out.
    func appDid(_ event: RecorderJournal.Event) {
        guard isEnabled else {
            journal?.prune(at: now())
            return
        }
        if event == .scene(.background) || event == .terminate { flushTally() }
        note(event)
    }

    /// One minute of recording ended (`startTicking`, or a test).
    func tick() {
        if let minute = tally.take(at: now(), isPartial: false) { note(.minute(minute)) }
    }

    func flushTally() {
        if let minute = tally.take(at: now(), isPartial: true) { note(.minute(minute)) }
    }

    /// Ticks until cancelled, once per `waitForTick`.
    func startTicking() {
        tally.begin(at: now())
        guard journal != nil else { return }
        let wait = waitForTick
        tickTask = Task { [weak self] in
            while (try? await wait()) != nil, !Task.isCancelled {
                guard let self else { return }
                self.tick()
            }
        }
    }

    /// Clear History: what was counted before it goes with the folder, at the
    /// same point in the order of lines (eng O1).
    func clearJournal() async {
        tally = RecorderTally(since: now())
        await journal?.clear()
    }
}
