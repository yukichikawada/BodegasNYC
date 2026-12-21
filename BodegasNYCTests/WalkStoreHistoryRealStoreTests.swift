//
//  WalkStoreHistoryRealStoreTests.swift
//  BodegasNYCTests
//
//  #274 on a copy of a real store: the trim the first foreground pass of a
//  launch queues (`BlockMatchingActor.trimHistoryIfDue`), its time, and the
//  file before and after. Opt-in: set `TEST_RUNNER_BODEGAS_REAL_STORE` to
//  the folder of a store copy (`default.store`, with its `-wal` and `-shm`)
//  and `TEST_RUNNER_BODEGAS_REAL_STORE_OUT` to an empty folder outside the
//  source. The source is only ever copied. The out folder gets `before` (an
//  untouched copy), `control` (opened and closed, no trim), `trimmed` (opened,
//  trimmed, closed) and `written` (`trimmed` reopened, six fixes saved and
//  reopened again), and `report.txt`; compare their tables with sqlite3.
//  Nothing from the store is printed but counts and sizes.
//
//  protects=a store with months of history opens with the app's schema,
//  trims, and reopens writable; fails_when=the trim throws, leaves history
//  older than the window, changes the fix count, or a later save fails;
//  no_claim=row-by-row equality (checked outside the test, with sqlite3),
//  device timings.
//

import Foundation
import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class WalkStoreHistoryRealStoreTests: XCTestCase {
    private static func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: Schema(StreetsWalkedSchema.models), configurations: ModelConfiguration(url: url))
    }

    func testTrimOnACopyOfARealStore() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let sourcePath = environment["BODEGAS_REAL_STORE"],
              let outPath = environment["BODEGAS_REAL_STORE_OUT"] else {
            throw XCTSkip("set TEST_RUNNER_BODEGAS_REAL_STORE and TEST_RUNNER_BODEGAS_REAL_STORE_OUT to run")
        }
        let source = URL(fileURLWithPath: sourcePath).appending(path: "default.store")
        let out = URL(fileURLWithPath: outPath)
        XCTAssertFalse(out.path.hasPrefix(URL(fileURLWithPath: sourcePath).path), "the out folder is not the source")
        func copy(_ name: String) throws -> URL {
            let url = out.appending(path: name).appending(path: "default.store")
            try StoreFileStats.copyStore(source, to: url)
            return url
        }
        let clock = ContinuousClock()
        var report = ["source: " + String(describing: StoreFileStats(try copy("before"), integrity: true))]

        let control = try copy("control")
        do {
            let container = try Self.open(control)
            _ = try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>())
        }
        report.append("control, opened and closed: \(StoreFileStats(control, integrity: true))")

        let trimmed = try copy("trimmed")
        let now = Date()
        do {
            let container = try Self.open(trimmed)
            let opened = clock.now
            let actor = BlockMatchingActor(container: container, onGridLoadFailure: { _ in })
            let queued = await actor.trimHistoryIfDue(now: now)
            let trim = try XCTUnwrap(queued)
            await trim.value
            report.append("trim \(clock.now - opened)")
            let open = "file \(StoreFileStats.megabytes(StoreFileStats.size(trimmed.path))) + wal "
                + StoreFileStats.megabytes(StoreFileStats.size(trimmed.path + "-wal"))
            report.append("trimmed, still open: \(open)")
            let cutoff = now.addingTimeInterval(-WalkStoreHistory.window)
            let left = try ModelContext(container).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())
            XCTAssertTrue(left.allSatisfy { $0.timestamp >= cutoff }, "no history older than the window")
            report.append("history left: \(left.count) transactions, all within \(Int(WalkStoreHistory.window)) s")
        }
        let afterTrim = StoreFileStats(trimmed, integrity: true)
        report.append("trimmed, closed: \(afterTrim)")

        let written = out.appending(path: "written").appending(path: "default.store")
        try StoreFileStats.copyStore(trimmed, to: written)
        do {
            let container = try Self.open(written)
            let context = container.mainContext // the recorder's context
            for index in 0 ..< 6 {
                let recordedAt = now.addingTimeInterval(Double(index))
                context.insert(WalkedPoint(latitude: 0, longitude: 0, recordedAt: recordedAt))
                try context.save()
            }
        }
        do {
            let container = try Self.open(written)
            let count = try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>())
            XCTAssertEqual(count, afterTrim.fixes + 6, "every fix kept, and the six new ones saved")
        }
        report.append("written, six single-fix saves, reopened: \(StoreFileStats(written, integrity: true))")

        let text = report.joined(separator: "\n")
        print(text)
        try text.write(to: out.appending(path: "report.txt"), atomically: true, encoding: .utf8)
        XCTContext.runActivity(named: text) { _ in }
    }
}
