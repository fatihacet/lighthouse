import Foundation
import SQLite3

/// Text clipboard history in SQLite. Copying the same text again moves it to the top instead of
/// adding a duplicate. All access goes through one serial queue, so it is safe from any thread.
public final class ClipboardStore {
    public struct Item: Equatable, Sendable {
        public let id: Int64
        public let text: String
        public let sourceBundleID: String?
        public let sourceName: String?
        public let date: Date
    }

    public enum StoreError: Error, CustomStringConvertible {
        case sqlite(String)
        public var description: String {
            switch self { case let .sqlite(message): return "SQLite: \(message)" }
        }
    }

    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "lighthouse.clipboard-store")
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// `path` is a file path, or ":memory:" for tests.
    public init(path: String) throws {
        if path != ":memory:" {
            try FileManager.default.createDirectory(
                at: URL(fileURLWithPath: path).deletingLastPathComponent(), withIntermediateDirectories: true
            )
        }
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open \(path)"
            sqlite3_close(db)
            throw StoreError.sqlite(message)
        }
        try execute("PRAGMA journal_mode=WAL")
        try execute("""
            CREATE TABLE IF NOT EXISTS items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                text TEXT NOT NULL UNIQUE,
                source_bundle_id TEXT,
                source_name TEXT,
                date REAL NOT NULL
            )
            """)
        try execute("CREATE INDEX IF NOT EXISTS items_date ON items(date DESC)")
    }

    deinit {
        sqlite3_close(db)
    }

    /// Adds `text`, or moves it to the top if it is already in the history.
    public func add(_ text: String, sourceBundleID: String?, sourceName: String?, date: Date = Date()) {
        queue.sync {
            run("""
                INSERT INTO items (text, source_bundle_id, source_name, date) VALUES (?, ?, ?, ?)
                ON CONFLICT(text) DO UPDATE SET
                    date = excluded.date,
                    source_bundle_id = excluded.source_bundle_id,
                    source_name = excluded.source_name
                """, [.text(text), .text(sourceBundleID), .text(sourceName), .real(date.timeIntervalSince1970)])
        }
    }

    /// Newest first. Every whitespace-separated word of `query` must appear in the text.
    public func items(matching query: String = "", limit: Int = 200) -> [Item] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        var sql = "SELECT id, text, source_bundle_id, source_name, date FROM items"
        var bindings: [Binding] = []
        if !words.isEmpty {
            sql += " WHERE " + words.map { _ in "text LIKE ? ESCAPE '\\'" }.joined(separator: " AND ")
            bindings = words.map { .text("%" + Self.escapeLike($0) + "%") }
        }
        sql += " ORDER BY date DESC LIMIT ?"
        bindings.append(.int(Int64(limit)))
        return queue.sync {
            var items: [Item] = []
            run(sql, bindings) { statement in
                items.append(Item(
                    id: sqlite3_column_int64(statement, 0),
                    text: Self.columnText(statement, 1) ?? "",
                    sourceBundleID: Self.columnText(statement, 2),
                    sourceName: Self.columnText(statement, 3),
                    date: Date(timeIntervalSince1970: sqlite3_column_double(statement, 4))
                ))
            }
            return items
        }
    }

    public func delete(id: Int64) {
        queue.sync { run("DELETE FROM items WHERE id = ?", [.int(id)]) }
    }

    public func deleteAll() {
        queue.sync { run("DELETE FROM items", []) }
    }

    /// Removes items last copied before `date`. Returns how many were removed.
    @discardableResult
    public func purge(olderThan date: Date) -> Int {
        queue.sync {
            run("DELETE FROM items WHERE date < ?", [.real(date.timeIntervalSince1970)])
            return Int(sqlite3_changes(db))
        }
    }

    /// Deletes items copied (or copied again) at or after `date`; returns how many.
    @discardableResult
    public func delete(since date: Date) -> Int {
        queue.sync {
            run("DELETE FROM items WHERE date >= ?", [.real(date.timeIntervalSince1970)])
            return Int(sqlite3_changes(db))
        }
    }

    public var count: Int {
        queue.sync {
            var result = 0
            run("SELECT COUNT(*) FROM items", []) { result = Int(sqlite3_column_int64($0, 0)) }
            return result
        }
    }

    // MARK: - SQLite plumbing

    private enum Binding {
        case text(String?)
        case int(Int64)
        case real(Double)
    }

    private func execute(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(error)
            throw StoreError.sqlite(message)
        }
    }

    /// Prepares, binds and steps a statement, calling `row` for each result row. Must run on `queue`.
    private func run(_ sql: String, _ bindings: [Binding], row: ((OpaquePointer) -> Void)? = nil) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            NSLog("Lighthouse: SQLite prepare failed: \(String(cString: sqlite3_errmsg(db)))")
            return
        }
        defer { sqlite3_finalize(statement) }
        for (offset, binding) in bindings.enumerated() {
            let index = Int32(offset + 1)
            switch binding {
            case let .text(value?): sqlite3_bind_text(statement, index, value, -1, Self.transient)
            case .text(nil): sqlite3_bind_null(statement, index)
            case let .int(value): sqlite3_bind_int64(statement, index, value)
            case let .real(value): sqlite3_bind_double(statement, index, value)
            }
        }
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_ROW {
                row?(statement)
            } else {
                if status != SQLITE_DONE {
                    NSLog("Lighthouse: SQLite step failed: \(String(cString: sqlite3_errmsg(db)))")
                }
                break
            }
        }
    }

    private static func columnText(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(statement, column) else { return nil }
        let length = Int(sqlite3_column_bytes(statement, column))
        return String(decoding: UnsafeBufferPointer(start: pointer, count: length), as: UTF8.self)
    }

    private static func escapeLike(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }
}
