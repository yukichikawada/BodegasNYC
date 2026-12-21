import Foundation

// Driving (#251 PR B, eng A2, A3, A5; #278): which legs are driven, and how
// a driven leg credits blocks. A leg is walked, driven or neither, never both
// (`legKind`); walking's rule is unchanged (`isCreditableLeg`), and so is
// walking's lookup: only a driven leg checks direction.
nonisolated extension BlockMatcher {
    /// A walking-marked leg faster than this can be the late-marked start
    /// of a drive (A3), and an incremental pass holds such a leg back (A4).
    static let drivingRecoverySpeedMetersPerSecond = 7.0
    /// A driven leg is at most this fast (162 km/h).
    static let maxDrivingSpeedMetersPerSecond = 45.0
    /// A driven leg is at most this long: a fix every 45 m at speed (E2)
    /// leaves room for a few missed fixes, not for a tunnel.
    static let maxDrivenLegMeters = 150.0
    /// A recovered leg ends at most this long before an automotive leg
    /// starts (A3).
    static let recoveryWindowSeconds: TimeInterval = 120
    /// No two fixes between a recovered leg and its automotive leg are
    /// further apart than this (A3).
    static let recoveryMaxGapSeconds: TimeInterval = 60
    /// A driven leg faster than this prefers a freeway block within reach
    /// (A5).
    static let freewaySpeedMetersPerSecond = 22.0
    /// A driven sample snaps only to an edge within this angle of its leg,
    /// either way along it (#278).
    static let drivenMaxAngleDegrees = 45.0
    /// A driven leg shorter than this keeps the rule before #278 (no
    /// direction check): too short for its direction to mean anything. The
    /// recorder keeps fixes at least 15 m apart (`WalkRecorder`), so a
    /// recorded drive has few or none.
    static let drivenHeadingMinimumMeters = 10.0

    /// What a leg credits (A2).
    enum LegKind: Equatable, Sendable {
        case walked
        case driven
        case neither
    }

    /// The blocks a driven sample may snap to in one region (A1, A5).
    struct DrivingFilters: Sendable, Equatable {
        /// Street and freeway blocks of the areas with driving.
        let blocks: SegmentFilter
        /// Their freeway blocks only.
        let freeways: SegmentFilter

        /// `nil` for a region with no driving area.
        init?(region: Region) {
            guard let blocks = SegmentFilter.driving(in: region),
                  let freeways = SegmentFilter.freeways(in: region) else { return nil }
            self.blocks = blocks
            self.freeways = freeways
        }
    }

    /// The ride evidence a pass reads for the leg `start` to `end`: the
    /// end fix's saved evidence, else what `activity` says of a leg it
    /// covers (the value `evidence(_:activity:)` saves), else unknown.
    static func effectiveRide(
        from start: WalkedPointSnapshot,
        to end: WalkedPointSnapshot,
        activity: VehicleActivity
    ) -> RideEvidence {
        if end.ride != .unknown { return end.ride }
        guard let coverage = activity.coverage, coverage.contains(start.recordedAt) else { return .unknown }
        return activity.rideKind(from: start.recordedAt, to: end.recordedAt) ?? .walking
    }

    /// Whether `ride` on a leg of `meters` in `seconds` is a walking-marked
    /// leg fast enough to be the start of a drive (A3, A4).
    static func isFastWalkingMarked(_ ride: RideEvidence, meters: Double, seconds: TimeInterval) -> Bool {
        ride == .walking && seconds > 0 && meters / seconds > drivingRecoverySpeedMetersPerSecond
    }

    /// For each leg end index of `points` (index 0 is unused): whether the
    /// leg is recovered as driven (A3). It is marked walking, faster than
    /// 7 m/s, and ends at most 120 s before the start of a leg marked
    /// automotive, with no two consecutive fixes from its end to that
    /// start more than 60 s apart. Reads ahead to the end of `points`.
    /// `rides[i]` is the effective evidence of the leg ending at `i`.
    static func recoveredLegs(_ points: [WalkedPointSnapshot], rides: [RideEvidence]) -> [Bool] {
        var recovered = [Bool](repeating: false, count: points.count)
        guard points.count >= 2 else { return recovered }
        // The start time of the nearest automotive leg starting at or after
        // the fix at `index`, reached without a gap over 60 s.
        var reach: Date?
        for index in stride(from: points.count - 1, through: 1, by: -1) {
            let time = points[index].recordedAt
            if index + 1 < points.count {
                if rides[index + 1] == .automotive {
                    reach = time
                } else if points[index + 1].recordedAt.timeIntervalSince(time) > recoveryMaxGapSeconds {
                    reach = nil
                }
            }
            guard let reach, reach.timeIntervalSince(time) <= recoveryWindowSeconds else { continue }
            let start = points[index - 1]
            let seconds = time.timeIntervalSince(start.recordedAt)
            let meters = distance(start.coordinate, points[index].coordinate)
            recovered[index] = isFastWalkingMarked(rides[index], meters: meters, seconds: seconds)
        }
        return recovered
    }

    /// The kind of the leg `start` to `end` (A2). Walked by walking's rule,
    /// unchanged (`isCreditableLeg`); else, where `drives`, driven when it
    /// is in the same trip (20 min, 250 m), at most 150 m and 45 m/s (a
    /// zero-duration leg only under 5 m), and its end is marked automotive
    /// (`ride`) or the leg is `recovered`. No 10 s limit (A3).
    static func legKind(
        from start: WalkedPointSnapshot,
        to end: WalkedPointSnapshot,
        ride: RideEvidence,
        recovered: Bool,
        drives: Bool,
        activity: VehicleActivity
    ) -> LegKind {
        if isCreditableLeg(from: start, to: end, activity: activity) { return .walked }
        guard drives, ride == .automotive || recovered else { return .neither }
        let seconds = end.recordedAt.timeIntervalSince(start.recordedAt)
        let meters = distance(start.coordinate, end.coordinate)
        guard seconds >= 0,
              seconds <= StreetsWalkedViewModel.walkGapSeconds,
              meters <= StreetsWalkedViewModel.walkGapMeters,
              meters <= maxDrivenLegMeters
        else { return .neither }
        if seconds == 0 {
            return meters < zeroDurationMaxMeters ? .driven : .neither
        }
        return meters / seconds <= maxDrivingSpeedMetersPerSecond ? .driven : .neither
    }

    /// The direction check of a driven leg from `start` to `end` (#278):
    /// edges within `drivenMaxAngleDegrees` of it, or `nil` (every edge)
    /// when it is shorter than `drivenHeadingMinimumMeters`.
    static func drivenHeading(from start: Coordinate, to end: Coordinate) -> StreetGridCells.Heading? {
        StreetGridCells.Heading(
            from: start, to: end, minimumMeters: drivenHeadingMinimumMeters, maxDegrees: drivenMaxAngleDegrees
        )
    }

    /// `creditLeg` for a driven leg (A1, A5, #278): each sample snaps to
    /// the nearest block `filters.blocks` admits within 30 m whose edge
    /// runs within 45 degrees of the leg, either way, except that when
    /// `prefersFreeway` (the leg is faster than 22 m/s) such a freeway
    /// block within 30 m wins over a nearer street. So a road the drive
    /// only crosses (a freeway passed over or under, a cross street at an
    /// intersection) gets no tenth from it; before #278 the crossed road
    /// was the nearest for a few samples and got a tenth or two. A leg
    /// under 10 m checks no direction. Nothing carries between samples or
    /// legs.
    static func creditDrivenLeg(
        from start: Coordinate,
        to end: Coordinate,
        grid: StreetGrid,
        filters: DrivingFilters,
        prefersFreeway: Bool,
        into masks: inout [UInt32: UInt16]
    ) {
        // One read of each sample's cells gives both answers (#251 PR B2),
        // the direction checked once per edge as the lists are made.
        var lookup = grid.legLookup(
            from: start, to: end, within: matchRadiusMeters, filter: filters.blocks,
            preferring: prefersFreeway ? filters.freeways : nil, heading: drivenHeading(from: start, to: end)
        )
        credit(from: start, to: end, grid: grid, into: &masks) { sample in
            let found = grid.nearestSegments(to: sample, in: &lookup)
            guard prefersFreeway, let nearest = found.nearest,
                  grid.roadClass(for: nearest.segment) != StreetGrid.freewayClass else {
                return found.nearest
            }
            return found.preferred ?? nearest
        }
    }
}
