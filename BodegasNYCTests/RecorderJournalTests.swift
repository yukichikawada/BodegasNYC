//
//  RecorderJournalTests.swift
//  BodegasNYCTests
//
//  The journal's files (#317): the line format, one file per UTC day, what is
//  kept, Clear History, and a folder that cannot be written. Each test has a
//  real folder of its own; dates are passed in, so nothing waits. File
//  protection before the first unlock is not enforced by a simulator and is
//  not tested (eng E10).
//

import CoreLocation
import Foundation
import Testing

@testable import BodegasNYC

/// A journal folder that does not exist yet, in a parent deleted by `remove()`.
struct JournalFolder {
    let parent = URL.temporaryDirectory.appending(path: "journal-test-\(UUID().uuidString)", directoryHint: .isDirectory)
    var url: URL { parent.appending(path: RecorderJournal.folderName, directoryHint: .isDirectory) }

    init() throws {
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    }

    var exists: Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    /// The names in the folder, in order.
    func names() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false)).sorted()
    }

    func text(of name: String) throws -> String {
        try String(contentsOf: url.appending(path: name), encoding: .utf8)
    }

    /// Every whole line, oldest day first; none without a folder.
    func lines() throws -> [String] {
        guard exists else { return [] }
        return try names().flatMap { try text(of: $0).split(separator: "\n").map(String.init) }
    }

    func bytes() throws -> Int {
        try names().reduce(0) { try $0 + Data(contentsOf: url.appending(path: $1)).count }
    }

    /// Puts a day's file there as an earlier process would have left it.
    func write(_ text: String, day: String) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url.appending(path: "\(day).log"))
    }

    func remove() { try? FileManager.default.removeItem(at: parent) }
}

@Suite
struct RecorderJournalTests {
    private typealias Event = RecorderJournal.Event

    /// 2026-12-25T01:47:33Z.
    private static let now = Date(timeIntervalSince1970: 1_798_163_253)
    private static let day: TimeInterval = 86_400

    private static func dayName(_ daysAgo: Int) -> String {
        now.addingTimeInterval(-Double(daysAgo) * day).formatted(.iso8601.year().month().day())
    }

    /// `bytes` of numbered 64-byte lines, oldest first.
    private static func filler(bytes: Int) -> String {
        (0 ..< bytes / 64).map { String(format: "%07d ", $0) + String(repeating: "x", count: 55) + "\n" }.joined()
    }

    private struct Unnamed: Error {}

    // MARK: Format

    /// protects=the format `docs/RECORDER_JOURNAL.md` documents, for every event: the UTC head, the run and each
    /// key; fails_when=a key is renamed, dropped or reordered, a time is local, or a type's name with spaces in it
    /// splits its value; no_claim=when each event is written (`WalkRecorderJournalTests`).
    @Test func everyEventRendersAsDocumented() {
        var counts = RecorderTally.Counts(
            delivered: 10, located: 9, kept: 3, inaccurate: 2, stale: 1, close: 2, unsaved: 1, fast: 4,
            largestAccuracy: 80, largestAge: 45
        )
        let full = Event.minute(.init(counts: counts, seconds: 61, isPartial: false))
        counts = .init()
        let empty = Event.minute(.init(counts: counts, seconds: 12, isPartial: true))
        let launch = RecorderJournal.Launch(isBackground: true, build: 11, osMajor: 26, osMinor: 5)
        let expected: [(Event, String)] = [
            (.launch(launch), "launch bg=1 enabled=1 build=11 os=26.5"),
            (.start(.activation), "start why=activation"),
            (.stop(.notAlways), "stop why=notAlways"),
            (.stationary(true), "stationary value=1"),
            (.diagnostics([.locationUnavailable, .insufficientlyInUse]),
             "diagnostics flags=insufficientlyInUse,locationUnavailable"),
            (.diagnostics([]), "diagnostics flags=none"),
            (.problem(.needsAlways), "problem value=needsAlways"),
            (.problem(nil), "problem value=none"),
            (.streamEnded, "streamEnded"),
            (.threw(.init(URLError(.timedOut))), "threw type=Foundation.URLError code=-1001"),
            (.scene(.background), "scene value=background"),
            (.memoryWarning, "memoryWarning"),
            (.terminate, "terminate"),
            (full, "minute secs=61 delivered=10 located=9 kept=3 inaccurate=2 stale=1 close=2 unsaved=1 fast=4"
                + " accMax=80 ageMax=45"),
            (empty, "minute secs=12 delivered=0 located=0 kept=0 inaccurate=0 stale=0 close=0 unsaved=0 fast=0 partial=1")
        ]
        for (event, text) in expected {
            #expect(RecorderJournal.line(for: event, at: Self.now, run: 13) == "2026-12-25T01:47:33Z run=13 \(text)")
        }
        let unnamed = RecorderJournal.line(for: .saveFailed(.init(Unnamed())), at: Self.now, run: 13)
        #expect(unnamed.split(separator: " ").count == 5, "\(unnamed)")
        #expect(unnamed.hasSuffix(" code=1"))
    }

    /// protects=an error's type and code in the journal are the ones telemetry reports (eng E9a), its message is not
    /// there, and where telemetry has no code (a Core Location error) the journal has the `NSError` one while
    /// telemetry's report still has none; fails_when=a second sanitiser drifts from telemetry's, the text of an error
    /// is written, a Core Location error reads without its code, or the fallback leaks into telemetry; no_claim=which
    /// errors SwiftData and Core Location throw.
    @Test @MainActor func errorsAreNamedAsTelemetryNamesThem() throws {
        struct Loud: LocalizedError { var errorDescription: String? { "at 40.7505, -73.9934" } }
        let denied = NSError(domain: kCLErrorDomain, code: 1, userInfo: [NSLocalizedDescriptionKey: "at 40.7505"])
        let codes: [(any Error, telemetry: String?, journal: String)] = [
            (URLError(.cannotFindHost), "-1003", "-1003"), (Loud(), nil, "1"), (denied, nil, "1")
        ]
        for (error, telemetryCode, journalCode) in codes {
            let report = try #require(Telemetry.report(for: error, context: "test"))
            let name = RecorderJournal.ErrorName(error)
            #expect(name.type == report.errorType && report.code == telemetryCode)
            let line = RecorderJournal.line(for: .threw(name), at: Self.now, run: 1)
            #expect(line.hasSuffix(" code=\(journalCode)") && !line.contains("40.75"), "\(line)")
        }
    }

    // MARK: Files

    /// protects=making a journal touches no file (eng E7), the first line makes the folder, excluded from backup,
    /// lines land in the order they were handed over, each UTC day in its own file, and the next process adds to the
    /// day's file under its own run; fails_when=the folder is made at launch, a line goes to the wrong day or out of
    /// order, or a relaunch replaces the day; no_claim=that iOS honours the backup flag.
    @Test func eachDayHasItsFileAndRunsShareIt() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        let beforeMidnight = Self.now.addingTimeInterval(22 * 3_600 + 12 * 60) // 23:59:33
        let first = RecorderJournal(folder: folder.url, run: 7)
        await first.settle()
        #expect(!folder.exists)

        for flag in [true, false, true] { first.log(.stationary(flag), at: beforeMidnight) }
        first.log(.streamEnded, at: beforeMidnight.addingTimeInterval(60))
        await first.settle()
        let second = RecorderJournal(folder: folder.url, run: 8)
        second.log(.start(.launch), at: beforeMidnight.addingTimeInterval(120))
        await second.settle()

        #expect(try folder.names() == ["2026-12-25.log", "2026-12-26.log"])
        #expect(try folder.text(of: "2026-12-25.log") == """
        2026-12-25T23:59:33Z run=7 stationary value=1
        2026-12-25T23:59:33Z run=7 stationary value=0
        2026-12-25T23:59:33Z run=7 stationary value=1

        """)
        #expect(try folder.text(of: "2026-12-26.log") == """
        2026-12-26T00:00:33Z run=7 streamEnded
        2026-12-26T00:01:33Z run=8 start why=launch

        """)
        #expect(try folder.url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    // MARK: Retention

    /// protects=AC 8's 14 days: of 20 consecutive days the 14 newest stay after a process's first line, chosen by
    /// name though every file was written just now, and a new UTC day drops one more; fails_when=file dates decide,
    /// the count is off by one, or only a launch prunes; no_claim=none beyond protects.
    @Test func fourteenDaysAreKeptByName() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        for daysAgo in 0 ..< 20 { try folder.write("old\n", day: Self.dayName(daysAgo)) }
        let journal = RecorderJournal(folder: folder.url, run: 1)

        journal.log(.streamEnded, at: Self.now)
        await journal.settle()
        #expect(try folder.names() == (0 ..< 14).reversed().map { "\(Self.dayName($0)).log" })

        journal.log(.streamEnded, at: Self.now.addingTimeInterval(Self.day))
        await journal.settle()
        #expect(try folder.names() == (-1 ..< 13).reversed().map { "\(Self.dayName($0)).log" })
    }

    /// protects=a journal nobody adds to still ages out: pruning keeps the 14 newest days and writes nothing, the
    /// folder goes with its last day, and without a folder none is made; fails_when=turning recording off keeps its
    /// lines for good (the privacy policy says up to 14 days), or a prune leaves or makes an empty folder;
    /// no_claim=an app that is never opened again.
    @Test func pruningAgesOutAJournalNobodyWrites() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        let journal = RecorderJournal(folder: folder.url, run: 1)
        journal.prune(at: Self.now)
        await journal.settle()
        #expect(!folder.exists)

        for daysAgo in 10 ..< 20 { try folder.write("old\n", day: Self.dayName(daysAgo)) }
        journal.prune(at: Self.now)
        await journal.settle()
        #expect(try folder.names() == (10 ..< 14).reversed().map { "\(Self.dayName($0)).log" })
        #expect(try folder.lines() == Array(repeating: "old", count: 4))

        journal.prune(at: Self.now.addingTimeInterval(4 * Self.day))
        await journal.settle()
        #expect(!folder.exists)
    }

    /// protects=AC 8's cap: 3 MB inside the 14 days loses its oldest days, no more of them than it must, until the
    /// folder is at most 2,097,152 bytes; fails_when=the cap ignores earlier days, deletes the newest first, or
    /// deletes everything; no_claim=none beyond protects.
    @Test func theOldestDaysGoWhenTheFolderIsFull() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        for daysAgo in 0 ..< 6 { try folder.write(Self.filler(bytes: 524_288), day: Self.dayName(daysAgo)) }
        let journal = RecorderJournal(folder: folder.url, run: 1)

        journal.log(.streamEnded, at: Self.now)
        await journal.settle()

        #expect(try folder.names() == (0 ..< 3).reversed().map { "\(Self.dayName($0)).log" })
        #expect(try folder.bytes() <= RecorderJournal.maximumBytes)
        #expect(try folder.lines().last?.hasSuffix("run=1 streamEnded") == true)
    }

    /// protects=eng O3: a single day of 3 MB keeps its newest half, in whole lines, and goes on recording, and a
    /// storm that fills the day again (30,000 more lines) stays under the cap with its last line there, the size
    /// being tracked rather than read back (eng E6); fails_when=the journal goes silent for the day, keeps the
    /// oldest half, cuts a line in two, or loses count of its size; no_claim=how long a real day is.
    @Test func aStormOfEventsKeepsTheNewestHalfOfTheDay() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        try folder.write(Self.filler(bytes: 3 * 1_048_576), day: Self.dayName(0))
        let journal = RecorderJournal(folder: folder.url, run: 1)

        journal.log(.streamEnded, at: Self.now)
        await journal.settle()
        var lines = try folder.lines()
        #expect(try folder.bytes() <= RecorderJournal.maximumBytes)
        #expect(lines.count > 24_000 && lines.dropLast().allSatisfy { $0.utf8.count == 63 })
        #expect(lines.dropLast().last?.hasPrefix("0049151 ") == true)
        #expect(lines.last?.hasSuffix("run=1 streamEnded") == true)

        for index in 0 ..< 30_000 { journal.log(.stationary(index.isMultiple(of: 2)), at: Self.now) }
        journal.log(.terminate, at: Self.now)
        await journal.settle()
        lines = try folder.lines()
        #expect(try folder.bytes() <= RecorderJournal.maximumBytes)
        #expect(lines.last == "2026-12-25T01:47:33Z run=1 terminate")
        #expect(lines.dropLast().suffix(20_000).allSatisfy { $0.contains(" run=1 stationary value=") })
    }

    // MARK: Clear and failure

    /// protects=AC 9 and eng E5: a clear deletes the folder with every line handed over before it, and a line
    /// handed over after it starts a new file that is really there; fails_when=the folder stays, an earlier line
    /// comes back, or the next line goes to the deleted file still open; no_claim=who calls it
    /// (`WalkRecorderJournalTests`).
    @Test func aLineAfterAClearStartsANewFolder() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        try folder.write("old\n", day: Self.dayName(1))
        let journal = RecorderJournal(folder: folder.url, run: 1)
        for _ in 0 ..< 100 { journal.log(.memoryWarning, at: Self.now) }

        await journal.clear()
        #expect(!folder.exists)

        journal.log(.streamEnded, at: Self.now)
        await journal.settle()
        #expect(try folder.lines() == ["2026-12-25T01:47:33Z run=1 streamEnded"])
        #expect(try folder.names() == ["2026-12-25.log"])
    }

    /// protects=a folder that cannot be made loses its lines and nothing else: later calls return, a clear returns,
    /// and once the obstacle is gone the next line is written; fails_when=a failure traps, hangs the queue, or ends
    /// the journal for good; no_claim=a full disk or a locked phone, for which a file in the folder's place stands in.
    @Test func aFolderThatCannotBeWrittenLosesOnlyItsLines() async throws {
        let folder = try JournalFolder()
        defer { folder.remove() }
        try Data("in the way".utf8).write(to: folder.parent.appending(path: RecorderJournal.folderName))
        let journal = RecorderJournal(folder: folder.url, run: 1)

        journal.log(.streamEnded, at: Self.now)
        journal.log(.memoryWarning, at: Self.now)
        await journal.settle()
        let obstacle = try String(contentsOf: folder.parent.appending(path: RecorderJournal.folderName), encoding: .utf8)
        #expect(obstacle == "in the way")

        try FileManager.default.removeItem(at: folder.parent.appending(path: RecorderJournal.folderName))
        journal.log(.terminate, at: Self.now)
        await journal.settle()
        #expect(try folder.lines() == ["2026-12-25T01:47:33Z run=1 terminate"])
    }
}
