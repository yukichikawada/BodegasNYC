import Foundation
import Synchronization

/// Where recap videos live (#221 eng E11): `tmp/Recap/<uuid>/<name>.mp4`,
/// one directory per video. No file exists before Share Video is tapped. A
/// cancelled share deletes its directory at once; a completed share leaves
/// it for the destination, which may read the file late (as
/// `WalkHistoryTransfer.discard` notes for history files), and the next
/// sweep removes it. The sweep runs at launch and before each render, and
/// keeps a directory whose share sheet is still up.
nonisolated enum WalkRecapVideoFiles {
    static let defaultRoot = URL.temporaryDirectory.appending(path: "Recap", directoryHint: .isDirectory)

    /// Directories whose share sheet is up, app-wide (a second window's
    /// sweep must not take a file another window is offering).
    private static let live = Mutex<Set<String>>([])

    /// A new, empty directory for one video under `root`, and the file's
    /// URL in it: "Walks, October 2026.mp4" (design DS8).
    static func makeFile(named name: String, in root: URL = defaultRoot) throws -> URL {
        let directory = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: name + ".mp4", directoryHint: .notDirectory)
    }

    /// The share sheet is up with `file`: no sweep removes it.
    static func markLive(_ file: URL) {
        let path = key(file)
        live.withLock { _ = $0.insert(path) }
    }

    /// The share sheet closed: the next sweep may remove `file`.
    static func markDone(_ file: URL) {
        let path = key(file)
        live.withLock { _ = $0.remove(path) }
    }

    /// Deletes `file`'s directory now (a cancelled share, a cancelled or
    /// failed render).
    static func discard(_ file: URL) {
        markDone(file)
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    /// Removes every video directory under `root` except those whose share
    /// sheet is up.
    static func sweep(_ root: URL = defaultRoot) {
        let manager = FileManager.default
        guard let children = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        let keep = live.withLock { $0 }
        for child in children where !keep.contains(child.resolvingSymlinksInPath().path) {
            try? manager.removeItem(at: child)
        }
    }

    private static func key(_ file: URL) -> String {
        file.deletingLastPathComponent().resolvingSymlinksInPath().path
    }
}
