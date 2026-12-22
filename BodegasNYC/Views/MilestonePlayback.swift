import Foundation

/// Plays a milestone's celebration once, and says when it has been seen
/// (#280 PR 3, design DS2, DS3, DS9). The view draws `phase`; this owns the
/// order and the one promise: `onPlayed` is called only when the play came to
/// rest with the app active all the way, or when a tap ended a play under
/// way. Leaving the app stops the play and the next `play()` starts over.
@MainActor
@Observable
final class MilestonePlayback {
    enum Phase: Equatable {
        /// Nothing has moved: the name over an unlit map.
        case waiting
        case playing(since: Date)
        case atRest
    }

    enum Drawing {
        case loading, ready
        /// The place's blocks could not be read: the medal plays alone.
        case none
    }

    /// Lights on waits this long for the place's blocks, which may be
    /// behind a pass or a grid still to load.
    static let longestDrawingWait = 5.0
    /// How long the start waits for the map, which fades in when late.
    static let longestMapWait = 0.5
    private static let poll = 0.05

    private(set) var phase = Phase.waiting
    private(set) var motion: MilestoneMotion
    @ObservationIgnored var drawing = Drawing.loading
    @ObservationIgnored var hasMap = false
    @ObservationIgnored private(set) var hasPlayed: Bool
    @ObservationIgnored private let hasLights: Bool
    @ObservationIgnored private let isActive: () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: (Double) async -> Bool
    @ObservationIgnored var onLanding: () -> Void = {}
    @ObservationIgnored var onPlayed: () -> Void = {}

    /// - Parameters:
    ///   - celebrates: false for one that has played: it is at rest.
    ///   - isActive: whether the app is in front, asked after every wait: a
    ///     recording keeps the app, and its timers, running behind.
    ///   - sleep: waits some seconds; false when the task was cancelled.
    init(
        celebrates: Bool, hasLights: Bool,
        isActive: @escaping () -> Bool,
        now: @escaping () -> Date = Date.init,
        sleep: @escaping (Double) async -> Bool = { (try? await Task.sleep(for: .seconds($0))) != nil }
    ) {
        hasPlayed = !celebrates
        self.hasLights = hasLights
        motion = MilestoneMotion(hasLights: hasLights)
        self.isActive = isActive
        self.now = now
        self.sleep = sleep
        if !celebrates { phase = .atRest }
    }

    var isPlaying: Bool { if case .playing = phase { true } else { false } }

    /// Seconds in; before the start nothing has moved, and at rest all has.
    func time(at date: Date) -> Double {
        switch phase {
        case .waiting: 0
        case .playing(let start): max(0, date.timeIntervalSince(start))
        case .atRest: MilestoneMotion.atRest
        }
    }

    /// From the start to rest, or, when `isStill`, rest at once with the
    /// landing's haptic. Called each time the app comes to the front.
    func play(isStill: Bool) async {
        guard phase != .atRest, isActive() else { return }
        if isStill {
            phase = .atRest
            onLanding()
            played()
            return
        }
        phase = .waiting
        var waited = 0.0
        while hasLights && drawing == .loading && waited < Self.longestDrawingWait
            || drawing != .none && !hasMap && waited < Self.longestMapWait {
            guard await wait(Self.poll) else { return }
            waited += Self.poll
        }
        motion = MilestoneMotion(hasLights: hasLights && drawing == .ready)
        phase = .playing(since: now())
        guard await wait(motion.landing) else { return }
        onLanding()
        guard await wait(motion.rest - motion.landing) else { return }
        played()
        guard await wait(motion.end - motion.rest) else { return }
        phase = .atRest
    }

    /// The app is no longer in front: back to the start, or to rest when it
    /// had already been seen.
    func stop() {
        guard phase != .atRest else { return }
        phase = hasPlayed ? .atRest : .waiting
    }

    /// A tap: a play under way goes to its end, which counts as played.
    /// Before the start there is nothing to skip.
    func finish() {
        guard isPlaying else { return }
        phase = .atRest
        played()
    }

    /// False when the play is over: cancelled, skipped, or left.
    private func wait(_ seconds: Double) async -> Bool {
        let finished = await sleep(seconds)
        guard phase != .atRest else { return false }
        guard finished, isActive() else {
            stop()
            return false
        }
        return true
    }

    private func played() {
        guard !hasPlayed else { return }
        hasPlayed = true
        onPlayed()
    }
}
