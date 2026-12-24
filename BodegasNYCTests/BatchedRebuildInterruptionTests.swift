//
//  BatchedRebuildInterruptionTests.swift
//  BodegasNYCTests
//
//  #251 PR B2 (eng A7 kept): a history pass of more than one page deletes
//  the states of the regions it rebuilds, saves each page's evidence and
//  flips, the rows (in chunks) and the states last. Interrupted before any
//  of those saves, it must leave those regions with no state, and the next
//  launch must rebuild to the rows of an uninterrupted pass; a region the
//  same pass matched incrementally must lose nothing.
//

import Foundation
import SwiftData
import Testing

@testable import BodegasNYC

@MainActor
struct BatchedRebuildInterruptionTests {
    private typealias D = DrivingFixtures
    private typealias X = RebuildFixtures
    private typealias F = StreetFixtures

    private struct Interrupted: Error {}

    private final class Hit: @unchecked Sendable {
        private let lock = NSLock()
        private var marked = false
        func mark() { lock.withLock { marked = true } }
        var isMarked: Bool { lock.withLock { marked } }
    }

    /// The save points an uninterrupted pass reaches, in order.
    private final class Reached: @unchecked Sendable {
        private let lock = NSLock()
        private var points: [BlockMatchingActor.CommitPoint] = []
        func add(_ point: BlockMatchingActor.CommitPoint) { lock.withLock { points.append(point) } }
        func contains(_ point: BlockMatchingActor.CommitPoint) -> Bool { lock.withLock { points.contains(point) } }
    }

    /// Two days of history, then (after the first pass) the setup's change: region 2's stamp bumped with new
    /// fixes in region 1 (region 2 rebuilds whole, region 1 matches its tail incrementally); the history's
    /// rides are unknown and matched with Motion & Fitness unavailable, and it answers at the bump, so the
    /// rebuild has evidence to save on every fix and new driven rows to insert; or a late fix in region 2 (a
    /// day-scoped rebuild).
    enum Setup: CaseIterable, Sendable {
        case stampBump
        case lateFix
        /// The late fix with rides unknown, matched with Motion & Fitness unavailable and answering at the
        /// late fix: the day-scoped write has more new rows than a chunk of 8, so region 2 rebuilds whole.
        case lateFixFallback
    }

    /// One history for every run, so fix ids match across containers.
    private nonisolated static let fixes: (history: [WalkedPointSnapshot], tail: [WalkedPointSnapshot]) = {
        var rng = SplitMix(state: 251)
        let history = X.history(&rng, days: 2)
        let end = (history.last?.recordedAt.timeIntervalSince(F.baseDate) ?? 0) + 3_600
        return (history, (0 ..< 6).map { D.fix(Double($0) * 14, 0, end + Double($0) * 10, .walking) })
    }()

    private nonisolated static func prepare(_ setup: Setup, in container: ModelContainer) async throws -> UInt32 {
        let (history, tail) = fixes
        let context = ModelContext(container)
        switch setup {
        case .stampBump:
            try D.seed(D.marked(history, .unknown), in: context)
            _ = await X.actor(container).catchUp()
            try D.seed(tail, in: context)
            return 3
        case .lateFix, .lateFixFallback:
            let late = history.firstIndex { $0.ride == .automotive } ?? 1
            var early = setup == .lateFix ? history : D.marked(history, .unknown)
            let fix = early.remove(at: late)
            try D.seed(early + tail, in: context)
            _ = await X.actor(container).catchUp()
            try D.seed([fix], in: context)
            return 2
        }
    }

    /// protects=eng A7 for PR B2's batched passes, and QA finding 2: a whole rebuild (with region 1's new
    /// fixes matched in the same pass), in pages of 160 fixes and chunks of 8 rows, interrupted before each of
    /// its saves in turn (the states' delete, which comes only after every leg is matched, every page, every
    /// row chunk, the last save), leaves region 2 with no match state and no summary to show from the
    /// delete on; interrupted after any page it reads (before it writes), or before the delete, it leaves
    /// the state and every row, evidence and flag as they were (QA round 2: a delete moved back to the start
    /// of the pass fails here); a
    /// day-scoped pass (a late fix), interrupted before its check or its one save, leaves both regions'
    /// rows, states, evidence and flags exactly as they were; a late fix whose day-scoped save would insert
    /// more than a chunk falls back to the whole rebuild and behaves as one; and a relaunch saves exactly what an
    /// uninterrupted pass saves in both regions; fails_when=a state survives a whole rebuild's interrupted
    /// save after the delete, a day-scoped pass deletes a state or saves anything before its last save, a
    /// page's flips reach the store before the rows they stand for are safe, or the relaunch differs;
    /// no_claim=the interruption is a throw between saves, not a kill inside one.
    @Test(arguments: Setup.allCases)
    func anInterruptedBatchedPassLeavesNoStateAndRebuildsTheSame(_ setup: Setup) async throws {
        let activity = setup == .lateFix ? .unavailable : X.activity(for: Self.fixes.history)
        // The plain late fix stays day-scoped (no chunk bound in reach); the others save in chunks of 8.
        let chunk = setup == .lateFix ? 100_000 : 8
        let reference = try makeInMemoryModelContainer()
        let stamp = try await Self.prepare(setup, in: reference)
        let whole = Reached()
        _ = await X.actor(reference, northStamp: stamp, activity: activity, pageSize: 160, chunkSize: chunk) { reached in
            whole.add(reached)
        }.catchUp()
        let expected = try X.saved(reference)
        #expect(expected.matched.values.allSatisfy { $0 })

        // Whether the pass reaches `point`; when it does, it is interrupted there and everything below is checked.
        @Sendable func isReached(_ point: BlockMatchingActor.CommitPoint) async throws -> Bool {
            let container = try makeInMemoryModelContainer()
            _ = try await Self.prepare(setup, in: container)
            let before = try X.saved(container)
            let hit = Hit()
            let broken = X.actor(container, northStamp: stamp, activity: activity, pageSize: 160, chunkSize: chunk) { reached in
                if reached == point {
                    hit.mark()
                    throw Interrupted()
                }
            }
            _ = await broken.catchUp()
            guard hit.isMarked else { return false }
            let state = try D.rows(container, region: 2).state
            switch setup {
            case .lateFix:
                let changed = try X.saved(container).differences(from: before)
                #expect(changed.isEmpty, "\(setup) at \(point): the interrupted pass changed \(changed)")
            case .stampBump, .lateFixFallback:
                if case .historyRead = point {
                    // Reading and matching: nothing written yet, the state and every row as they were.
                    let changed = try X.saved(container).differences(from: before)
                    #expect(state != nil && changed.isEmpty, "\(setup) at \(point): written before matching: \(changed)")
                } else if point != .historyPage(0) {
                    #expect(state == nil, "\(setup) at \(point): a state survived")
                }
            }
            let fresh = try #require(RegionFixtures.summary(await X.actor(container, northStamp: stamp, activity: activity).summary(regionID: 2)))
            if state == nil {
                #expect(fresh.walkedIDs.isEmpty && fresh.drivenIDs.isEmpty, "\(setup) at \(point): a partial result is shown")
            }
            _ = await X.actor(container, northStamp: stamp, activity: activity, pageSize: 160, chunkSize: chunk).catchUp()
            let differences = try X.saved(container).differences(from: expected)
            #expect(differences.isEmpty, "\(setup) at \(point): \(differences)")
            return true
        }

        // Every save point: the numbered ones until the first that a pass does not reach. The reference pass says how
        // many there are, so they and the one after them run side by side (#311); should that one be reached too,
        // the next is tried.
        var interrupted: [BlockMatchingActor.CommitPoint] = []
        let families: [(Int) -> BlockMatchingActor.CommitPoint] = [
            { .historyRead($0 + 1) }, { .historyPage($0) }, { .rebuildChunk($0) }
        ]
        for family in families {
            let expectedCount = (0...).first { !whole.contains(family($0)) } ?? 0
            var numbers = 0 ..< expectedCount + 1
            while true {
                let points = numbers.map(family)
                let reached = zip(points, try await inParallel(points, isReached)).prefix { $0.1 }.map(\.0)
                interrupted += reached
                guard reached.count == points.count else { break }
                numbers = numbers.upperBound ..< numbers.upperBound + 1
            }
        }
        let last: [BlockMatchingActor.CommitPoint] = [.beforeCheck, .beforeSave]
        interrupted += zip(last, try await inParallel(last, isReached)).filter(\.1).map(\.0)
        print("B2 interrupted \(setup): \(interrupted.count) save points \(interrupted.prefix(3))")
        #expect(interrupted.count >= (setup == .lateFix ? 2 : 5))
        if setup == .lateFix { #expect(!interrupted.contains(.historyPage(0)), "a day-scoped pass deleted a state") }
        if setup == .lateFixFallback { #expect(interrupted.contains(.historyPage(0)), "the fallback did not rebuild whole") }
    }
}
