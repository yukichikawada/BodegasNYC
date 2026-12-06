//
//  RegionInsertCostTests.swift
//  BodegasNYCTests
//
//  #251 eng A7, PR B's first task: is SwiftData's insert cost for the
//  region tables (each with a `#Unique` key) per save, or does it grow with
//  the rows already in the table? #255 measured one save inserting N rows
//  at about N squared (4,500 rows 0.6 s, 20,000 rows 10 s, 80,000 rows
//  152 s on the simulator). Here rows go in as a chunked rebuild writes
//  them: saves of 2,000 inserts into an on-disk store (as the app's is)
//  whose table grows to 200,000 rows, timed per chunk, with the process's
//  peak footprint; and the 40,000-row case of spec AC 14, chunked, against
//  its 15 s bar.
//
//  Like the other performance tests, Debug runs skip unless opted in
//  (`TEST_RUNNER_BODEGAS_PERF_TESTS=1`, or
//  `TEST_RUNNER_BODEGAS_INSERT_COST_TESTS=1` for these alone).
//
//  protects=the chunked rebuild's premise (A7): a 2,000-insert save costs
//  about the same whatever the table already holds, so 40,000 rows save in
//  under 15 s and 200,000 in a time linear in the rows.
//  fails_when=the 40,000-row chunked write passes 15 s, or the last 2,000-row
//  chunk into a 198,000-row table costs more than 10 times the first.
//  no_claim=device timings; rows are made up (ids and days in order, as a
//  rebuild's dictionaries are not); the save is SwiftData's own code, so
//  Debug and Release differ little here.
//

import SwiftData
import XCTest

@testable import BodegasNYC

@MainActor
final class RegionInsertCostTests: XCTestCase {
    private func skipUnlessMeasurable() throws {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(
            environment["BODEGAS_PERF_TESTS"] == "1" || environment["BODEGAS_INSERT_COST_TESTS"] == "1",
            "Debug build: set TEST_RUNNER_BODEGAS_PERF_TESTS=1 (or _INSERT_COST_TESTS=1, these alone) to measure"
        )
        #endif
    }

    /// Runs `body` on a fresh on-disk store, deleted once the container is released.
    private static func withOnDiskContainer<T>(_ body: (ModelContainer) throws -> T) throws -> T {
        let directory = URL.temporaryDirectory.appending(path: "RegionInsertCost-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        return try {
            let container = try ModelContainer(
                for: Schema(StreetsWalkedSchema.models),
                configurations: ModelConfiguration(url: directory.appending(path: "walks.store"))
            )
            return try body(container)
        }()
    }

    /// Day-block row `index` of a made-up history: 600 blocks a day.
    private static func dayBlock(_ index: Int, mode: TravelMode) -> RegionDayBlock {
        RegionDayBlock(
            region: 2,
            mode: mode,
            day: WalkedDayKey(value: 20_000 + index / 600),
            physicalID: UInt32(100_000_000 + index % 600 * 7 + index / 600 % 7),
            mask: 0x3FF
        )
    }

    /// Chunks of 2,000 `RegionDayBlock` inserts, one save each, until the
    /// table holds 200,000 rows; each chunk timed. With `freshContext`, each
    /// chunk saves from a context of its own (nothing stays registered).
    private func growTable(freshContext: Bool) throws -> (chunks: [Duration], peak: Int) {
        try Self.withOnDiskContainer { container in try Self.growTable(container, freshContext: freshContext) }
    }

    private static func growTable(_ container: ModelContainer, freshContext: Bool) throws -> (chunks: [Duration], peak: Int) {
        let clock = ContinuousClock()
        let meter = PeakFootprint()
        var shared = WalkedBlockStore.makeContext(container)
        var chunks: [Duration] = []
        let chunk = 2_000
        for start in stride(from: 0, to: 200_000, by: chunk) {
            if freshContext { shared = WalkedBlockStore.makeContext(container) }
            let began = clock.now
            for index in start ..< start + chunk {
                shared.insert(dayBlock(index, mode: .driving))
            }
            try shared.save()
            chunks.append(clock.now - began)
        }
        let peak = meter.stop()
        let count = try WalkedBlockStore.makeContext(container).fetchCount(FetchDescriptor<RegionDayBlock>())
        XCTAssertEqual(count, 200_000)
        return (chunks, peak)
    }

    func testChunkCostAgainstTableSize() throws {
        try skipUnlessMeasurable()
        for fresh in [true, false] {
            let (chunks, peak) = try growTable(freshContext: fresh)
            let total = chunks.reduce(Duration.zero, +)
            let marks = [0, 25, 50, 75, 99].map { "\($0 * 2_000) rows: \(chunks[$0])" }.joined(separator: "; ")
            print("INSERT COST fresh context=\(fresh): chunk of 2,000 at \(marks); total \(total); peak +\(peak / 1_000_000) MB")
            let firstFive = chunks.prefix(5).reduce(Duration.zero, +) / 5
            let lastFive = chunks.suffix(5).reduce(Duration.zero, +) / 5
            XCTAssertLessThan(lastFive, firstFive * 10, "chunk cost grows with the table (fresh context \(fresh))")
        }
    }

    /// AC 14's size: 40,000 rows of the three row tables (10,000 blocks,
    /// 29,000 day blocks, 1,000 days, both modes), chunked by 2,000 inserts
    /// from one context, as `WalkedBlockStore` writes a rebuild.
    func testFortyThousandRowsChunked() throws {
        try skipUnlessMeasurable()
        try Self.withOnDiskContainer { container in try Self.writeFortyThousand(container) }
    }

    private static func writeFortyThousand(_ container: ModelContainer) throws {
        let context = WalkedBlockStore.makeContext(container)
        let clock = ContinuousClock()
        let meter = PeakFootprint()
        let began = clock.now
        var pending = 0
        func inserted() throws {
            pending += 1
            if pending == 2_000 {
                try context.save()
                pending = 0
            }
        }
        for index in 0 ..< 10_000 {
            let mode: TravelMode = index % 2 == 0 ? .walking : .driving
            context.insert(RegionBlock(region: 2, mode: mode, physicalID: UInt32(100_000_000 + index / 2), mask: 0x3FF))
            try inserted()
        }
        for index in 0 ..< 29_000 {
            context.insert(dayBlock(index, mode: index % 2 == 0 ? .walking : .driving))
            try inserted()
        }
        for index in 0 ..< 1_000 {
            let mode: TravelMode = index % 2 == 0 ? .walking : .driving
            context.insert(RegionDay(region: 2, mode: mode, day: WalkedDayKey(value: 20_000 + index / 2), meters: 1))
            try inserted()
        }
        try context.save()
        let elapsed = clock.now - began
        let peak = meter.stop()
        print("INSERT COST 40,000 rows chunked by 2,000: \(elapsed); peak +\(peak / 1_000_000) MB")
        XCTAssertLessThan(elapsed, .seconds(15))
    }
}
