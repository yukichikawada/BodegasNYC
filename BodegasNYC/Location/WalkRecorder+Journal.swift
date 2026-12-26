import Foundation

// The recorder's journal (#317): what it hands over, and when. Nothing here
// changes which fixes are saved, and nothing waits on the disk but
// `clearJournal()`.
extension WalkRecorder {
    /// Hands one line over; nothing without a journal.
    func note(_ event: RecorderJournal.Event) {
        journal?.log(event, at: now())
    }

    /// The app's own events. The process may not run again after going to the
    /// background or terminating, so what was counted goes first.
    func appDid(_ event: RecorderJournal.Event) {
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
