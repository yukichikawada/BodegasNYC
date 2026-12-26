import CoreLocation

/// Why a delivered fix was not saved (#317). A fix both inaccurate and stale
/// is `inaccurate`; `close` passed both checks but not the spacing.
nonisolated enum FixRejection: Equatable, Sendable {
    case inaccurate, stale, close
}

/// What the recorder was delivered since the journal's last `minute` line,
/// and when a line is due (#317 eng E2). A value in memory: counting a
/// delivery touches no file.
nonisolated struct RecorderTally: Sendable, Equatable {
    /// What became of one located update.
    enum Outcome: Equatable, Sendable {
        case kept
        /// Passed the filter, but its save threw (eng E8).
        case unsaved
        case rejected(FixRejection)
    }

    /// `kept + inaccurate + stale + close + unsaved == located`.
    struct Counts: Sendable, Equatable {
        var delivered = 0
        var located = 0
        var kept = 0
        var inaccurate = 0
        var stale = 0
        var close = 0
        var unsaved = 0
        var fast = 0
        /// Whole metres and seconds, rounded up, so a fix rejected at 50.3 m
        /// never reads as the 50 that passes; `nil` with nothing located.
        var largestAccuracy: Int?
        var largestAge: Int?
    }

    /// One `minute` line.
    struct Minute: Sendable, Equatable {
        var counts: Counts
        /// How long the counts were gathered for: a tick after a suspension
        /// comes late, and says so (eng E1).
        var seconds: Int
        var isPartial: Bool
    }

    private struct Written: Equatable {
        var date: Date
        var wasEmpty: Bool
    }

    /// An idle recorder still writes a line this often.
    static let idleLineInterval: TimeInterval = 600

    private(set) var counts = Counts()
    private var since: Date
    /// The last `minute` line this process wrote.
    private var lastWritten: Written?

    init(since: Date) {
        self.since = since
    }

    /// Recording started: the counts run from here.
    mutating func begin(at date: Date) {
        counts = Counts()
        since = date
    }

    /// One update; `outcome` is `nil` for one with no location.
    mutating func count(_ location: CLLocation?, outcome: Outcome?, now: Date) {
        counts.delivered += 1
        guard let location, let outcome else { return }
        counts.located += 1
        switch outcome {
        case .kept: counts.kept += 1
        case .unsaved: counts.unsaved += 1
        case .rejected(.inaccurate): counts.inaccurate += 1
        case .rejected(.stale): counts.stale += 1
        case .rejected(.close): counts.close += 1
        }
        if location.speed > WalkRecorder.fastSpeedMetersPerSecond { counts.fast += 1 }
        let accuracy = Self.whole(location.horizontalAccuracy)
        let age = Self.whole(abs(location.timestamp.timeIntervalSince(now)))
        counts.largestAccuracy = max(counts.largestAccuracy ?? accuracy, accuracy)
        counts.largestAge = max(counts.largestAge ?? age, age)
    }

    /// The line due at `date`, and a fresh start; `nil` when none is.
    ///
    /// A tick with nothing delivered is a line only after one that had
    /// something, as the first of the process, or 10 minutes after the last.
    /// A partial flush with nothing delivered is none, and the minute runs on.
    mutating func take(at date: Date, isPartial: Bool) -> Minute? {
        let isEmpty = counts.delivered == 0
        if isPartial, isEmpty { return nil }
        let seconds = Self.whole(max(0, date.timeIntervalSince(since)), .down)
        let minute = Minute(counts: counts, seconds: seconds, isPartial: isPartial)
        begin(at: date)
        if isEmpty, let lastWritten, lastWritten.wasEmpty,
           abs(date.timeIntervalSince(lastWritten.date)) < Self.idleLineInterval { return nil }
        lastWritten = Written(date: date, wasEmpty: isEmpty)
        return minute
    }

    /// Safe for any value Core Location or the clock could hand over.
    private static func whole(_ value: Double, _ rule: FloatingPointRoundingRule = .up) -> Int {
        let limit = 1_000_000_000.0
        guard !value.isNaN else { return Int(limit) }
        return Int(min(max(value, -1), limit).rounded(rule))
    }
}
