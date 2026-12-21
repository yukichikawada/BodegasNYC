//
//  WalkStoreHistoryRealStoreTests.swift
//  BodegasNYCTests
//
//  #274 on copies of real stores: the trim the first foreground pass of a
//  launch queues (`BlockMatchingActor.trimHistoryIfDue`), its time, and the
//  file before and after. Opt-in: set `TEST_RUNNER_BODEGAS_REAL_STORE` to
//  the folder of a store copy (`default.store`, with its `-wal` and `-shm`),
//  or several joined with ":", and `TEST_RUNNER_BODEGAS_REAL_STORE_OUT` to an
//  empty folder outside them. A source is only ever copied. Each gets an out
//  folder (`1-<name>`, ...) holding `before` (an untouched copy), `control`
//  (opened and closed, no trim), `trimmed` (opened, trimmed, closed),
//  `written` (`trimmed` reopened, 30 fixes saved one a save, reopened again)
//  and `report.txt`; compare their tables with sqlite3. Nothing from a
//  store is printed but counts and sizes.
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

    func testTrimOnCopiesOfRealStores() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let sources = environment["BODEGAS_REAL_STORE"],
              let outPath = environment["BODEGAS_REAL_STORE_OUT"] else {
            throw XCTSkip("set TEST_RUNNER_BODEGAS_REAL_STORE and TEST_RUNNER_BODEGAS_REAL_STORE_OUT to run")
        }
        // Several stores: folders joined with ":", each to its own out folder.
        for (index, sourcePath) in sources.split(separator: ":").map(String.init).enumerated() {
            let folder = URL(fileURLWithPath: sourcePath)
            let out = URL(fileURLWithPath: outPath).appending(path: "\(index + 1)-\(folder.lastPathComponent)")
            XCTAssertFalse(out.path.hasPrefix(folder.path), "the out folder is not the source")
            try await trimCopies(of: folder.appending(path: "default.store"), into: out)
        }
    }

    /// Copies `trimmed` to `written`, then saves 30 fixes there in the
    /// recorder's pattern, one a save on the main context (Core Data's
    /// post-save maintenance hands back free pages after each), and checks
    /// every fix is kept: the file after 6 and after 30.
    private static func write(from trimmed: URL, into written: URL) throws -> [String] {
        let fixes = StoreFileStats(trimmed).fixes
        try StoreFileStats.copyStore(trimmed, to: written)
        var (report, saved) = ([String](), 0)
        for batch in [6, 24] {
            do {
                let container = try open(written)
                for _ in 0 ..< batch {
                    saved += 1
                    let recordedAt = Date().addingTimeInterval(Double(saved))
                    container.mainContext.insert(WalkedPoint(latitude: 0, longitude: 0, recordedAt: recordedAt))
                    try container.mainContext.save()
                }
            }
            report.append("written, \(saved) single-fix saves, closed: \(StoreFileStats(written, integrity: true))")
        }
        let container = try open(written)
        let count = try ModelContext(container).fetchCount(FetchDescriptor<WalkedPoint>())
        XCTAssertEqual(count, fixes + saved, "every fix kept, and the new ones saved")
        return report
    }

    private func trimCopies(of source: URL, into out: URL) async throws {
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
            let run = await trim.value
            report.append("trim \(clock.now - opened): \(run.batches) batches, longest \(run.longest)")
            let open = "file \(StoreFileStats.megabytes(StoreFileStats.size(trimmed.path))) + wal "
                + StoreFileStats.megabytes(StoreFileStats.size(trimmed.path + "-wal"))
            report.append("trimmed, still open: \(open)")
            let cutoff = now.addingTimeInterval(-WalkStoreHistory.window)
            let left = try ModelContext(container).fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())
            XCTAssertTrue(left.allSatisfy { $0.timestamp >= cutoff }, "no history older than the window")
            report.append("history left: \(left.count) transactions, all within \(Int(WalkStoreHistory.window)) s")
        }
        report.append("trimmed, closed: \(StoreFileStats(trimmed, integrity: true))")
        report += try Self.write(from: trimmed, into: out.appending(path: "written").appending(path: "default.store"))

        let text = report.joined(separator: "\n")
        print(text)
        try text.write(to: out.appending(path: "report.txt"), atomically: true, encoding: .utf8)
        XCTContext.runActivity(named: text) { _ in }
    }
}
