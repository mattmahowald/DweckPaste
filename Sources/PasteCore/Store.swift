import CryptoKit
import Foundation
import SQLite3

/// The history on disk, or in memory when `file` is nil. Newest has the highest `ord`.
/// With a key, everything written to disk is encrypted on its way there, and the rest of the code never sees the difference.
final class Store {
    private var db: OpaquePointer?
    private let sealer: Sealer?
    let key: SymmetricKey?
    private var cache: [String: OpaquePointer] = [:]
    let file: URL?
    private static let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Fails when the file can't be opened or isn't a healthy history.
    init?(file: URL?, key: SymmetricKey? = nil) {
        self.file = file; self.key = key
        sealer = file == nil ? nil : key.map(Sealer.init)
        let fm = FileManager.default
        if let file {
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            // Readable by this user only, from the start. SQLite gives its side files the same permissions.
            if !fm.fileExists(atPath: file.path) { fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        }
        guard sqlite3_open_v2(file?.path ?? ":memory:", &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_URI, sealer?.name) == SQLITE_OK else { close(); return nil }
        sqlite3_busy_timeout(db, 1000)
        // Decrypting costs more than reading, so more of an encrypted history is kept in memory once read: up to 32 MB, not SQLite's usual 2.
        if sealer != nil { exec("PRAGMA cache_size=-32000") }
        // secure_delete overwrites deleted copies instead of leaving them readable in the file.
        guard exec("PRAGMA secure_delete=ON"),
              exec("CREATE TABLE IF NOT EXISTS clips(id INTEGER PRIMARY KEY AUTOINCREMENT, ord INTEGER NOT NULL, at REAL, text TEXT NOT NULL, html BLOB, rtf BLOB)"),
              exec("CREATE UNIQUE INDEX IF NOT EXISTS clips_ord ON clips(ord)") else { close(); return nil }
        // Added in 0.1.3, 0.1.5 and, after that, `name` for snippets and `words` for picture text. Older versions ignore these, so going back still works.
        var have = Set<String>()
        run("SELECT name FROM pragma_table_info('clips')") { have.insert(Self.text($0, 0)) }
        for (c, t) in [("kind", "INTEGER NOT NULL DEFAULT 0"), ("app", "TEXT"), ("pin", "INTEGER"), ("thumb", "BLOB"), ("data", "BLOB"), ("page", "TEXT"), ("name", "TEXT"), ("words", "TEXT")] where !have.contains(c) {
            guard exec("ALTER TABLE clips ADD COLUMN \(c) \(t)") else { close(); return nil }
        }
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
            case let v as String: let u = Array(v.utf8); sqlite3_bind_text(s, n, u.isEmpty ? "" : String(decoding: u, as: UTF8.self), Int32(u.count), Self.copy)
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

    func number(_ sql: String, _ args: [Any?] = []) -> Int { var n = 0; run(sql, args) { n = Int(sqlite3_column_int64($0, 0)) }; return n }

    /// Copies everything into `other`, replacing what is there.
    func copy(to other: Store) -> Bool {
        guard let b = sqlite3_backup_init(other.db, "main", db, "main") else { return false }
        sqlite3_backup_step(b, -1)
        return sqlite3_backup_finish(b) == SQLITE_OK
    }

    /// Adds every copy in an unencrypted history file above the ones here, all or nothing. Pins there come after the pins here.
    func absorb(_ plain: URL) -> Bool {
        let usual = String(cString: sqlite3_vfs_find(nil).pointee.zName)
        guard exec("ATTACH '\(plain.absoluteString.replacingOccurrences(of: "'", with: "''"))?vfs=\(usual)' AS old") else { return false }
        defer { cache.values.forEach { sqlite3_finalize($0) }; cache = [:]; exec("DETACH old") }
        var columns: [String] = []
        run("SELECT name FROM pragma_table_info('clips') WHERE name != 'id'") { columns.append(Self.text($0, 0)) }
        let up = number("SELECT coalesce(max(ord), 0) FROM clips") - number("SELECT coalesce(min(ord), 1) FROM old.clips") + 1
        let pins = number("SELECT coalesce(max(pin), 0) FROM clips")
        let moved = columns.map { $0 == "ord" ? "ord + \(up)" : $0 == "pin" ? "pin + \(pins)" : $0 }
        return exec("INSERT INTO clips(\(columns.joined(separator: ", "))) SELECT \(moved.joined(separator: ", ")) FROM old.clips ORDER BY ord")
    }

    /// Reads the whole file again from disk, as the next launch will, and checks it is sound and holds `count` copies.
    func readsBack(_ count: Int) -> Bool {
        guard let again = Store(file: file, key: key) else { return false }
        var sound = false
        again.run("PRAGMA integrity_check") { sound = Self.text($0, 0) == "ok" }
        return sound && again.number("SELECT count(*) FROM clips") == count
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
