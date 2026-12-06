import Foundation

// A match split by walk day and by mode (#170, #192, #249, #251 PR B).
nonisolated extension BlockMatcher {
    /// One walk day's share of a match (#170 spec rule 2).
    struct DayDelta: Equatable, Sendable {
        var masks: [UInt32: UInt16] = [:]
        /// The day's street meters (#192 eng E1, E2): each creditable leg
        /// adds the shorter of its straight length and the distance between
        /// its two ends' snapped positions, nothing when either end is more
        /// than 30 m from every block, and nothing when its end fix is
        /// standing still (`isDwelling`). Repeats count.
        var meters: Double = 0
    }

    /// One mode's match: the masks (the OR of the day masks) and the days.
    struct ModeResult: Equatable, Sendable {
        var masks: [UInt32: UInt16] = [:]
        var days: [WalkedDayKey: DayDelta] = [:]
    }

    /// A match split by walk day (each leg belongs to the day of its end
    /// fix, `WalkedDayKey`) and by mode (#251 eng A2): `walked` from the
    /// walked legs, `driven` from the driven ones. `masks` and `days` are
    /// `walked`'s, what `match` always returned.
    struct MatchResult: Equatable, Sendable {
        var walked = ModeResult()
        var driven = ModeResult()

        var masks: [UInt32: UInt16] { walked.masks }
        var days: [WalkedDayKey: DayDelta] { walked.days }

        subscript(mode: TravelMode) -> ModeResult {
            switch mode {
            case .walking: walked
            case .driving: driven
            }
        }
    }

    /// One mode's days as legs arrive in history order: the current day's
    /// interval is kept and recomputed only when a leg's end fix falls
    /// outside it, so a long history costs about one calendar call per day
    /// (eng A7). A day's metres are summed leg by leg in history order
    /// however the legs arrive in windows (#251 PR B2), so a windowed match
    /// gives the same `Double`s as one call over all history.
    struct DayAccumulator {
        let timeZone: TimeZone
        var result = ModeResult()
        var current: (key: WalkedDayKey, interval: DateInterval)?
        var delta = DayDelta()

        init(timeZone: TimeZone) { self.timeZone = timeZone }

        mutating func day(of time: Date) {
            if let interval = current?.interval, interval.start <= time, time < interval.end { return }
            flush()
            let key = WalkedDayKey(date: time, in: timeZone)
            current = (key, key.interval(in: timeZone))
        }

        mutating func flush() {
            guard let key = current?.key else { return }
            result.days[key, default: DayDelta()].meters += delta.meters
            result.days[key, default: DayDelta()].masks.merge(delta.masks) { $0 | $1 }
            delta = DayDelta()
        }

        mutating func finish() -> ModeResult {
            flush()
            for day in result.days.values {
                result.masks.merge(day.masks) { $0 | $1 }
            }
            return result
        }
    }

    /// `match`, keeping each leg's day, mode and street meters. Legs are
    /// formed only for end indexes from `firstLegEnd` and before
    /// `legEndLimit` (all when `nil`); the fixes before `firstLegEnd` are
    /// context an incremental pass loaded for the standing-still look-back
    /// (#192 eng E3), and those from `legEndLimit` on are fixes it holds
    /// back (#251 eng A4), read only as the late-start recovery's look-ahead.
    /// So the same history gives the same result in any batching. Days are
    /// keyed in `timeZone`, the grid's region's (#249 A13).
    ///
    /// `inRegion` routes the legs (#249 A2): when given, it holds one flag
    /// per fix (whether the grid's region's bounds hold it), and a leg
    /// credits nothing and adds no metres unless both its fixes are in.
    /// The legs are still formed over every fix in history order, so a fix
    /// elsewhere between two of the region's breaks the leg between them.
    /// A fix outside is not snapped. `nil` treats every fix as in.
    ///
    /// `filter` is which blocks a walked fix or sample may snap to (#251 eng
    /// A1), for credit and for street metres alike: a store passes
    /// `SegmentFilter.walking(in:)` for its region. The default admits every
    /// block of `grid`. `driving` is the same for driven legs (A1, A5); with
    /// `nil` (a region with no driving area, and the default) no leg is
    /// driven. Which kind a leg is: `legKind`. The work is `RegionMatcher`'s,
    /// which a rebuild feeds window by window (#251 PR B2).
    static func matchByDay(
        _ points: [WalkedPointSnapshot],
        grid: StreetGrid,
        activity: VehicleActivity = .unavailable,
        firstLegEnd: Int = 1,
        legEndLimit: Int? = nil,
        timeZone: TimeZone,
        inRegion: [Bool]? = nil,
        filter: SegmentFilter = .all,
        driving: DrivingFilters? = nil
    ) -> MatchResult {
        let firstEnd = max(1, firstLegEnd)
        let endLimit = min(points.count, legEndLimit ?? points.count)
        guard endLimit > firstEnd else { return MatchResult() }
        precondition(inRegion == nil || inRegion?.count == points.count, "one region flag per fix")
        var matcher = RegionMatcher(
            grid: grid, activity: activity, timeZone: timeZone, filter: filter, driving: driving
        )
        let marks = driving == nil ? nil : rideMarks(points, activity: activity)
        matcher.match(points, ends: firstEnd ..< endLimit, inRegion: inRegion, marks: marks)
        return matcher.finish()
    }

    /// Each leg's effective evidence (`effectiveRide`, index 0 unused) and
    /// whether the late-start recovery makes it driven (`recoveredLegs`),
    /// for a run of fixes in history order. A leg's recovery reads ahead
    /// (eng A3), so it is right for every leg whose end is followed in the
    /// run by a fix more than `recoveryWindowSeconds` later, and for every
    /// leg when the run reaches the end of history.
    struct RideMarks: Sendable {
        var rides: [RideEvidence]
        var recovered: [Bool]
    }

    static func rideMarks(_ points: [WalkedPointSnapshot], activity: VehicleActivity) -> RideMarks {
        guard points.count >= 2 else {
            let none = [Bool](repeating: false, count: points.count)
            return RideMarks(rides: [RideEvidence](repeating: .unknown, count: points.count), recovered: none)
        }
        let rides = [.unknown] + (1 ..< points.count).map {
            effectiveRide(from: points[$0 - 1], to: points[$0], activity: activity)
        }
        return RideMarks(rides: rides, recovered: recoveredLegs(points, rides: rides))
    }
}
