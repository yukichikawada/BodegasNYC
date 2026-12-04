import Foundation
import Synchronization

/// One walk day (#170 eng A7): a date in its region's zone, stored as a
/// `yyyymmdd` Int. A day starts at 4:00 am wall-clock time in that zone, so
/// a 10 pm to 2 am night out is one day. The zone is the region's whatever
/// the device's (a fixed zone keeps stored days stable), and it is always
/// passed in (#249 A13: no default that quietly means New York). The day
/// comes from calendar components, never from subtracting four hours, so
/// daylight-saving changes do not move the boundary.
nonisolated struct WalkedDayKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// `yyyymmdd`, e.g. 20261103.
    let value: Int

    static let startHour = 4

    init(value: Int) {
        self.value = value
    }

    init(year: Int, month: Int, day: Int) {
        value = year * 10_000 + month * 100 + day
    }

    /// The walk day `date` falls in, in `timeZone`: its date there, or the
    /// date before when its hour there is under `startHour`.
    init(date: Date, in timeZone: TimeZone) {
        let calendar = Self.calendar(in: timeZone)
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        let key = WalkedDayKey(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
        self = (parts.hour ?? 0) < Self.startHour ? key.advanced(by: -1, in: timeZone) : key
    }

    var year: Int { value / 10_000 }
    var month: Int { value / 100 % 100 }
    var day: Int { value % 100 }

    /// Noon on this date in `timeZone`: an instant safely inside the day for
    /// formatting and day arithmetic.
    func noon(in timeZone: TimeZone) -> Date { wallClock(hour: 12, in: timeZone) }

    /// From 4:00 am on this date to 4:00 am on the next, in `timeZone`.
    func interval(in timeZone: TimeZone) -> DateInterval {
        DateInterval(
            start: wallClock(hour: Self.startHour, in: timeZone),
            end: advanced(by: 1, in: timeZone).wallClock(hour: Self.startHour, in: timeZone)
        )
    }

    /// The key `days` calendar days later (earlier when negative).
    func advanced(by days: Int, in timeZone: TimeZone) -> WalkedDayKey {
        let calendar = Self.calendar(in: timeZone)
        guard days != 0, let moved = calendar.date(byAdding: .day, value: days, to: noon(in: timeZone)) else {
            return self
        }
        let parts = calendar.dateComponents([.year, .month, .day], from: moved)
        return WalkedDayKey(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
    }

    static func < (lhs: WalkedDayKey, rhs: WalkedDayKey) -> Bool { lhs.value < rhs.value }

    var description: String { String(value) }

    /// Gregorian in `timeZone`: the calendar day keys are computed in. One
    /// per zone, built once per process.
    static func calendar(in timeZone: TimeZone) -> Calendar {
        calendars.withLock { cache in
            if let cached = cache[timeZone.identifier] { return cached }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            cache[timeZone.identifier] = calendar
            return calendar
        }
    }

    private static let calendars = Mutex<[String: Calendar]>([:])

    private func wallClock(hour: Int, in timeZone: TimeZone) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: hour)
        return Self.calendar(in: timeZone).date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }
}

/// Which days were rebuilt without saved ride evidence (#170 eng E2): kept
/// apart in one small function because a pending device check may change
/// the rule (very recent legs left unknown and settled on a later pass).
nonisolated enum WalkedEstimate {
    /// CoreMotion's window: an unknown leg older than this can no longer be
    /// asked about, so its day is an estimate.
    static let window = CoreMotionActivityProvider.historyWindow

    /// How far back a pass of `kind` could ask CoreMotion: a backfill never
    /// asks (eng A1), so every unknown leg it matched is an estimate, of any
    /// age; a rebuild or incremental pass asks for the last `window`.
    static func askableWindow(for kind: WalkedPassKind) -> TimeInterval {
        kind == .backfill ? 0 : window
    }

    /// The day of the newest fix whose leg has no ride evidence (saved, or
    /// found by this pass in `found`) and which is older than `window` at
    /// `now` (any fix before `now` when `window` is 0), or of the newest
    /// `.imported` fix at any age (#180 eng E2: this phone could never ask
    /// about it); `nil` when there is none. `points` is in history order
    /// and its first fix ends no leg, so it is skipped. Days are keyed in
    /// `timeZone`, the region's.
    static func throughDay(
        _ points: [WalkedPointSnapshot],
        found: [UUID: RideEvidence],
        now: Date,
        window: TimeInterval = window,
        in timeZone: TimeZone
    ) -> WalkedDayKey? {
        let cutoff = now.addingTimeInterval(-window)
        for point in points.dropFirst().reversed() {
            switch point.ride {
            case .imported:
                return WalkedDayKey(date: point.recordedAt, in: timeZone)
            case .unknown where point.recordedAt < cutoff && found[point.id] == nil:
                return WalkedDayKey(date: point.recordedAt, in: timeZone)
            default:
                continue
            }
        }
        return nil
    }
}
