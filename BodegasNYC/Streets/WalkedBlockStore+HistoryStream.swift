import Foundation
import SwiftData

// The fixes of a history pass as they are read (#251 PR B2): the ride
// evidence and flips the pass will write (`writes`, in history order; nothing
// is written while reading), the estimate of each region rebuilt
// whole, and every stepped region's legs matched window by window. A window
// holds the page just read, at least `BlockMatcher.dwellMaxFixes` fixes
// before the next leg to form (its start and standing-still look-back), and
// forms only the legs whose late-start recovery look-ahead (eng A3) is read:
// those ending more than `recoveryWindowSeconds` before the newest fix read,
// or every leg once its span is read to the end.
nonisolated extension WalkedBlockStore {
    /// A history pass stopped by `shouldCommit` between pages.
    struct HistoryCancelled: Error {}

    /// What a history pass writes on one fix once it has matched.
    struct PendingWrite {
        let id: UUID
        let recordedAt: Date
        /// Bit i set when the i-th stepped region's bounds hold the fix (one
        /// byte: a whole rebuild holds a write per fix of history).
        let regions: UInt8
        /// Set `isMatched`.
        let flips: Bool
        /// Save this ride evidence (the fix's is unknown).
        let ride: RideEvidence?
        /// Inside a region this pass does not rebuild whole (matched
        /// incrementally or by days): written only in the last save, with
        /// that region's rows.
        let isDeferred: Bool
    }

    /// A stepped region's result.
    struct SteppedResult {
        let store: WalkedBlockStore
        let step: RegionStep
        let result: BlockMatcher.MatchResult
    }

    final class HistoryStream {
        let stepped: [(WalkedBlockStore, RegionStep)]
        let activity: VehicleActivity
        /// The first held fix (eng A4): no leg ends at it or after it, and
        /// nothing is written on it.
        let held: WalkedPointSnapshot?
        let scope: HistoryScope
        /// Unknown fixes older than this are estimates (`WalkedEstimate`).
        let cutoff: Date
        /// Ride evidence found on fixes older than `cutoff`, for a day-scoped
        /// region's estimate (`scopedEstimate`).
        private(set) var found: [UUID: RideEvidence] = [:]
        /// The evidence and flips to write, in history order.
        private(set) var writes: [PendingWrite] = []
        private var matchers: [Int: BlockMatcher.RegionMatcher] = [:]
        private var trackers: [Int: EstimateTracker] = [:]
        private let drives: Bool
        /// Each day-scoped region's days as intervals in its zone.
        private var dayIntervals: [Int: [DateInterval]] = [:]
        private var window: [WalkedPointSnapshot] = []
        private var nextEnd = 1

        init(
            stepped: [(WalkedBlockStore, RegionStep)],
            activity: VehicleActivity,
            held: WalkedPointSnapshot?,
            scope: HistoryScope,
            cutoff: Date
        ) {
            self.stepped = stepped
            self.activity = activity
            self.held = held
            self.scope = scope
            self.cutoff = cutoff
            drives = stepped.contains { $0.0.driving != nil }
            for (store, step) in stepped {
                matchers[store.region.id] = BlockMatcher.RegionMatcher(
                    grid: store.grid, activity: activity, timeZone: store.region.timeZone,
                    filter: store.walkingFilter, driving: store.driving
                )
                if step.kind == .rebuild, step.days == nil {
                    trackers[store.region.id] = EstimateTracker(region: store.region, cutoff: cutoff)
                }
                if let days = step.days {
                    dayIntervals[store.region.id] = days.map { $0.interval(in: store.region.timeZone) }
                }
            }
        }

        private func isHeld(_ fix: WalkedPointSnapshot) -> Bool {
            held.map { !WalkedPointSnapshot.sortsBefore(fix, $0) } ?? false
        }

        /// A span starts: its first fix closes no leg read here.
        func startSpan() {
            window = []
            nextEnd = 1
        }

        /// Notes a page's evidence and flips (`writes`) and adds it to the
        /// window; `rows` are read, never changed. The evidence is the
        /// pass's (`BlockMatcher.evidence`): a leg whose end is unknown and
        /// whose start the activity covers.
        func read(_ rows: [WalkedPoint], _ snapshots: [WalkedPointSnapshot]) {
            let partial = stepped.filter { $0.1.kind != .rebuild || $0.1.days != nil }.map(\.0.region.bounds)
            for (index, row) in rows.enumerated() {
                let fix = snapshots[index]
                let previous = index > 0 ? snapshots[index - 1] : window.last
                var evidence: RideEvidence?
                if let previous, fix.ride == .unknown, let coverage = activity.coverage,
                   coverage.contains(previous.recordedAt) {
                    evidence = activity.rideKind(from: previous.recordedAt, to: fix.recordedAt) ?? .walking
                }
                let held = isHeld(fix)
                if let evidence, fix.recordedAt < cutoff { found[fix.id] = evidence }
                for (id, tracker) in trackers where tracker.region.bounds.contains(fix.coordinate) {
                    trackers[id]?.see(fix, found: evidence != nil)
                }
                guard !held else { continue }
                let withheld = scope.withheld.contains { $0.bounds.contains(fix.coordinate) }
                let flips = !row.isMatched && !withheld && settles(fix)
                guard flips || evidence != nil else { continue }
                writes.append(PendingWrite(
                    id: fix.id, recordedAt: fix.recordedAt, regions: regionBits(fix), flips: flips, ride: evidence,
                    isDeferred: partial.contains { $0.contains(fix.coordinate) }
                ))
            }
            window += snapshots
        }

        /// `PendingWrite.regions` for `fix`.
        private func regionBits(_ fix: WalkedPointSnapshot) -> UInt8 {
            var bits: UInt8 = 0
            for (index, entry) in stepped.prefix(8).enumerated() where entry.0.region.bounds.contains(fix.coordinate) {
                bits |= 1 << UInt8(index)
            }
            return bits
        }

        /// Whether the pass forms or settles the leg ending at `fix`, so it
        /// may flip it (QA round 3): a region rebuilt whole forms every leg;
        /// a region matched incrementally or by days forms only the legs its
        /// step includes (after the predecessor, or ending in its days); a
        /// fix in no stepped region ends no leg any region counts. A fix
        /// inside a stepped region whose step does not include it stays
        /// unmatched for a pass that does.
        private func settles(_ fix: WalkedPointSnapshot) -> Bool {
            let holding = stepped.filter { $0.0.region.bounds.contains(fix.coordinate) }
            return holding.allSatisfy { store, step in
                if step.kind == .rebuild, step.days == nil { return true }
                if step.kind == .incremental {
                    return scope.predecessor.map { WalkedPointSnapshot.sortsBefore($0, fix) } ?? true
                }
                let intervals = dayIntervals[store.region.id] ?? []
                return intervals.contains { $0.start <= fix.recordedAt && fix.recordedAt < $0.end }
            }
        }

        /// Forms the window's legs whose look-ahead is read (all of them
        /// when `final`: the span is read to its end), then trims the window.
        func matchReady(final: Bool) {
            guard let newest = window.last, window.count >= 2 else { return }
            var ready = window.count
            if !final {
                let limit = newest.recordedAt.addingTimeInterval(-BlockMatcher.recoveryWindowSeconds)
                ready = window[nextEnd...].firstIndex { $0.recordedAt >= limit } ?? window.count
            }
            if ready > nextEnd {
                let points = window
                let marks = drives ? BlockMatcher.rideMarks(points, activity: activity) : nil
                for (store, step) in stepped {
                    let bounds = store.region.bounds
                    let includes = includes(step, store: store, points: points)
                    matchers[store.region.id]?.match(
                        points, ends: nextEnd ..< ready, inRegion: points.map { bounds.contains($0.coordinate) },
                        marks: marks, includes: includes
                    )
                }
                nextEnd = ready
            }
            let drop = nextEnd - (BlockMatcher.dwellMaxFixes + 1)
            if drop > 0 {
                window.removeFirst(drop)
                nextEnd -= drop
            }
        }

        /// Which legs of `points` a step forms, by end index: a whole
        /// rebuild every leg, an incremental step those after the
        /// predecessor, a day-scoped one those of its days; none at or
        /// after the first held fix.
        private func includes(
            _ step: RegionStep,
            store: WalkedBlockStore,
            points: [WalkedPointSnapshot]
        ) -> (Int) -> Bool {
            let held = held
            func open(_ fix: WalkedPointSnapshot) -> Bool {
                held.map { WalkedPointSnapshot.sortsBefore(fix, $0) } ?? true
            }
            if step.kind == .incremental {
                let predecessor = scope.predecessor
                return { index in
                    let fix = points[index]
                    return open(fix) && (predecessor.map { WalkedPointSnapshot.sortsBefore($0, fix) } ?? true)
                }
            }
            guard let days = step.days else { return { open(points[$0]) } }
            let intervals = days.map { $0.interval(in: store.region.timeZone) }
            return { index in
                let fix = points[index]
                return open(fix) && intervals.contains { $0.start <= fix.recordedAt && fix.recordedAt < $0.end }
            }
        }

        /// Each stepped region's result.
        func finish() -> [SteppedResult] {
            stepped.map { store, step in
                SteppedResult(
                    store: store, step: step, result: matchers[store.region.id]?.finish() ?? BlockMatcher.MatchResult()
                )
            }
        }

        /// The estimate of a region rebuilt whole (`WalkedEstimate.throughDay`
        /// over its fixes as they streamed past).
        func estimate(for regionID: Int) -> WalkedDayKey? { trackers[regionID]?.day }
    }

    /// `WalkedEstimate.throughDay` for a rebuild, one fix at a time in
    /// history order: the newest of the region's fixes but its first that
    /// is imported, or unknown, older than the cutoff and with no evidence
    /// found by this pass.
    struct EstimateTracker {
        let region: Region
        let cutoff: Date
        private var seenFirst = false
        private var newest: WalkedPointSnapshot?

        init(region: Region, cutoff: Date) {
            self.region = region
            self.cutoff = cutoff
        }

        mutating func see(_ fix: WalkedPointSnapshot, found: Bool) {
            guard seenFirst else {
                seenFirst = true
                return
            }
            switch fix.ride {
            case .imported: newest = fix
            case .unknown where fix.recordedAt < cutoff && !found: newest = fix
            default: break
            }
        }

        var day: WalkedDayKey? { newest.map { WalkedDayKey(date: $0.recordedAt, in: region.timeZone) } }
    }
}
