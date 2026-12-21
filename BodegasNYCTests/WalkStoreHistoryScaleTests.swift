//
//  WalkStoreHistoryScaleTests.swift
//  BodegasNYCTests
//
//  #274 at scale: the scale test's made-up history (`DrivingScalePerformanceTests`,
//  1,000,000 driving fixes in Los Angeles County by default, or
//  `TEST_RUNNER_BODEGAS_SCALE_FIXES`), seeded unmatched into an on-disk
//  store, then copied. One copy is rebuilt with the seeding's change log in
//  place, as every store was before #274; the other is trimmed first, then
//  rebuilt, then trimmed again (what the next launch's trim deletes after a
//  rebuild), then saves six single fixes, the recorder's pattern, so Core
//  Data's own maintenance has saves to vacuum after. Each step reports the
//  file and its change log; each rebuild its time and its SwiftData saves;
//  each trim (the actor's, in batches) its batches, its longest batch and
//  the longest main-context save while it ran (one fix a save every 20 ms).
//
//  Opt-in (`TEST_RUNNER_BODEGAS_PERF_TESTS=1`, or
//  `TEST_RUNNER_BODEGAS_HISTORY_SCALE_TESTS=1` for this alone): two rebuilds
//  of the scale history take many minutes in Debug.
//
//  protects=#274's measurement: the file and rebuild time with and without
//  the change log, and the batched trim's longest batch and main-context
//  wait at their largest; fails_when=a
//  rebuild fails, a trim throws or leaves history, or the trimmed store
//  loses a fix; no_claim=device timings, Release matching times (Debug
//  matching is far slower; the saves are SwiftData's own code).
//

import Foundation
import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class WalkStoreHistoryScaleTests: XCTestCase {
    private typealias F = StreetFixtures
    private typealias R = RegionFixtures

    private func skipUnlessMeasurable() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_PERF_TESTS"] == "1" || environment["BODEGAS_HISTORY_SCALE_TESTS"] == "1",
            "set TEST_RUNNER_BODEGAS_PERF_TESTS=1 (or _HISTORY_SCALE_TESTS=1, this alone) to measure"
        )
    }

    private static func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: Schema(StreetsWalkedSchema.models), configurations: ModelConfiguration(url: url))
    }

    private static func seconds(_ duration: Duration) -> String {
        String(format: "%.2f s", Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18)
    }

    /// A whole rebuild of `url`'s history: its time and the time of its saves.
    private static func rebuild(_ url: URL) async throws -> String {
        let container = try open(url)
        let actor = R.shippedActor(container, loader: StreetGridLoader { id in
            id == 1 ? F.cornerGrid() : try StreetGridLoader.shared.grid(for: id)
        })
        let meter = ScaleStageMeter()
        let clock = ContinuousClock()
        let began = clock.now
        let outcome = await actor.catchUp()
        let elapsed = clock.now - began
        let (stages, _) = meter.stop()
        if case .failed(let message) = outcome { XCTFail("the rebuild failed: \(message)") }
        let saves = stages.filter { $0.name.contains("save") }.reduce(0) { $0 + $1.seconds }
        return "rebuild \(seconds(elapsed)), of it saves \(String(format: "%.2f s", saves))\n"
            + ScaleStageMeter.table(stages)
    }

    /// Trims all of `url`'s change log through the actor, as a launch's pass
    /// queues it but with the cutoff now: its batches, the longest batch,
    /// and the main context's longest save while it ran (the recorder's
    /// pattern, one fix a save every 20 ms).
    private static func trimAll(_ url: URL) async throws -> String {
        let container = try open(url)
        let actor = BlockMatchingActor(container: container, onGridLoadFailure: { _ in })
        let cutoff = Date()
        let queued = await actor.trimHistoryIfDue(now: cutoff.addingTimeInterval(WalkStoreHistory.window))
        let trim = try XCTUnwrap(queued)
        let finished = Finished()
        Task { _ = await trim.value; finished.set() }
        let clock = ContinuousClock()
        var (saves, longestSave) = (0, Duration.zero)
        let main = container.mainContext
        while !finished.get() {
            let began = clock.now
            main.insert(WalkedPoint(latitude: 0, longitude: 0, recordedAt: Date()))
            try main.save()
            longestSave = max(longestSave, clock.now - began)
            saves += 1
            try await Task.sleep(for: .milliseconds(20))
        }
        let run = await trim.value
        let older = HistoryDescriptor<DefaultHistoryTransaction>(predicate: #Predicate { $0.timestamp < cutoff })
        XCTAssertEqual(try ModelContext(container).fetchHistory(older).count, 0)
        return "trim \(run.batches) batches, \(seconds(run.total)) in all, longest \(seconds(run.longest)); "
            + "\(saves) main-context saves meanwhile, longest \(seconds(longestSave))"
    }

    /// Set once, from any thread.
    private final class Finished: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.withLock { value = true } }
        func get() -> Bool { lock.withLock { value } }
    }

    /// Seeds `fixes` unmatched into a new store at `url`, in saves of 50,000
    /// as the scale test does; the seeding's time.
    private static func seed(_ fixes: [WalkedPointSnapshot], at url: URL) throws -> String {
        let container = try open(url)
        let clock = ContinuousClock()
        let began = clock.now
        for start in stride(from: 0, to: fixes.count, by: 50_000) {
            let context = WalkedBlockStore.makeContext(container)
            for fix in fixes[start ..< min(start + 50_000, fixes.count)] {
                let point = WalkedPoint(
                    id: fix.id, latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude,
                    recordedAt: fix.recordedAt
                )
                point.ride = fix.ride
                context.insert(point)
            }
            try context.save()
        }
        return "seeded in \(seconds(clock.now - began))"
    }

    func testAScaleStoreWithAndWithoutItsChangeLog() async throws {
        try skipUnlessMeasurable()
        let grid = try StreetGridLoader.shared.grid(for: Region.lancaster.id)
        let (fixes, days) = DrivingScalePerformanceTests.drives(
            count: DrivingScalePerformanceTests.fixCount, grid: grid, start: F.baseDate
        )
        let root = URL.temporaryDirectory.appending(path: "WalkStoreHistoryScale-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let kept = root.appending(path: "kept").appending(path: "walks.store")
        let trimmed = root.appending(path: "trimmed").appending(path: "walks.store")
        try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        var report = ["\(fixes.count) fixes over \(days) days", try Self.seed(fixes, at: kept)]
        let seeded = StoreFileStats(kept)
        report.append("seeded: \(seeded)")
        try StoreFileStats.copyStore(kept, to: trimmed)

        report.append("-- change log kept (before #274)")
        report.append(try await Self.rebuild(kept))
        report.append("rebuilt: \(StoreFileStats(kept))")

        report.append("-- change log trimmed (#274)")
        report.append("seeded, " + (try await Self.trimAll(trimmed)))
        report.append("seeded, trimmed: \(StoreFileStats(trimmed))")
        report.append(try await Self.rebuild(trimmed))
        report.append("rebuilt: \(StoreFileStats(trimmed))")
        report.append("rebuilt, " + (try await Self.trimAll(trimmed)))
        report.append("rebuilt, trimmed: \(StoreFileStats(trimmed))")
        do {
            let container = try Self.open(trimmed)
            for index in 0 ..< 6 {
                let context = container.mainContext
                let recordedAt = Date().addingTimeInterval(Double(index))
                context.insert(WalkedPoint(latitude: 0, longitude: 0, recordedAt: recordedAt))
                try context.save()
            }
        }
        let written = StoreFileStats(trimmed, integrity: true)
        report.append("six single-fix saves: \(written)")
        XCTAssertGreaterThanOrEqual(written.fixes, fixes.count + 6, "every fix kept; the saves during the trims too")

        let text = report.joined(separator: "\n")
        print(text)
        XCTContext.runActivity(named: text) { _ in }
    }
}
