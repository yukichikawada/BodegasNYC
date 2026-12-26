import Foundation

/// The recorder's own technical log (#317, `docs/RECORDER_JOURNAL.md`): one
/// text file per UTC day in `recorder-journal`, beside the walk store, so a
/// thin stretch in a drive can be read back to its cause. It holds times,
/// counts and fixed names, never a position: `Event` has no payload that
/// could carry one (eng E3). Nothing in the app reads it and nothing sends it.
///
/// `log(_:at:)` hands a line over without waiting; one task writes them in
/// the order they came. Every failure is swallowed: the line is lost, and
/// recording never knows. The actor owns the open file and closes it on a new
/// day and on `clear()`, so no line lands in a deleted file (eng E5).
actor RecorderJournal {
    nonisolated static let folderName = "recorder-journal"
    nonisolated static let runDefaultsKey = "recorderJournal.run"
    /// Today and the 13 days before it.
    nonisolated static let keptDays = 14
    /// The folder never holds more: 2 MB.
    nonisolated static let maximumBytes = 2_097_152

    private enum Command: Sendable {
        case write(Event, Date)
        case prune(Date)
        case clear(CheckedContinuation<Void, Never>)
        case settle(CheckedContinuation<Void, Never>)
    }

    private struct OpenFile {
        let day: String
        let handle: FileHandle
    }

    nonisolated let folder: URL
    /// This process's number, on every line.
    nonisolated let run: Int
    private nonisolated let commands: AsyncStream<Command>.Continuation
    private var file: OpenFile?
    /// Bytes per day file, listed once and then kept in step with each write
    /// (eng E6). `nil` before the first line, and after a clear or a failure,
    /// so the next line lists the folder again.
    private var sizes: [String: Int]?

    /// Touches no file (eng E7): the folder is made by the first line.
    init(folder: URL, run: Int) {
        self.folder = folder
        self.run = run
        let (stream, commands) = AsyncStream.makeStream(of: Command.self)
        self.commands = commands
        Task.detached { [weak self] in
            for await command in stream { await self?.perform(command) }
        }
    }

    deinit { commands.finish() }

    /// Hands one line over and returns at once.
    nonisolated func log(_ event: Event, at date: Date) {
        commands.yield(.write(event, date))
    }

    /// Deletes the days too old at `date` and writes nothing: for a journal
    /// nobody is adding to, whose lines would otherwise never age out.
    nonisolated func prune(at date: Date) {
        commands.yield(.prune(date))
    }

    /// Deletes the folder. Runs in the lines' own queue, joined before this
    /// first suspends: a line handed over earlier goes with the folder, one
    /// handed over later starts a new one.
    nonisolated(nonsending) func clear() async {
        await withCheckedContinuation { commands.yield(.clear($0)) }
    }

    /// Returns once every line handed over so far is written, for tests.
    nonisolated(nonsending) func settle() async {
        await withCheckedContinuation { commands.yield(.settle($0)) }
    }

    private func perform(_ command: Command) {
        switch command {
        case .write(let event, let date):
            do {
                try append(event, at: date)
            } catch {
                closeFile()
                sizes = nil
            }
        case .prune(let date):
            closeFile()
            sizes = nil
            try? deleteOldDays(at: date)
        case .clear(let done):
            closeFile()
            sizes = nil
            try? FileManager.default.removeItem(at: folder)
            done.resume()
        case .settle(let done):
            done.resume()
        }
    }

    // MARK: Writing

    private func append(_ event: Event, at date: Date) throws {
        let day = Self.day(of: date)
        let handle = try openFile(for: day, at: date)
        let line = Data((Self.line(for: event, at: date, run: run) + "\n").utf8)
        try makeRoom(for: line.count, today: day, in: handle)
        let size = sizes?[day] ?? 0
        do {
            try handle.write(contentsOf: line)
        } catch {
            // A full disk can take half a line; the next one must not join it.
            try? handle.truncate(atOffset: UInt64(size))
            throw error
        }
        sizes?[day] = size + line.count
    }

    /// The day's open file; the first line of a day, or of a process, makes
    /// the folder and the file and deletes the days that are too old.
    private func openFile(for day: String, at date: Date) throws -> FileHandle {
        if let file, file.day == day { return file.handle }
        closeFile()
        try makeFolder()
        var sizes = try self.sizes ?? listSizes()
        for old in Self.oldDays(in: sizes, at: date) {
            try FileManager.default.removeItem(at: url(for: old))
            sizes[old] = nil
        }
        let url = url(for: day)
        if sizes[day] == nil {
            // Written while the phone is locked, so not `.complete`.
            let isCreated = FileManager.default.createFile(
                atPath: url.path(percentEncoded: false),
                contents: nil,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
            guard isCreated else { throw CocoaError(.fileWriteUnknown) }
        }
        let handle = try FileHandle(forUpdating: url)
        sizes[day] = Int(try handle.seekToEnd())
        self.sizes = sizes
        file = OpenFile(day: day, handle: handle)
        return handle
    }

    private func closeFile() {
        try? file?.handle.close()
        file = nil
    }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(values)
    }

    // MARK: Retention

    private static func oldDays(in sizes: [String: Int], at date: Date) -> [String] {
        let oldestKept = day(of: date.addingTimeInterval(-Double(keptDays - 1) * 86_400))
        return sizes.keys.filter { $0 < oldestKept }
    }

    /// The folder goes with its last day; without a folder this throws and
    /// makes none.
    private func deleteOldDays(at date: Date) throws {
        let sizes = try listSizes()
        let old = Self.oldDays(in: sizes, at: date)
        for day in old { try FileManager.default.removeItem(at: url(for: day)) }
        if old.count == sizes.count { try FileManager.default.removeItem(at: folder) }
    }

    /// Deletes the oldest days until `count` more bytes fit; with only today
    /// left, today keeps its newest half, so a storm of events never silences
    /// the rest of the day (eng O3).
    private func makeRoom(for count: Int, today: String, in handle: FileHandle) throws {
        while let sizes, sizes.values.reduce(count, +) > Self.maximumBytes {
            if let oldest = sizes.keys.filter({ $0 != today }).min() {
                try FileManager.default.removeItem(at: url(for: oldest))
                self.sizes?[oldest] = nil
            } else {
                self.sizes?[today] = try keepNewestHalf(of: handle)
            }
        }
    }

    /// Whole lines only. Returns the bytes kept. Rewritten in place: no
    /// second file to leave behind if the process dies here.
    private func keepNewestHalf(of handle: FileHandle) throws -> Int {
        try handle.seek(toOffset: 0)
        let bytes = try handle.readToEnd() ?? Data()
        let half = bytes.suffix(bytes.count / 2)
        let lineEnd = half.firstIndex(of: UInt8(ascii: "\n")) ?? half.endIndex - 1
        let kept = Data(half[(lineEnd + 1)...])
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: kept)
        try handle.truncate(atOffset: UInt64(kept.count))
        return kept.count
    }

    private func listSizes() throws -> [String: Int] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        var sizes: [String: Int] = [:]
        for file in files {
            guard let day = Self.day(ofFile: file) else { continue }
            sizes[day] = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        }
        return sizes
    }

    private func url(for day: String) -> URL {
        folder.appending(path: "\(day).log", directoryHint: .notDirectory)
    }

    /// "2026-12-25", in UTC. Days compare as their names do.
    private static func day(of date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }

    /// The day in a day file's name (never the file's own dates), `nil` for
    /// any other file.
    private static func day(ofFile url: URL) -> String? {
        let name = url.lastPathComponent
        guard let match = name.wholeMatch(of: /(\d{4}-\d{2}-\d{2})\.log/) else { return nil }
        return String(match.output.1)
    }
}

// MARK: - Events

nonisolated extension RecorderJournal {
    enum StartReason: String, Sendable { case start, launch, activation, rebuild }
    enum StopReason: String, Sendable { case stop, notAlways, rebuild }
    enum ScenePhase: String, Sendable { case active, background }

    struct Launch: Sendable, Equatable {
        var isBackground: Bool
        var build: Int
        var osMajor: Int
        var osMinor: Int
    }

    /// An error's type and machine code, from telemetry's own sanitising (eng
    /// E9a), never its message. Where telemetry has no code (Core Location,
    /// SwiftData) it is the `NSError` one, a bare integer; telemetry's reports
    /// stay without it. Made only from an error, so it cannot carry any other
    /// text.
    struct ErrorName: Sendable, Equatable {
        let type: String
        let code: String

        init(_ error: any Error) {
            type = Telemetry.typeName(of: error)
            code = Telemetry.code(of: error) ?? String((error as NSError).code)
        }
    }

    /// What the journal can say. Payloads are integers, booleans and fixed
    /// names: no floating point, so no caller can pass a coordinate (eng E3).
    enum Event: Sendable, Equatable {
        case launch(Launch)
        case start(StartReason)
        case stop(StopReason)
        case stationary(Bool)
        case diagnostics(Set<WalkUpdate.Diagnostic>)
        case problem(RecorderProblem?)
        case streamEnded
        case threw(ErrorName)
        case saveFailed(ErrorName)
        case scene(ScenePhase)
        case memoryWarning
        case terminate
        case minute(RecorderTally.Minute)
    }

    /// One line, without its newline: "2026-12-25T01:47:33Z run=13 start why=launch".
    static func line(for event: Event, at date: Date, run: Int) -> String {
        "\(date.formatted(.iso8601)) run=\(run) \(event.text)"
    }
}

nonisolated private extension RecorderJournal.Event {
    var text: String {
        switch self {
        case .launch(let launch):
            // Written only with the recording intent on.
            "launch bg=\(launch.isBackground.digit) enabled=1 build=\(launch.build)"
                + " os=\(launch.osMajor).\(launch.osMinor)"
        case .start(let reason): "start why=\(reason.rawValue)"
        case .stop(let reason): "stop why=\(reason.rawValue)"
        case .stationary(let value): "stationary value=\(value.digit)"
        case .diagnostics(let flags):
            "diagnostics flags=\(flags.isEmpty ? "none" : flags.map(\.rawValue).sorted().joined(separator: ","))"
        case .problem(let problem): "problem value=\(problem.map { "\($0)" } ?? "none")"
        case .streamEnded: "streamEnded"
        case .threw(let error): "threw \(error.text)"
        case .saveFailed(let error): "saveFailed \(error.text)"
        case .scene(let phase): "scene value=\(phase.rawValue)"
        case .memoryWarning: "memoryWarning"
        case .terminate: "terminate"
        case .minute(let minute): "minute \(minute.text)"
        }
    }
}

nonisolated private extension RecorderJournal.ErrorName {
    var text: String { "type=\(Self.token(type)) code=\(Self.token(code))" }

    /// A private type's name has spaces in it, which would split the value.
    static func token(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: "_")
    }
}

nonisolated private extension RecorderTally.Minute {
    var text: String {
        var fields = [
            "secs=\(seconds)", "delivered=\(counts.delivered)", "located=\(counts.located)", "kept=\(counts.kept)",
            "inaccurate=\(counts.inaccurate)", "stale=\(counts.stale)", "close=\(counts.close)",
            "unsaved=\(counts.unsaved)", "fast=\(counts.fast)"
        ]
        if let accuracy = counts.largestAccuracy { fields.append("accMax=\(accuracy)") }
        if let age = counts.largestAge { fields.append("ageMax=\(age)") }
        if isPartial { fields.append("partial=1") }
        return fields.joined(separator: " ")
    }
}

nonisolated private extension Bool {
    var digit: Int { self ? 1 : 0 }
}
