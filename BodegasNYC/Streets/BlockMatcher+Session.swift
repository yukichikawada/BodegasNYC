import Foundation

// One region's match fed a window of history at a time (#251 PR B2), so a
// rebuild holds a window of fixes instead of all history. `matchByDay` is
// one window over the whole history; a rebuild calls `match` once per window
// with the same matcher, so every day's metres are summed leg by leg in the
// same order and the result is the same, `Double` for `Double`.
nonisolated extension BlockMatcher {
    struct RegionMatcher {
        let grid: StreetGrid
        let activity: VehicleActivity
        let filter: SegmentFilter
        let driving: DrivingFilters?
        private var walked: DayAccumulator
        private var driven: DayAccumulator

        init(
            grid: StreetGrid,
            activity: VehicleActivity,
            timeZone: TimeZone,
            filter: SegmentFilter,
            driving: DrivingFilters?
        ) {
            self.grid = grid
            self.activity = activity
            self.filter = filter
            self.driving = driving
            walked = DayAccumulator(timeZone: timeZone)
            driven = DayAccumulator(timeZone: timeZone)
        }

        private func position(
            _ snaps: inout Snaps, _ points: [WalkedPointSnapshot], driving mode: Bool
        ) -> Coordinate? {
            if mode {
                if let known = snaps.driving { return known }
                let found = driving.flatMap {
                    snappedPosition(of: points[snaps.index].coordinate, grid: grid, filter: $0.blocks)
                }
                snaps.driving = .some(found)
                return found
            }
            if let known = snaps.walking { return known }
            let found = snappedPosition(of: points[snaps.index].coordinate, grid: grid, filter: filter)
            snaps.walking = .some(found)
            return found
        }

        /// Forms the legs ending at `ends` of `points` (history order; the
        /// fixes before `ends` are look-back, those after it look-ahead) and
        /// adds them to the days. `inRegion` as in `matchByDay`. `marks` are
        /// `rideMarks(points, ...)`, required when the region drives and
        /// right for every leg in `ends` (enough look-ahead read). A leg
        /// whose end index `includes` turns away is skipped, as if outside
        /// the region (a day-scoped rebuild forms only its days' legs).
        mutating func match(
            _ points: [WalkedPointSnapshot],
            ends: Range<Int>,
            inRegion: [Bool]?,
            marks: RideMarks?,
            includes: ((Int) -> Bool)? = nil
        ) {
            guard !ends.isEmpty else { return }
            precondition(ends.lowerBound >= 1 && ends.upperBound <= points.count, "legs inside the window")
            precondition(driving == nil || marks?.rides.count == points.count, "ride marks for a driving region")
            var start = Snaps(index: ends.lowerBound - 1)
            for index in ends {
                var end = Snaps(index: index)
                defer { start = end }
                guard inRegion?[index - 1] != false, inRegion?[index] != false else { continue }
                if let includes, !includes(index) { continue }
                let ride = marks?.rides[index] ?? .unknown
                let recovered = marks?.recovered[index] ?? false
                let drives = driving != nil
                let kind = legKind(
                    from: points[index - 1], to: points[index], ride: drives ? ride : .unknown,
                    recovered: drives && recovered, drives: drives, activity: activity
                )
                switch kind {
                case .neither:
                    continue
                case .walked:
                    walked.day(of: points[index].recordedAt)
                    walked.delta.meters += streetMeters(
                        points, endingAt: index,
                        from: position(&start, points, driving: false), to: position(&end, points, driving: false)
                    )
                    creditLeg(
                        from: points[index - 1].coordinate, to: points[index].coordinate, grid: grid, filter: filter,
                        into: &walked.delta.masks
                    )
                case .driven:
                    guard let driving else { continue }
                    driven.day(of: points[index].recordedAt)
                    driven.delta.meters += streetMeters(
                        points, endingAt: index,
                        from: position(&start, points, driving: true), to: position(&end, points, driving: true)
                    )
                    let legStart = points[index - 1], legEnd = points[index]
                    let seconds = legEnd.recordedAt.timeIntervalSince(legStart.recordedAt)
                    let fast = seconds > 0
                        && distance(legStart.coordinate, legEnd.coordinate) / seconds > freewaySpeedMetersPerSecond
                    creditDrivenLeg(
                        from: legStart.coordinate, to: legEnd.coordinate, grid: grid, filters: driving,
                        prefersFreeway: fast, into: &driven.delta.masks
                    )
                }
            }
        }

        /// Both modes' results; the matcher is spent.
        mutating func finish() -> MatchResult {
            MatchResult(walked: walked.finish(), driven: driven.finish())
        }
    }
}

/// A fix's snapped positions for street metres (#192 eng E1), each
/// computed the first time a leg needs it: a walked leg needs its
/// fixes' walking positions, a driven leg their driving ones, and a
/// leg that credits nothing needs neither (#251 PR B2: a fix used to
/// be snapped once per mode whatever its legs were).
nonisolated private struct Snaps {
    let index: Int
    var walking: Coordinate??
    var driving: Coordinate??

    init(index: Int) { self.index = index }
}
