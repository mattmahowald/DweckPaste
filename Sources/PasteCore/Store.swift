import Foundation
import SQLite3

/// The history on disk, or in memory when `file` is nil. Newest has the highest `ord`.
final class Store {
    private var db: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]
    let file: URL?
    private static let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    enum OpenError: Error { case damaged, unavailable }

    init(file: URL?) throws {
        self.file = file
        let fm = FileManager.default
        if let file {
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            // Readable by this user only, from the start. SQLite gives its side files the same permissions.
            if !fm.fileExists(atPath: file.path) { fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        }
        func failure() -> OpenError {
            let rc = sqlite3_errcode(db)
            close()
            return rc == SQLITE_CORRUPT || rc == SQLITE_NOTADB ? .damaged : .unavailable
        }
        guard sqlite3_open(file?.path ?? ":memory:", &db) == SQLITE_OK else { throw failure() }
        sqlite3_busy_timeout(db, 1000)
        // secure_delete overwrites deleted copies instead of leaving them readable in the file.
        guard exec("PRAGMA secure_delete=ON"),
              exec("CREATE TABLE IF NOT EXISTS clips(id INTEGER PRIMARY KEY AUTOINCREMENT, ord INTEGER NOT NULL, at REAL, text TEXT NOT NULL, html BLOB, rtf BLOB)"),
              exec("CREATE UNIQUE INDEX IF NOT EXISTS clips_ord ON clips(ord)") else { throw failure() }
        // Added in 0.1.3, 0.1.5 and, after that, `name` for snippets and `words` for picture text. Older versions ignore these, so going back still works.
        var have = Set<String>()
        guard run("SELECT name FROM pragma_table_info('clips')", row: { have.insert(Self.text($0, 0)) }) else { throw failure() }
        for (c, t) in [("kind", "INTEGER NOT NULL DEFAULT 0"), ("app", "TEXT"), ("pin", "INTEGER"), ("thumb", "BLOB"), ("data", "BLOB"), ("page", "TEXT"), ("name", "TEXT"), ("words", "TEXT"), ("files", "BLOB"), ("sensitive", "INTEGER NOT NULL DEFAULT 0"), ("rich", "BLOB"), ("inside", "INTEGER NOT NULL DEFAULT 0")] where !have.contains(c) {
            guard exec("ALTER TABLE clips ADD COLUMN \(c) \(t)") else { throw failure() }
        }
        // The second picture of a stack onward; the first is in `clips`, so older versions show that one. The trigger is
        // kept in the file, so whatever removes a stack, in any version, removes all of it.
        guard exec("CREATE TABLE IF NOT EXISTS pictures(clip INTEGER NOT NULL, n INTEGER NOT NULL, data BLOB NOT NULL, thumb BLOB, UNIQUE(clip, n))"),
              exec("CREATE TRIGGER IF NOT EXISTS clips_gone AFTER DELETE ON clips BEGIN DELETE FROM pictures WHERE clip = old.id; END") else { throw failure() }
        exec("CREATE INDEX IF NOT EXISTS clips_pin ON clips(pin) WHERE pin IS NOT NULL")
        // Finds the pictures still to be read without going through the whole history.
        exec("CREATE INDEX IF NOT EXISTS clips_unread ON clips(ord) WHERE kind = 1 AND words IS NULL")
    }
    deinit { close() }

    func close() {
        cache.values.forEach { sqlite3_finalize($0) }; cache = [:]
        sqlite3_close_v2(db); db = nil
    }

    @discardableResult func exec(_ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }

    /// Runs a statement; `row` is called for each result.
    @discardableResult
    func run(_ sql: String, _ args: [Any?] = [], row: ((OpaquePointer) -> Void)? = nil) -> Bool {
        var s = cache[sql]
        if s == nil { guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { return false }; cache[sql] = s }
        guard let s else { return false }
        defer { sqlite3_reset(s); sqlite3_clear_bindings(s) }
        for (i, a) in args.enumerated() {
            let n = Int32(i + 1)
            switch a {
            case let v as Int: sqlite3_bind_int64(s, n, Int64(v))
            case let v as Int64: sqlite3_bind_int64(s, n, v)
            case let v as Double: sqlite3_bind_double(s, n, v)
            case let v as String: sqlite3_bind_text(s, n, v, Int32(v.utf8.count), Self.copy)
            case let v as Data: _ = v.withUnsafeBytes { sqlite3_bind_blob(s, n, $0.baseAddress, Int32(v.count), Self.copy) }
            default: sqlite3_bind_null(s, n)
            }
        }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: row?(s)
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }

    var insertedID: Int64 { sqlite3_last_insert_rowid(db) }

    /// An UPDATE or DELETE targeting a single item must actually find it.
    func change(_ sql: String, _ args: [Any?]) -> Bool {
        run(sql, args) && sqlite3_changes(db) == 1
    }

    func number(_ sql: String, _ args: [Any?] = []) -> Int { var n = 0; run(sql, args) { n = Int(sqlite3_column_int64($0, 0)) }; return n }

    /// Copies everything into `other`, replacing what is there.
    func copy(to other: Store) -> Bool {
        guard let b = sqlite3_backup_init(other.db, "main", db, "main") else { return false }
        let result = sqlite3_backup_step(b, -1)
        return sqlite3_backup_finish(b) == SQLITE_OK && result == SQLITE_DONE
    }

    static func text(_ s: OpaquePointer, _ c: Int32) -> String {
        guard let p = sqlite3_column_text(s, c) else { return "" }
        return String(decoding: UnsafeBufferPointer(start: p, count: Int(sqlite3_column_bytes(s, c))), as: UTF8.self)
    }
    static func data(_ s: OpaquePointer, _ c: Int32) -> Data? {
        guard let p = sqlite3_column_blob(s, c) else { return nil }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(s, c)))
    }
    static func date(_ s: OpaquePointer, _ c: Int32) -> Date? {
        sqlite3_column_type(s, c) == SQLITE_NULL ? nil : Date(timeIntervalSince1970: sqlite3_column_double(s, c))
    }
    static func id(_ s: OpaquePointer) -> Int64 { sqlite3_column_int64(s, 0) }
}
