import AppKit
import Combine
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
    var sensitive = false           // keep recognized passwords verbatim even when saved by explicit opt-in
    public var secret = false       // a password: never saved, and its text is left out of lists
    public var length = 0           // full length of the text; lists carry only its beginning
    public init(text: String, html: Data? = nil, rtf: Data? = nil) { self.text = text; self.html = html; self.rtf = rtf; length = text.unicodeScalars.count }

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
        fileURLs = files
    }
    fileprivate var fileURLs: [URL]?
    // Older histories have only the newline-separated display text.
    public var files: [URL] { fileURLs ?? (kind == .files ? text.split(separator: "\n").map { URL(fileURLWithPath: String($0), isDirectory: $0.hasSuffix("/")) } : []) }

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
        guard kind == .text, !secret, !sensitive, text.unicodeScalars.count == length else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count < 2_100, !t.contains(where: \.isWhitespace), let u = URL(string: t),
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
public final class History: ObservableObject {
    @Published public private(set) var storageWarning: String?
    public private(set) var count = 0
    public private(set) var position = 0
    public var options: HistoryOptions {
        didSet {
            if options.save != oldValue.save { move() }
            if options.limit != oldValue.limit { trim() }
        }
    }
    private let file: URL?
    private var store: Store

    static let transient = ["de.petermaurer.TransientPasteboardType", "com.typeit4me.clipping", "Pasteboard generator type",
                            "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"]
    static let passwordApps: Set<String> = ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password"]
    static let sensitive = ["PasswordPboardType", "org.nspasteboard.ConcealedType", "com.agilebits.onepassword"]

    static func isSensitive(_ pb: NSPasteboard, app: String?) -> Bool {
        passwordApps.contains(app ?? "") || (pb.types ?? []).contains { sensitive.contains($0.rawValue) }
            || (pb.pasteboardItems ?? []).contains { item in
            item.types.contains { sensitive.contains($0.rawValue) }
        }
    }

    public init(file: URL?, options: HistoryOptions = .init()) {
        self.file = file; self.options = options
        if let file, options.save {
            do { store = try Self.open(file) }
            catch {
                store = try! Store(file: nil)
                storageWarning = "Couldn’t open history. New copies are in memory only. Quit and reopen DweckPaste to retry."
            }
        } else { store = try! Store(file: nil) }
        count = store.number("SELECT count(*) FROM clips")
        if store.file != nil { upgrade() }
        trim()
    }

    private static func open(_ file: URL) throws -> Store {
        do { return try Store(file: file) }
        catch Store.OpenError.damaged {
            let fm = FileManager.default
            var aside = file.appendingPathExtension("damaged")
            if fm.fileExists(atPath: aside.path) { aside = file.appendingPathExtension(UUID().uuidString + ".damaged") }
            try fm.moveItem(at: file, to: aside)
            return try Store(file: file)
        }
    }

    private static let columns = "id, text, html, rtf, at, kind, app, pin, length(text), page, name, words, files, sensitive"
    /// For lists: no formatting, and only the start of long texts.
    private static let brief = "id, substr(text, 1, 1500), NULL, NULL, at, kind, app, pin, length(text), page, name, substr(words, 1, 1500), files, sensitive"
    private static func clip(_ s: OpaquePointer) -> Clip {
        func open(_ d: Data?) -> Data? { d.flatMap { try? ($0 as NSData).decompressed(using: .lzfse) as Data } }
        var c = Clip(text: Store.text(s, 1), html: open(Store.data(s, 2)), rtf: open(Store.data(s, 3)))
        c.id = Store.id(s); c.date = Store.date(s, 4)
        c.kind = .init(rawValue: Int(sqlite3_column_int64(s, 5))) ?? .text
        if let files = Store.data(s, 12) { c.fileURLs = try? PropertyListDecoder().decode([URL].self, from: files) }
        c.sensitive = sqlite3_column_int(s, 13) != 0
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
    @discardableResult
    public func setPage(_ id: Int64, _ title: String, _ image: Data?, for url: URL? = nil) -> Bool {
        if let url, clip(id: id)?.link != url { return false }
        return store.change("UPDATE clips SET page = ?, thumb = ? WHERE id = ?", [title, image.flatMap(Self.small), id])
    }

    /// Replaces a text item's words with an edited version. The formatting it was copied with no longer matches, so it goes.
    @discardableResult
    public func setText(_ id: Int64, _ text: String) -> Bool {
        guard id > 0, !text.isEmpty, let c = clip(id: id), c.kind == .text else { return false }
        if c.text == text { return true }
        return store.change("UPDATE clips SET text = ?, html = NULL, rtf = NULL, page = NULL, thumb = NULL WHERE id = ?", [text, id])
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
    var removed: ((Int64) -> Void)?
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
        old.forEach { removed?($0) }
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
        let pins = pinsFirst ? list("SELECT \(Self.brief) FROM clips WHERE pin IS NOT NULL\(test) ORDER BY pin LIMIT ?", args + [limit]) : []
        let n = limit - pins.count
        guard n > 0 else { return pins }
        let filter = pinsFirst ? "pin IS NULL" : "1"
        var rest = list("SELECT \(Self.brief) FROM clips WHERE \(filter)\(test) ORDER BY ord DESC LIMIT ?", args + [n])
        if query.allSatisfy(\.isWhitespace) || "password".contains(query.lowercased()) {
            for s in secrets.prefix(n).reversed() {
                let i = rest.firstIndex { ($0.date ?? .distantPast) <= s.date! } ?? rest.count
                rest.insert(masked(s), at: i)
            }
        }
        return pins + rest.prefix(n)
    }

    // MARK: Recording

    /// Remembers what is on the pasteboard, unless it should be ignored.
    @discardableResult
    public func record(_ pb: NSPasteboard, app: String? = nil, secret: Bool? = nil) -> Bool {
        let sensitive = secret ?? Self.isSensitive(pb, app: app)
        if sensitive, options.passwords != .always {
            guard options.passwords == .once, let t = pb.string(forType: .string), !t.isEmpty, t.count < 10_000 else { return false }
            addSecret(t, app)
            return true
        }
        let items = (pb.pasteboardItems ?? []).filter { i in
            let types = Set(i.types.map(\.rawValue))
            return types.isDisjoint(with: Self.transient)
        }
        func keep(_ c: Clip) -> Bool { var c = c; c.app = app; c.sensitive = sensitive; return add(c) }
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
        else {
            let files = try? c.fileURLs.map { try PropertyListEncoder().encode($0) }
            store.run("SELECT id FROM clips WHERE text = ? AND kind = ? AND name IS NULL AND files IS ? ORDER BY ord DESC LIMIT 1", [c.text, c.kind.rawValue, files]) { same = Store.id($0) }
        }
        if let same {
            let i = index(of: same)
            guard store.change("UPDATE clips SET html = ?, rtf = ?, at = ?, app = ?, sensitive = ?, ord = (SELECT max(ord) + 1 FROM clips) WHERE id = ?",
                               [pack(c.html), pack(c.rtf), Date().timeIntervalSince1970, c.app, c.sensitive ? 1 : 0, same]) else { return false }
            latest = same
            if options.newestFirst || i == position { position = 0 } else if i > position { position += 1 }
            return true
        }
        guard insert(c, "(SELECT coalesce(max(ord), 0) + 1 FROM clips)", Date()) else { return false }
        latest = store.insertedID
        position = options.newestFirst ? 0 : position + 1
        trim(); clamp()
        return true
    }

    private func pack(_ d: Data?) -> Data? { d.flatMap { try? ($0 as NSData).compressed(using: .lzfse) as Data } }
    private func insert(_ c: Clip, _ ord: String, _ date: Date?, snippet: String? = nil) -> Bool {
        let pin = snippet == nil ? "NULL" : Self.nextPin
        let files = try? c.fileURLs.map { try PropertyListEncoder().encode($0) }
        guard store.run("INSERT INTO clips(ord, at, text, html, rtf, kind, app, thumb, data, files, sensitive, name, pin) VALUES (\(ord), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, \(pin))",
                        [date?.timeIntervalSince1970, c.text, pack(c.html), pack(c.rtf), c.kind.rawValue, c.app, c.image.flatMap(Self.small), c.image, files, c.sensitive ? 1 : 0, snippet]) else { return false }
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
    private static let nextPin = "(SELECT coalesce(max(pin), 0) + 1 FROM clips)"
    @discardableResult public func pin(_ id: Int64, _ on: Bool) -> Bool {
        guard store.change("UPDATE clips SET pin = \(on ? Self.nextPin : "NULL") WHERE id = ?", [id]) else { return false }
        if !on { trim() }
        return true
    }

    // MARK: Snippets

    /// Save the name and optional edited body together. Removing a name leaves its pin.
    @discardableResult
    public func rename(_ id: Int64, _ name: String, text: String? = nil) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let pin = n.isEmpty ? "pin" : "coalesce(pin, \(Self.nextPin))"
        var changes = "name = ?, pin = \(pin)"
        var args: [Any?] = [n.isEmpty ? nil : n]
        if let text {
            guard !text.isEmpty, clip(id: id)?.kind == .text else { return false }
            changes += ", text = ?, html = NULL, rtf = NULL, page = NULL, thumb = NULL"
            args.append(text)
        }
        return store.change("UPDATE clips SET \(changes) WHERE id = ?", args + [id])
    }
    /// A typed snippet has its own identity, even if another copy has the same words.
    @discardableResult
    public func addSnippet(name: String, text: String) -> Int64? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !text.isEmpty, insert(Clip(text: text), "(SELECT coalesce(max(ord), 0) + 1 FROM clips)", Date(), snippet: n) else { return nil }
        latest = store.insertedID
        position = options.newestFirst ? 0 : min(position + 1, count - 1)
        return latest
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

    @discardableResult public func delete(_ id: Int64) -> Bool {
        if id < 0 { secrets.removeAll { $0.id == id }; removed?(id); return true }
        let i = index(of: id)
        guard store.change("DELETE FROM clips WHERE id = ?", [id]) else { return false }
        if position > 0 && position >= i { position -= 1 }
        recount()
        removed?(id)
        return true
    }

    @discardableResult public func clear(pinnedToo: Bool = false) -> Bool {
        guard store.run("DELETE FROM clips" + (pinnedToo ? "" : " WHERE pin IS NULL")) else { return false }
        secrets = []
        store.exec("VACUUM")
        recount()
        return true
    }

    /// Call after a clip has been used.
    public func used(_ id: Int64) {
        if options.moveUsedToTop, number(id) > 0 { raise(id) }
    }
    private func raise(_ id: Int64) {
        let i = index(of: id)
        guard i > 0 else { return }
        guard store.change("UPDATE clips SET ord = (SELECT max(ord) + 1 FROM clips) WHERE id = ?", [id]) else { return }
        position = i == position ? 0 : i > position ? position + 1 : position
        clamp()
    }

    // MARK: Disk

    /// Space used on disk, or nil when nothing is saved.
    public var bytes: Int? { store.file.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int } }

    /// Follows the "save to disk" setting without losing anything from this session.
    private func move() {
        guard let file else { return }
        let fm = FileManager.default
        if options.save {
            // A failed open or removal may have left a previous session here. Never replace it.
            guard !fm.fileExists(atPath: file.path), let disk = try? Store(file: file), store.copy(to: disk) else {
                storageWarning = "Couldn’t save this session. Copies remain in memory. Check the history file before restarting."
                return
            }
            store = disk
            storageWarning = nil
        } else {
            guard store.file != nil else { return }
            let memory = try! Store(file: nil)
            let copied = store.copy(to: memory)
            store.close()
            store = memory
            recount()
            guard copied else {
                storageWarning = "Saving stopped. Couldn’t load the old history into memory. Its file is still on disk."
                return
            }
            do {
                for suffix in ["", "-journal", "-wal", "-shm"] {
                    let path = file.path + suffix
                    if fm.fileExists(atPath: path) { try fm.removeItem(atPath: path) }
                }
                storageWarning = nil
            } catch {
                storageWarning = "Saving stopped, but the saved history couldn’t be fully deleted."
            }
        }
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
