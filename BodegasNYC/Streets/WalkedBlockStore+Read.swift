import Foundation
import SwiftData

// History read in time spans and pages (#251 PR B2): a rebuild reads its
// fixes a page at a time instead of every fix at once, and a day-scoped
// rebuild reads only the spans it needs. Pages are cut between timestamps
// (a page holds every fix of each timestamp it holds), so sorting each page
// by `WalkedPointSnapshot.sortsBefore` gives history order across pages.
nonisolated extension WalkedBlockStore {
    /// Fixes recorded from `start` through `end`, both included.
    struct TimeSpan: Equatable {
        var start: Date
        var end: Date

        func overlapsOrTouches(_ other: TimeSpan) -> Bool { start <= other.end && other.start <= end }
    }

    /// Spans merged where they overlap, in time order.
    static func merged(_ spans: [TimeSpan]) -> [TimeSpan] {
        var out: [TimeSpan] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = out.last, last.overlapsOrTouches(span) {
                out[out.count - 1].end = max(last.end, span.end)
            } else {
                out.append(span)
            }
        }
        return out
    }

    /// How many fixes `span` holds.
    static func count(_ span: TimeSpan, in context: ModelContext) throws -> Int {
        let start = span.start, end = span.end
        return try context.fetchCount(FetchDescriptor<WalkedPoint>(predicate: #Predicate {
            $0.recordedAt >= start && $0.recordedAt <= end
        }))
    }

    /// Reads `span` in history order, about `pageSize` fixes a page (more
    /// when one timestamp holds more), each page's rows in a context from
    /// `context()`, and hands each page to `body` with its snapshots (rides
    /// as read, before this pass writes any).
    static func readPages(
        _ span: TimeSpan,
        pageSize: Int,
        unmatchedOnly: Bool = false,
        context: () -> ModelContext,
        body: (_ rows: [WalkedPoint], _ snapshots: [WalkedPointSnapshot], _ context: ModelContext) throws -> Void
    ) throws {
        var lower = span.start
        var lowerIncluded = true
        let end = span.end
        let size = max(1, pageSize)
        while true {
            let pageContext = context()
            let bound = lower
            let predicate: Predicate<WalkedPoint>
            if unmatchedOnly {
                predicate = lowerIncluded
                    ? #Predicate { $0.isMatched == false && $0.recordedAt >= bound && $0.recordedAt <= end }
                    : #Predicate { $0.isMatched == false && $0.recordedAt > bound && $0.recordedAt <= end }
            } else {
                predicate = lowerIncluded
                    ? #Predicate { $0.recordedAt >= bound && $0.recordedAt <= end }
                    : #Predicate { $0.recordedAt > bound && $0.recordedAt <= end }
            }
            var descriptor = FetchDescriptor<WalkedPoint>(predicate: predicate, sortBy: [SortDescriptor(\.recordedAt)])
            descriptor.fetchLimit = size
            var rows = try pageContext.fetch(descriptor)
            var done = rows.count < size
            if !done, let last = rows.last?.recordedAt {
                if rows.first?.recordedAt == last {
                    // One timestamp fills the page: read all of it.
                    rows = try pageContext.fetch(
                        FetchDescriptor<WalkedPoint>(predicate: #Predicate { $0.recordedAt == last })
                    )
                    if unmatchedOnly { rows.removeAll { $0.isMatched } }
                    lower = last
                    lowerIncluded = false
                } else {
                    rows.removeAll { $0.recordedAt == last }
                    lower = last
                    lowerIncluded = true
                }
                done = last >= end && !lowerIncluded
            }
            let snapshots = rows.map(snapshot)
            let order = rows.indices.sorted { WalkedPointSnapshot.sortsBefore(snapshots[$0], snapshots[$1]) }
            if !order.isEmpty {
                try body(order.map { rows[$0] }, order.map { snapshots[$0] }, pageContext)
            }
            if done { return }
        }
    }

    /// The time of the `count`th fix recorded before `date` (or of the
    /// oldest, when fewer are), or `nil` when none is: a span starting
    /// there holds at least `count` fixes before `date`.
    static func time(ofFix count: Int, before date: Date, in context: ModelContext) throws -> Date? {
        var descriptor = FetchDescriptor<WalkedPoint>(
            predicate: #Predicate { $0.recordedAt < date },
            sortBy: [SortDescriptor(\.recordedAt, order: .reverse)]
        )
        descriptor.fetchLimit = max(1, count)
        return try context.fetch(descriptor).last?.recordedAt
    }

    /// The time of the first fix recorded after `date`, or `nil`.
    static func time(ofFixAfter date: Date, in context: ModelContext) throws -> Date? {
        var descriptor = FetchDescriptor<WalkedPoint>(
            predicate: #Predicate { $0.recordedAt > date },
            sortBy: [SortDescriptor(\.recordedAt)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.recordedAt
    }

    /// The oldest and newest fix times, or `nil` for an empty history.
    static func historySpan(in context: ModelContext) throws -> TimeSpan? {
        var oldest = FetchDescriptor<WalkedPoint>(sortBy: [SortDescriptor(\.recordedAt)])
        oldest.fetchLimit = 1
        var newest = FetchDescriptor<WalkedPoint>(sortBy: [SortDescriptor(\.recordedAt, order: .reverse)])
        newest.fetchLimit = 1
        guard let first = try context.fetch(oldest).first?.recordedAt,
              let last = try context.fetch(newest).first?.recordedAt else { return nil }
        return TimeSpan(start: first, end: last)
    }

    /// Every fix of `span` as snapshots, in history order (small spans).
    static func snapshots(in span: TimeSpan, context: ModelContext) throws -> [WalkedPointSnapshot] {
        let start = span.start, end = span.end
        let rows = try context.fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate {
            $0.recordedAt >= start && $0.recordedAt <= end
        }))
        return ordered(rows)
    }

    /// `snapshots(in:context:)` as of `scope`'s plan: without the fixes
    /// delivered since (`HistoryScope.unmatchedAtPlan`).
    static func snapshots(
        in span: TimeSpan, asOf scope: HistoryScope, context: ModelContext
    ) throws -> [WalkedPointSnapshot] {
        let start = span.start, end = span.end
        let rows = try context.fetch(FetchDescriptor<WalkedPoint>(predicate: #Predicate {
            $0.recordedAt >= start && $0.recordedAt <= end
        }))
        return ordered(rows.filter { $0.isMatched || scope.unmatchedAtPlan.contains($0.id) })
    }

    /// The ids of every unmatched fix, read a page at a time.
    static func unmatchedIDs(_ container: ModelContainer, pageSize: Int) throws -> Set<UUID> {
        var ids = Set<UUID>()
        let everything = TimeSpan(start: .distantPast, end: .distantFuture)
        let context = { makeContext(container) }
        try readPages(everything, pageSize: pageSize, unmatchedOnly: true, context: context) { rows, _, _ in
            ids.formUnion(rows.map(\.id))
        }
        return ids
    }

    /// The span `core` with read context around it: at least
    /// `BlockMatcher.dwellMaxFixes` fixes before it (each leg's start and
    /// standing-still look-back, #192), and after it every fix within
    /// `BlockMatcher.recoveryWindowSeconds` of its end plus the next one
    /// (the late-start recovery's look-ahead, #251 eng A3).
    static func withContext(_ core: TimeSpan, in context: ModelContext) throws -> TimeSpan {
        let before = try time(ofFix: BlockMatcher.dwellMaxFixes + 1, before: core.start, in: context) ?? core.start
        let reach = core.end.addingTimeInterval(BlockMatcher.recoveryWindowSeconds)
        let after = try time(ofFixAfter: reach, in: context) ?? reach
        return TimeSpan(start: before, end: max(core.end, after))
    }
}

// Reading fixes, as every pass does.
nonisolated extension WalkedBlockStore {
    func fetchPaged(_ context: ModelContext, predicate: Predicate<WalkedPoint>?) throws -> [WalkedPoint] {
        var result: [WalkedPoint] = []
        var offset = 0
        while true {
            var descriptor = FetchDescriptor<WalkedPoint>(predicate: predicate, sortBy: Self.oldestFirst)
            descriptor.fetchLimit = Self.pageSize
            descriptor.fetchOffset = offset
            let page = try context.fetch(descriptor)
            result.append(contentsOf: page)
            guard page.count == Self.pageSize else { return result }
            offset += page.count
        }
    }

    fileprivate static let oldestFirst = [SortDescriptor(\WalkedPoint.recordedAt), SortDescriptor(\WalkedPoint.id)]

    static func makeContext(_ container: ModelContainer) -> ModelContext {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return context
    }

    static func snapshot(_ point: WalkedPoint) -> WalkedPointSnapshot {
        WalkedPointSnapshot(
            coordinate: Coordinate(latitude: point.latitude, longitude: point.longitude),
            recordedAt: point.recordedAt,
            id: point.id,
            ride: point.ride
        )
    }

    /// Snapshots in history order. The store sorts pages the same way; this
    /// settles timestamp ties by id exactly as `sortsBefore` defines them.
    static func ordered(_ points: [WalkedPoint]) -> [WalkedPointSnapshot] {
        points.map(snapshot).sorted(by: WalkedPointSnapshot.sortsBefore)
    }
}
