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
//  file and its change log; each rebuild its time and its SwiftData saves.
//
//  Opt-in (`TEST_RUNNER_BODEGAS_PERF_TESTS=1`, or
//  `TEST_RUNNER_BODEGAS_HISTORY_SCALE_TESTS=1` for this alone): two rebuilds
//  of the scale history take many minutes in Debug.
//
//  protects=#274's measurement: the file and rebuild time with and without
//  the change log, and the trim's own time at its largest; fails_when=a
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

    /// Trims all of `url`'s change log (the cutoff is now): the trim's time.
    private static func trimAll(_ url: URL) throws -> String {
        let container = try open(url)
        let clock = ContinuousClock()
        let began = clock.now
        try WalkStoreHistory.trim(in: container, before: Date())
        let elapsed = clock.now - began
        let left = try ModelContext(container).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>()).count
        XCTAssertEqual(left, 0)
        return "trim \(seconds(elapsed))"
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
        var report = ["\(fixes.count) fixes over \(days) days"]
        let clock = ContinuousClock()
        do {
            let container = try Self.open(kept)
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
            report.append("seeded in \(Self.seconds(clock.now - began))")
        }
        let seeded = StoreFileStats(kept)
        report.append("seeded: \(seeded)")
        try StoreFileStats.copyStore(kept, to: trimmed)

        report.append("-- change log kept (before #274)")
        report.append(try await Self.rebuild(kept))
        report.append("rebuilt: \(StoreFileStats(kept))")

        report.append("-- change log trimmed (#274)")
        report.append("seeded, " + (try Self.trimAll(trimmed)))
        report.append("seeded, trimmed: \(StoreFileStats(trimmed))")
        report.append(try await Self.rebuild(trimmed))
        report.append("rebuilt: \(StoreFileStats(trimmed))")
        report.append("rebuilt, " + (try Self.trimAll(trimmed)))
        let afterTrim = StoreFileStats(trimmed)
        report.append("rebuilt, trimmed: \(afterTrim)")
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
        XCTAssertEqual(written.fixes, fixes.count + 6)

        let text = report.joined(separator: "\n")
        print(text)
        XCTContext.runActivity(named: text) { _ in }
    }
}
