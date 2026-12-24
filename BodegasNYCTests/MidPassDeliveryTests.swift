//
//  MidPassDeliveryTests.swift
//  BodegasNYCTests
//
//  #251 PR B2, QA rounds 2 and 3: a fix saved while a pass runs (a deferred
//  delivery, an import) must neither be flipped without its legs nor shape
//  the legs the pass forms; the next pass matches it, and the store then
//  equals a whole rebuild of itself. Deliveries land while planning (after
//  the late fixes are read), during the Motion & Fitness query (the real
//  suspension between plan and apply) and after each page a history pass
//  reads, into either region, in every pass kind.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

/// Motion & Fitness answering `activity`, and running `deliver` once, inside its first query.
final class DeliveringMotionProvider: MotionActivityProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: (() throws -> Void)?
    private var delivered = false
    let activity: VehicleActivity

    init(activity: VehicleActivity, deliver: (() throws -> Void)?) {
        self.activity = activity
        pending = deliver
    }

    var authorization: MotionAuthorization { .authorized }
    func requestAuthorization() async {}

    func vehicleActivity(from start: Date, to end: Date) async -> VehicleActivity {
        let action = lock.withLock { () -> (() throws -> Void)? in
            defer { pending = nil }
            return pending
        }
        if let action {
            try? action()
            lock.withLock { delivered = true }
        }
        return activity
    }

    var didDeliver: Bool { lock.withLock { delivered } }
}

@MainActor
struct MidPassDeliveryTests {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures
    private typealias F = StreetFixtures

    enum Kind: CaseIterable, Sendable {
        /// New fixes after the newest matched one: an incremental pass.
        case incremental
        /// A late fix in region 2: a day-scoped pass.
        case dayScoped
        /// The same, with a chunk of one row: the day-scoped save is too large and the region rebuilds whole.
        case fallback
        /// Region 2's stamp bumped: region 2 rebuilds whole, region 1 is matched incrementally.
        case whole
    }

    enum When: Sendable, Equatable {
        case planning
        case motionQuery
        case read(Int)

        var seam: BlockMatchingActor.CommitPoint? {
            switch self {
            case .planning: .planning
            case .motionQuery: nil
            case .read(let page): .historyRead(page)
            }
        }
    }

    /// Two days of history (rides unknown, Motion & Fitness answering throughout) with the pieces every seed
    /// holds, then a walk in region 1, then new fixes (the tail an incremental pass matches).
    private nonisolated static let history: [WalkedPointSnapshot] = {
        var rng = SplitMix(state: 263)
        let history = X.withFeatures(X.history(&rng, days: 2, maxFixes: 50))
        let end = (history.last?.recordedAt.timeIntervalSince(F.baseDate) ?? 0) + 86_400
        return D.marked(history, .unknown) + (0 ..< 4).map { D.fix(Double($0) * 14, 0, end + Double($0) * 10, .walking) }
    }()

    private nonisolated static let activity = X.activity(for: history)
    private nonisolated static let tailCount = 4

    /// The late fix of a day-scoped pass: a region 2 fix a third of the way in.
    private nonisolated static var late: Int {
        let inNorth = history.indices.filter { D.north.bounds.contains(history[$0].coordinate) }
        return inNorth[inNorth.count / 3]
    }

    /// The delivered fixes: by default fixes in region 1, in region 2 and between the regions, early, middle
    /// and late in history; every fix but the tail with `TEST_RUNNER_BODEGAS_PERF_TESTS=1`.
    private static var delivered: [Int] {
        let candidates = history.indices.dropLast(tailCount).filter { $0 != late }
        guard !X.exhaustive else { return Array(candidates) }
        func pick(_ inside: (Coordinate) -> Bool) -> [Int] {
            let all = candidates.filter { inside(history[$0].coordinate) }
            return all.isEmpty ? [] : Array(Set([all[0], all[all.count / 2], all[all.count - 1]])).sorted()
        }
        let between = candidates.filter {
            !D.north.bounds.contains(history[$0].coordinate) && !RegionFixtures.south.bounds.contains(history[$0].coordinate)
        }
        return pick { RegionFixtures.south.bounds.contains($0) } + pick { D.north.bounds.contains($0) } + between.prefix(1)
    }

    /// Runs `kind`'s pass with the fix at `index` delivered `when`, then one more pass: the saved state, or `nil`
    /// when the pass never got there.
    /// Also how many times the first pass recounted (`.historyRecount`).
    private nonisolated static func run(
        _ kind: Kind, delivering index: Int, when: When
    ) async throws -> (saved: X.Saved?, container: ModelContainer, recounts: Int) {
        let fix = history[index]
        var early = history
        early.remove(at: index)
        let tail = Array(early.suffix(tailCount))
        switch kind {
        case .incremental: early.removeLast(tailCount)
        case .dayScoped, .fallback: early.removeAll { $0.id == history[late].id }
        case .whole: break
        }
        let container = try makeInMemoryModelContainer()
        let context = ModelContext(container)
        try D.seed(early, in: context)
        _ = await X.actor(container, activity: activity, pageSize: 8).catchUp()
        switch kind {
        case .incremental: try D.seed(tail, in: context)
        case .dayScoped, .fallback: try D.seed([history[late]], in: context)
        case .whole: break
        }
        let save: @Sendable () throws -> Void = {
            let context = ModelContext(container)
            let row = WalkedPoint(
                id: fix.id, latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude, recordedAt: fix.recordedAt
            )
            row.ride = fix.ride
            context.insert(row)
            try context.save()
        }
        let fired = Fired()
        let seam = when.seam
        let provider = DeliveringMotionProvider(activity: activity, deliver: seam == nil ? { try save(); fired.mark() } : nil)
        let north = X.north(stamp: kind == .whole ? 3 : 2)
        let actor = BlockMatchingActor(
            container: container, catalog: D.catalog, activityProvider: provider,
            loadGrid: { $0.id == 1 ? X.south : north }, onGridLoadFailure: { _ in },
            willCommit: { point in
                if point == .historyRecount { fired.countRecount() }
                guard let seam, point == seam, fired.fire() else { return }
                try save()
            },
            rebuildChunkSize: kind == .fallback ? 1 : WalkedBlockStore.rebuildChunkSize, historyPageSize: 8
        )
        _ = await actor.catchUp()
        let recounts = fired.recounts
        guard fired.happened else { return (nil, container, recounts) }
        _ = await actor.catchUp()
        return (try X.saved(container), container, recounts)
    }

    private final class Fired: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func fire() -> Bool { lock.withLock { defer { done = true }; return !done } }
        func mark() { lock.withLock { done = true } }
        var happened: Bool { lock.withLock { done } }
        private var recounted = 0
        func countRecount() { lock.withLock { recounted += 1 } }
        var recounts: Int { lock.withLock { recounted } }
    }

    /// The store equals a whole rebuild of itself, and the delivered fix is matched.
    private nonisolated static func check(_ saved: X.Saved, _ container: ModelContainer, kind: Kind, fix: UUID) async throws -> [String] {
        var found: [String] = []
        if saved.matched[fix] != true { found.append("left unmatched") }
        let context = ModelContext(container)
        try context.delete(model: RegionMatchState.self)
        try context.save()
        _ = await X.actor(container, northStamp: kind == .whole ? 3 : 2, activity: activity, pageSize: 8).catchUp()
        return found + saved.differences(from: try X.saved(container))
    }

    /// protects=QA rounds 2 and 3, finding 1: in every pass kind (incremental; day-scoped; day-scoped falling
    /// back to whole; region 2 whole with region 1 incremental), a fix saved while planning, during the Motion
    /// & Fitness query or after any page the pass reads, into region 1, region 2 or between them, is neither
    /// flipped without its legs nor kept in the legs the pass forms: after the next pass both regions' rows,
    /// states, evidence and flags equal a whole rebuild of the same store and the fix is matched;
    /// fails_when=the pass flips a fix it did not plan for, or forms legs with it that no later pass revisits, or a late
    /// fix saved while an incremental pass is planned makes it read and match history twice (one recount, not two);
    /// no_claim=deliveries are saves from another context at seams; by default three fixes per region and one
    /// between (every fix with `TEST_RUNNER_BODEGAS_PERF_TESTS=1`), reads after pages 1 and 4 (every page with
    /// it).
    @Test(arguments: Kind.allCases)
    func aFixDeliveredDuringAPassIsLeftForTheNext(_ kind: Kind) async throws {
        let reads: [When] = kind == .incremental ? [] : (X.exhaustive ? (1 ... 40).map { .read($0) } : [.read(1), .read(4)])
        let deliveries = Self.delivered.flatMap { index in
            ([When.planning, .motionQuery] + reads).map { (index: index, when: $0) }
        }
        // `nil` for a delivery whose seam the pass never got to.
        let outcomes = try await inParallel(deliveries) { index, when -> [String]? in
            let (saved, container, recounts) = try await Self.run(kind, delivering: index, when: when)
            guard let saved else { return nil }
            var failures: [String] = []
            if kind == .incremental, when == .planning, recounts != 1 {
                // The late fix turns the incremental plan into a history plan, planned once (QA round 4).
                failures.append("\(kind) delivered \(index) \(when): \(recounts) recounts, not 1")
            }
            return failures + (try await Self.check(saved, container, kind: kind, fix: Self.history[index].id)
                .map { "\(kind) delivered \(index) \(when): \($0)" })
        }.compactMap(\.self)
        let tried = outcomes.count
        let failures = outcomes.flatMap(\.self)
        print("B2 mid-pass delivery \(kind): \(tried) deliveries, \(failures.count) differences")
        for failure in failures.prefix(8) { print("B2 mid-pass delivery: \(failure)") }
        #expect(failures.isEmpty)
        #expect(tried >= Self.delivered.count * 2)
    }

    /// protects=the recount that replans a history pass when fixes arrive in its span (QA round 3): a late
    /// fix at 2 a.m. makes the pass rebuild that walk day; a fix delivered during its Motion & Fitness query, at
    /// 3:59:30 on the same day and 100 m from someone standing still across 4 a.m., falls in that day's legs,
    /// and its standing-still reach goes into the next day, which the pass does not rebuild; the store must
    /// still equal a whole rebuild of itself after the next pass; fails_when=a fix the plan did not know is
    /// read and flipped (the flip rule alone lets it through: its leg is in the scoped day), leaving the next
    /// day's rows stale; no_claim=one made-up stand; checked to fail with the recount removed (PR B2 report).
    @Test func aDeliveredFixReachingPastTheScopedDaysWaitsForTheNextPass() async throws {
        let start = X.northDayStart - 300
        let lateFix = D.fix(250, 250, X.northDayStart - 7_200, .walking)
        let stand = (0 ..< 28).map { D.fix($0 % 2 == 0 ? 50 : 52, 80, start + Double($0) * 20, .walking) }
        let delivered = D.fix(150, 80, X.northDayStart - 30, .walking)
        let after = (0 ..< 4).map { D.fix(Double($0) * 14, 0, 86_400 + Double($0) * 10, .walking) }
        let container = try makeInMemoryModelContainer()
        try D.seed(stand + after, in: container.mainContext)
        _ = await X.actor(container).catchUp()
        try D.seed([lateFix], in: container.mainContext)
        let provider = DeliveringMotionProvider(activity: .unavailable) {
            let context = ModelContext(container)
            context.insert(WalkedPoint(
                id: delivered.id, latitude: delivered.coordinate.latitude, longitude: delivered.coordinate.longitude,
                recordedAt: delivered.recordedAt
            ))
            try context.save()
        }
        let north = X.north(stamp: 2)
        let actor = BlockMatchingActor(
            container: container, catalog: D.catalog, activityProvider: provider,
            loadGrid: { $0.id == 1 ? X.south : north }, onGridLoadFailure: { _ in }
        )
        _ = await actor.catchUp()
        #expect(provider.didDeliver)
        _ = await actor.catchUp()
        let saved = try X.saved(container)
        try container.mainContext.delete(model: RegionMatchState.self)
        try container.mainContext.save()
        _ = await X.actor(container).catchUp()
        let differences = saved.differences(from: try X.saved(container))
        #expect(saved.matched[delivered.id] == true && differences.isEmpty, "\(differences)")
    }
}
