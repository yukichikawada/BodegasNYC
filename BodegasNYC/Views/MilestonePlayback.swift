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

    enum Load {
        case loading, ready
        /// It could not be read: the play goes on without it.
        case none
    }

    /// The start waits this long for the place's blocks, which may be
    /// behind a pass or a grid still to load.
    static let longestDrawingWait = 5.0
    /// And then this long for the place's own map, which can only be asked
    /// for once the blocks say where it is.
    static let longestMapWait = 2.0
    private static let poll = 0.05

    private(set) var phase = Phase.waiting
    private(set) var motion: MilestoneMotion
    @ObservationIgnored var drawing = Load.loading
    @ObservationIgnored var map = Load.loading
    /// An iPhone in landscape has no lights stage, the medal only (DS12).
    /// Turned there while the blocks light up, the medal comes at once;
    /// turned later, or back, the play goes on as it is.
    @ObservationIgnored var isCompact = false {
        didSet {
            guard isCompact, motion.hasLights, phase != .atRest, time(at: now()) < motion.medalStart else { return }
            motion = MilestoneMotion()
            if isPlaying { phase = .playing(since: now()) }
        }
    }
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
        guard await hold(upTo: Self.longestDrawingWait, while: { $0.drawing == .loading }),
              await hold(upTo: Self.longestMapWait, while: { $0.drawing == .ready && $0.map == .loading })
        else { return }
        motion = MilestoneMotion(hasLights: hasLights && !isCompact && drawing == .ready)
        phase = .playing(since: now())
        guard await reach(\.landing) else { return }
        onLanding()
        guard await reach(\.rest) else { return }
        played()
        guard await reach(\.end) else { return }
        phase = .atRest
    }

    private func hold(upTo longest: Double, while isLoading: (MilestonePlayback) -> Bool) async -> Bool {
        var waited = 0.0
        while isLoading(self), waited < longest {
            guard await wait(Self.poll) else { return false }
            waited += Self.poll
        }
        return true
    }

    /// Waits for a moment of the play, in short steps: turning the phone can
    /// bring it forward.
    private func reach(_ moment: KeyPath<MilestoneMotion, Double>) async -> Bool {
        while true {
            let left = motion[keyPath: moment] - time(at: now())
            guard left > 0.0001 else { return true }
            guard await wait(min(left, 0.1)) else { return false }
        }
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
