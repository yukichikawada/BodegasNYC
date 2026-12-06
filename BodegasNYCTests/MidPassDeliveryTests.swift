//
//  MidPassDeliveryTests.swift
//  BodegasNYCTests
//
//  #251 PR B2, QA round 2: a fix saved while a pass runs (a late or
//  deferred delivery, an import) must not be read by that pass: not flipped
//  without its legs matched, and not shaping the legs the pass does form.
//  The next pass matches it, and the store then equals a whole rebuild of
//  itself.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct MidPassDeliveryTests {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures
    private typealias F = StreetFixtures

    enum Kind: CaseIterable, Sendable {
        /// New fixes after the newest matched one: an incremental pass.
        case incremental
        /// A late fix: a day-scoped pass.
        case dayScoped
        /// The same, with a chunk of one row: the day-scoped save is too large and the region rebuilds whole.
        case fallback
        /// Region 2's stamp bumped: a whole rebuild.
        case whole
    }

    /// Two days of history (rides unknown, Motion & Fitness answering throughout), then a walk in region 1.
    private static let history: [WalkedPointSnapshot] = {
        var rng = SplitMix(state: 263)
        let history = X.history(&rng, days: 2, maxFixes: 70)
        let end = (history.last?.recordedAt.timeIntervalSince(F.baseDate) ?? 0) + 86_400
        return D.marked(history, .unknown) + (0 ..< 4).map { D.fix(Double($0) * 14, 0, end + Double($0) * 10, .walking) }
    }()

    private static let activity = X.activity(for: history)

    /// The fix delivered mid-pass (`L`) and the late fix that makes a day-scoped pass (`A`): fixes in region 2.
    private static var picks: (late: Int, delivered: Int) {
        let inNorth = history.indices.filter { D.north.bounds.contains(history[$0].coordinate) }
        return (inNorth[inNorth.count / 3], inNorth[inNorth.count / 2])
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var reached = false
        func fire() -> Bool { lock.withLock { defer { done = true }; return !done } }
        func mark() { lock.withLock { reached = true } }
        var wasReached: Bool { lock.withLock { reached } }
    }

    /// Runs `kind`'s pass with the delivered fix saved at `point`, then one more pass; the store's saved state.
    private static func run(_ kind: Kind, at point: BlockMatchingActor.CommitPoint) async throws -> (X.Saved?, ModelContainer) {
        let (late, delivered) = picks
        let fix = history[delivered]
        var early = history
        early.remove(at: delivered)
        let tail = Array(early.suffix(4))
        switch kind {
        case .incremental: early.removeLast(4)
        case .dayScoped, .fallback: early.removeAll { $0.id == history[late].id }
        case .whole: break
        }
        let container = try makeInMemoryModelContainer()
        try D.seed(early, in: container.mainContext)
        _ = await X.actor(container, activity: activity, pageSize: 8).catchUp()
        switch kind {
        case .incremental: try D.seed(tail, in: container.mainContext)
        case .dayScoped, .fallback: try D.seed([history[late]], in: container.mainContext)
        case .whole: break
        }
        let once = Once()
        let deliver: @Sendable (BlockMatchingActor.CommitPoint) throws -> Void = { reached in
            guard reached == point, once.fire() else { return }
            once.mark()
            let context = ModelContext(container)
            let row = WalkedPoint(
                id: fix.id, latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude, recordedAt: fix.recordedAt
            )
            row.ride = fix.ride
            context.insert(row)
            try context.save()
        }
        let actor = X.actor(
            container, northStamp: kind == .whole ? 3 : 2, activity: activity, pageSize: 8,
            chunkSize: kind == .fallback ? 1 : WalkedBlockStore.rebuildChunkSize, willCommit: deliver
        )
        _ = await actor.catchUp()
        guard once.wasReached else { return (nil, container) }
        _ = await actor.catchUp()
        return (try X.saved(container), container)
    }

    /// protects=QA round 2 finding 1 and its mirror: in every pass kind (incremental, day-scoped, day-scoped
    /// falling back to whole, whole), a fix saved while the pass runs (after every page it reads, or before
    /// its check for an incremental pass) is not flipped by it and shapes none of its legs; after the next
    /// pass both regions' rows, states, evidence and flags equal a whole rebuild of the same store, and the
    /// delivered fix is matched; fails_when=the fix is flagged matched without its legs, or a leg the pass
    /// formed used it as a predecessor, a standing-still look-back or a recovery look-ahead and kept that
    /// result; no_claim=the delivery is a save from another context at a seam, not the recorder; one history.
    @Test(arguments: Kind.allCases)
    func aFixDeliveredDuringAPassIsLeftForTheNext(_ kind: Kind) async throws {
        let points: [BlockMatchingActor.CommitPoint] = kind == .incremental
            ? [.beforeCheck] : (1 ... 60).map { .historyRead($0) }
        var tried = 0
        for point in points {
            let (saved, container) = try await Self.run(kind, at: point)
            guard let saved else { break }
            tried += 1
            #expect(saved.matched[Self.history[Self.picks.delivered].id] == true, "\(kind) at \(point): left unmatched")
            try container.mainContext.delete(model: RegionMatchState.self)
            try container.mainContext.save()
            _ = await X.actor(container, northStamp: kind == .whole ? 3 : 2, activity: Self.activity, pageSize: 8).catchUp()
            let differences = saved.differences(from: try X.saved(container))
            #expect(differences.isEmpty, "\(kind) at \(point): \(differences)")
        }
        print("B2 mid-pass delivery \(kind): \(tried) points")
        #expect(tried >= 1)
    }
}
