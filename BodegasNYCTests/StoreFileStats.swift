//
//  StoreFileStats.swift
//  BodegasNYCTests
//
//  #274's measurements: a store file's size on disk and what SQLite says
//  about it (pages, free pages, change log rows, integrity), read with a
//  read-only connection. Only for a file whose container is gone: a second
//  connection never touches a store Core Data has open.
//

import Foundation
import SQLite3

struct StoreFileStats: CustomStringConvertible {
    var mainBytes = 0
    var walBytes = 0
    var pages = 0
    var freePages = 0
    var transactions = 0
    var changes = 0
    var fixes = 0
    var check = "-"

    /// - Parameter integrity: run `PRAGMA integrity_check` (slow on a large
    ///   file) instead of `quick_check`.
    init(_ url: URL, integrity: Bool = false) {
        mainBytes = Self.size(url.path)
        walBytes = Self.size(url.path + "-wal")
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            check = "open failed"
            sqlite3_close(database)
            return
        }
        defer { sqlite3_close(database) }
        pages = Int(Self.text(database, "PRAGMA page_count")) ?? -1
        freePages = Int(Self.text(database, "PRAGMA freelist_count")) ?? -1
        transactions = Int(Self.text(database, "SELECT count(*) FROM ATRANSACTION")) ?? -1
        changes = Int(Self.text(database, "SELECT count(*) FROM ACHANGE")) ?? -1
        fixes = Int(Self.text(database, "SELECT count(*) FROM ZWALKEDPOINT")) ?? -1
        check = Self.text(database, integrity ? "PRAGMA integrity_check" : "PRAGMA quick_check")
    }

    var description: String {
        "file \(Self.megabytes(mainBytes)) + wal \(Self.megabytes(walBytes)); \(pages) pages, \(freePages) free; "
            + "\(fixes) fixes; change log \(transactions) transactions, \(changes) changes; check \(check)"
    }

    static func megabytes(_ bytes: Int) -> String { String(format: "%.2f MB", Double(bytes) / 1_000_000) }

    static func size(_ path: String) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int) ?? 0
    }

    /// The first column of the first row, as text.
    private static func text(_ database: OpaquePointer?, _ sql: String) -> String {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return "error" }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW, let value = sqlite3_column_text(statement, 0) else {
            return "none"
        }
        return String(cString: value)
    }

    /// Copies a store and its `-wal` and `-shm` (those that exist) from
    /// `source` to `destination`, replacing what is there.
    static func copyStore(_ source: URL, to destination: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        for suffix in ["", "-wal", "-shm"] {
            let from = URL(fileURLWithPath: source.path + suffix)
            let target = URL(fileURLWithPath: destination.path + suffix)
            try? manager.removeItem(at: target)
            guard manager.fileExists(atPath: from.path) else { continue }
            try manager.copyItem(at: from, to: target)
            // Writable even when the source is not.
            try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target.path)
        }
    }
}
