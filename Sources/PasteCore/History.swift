import AppKit
import CryptoKit
import ImageIO
import SQLite3

/// One remembered copy. Formatting is kept so an old copy still pastes well.
public struct Clip {
    public var id: Int64 = 0        // 0 until it is in the history
    public var text: String
    public var html: Data?
    public var rtf: Data?
    public var date: Date?
    public enum Kind: Int { case text, image, files }
    public var kind = Kind.text
    public var app: String?         // bundle identifier of the app it was copied from
    public var pinned = false
    public var name: String?        // a snippet's name: a pinned copy that was given one
    public var image: Data?         // the picture itself, only when fetched by id
    public var page: String?        // a link's page title; empty when it has none, nil when not looked up
    public var words: String?       // the text in a picture; empty when it has none, nil when not read yet
    public var secret = false       // a password: never saved, and its text is left out of lists
    public var length = 0           // full length of the text; lists carry only its beginning
    public init(text: String, html: Data? = nil, rtf: Data? = nil) { self.text = text; self.html = html; self.rtf = rtf; length = text.count }

    /// A picture. Nil when the data isn't one.
    public init?(image: Data) {
        guard let s = CGImageSourceCreateWithData(image as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        self.init(text: "Picture \(w) × \(h)")
        kind = .image; self.image = image
    }
    /// Files, remembered by where they are. Folders keep a trailing slash.
    public init(files: [URL]) {
        self.init(text: files.map { $0.path + ($0.hasDirectoryPath && $0.path != "/" ? "/" : "") }.joined(separator: "\n"))
        kind = .files
    }
    public var files: [URL] { kind == .files ? text.split(separator: "\n").map { URL(fileURLWithPath: String($0), isDirectory: $0.hasSuffix("/")) } : [] }

    /// First line, short enough for a menu.
    public var title: String { secret ? "Password" : name ?? firstLine(40) }
    public func firstLine(_ max: Int) -> String {
        if secret { return "Password" }
        if kind == .files, let f = files.first { let n = files.count; return f.lastPathComponent + (n > 1 ? " and \(n - 1) more" : "") }
        // A picture is easier to tell apart by what it says than by its size.
        if kind == .image, let w = words?.split(whereSeparator: \.isNewline).first { return Clip(text: "Picture: " + w).firstLine(max) }
        let line = text.drop(while: \.isWhitespace).prefix(while: { !$0.isNewline })
        if line.isEmpty { return "(blank)" }
        let p = line.prefix(max)
        return p.endIndex < line.endIndex ? p + "…" : String(p)
    }
}

extension Clip {
    /// The web address, when the copy is nothing else.
    public var link: URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind == .text, t.count < 2_100, !t.contains(where: \.isWhitespace), let u = URL(string: t),
              ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host?.isEmpty == false else { return nil }
        return u
    }
    /// Red, green, blue and opacity for a hex color such as #1A2B3C. Without the # it needs both letters and digits, so words don't count.
    public var color: [Double]? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)[...]
        let hash = t.hasPrefix("#"); if hash { t = t.dropFirst() }
        guard kind == .text, t.allSatisfy({ $0.isASCII && $0.isHexDigit }), hash ? [3, 6, 8].contains(t.count) : t.count == 6 && t.contains(where: \.isLetter) && t.contains(where: \.isNumber) else { return nil }
        let full = t.count == 3 ? t.map { "\($0)\($0)" }.joined() : String(t), n = UInt64(full, radix: 16)!, v = full.count == 6 ? n << 8 | 255 : n
        return [24, 16, 8, 0].map { Double(v >> $0 & 255) / 255 }
    }
}

private extension Int { var asID: Int64 { Int64(self) } }

public struct HistoryOptions {
    public var limit = 0                // 0 keeps everything
    public var ignoreLarge = true
    /// Copies marked as passwords: keep in memory for one paste, never keep, or keep like any other.
    public enum Passwords: String { case once, never, always }
    public var passwords = Passwords.never
    public var allowBlank = false
    public var wraps = false
    public var newestFirst = true       // jump to the newest copy, or stay on the last one used
    public var moveUsedToTop = false
    public var save = true
    public var media = true             // pictures and files
    public init() {}
}

/// Every remembered copy, newest first. Only the ones being looked at are read into memory.
public final class History {
    public private(set) var count = 0
    public private(set) var position = 0
    public var options: HistoryOptions {
        didSet {
            if options.save != oldValue.save { move() }
            if options.limit != oldValue.limit { trim() }
        }
    }
    private let file: URL?
    private let keys: KeyStore?
    private var store: Store

    /// Something about the saved history that the person should be told.
    public enum Trouble: Equatable {
        case unreadable(URL)    // the key was gone or the file wouldn't open with it: the file is kept here, and a new history was started
        case locked             // the key couldn't be fetched or kept, or the folder can't be written: what is on disk is left alone, and nothing is saved for now
        case stillPlain         // an older, unencrypted history couldn't be brought over yet
    }
    public private(set) var trouble: Trouble?

    static let transient = ["de.petermaurer.TransientPasteboardType", "com.typeit4me.clipping", "Pasteboard generator type",
                            "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"]
    static let sensitive = ["PasswordPboardType", "org.nspasteboard.ConcealedType", "com.agilebits.onepassword"]

    /// With `keys`, the file is encrypted with a key kept there. Without, it is a plain one, as the checks and older versions use.
    public init(file: URL?, options: HistoryOptions = .init(), keys: KeyStore? = nil) {
        self.file = file; self.options = options; self.keys = keys
        (store, trouble) = Self.open(options.save ? file : nil, keys)
        count = store.number("SELECT count(*) FROM clips")
        if options.save { upgrade(); adopt() }
        trim()
    }

    private static func open(_ file: URL?, _ keys: KeyStore?) -> (Store, Trouble?) {
        guard let file else { return (Store(file: nil)!, nil) }
        let fm = FileManager.default
        guard let keys else {
            if let s = Store(file: file) { return (s, nil) }
            // damaged: set it aside and start again
            let aside = file.appendingPathExtension("damaged")
            try? fm.removeItem(at: aside)
            try? fm.moveItem(at: file, to: aside)
            return (Store(file: file) ?? Store(file: nil)!, nil)
        }
        // An encrypted file that can't be read is never thrown away: the key may come back, from a backup or another Mac.
        var aside: URL?
        func setAside() {
            let to = file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")
            guard (try? fm.moveItem(at: file, to: to)) != nil else { return }
            try? fm.moveItem(atPath: file.path + "-journal", toPath: to.path + "-journal")
            aside = to
        }
        do {
            var key = try keys.load()
            if key == nil {
                let new = SymmetricKey(size: .bits256)
                try keys.save(new); key = new
                if ((try? fm.attributesOfItem(atPath: file.path)[.size]) as? Int ?? 0) > 0 { setAside() }
            }
            if let s = Store(file: file, key: key) { return (s, aside.map(Trouble.unreadable)) }
            if aside == nil { setAside() }
            if let s = Store(file: file, key: key) { return (s, aside.map(Trouble.unreadable)) }
            return (Store(file: nil)!, aside.map(Trouble.unreadable) ?? .locked)
        } catch { return (Store(file: nil)!, .locked) }
    }

    private static let columns = "id, text, html, rtf, at, kind, app, pin, length(text), page, name, words"
    /// For lists: no formatting, and only the start of long texts.
    private static let brief = "id, substr(text, 1, 1500), NULL, NULL, at, kind, app, pin, length(text), page, name, substr(words, 1, 1500)"
    private static func clip(_ s: OpaquePointer) -> Clip {
        func open(_ d: Data?) -> Data? { d.flatMap { try? ($0 as NSData).decompressed(using: .lzfse) as Data } }
        var c = Clip(text: Store.text(s, 1), html: open(Store.data(s, 2)), rtf: open(Store.data(s, 3)))
        c.id = Store.id(s); c.date = Store.date(s, 4)
        c.kind = .init(rawValue: Int(sqlite3_column_int64(s, 5))) ?? .text
        c.app = sqlite3_column_type(s, 6) == SQLITE_NULL ? nil : Store.text(s, 6)
        c.pinned = sqlite3_column_type(s, 7) != SQLITE_NULL
        c.length = Int(sqlite3_column_int64(s, 8))
        c.page = sqlite3_column_type(s, 9) == SQLITE_NULL ? nil : Store.text(s, 9)
        c.name = sqlite3_column_type(s, 10) == SQLITE_NULL ? nil : Store.text(s, 10)
        c.words = sqlite3_column_type(s, 11) == SQLITE_NULL ? nil : Store.text(s, 11)
        return c
    }
    private func list(_ sql: String, _ args: [Any?]) -> [Clip] { var o: [Clip] = []; store.run(sql, args) { o.append(Self.clip($0)) }; return o }

    public func clip(at i: Int) -> Clip? {
        guard i >= 0, i < count else { return nil }
        // Count from the nearer end.
        return i <= count / 2 ? list("SELECT \(Self.columns) FROM clips ORDER BY ord DESC LIMIT 1 OFFSET ?", [i]).first
                              : list("SELECT \(Self.columns) FROM clips ORDER BY ord LIMIT 1 OFFSET ?", [count - 1 - i]).first
    }
    public func clip(id: Int64) -> Clip? {
        if id < 0 { return secrets.first { $0.id == id } }
        var c = list("SELECT \(Self.columns) FROM clips WHERE id = ?", [id]).first
        if c?.kind == .image { store.run("SELECT data FROM clips WHERE id = ?", [id]) { c?.image = Store.data($0, 0) } }
        return c
    }
    /// What was found at a link: its title and a small picture.
    public func setPage(_ id: Int64, _ title: String, _ image: Data?) {
        store.run("UPDATE clips SET page = ?, thumb = ? WHERE id = ?", [title, image.flatMap(Self.small), id])
    }

    /// Replaces a text item's words with an edited version. The formatting it was copied with no longer matches, so it goes.
    @discardableResult
    public func setText(_ id: Int64, _ text: String) -> Bool {
        guard id > 0, !text.isEmpty, let c = clip(id: id), c.kind == .text else { return false }
        if c.text == text { return true }
        return store.run("UPDATE clips SET text = ?, html = NULL, rtf = NULL, page = NULL, thumb = NULL WHERE id = ?", [text, id])
    }

    /// The text read from a picture. Empty means it was looked at and has none, so it isn't read again.
    public func setWords(_ id: Int64, _ words: String) { store.run("UPDATE clips SET words = ? WHERE id = ? AND kind = 1", [words, id]) }
    /// Pictures nobody has read yet, newest first.
    public func unread(_ n: Int) -> [Int64] {
        var ids: [Int64] = []
        store.run("SELECT id FROM clips WHERE kind = 1 AND words IS NULL ORDER BY ord DESC LIMIT ?", [n]) { ids.append(Store.id($0)) }
        return ids
    }

    // MARK: Passwords

    /// Kept in memory only. Their ids are negative.
    private var secrets: [Clip] = []
    private var nextSecret: Int64 = -1
    /// The most recently recorded copy.
    public private(set) var latest: Int64?
    public func isSecret(_ id: Int64?) -> Bool { id.map { i in secrets.contains { $0.id == i } } ?? false }

    private func addSecret(_ text: String, _ app: String?) {
        secrets.removeAll { $0.text == text }
        var c = Clip(text: text); c.id = nextSecret; c.secret = true; c.app = app; c.date = Date()
        nextSecret -= 1; secrets.insert(c, at: 0); latest = c.id
    }
    /// Drops passwords nobody pasted in time. Returns the ids that went.
    public func expireSecrets(olderThan seconds: Double) -> [Int64] {
        let old = secrets.filter { -($0.date ?? .distantPast).timeIntervalSinceNow > seconds }.map(\.id)
        secrets.removeAll { old.contains($0.id) }
        return old
    }
    private func masked(_ c: Clip) -> Clip { var c = c; c.text = ""; c.length = 0; return c }

    /// A small version of a picture.
    public func thumb(_ id: Int64) -> Data? { var d: Data?; store.run("SELECT thumb FROM clips WHERE id = ?", [id]) { d = Store.data($0, 0) }; return d }
    public var current: Clip? { clip(at: position) }
    public func recent(_ n: Int) -> [Clip] { list("SELECT \(Self.columns) FROM clips ORDER BY ord DESC LIMIT ?", [n]) }

    /// Pinned copies, then the newest, that contain every word of `query`, in their text, page title or picture. Formatting is left out.
    public func search(_ query: String, limit: Int = 200, pinsFirst: Bool = true) -> [Clip] {
        let words = query.split(whereSeparator: \.isWhitespace).map {
            "%" + $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_") + "%"
        }
        let test = words.map { _ in " AND (text LIKE ? ESCAPE '\\' OR page LIKE ? ESCAPE '\\' OR name LIKE ? ESCAPE '\\' OR words LIKE ? ESCAPE '\\')" }.joined(), args = words.flatMap { [$0, $0, $0, $0] }
        // Passwords go where their time puts them. Searching never looks inside them.
        func mix(_ l: [Clip]) -> [Clip] {
            guard query.allSatisfy(\.isWhitespace) || "password".contains(query.lowercased()) else { return l }
            var l = l
            for s in secrets.reversed() { l.insert(masked(s), at: l.firstIndex { !$0.secret && ($0.date ?? .distantPast) <= s.date! } ?? l.count) }
            return l
        }
        guard pinsFirst else { return mix(list("SELECT \(Self.brief) FROM clips WHERE 1\(test) ORDER BY ord DESC LIMIT ?", args + [limit])) }
        let pins = list("SELECT \(Self.brief) FROM clips WHERE pin IS NOT NULL\(test) ORDER BY pin LIMIT ?", args + [limit])
        guard pins.count < limit else { return pins }
        return pins + mix(list("SELECT \(Self.brief) FROM clips WHERE pin IS NULL\(test) ORDER BY ord DESC LIMIT ?", args + [limit - pins.count]))
    }

    // MARK: Recording

    /// Remembers what is on the pasteboard, unless it should be ignored.
    @discardableResult
    /// `secret` treats the copy as a password even when it isn't marked as one.
    public func record(_ pb: NSPasteboard, app: String? = nil, secret: Bool = false) -> Bool {
        if options.passwords != .always, let i = pb.pasteboardItems?.first(where: { secret || !Set($0.types.map(\.rawValue)).isDisjoint(with: Self.sensitive) }) {
            guard options.passwords == .once, let t = i.string(forType: .string), !t.isEmpty, t.count < 10_000 else { return false }
            addSecret(t, app)
            return true
        }
        let items = (pb.pasteboardItems ?? []).filter { i in
            let types = Set(i.types.map(\.rawValue))
            return types.isDisjoint(with: Self.transient)
        }
        func keep(_ c: Clip) -> Bool { var c = c; c.app = app; return add(c) }
        if options.media {
            let files = items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:)).flatMap { ($0 as NSURL).filePathURL } }
            if !files.isEmpty { return keep(Clip(files: files)) }
        }
        for item in items {
            let words = item.string(forType: .string) ?? ""
            // Browsers add the address to a copied picture. Word and Excel add a picture to copied text, which stays text.
            if options.media, words.allSatisfy(\.isWhitespace) || Clip(text: words).link != nil, let png = Self.png(item) {
                if options.ignoreLarge && png.count > 20_000_000 { continue }
                if let c = Clip(image: png) { return keep(c) }
            }
            guard let text = item.string(forType: .string) else { continue }
            if text.isEmpty || !options.allowBlank && text.allSatisfy(\.isWhitespace) { continue }
            if options.ignoreLarge && text.count > 50_000 { continue }
            func extra(_ t: NSPasteboard.PasteboardType) -> Data? { item.data(forType: t).flatMap { $0.count <= 500_000 ? $0 : nil } }
            return keep(Clip(text: text, html: extra(.html), rtf: extra(.rtf)))
        }
        return false
    }

    private static func png(_ i: NSPasteboardItem) -> Data? {
        i.data(forType: .png) ?? i.data(forType: .tiff).flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
    }
    private static func small(_ d: Data) -> Data? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                 kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary) else { return nil }
        return NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])
    }

    /// Copying something already here moves it to the top instead of adding it twice. False when it couldn't be stored.
    @discardableResult
    public func add(_ c: Clip) -> Bool {
        var same: Int64?
        if let d = c.image { store.run("SELECT id FROM clips WHERE kind = 1 AND length(data) = ? AND data = ? LIMIT 1", [d.count, d]) { same = Store.id($0) } }
        else { store.run("SELECT id FROM clips WHERE text = ? AND kind = ? ORDER BY ord DESC LIMIT 1", [c.text, c.kind.rawValue]) { same = Store.id($0) } }
        if let same {
            store.run("UPDATE clips SET html = ?, rtf = ?, at = ?, app = ? WHERE id = ?", [pack(c.html), pack(c.rtf), Date().timeIntervalSince1970, c.app, same])
            raise(same); latest = same
            if options.newestFirst { position = 0 }
            return true
        }
        guard insert(c, "(SELECT coalesce(max(ord), 0) + 1 FROM clips)", Date()) else { return false }
        latest = store.number("SELECT max(id) FROM clips").asID
        position = options.newestFirst ? 0 : position + 1
        trim(); clamp()
        return true
    }

    private func pack(_ d: Data?) -> Data? { d.flatMap { try? ($0 as NSData).compressed(using: .lzfse) as Data } }
    private func insert(_ c: Clip, _ ord: String, _ date: Date?) -> Bool {
        guard store.run("INSERT INTO clips(ord, at, text, html, rtf, kind, app, thumb, data) VALUES (\(ord), ?, ?, ?, ?, ?, ?, ?, ?)",
                        [date?.timeIntervalSince1970, c.text, pack(c.html), pack(c.rtf), c.kind.rawValue, c.app, c.image.flatMap(Self.small), c.image]) else { return false }
        count += 1
        return true
    }
    /// Adds older copies below everything already here, all or nothing.
    private func append(_ clips: [Clip]) -> Bool {
        let before = count
        guard store.exec("BEGIN IMMEDIATE") else { return false }
        for c in clips where !insert(c, "(SELECT coalesce(min(ord), 1) - 1 FROM clips)", nil) { store.exec("ROLLBACK"); count = before; return false }
        guard store.exec("COMMIT") else { store.exec("ROLLBACK"); count = before; return false }
        return true
    }

    /// For the speed checks.
    public func seed(_ clips: [Clip]) { _ = append(clips) }

    private func trim() {
        guard options.limit > 0, unpinned > options.limit else { return }
        store.run("DELETE FROM clips WHERE pin IS NULL AND ord <= (SELECT ord FROM clips WHERE pin IS NULL ORDER BY ord DESC LIMIT 1 OFFSET ?)", [options.limit])
        recount()
    }
    public var pinned: Int { store.number("SELECT count(*) FROM clips WHERE pin IS NOT NULL") }
    public var unpinned: Int { count - pinned }

    /// Pinned copies come first and are never removed by the limit or by clearing.
    public func pin(_ id: Int64, _ on: Bool) {
        store.run("UPDATE clips SET pin = \(on ? "(SELECT coalesce(max(pin), 0) + 1 FROM clips)" : "NULL") WHERE id = ?", [id])
        if !on { trim() }
    }
    // MARK: Snippets

    /// A snippet is a pinned copy with a name. Naming a copy pins it, so the limit and clearing leave it alone;
    /// an empty name takes the name off and leaves the pin.
    public func rename(_ id: Int64, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        store.run("UPDATE clips SET name = ? WHERE id = ?", [n.isEmpty ? nil : n, id])
        if !n.isEmpty, store.number("SELECT count(*) FROM clips WHERE id = ? AND pin IS NULL", [id]) == 1 { pin(id, true) }
    }
    /// A snippet typed in rather than copied. Returns its id, or nil when it couldn't be stored.
    @discardableResult
    public func addSnippet(name: String, text: String) -> Int64? {
        guard !text.isEmpty, add(Clip(text: text)), let id = latest else { return nil }
        rename(id, name)
        return id
    }

    private func recount() { count = store.number("SELECT count(*) FROM clips"); clamp() }

    // MARK: Moving about

    public func step(_ n: Int) {
        guard count > 0 else { return }
        let p = position + n
        if abs(n) == 1 && options.wraps { position = (p + count) % count } else { position = p; clamp() }
    }
    public func go(to p: Int) { position = p; clamp() }
    public func go(toID id: Int64) { if number(id) > 0 { go(to: index(of: id)) } }
    private func number(_ id: Int64) -> Int { store.number("SELECT count(*) FROM clips WHERE id = ?", [id]) }
    private func clamp() { position = max(0, min(position, count - 1)) }
    private func index(of id: Int64) -> Int { store.number("SELECT count(*) FROM clips WHERE ord > (SELECT ord FROM clips WHERE id = ?)", [id]) }

    public func delete(_ id: Int64) {
        if id < 0 { secrets.removeAll { $0.id == id }; return }
        guard clip(id: id) != nil else { return }
        let i = index(of: id)
        guard store.run("DELETE FROM clips WHERE id = ?", [id]) else { return }
        if position > 0 && position >= i { position -= 1 }
        recount()
    }

    public func clear(pinnedToo: Bool = false) { secrets = []; store.run("DELETE FROM clips" + (pinnedToo ? "" : " WHERE pin IS NULL")); store.exec("VACUUM"); recount() }

    /// Call after a clip has been used.
    public func used(_ id: Int64) {
        if options.moveUsedToTop, number(id) > 0 { raise(id) }
    }
    private func raise(_ id: Int64) {
        let i = index(of: id)
        guard i > 0 else { return }
        store.run("UPDATE clips SET ord = (SELECT max(ord) + 1 FROM clips) WHERE id = ?", [id])
        position = i == position ? 0 : i > position ? position + 1 : position
        clamp()
    }

    // MARK: Disk

    /// Space used on disk, or nil when nothing is saved.
    public var bytes: Int? { store.file.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int } }

    /// Follows the "save to disk" setting without losing anything from this session.
    private func move() {
        guard let file else { return }
        let (next, problem) = Self.open(options.save ? file : nil, keys)
        guard store.copy(to: next) else { return }
        store.close(); store = next; trouble = problem
        if !options.save {      // with everything kept beside it: side files, and histories set aside or not yet brought over
            let fm = FileManager.default, dir = file.deletingLastPathComponent(), names = [file.lastPathComponent] + (keys == nil ? [] : [Self.plainName])
            for f in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where names.contains(where: f.hasPrefix) { try? fm.removeItem(at: dir.appendingPathComponent(f)) }
        }
        recount()
    }

    /// Before the history was encrypted it was a plain file with this name, in the same folder.
    private static let plainName = "history.db"

    /// Brings a plain history into the encrypted one, and removes it once the result has been read back from disk.
    private func adopt() {
        guard let file, let key = store.key, store.file != nil else { return }
        let fm = FileManager.default, old = file.deletingLastPathComponent().appendingPathComponent(Self.plainName)
        /// For what SQLite can't read: kept whole, but no longer readable where it lies.
        func sealWhole(_ f: URL) -> URL? {
            let to = file.appendingPathExtension("unreadable-\(f.lastPathComponent)")
            guard let d = try? Data(contentsOf: f), let sealed = try? AES.GCM.seal(d, using: key).combined,
                  fm.createFile(atPath: to.path, contents: sealed, attributes: [.posixPermissions: 0o600]) else { return nil }
            try? fm.removeItem(at: f)
            return to
        }
        let damaged = old.appendingPathExtension("damaged")
        if fm.fileExists(atPath: damaged.path) { _ = sealWhole(damaged) }
        guard old != file, fm.fileExists(atPath: old.path) else { return }
        guard let plain = Store(file: old) else {
            trouble = sealWhole(old).map(Trouble.unreadable) ?? .stillPlain
            return
        }
        let all = count + plain.number("SELECT count(*) FROM clips")
        plain.close()
        guard store.absorb(old) else { trouble = .stillPlain; return }
        recount()
        guard count == all, store.readsBack(all) else { trouble = .stillPlain; return }
        for end in ["", "-journal", "-wal", "-shm"] { try? fm.removeItem(atPath: old.path + end) }
    }

    /// Version 0.1.0 kept its history in one property list beside this file.
    private func upgrade() {
        struct Old: Decodable { let text: String; let html: Data?; let rtf: Data? }
        guard let old = file?.deletingLastPathComponent().appendingPathComponent("history.plist"), let d = try? Data(contentsOf: old),
              let clips = try? PropertyListDecoder().decode([Old].self, from: d),
              append(clips.map { Clip(text: $0.text, html: $0.html, rtf: $0.rtf) }), store.file != nil else { return }
        try? FileManager.default.removeItem(at: old)
    }

    // MARK: Jumpcut

    public static let jumpcutFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Jumpcut/JCEngine.save")

    /// Adds Jumpcut's saved copies after the ones already here. Returns how many were added.
    public func importJumpcut(_ url: URL = History.jumpcutFile) throws -> Int {
        struct Saved: Decodable { struct Item: Decodable { let Contents: String }; let jcList: [Item] }
        let saved = try PropertyListDecoder().decode(Saved.self, from: Data(contentsOf: url))
        var known = Set<String>()
        let new = saved.jcList.map(\.Contents).filter {
            !$0.isEmpty && known.insert($0).inserted && store.number("SELECT EXISTS(SELECT 1 FROM clips WHERE text = ?)", [$0]) == 0
        }
        guard append(new.map { Clip(text: $0) }) else { throw CocoaError(.fileWriteUnknown) }
        let n = count; trim()
        return new.count - (n - count)
    }
}
