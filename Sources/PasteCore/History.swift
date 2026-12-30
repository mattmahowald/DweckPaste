import AppKit
import Combine
import ImageIO
import SQLite3
import UniformTypeIdentifiers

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
    public var more: [Data] = []    // the rest of a stack of pictures, only when fetched by id
    public var pictures = 1         // how many pictures a picture card holds
    public fileprivate(set) var rich: Data?     // text with its photos in it, as RTFD, only when fetched by id
    public var inside = 0           // how many photos are in the text
    fileprivate var firstPhoto: Data?
    public var page: String?        // a link's page title; empty when it has none, nil when not looked up
    public var words: String?       // the text in a picture; empty when it has none, nil when not read yet
    public internal(set) var sensitive = false           // keep recognized passwords verbatim even when saved by explicit opt-in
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
    /// The same text with the photos that were in it. Unchanged when there are none.
    public func holding(rtfd: Data) -> Clip {
        let photos = TextPhotos.pictures(rtfd)
        guard kind == .text, !photos.isEmpty else { return self }
        var c = self; c.rich = rtfd; c.inside = photos.count; c.firstPhoto = photos[0]
        return c
    }
    /// The words, without the marks that stand for pictures.
    public var wording: String { inside > 0 ? text.replacingOccurrences(of: TextPhotos.mark, with: "") : text }

    /// Pictures copied together. Anything that isn't a picture is left out; nil when none is.
    public init?(images: [Data]) {
        let good = images.filter { Clip(image: $0) != nil }
        guard let first = good.first, let c = Clip(image: first) else { return nil }
        self = c
        guard good.count > 1 else { return }
        text = "\(good.count) pictures"; length = text.unicodeScalars.count
        more = Array(good.dropFirst()); pictures = good.count
    }
    /// Every picture of this copy, in the order they were copied. Empty until fetched by id.
    public var images: [Data] { image.map { [$0] + more } ?? [] }
    /// How many photos a card can be flipped through: pictures copied together, or several picture files.
    public var photos: Int {
        switch kind {
        case .text: return 1
        case .image: return pictures
        case .files: return photoFiles ? files.count : 1
        }
    }
    /// One or more files that are all pictures.
    public var photoFiles: Bool {
        let f = files
        return !f.isEmpty && f.allSatisfy { !$0.hasDirectoryPath && UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
    }
    public var isStack: Bool { photos > 1 }

    /// Files, remembered by where they are. Folders keep a trailing slash.
    public init(files: [URL]) {
        self.init(text: files.map { $0.path + ($0.hasDirectoryPath && $0.path != "/" ? "/" : "") }.joined(separator: "\n"))
        kind = .files
        fileURLs = files
    }
    fileprivate var fileURLs: [URL]?
    fileprivate var encodedFiles: Data? { try? fileURLs.map { try PropertyListEncoder().encode($0) } }
    // Older histories have only the newline-separated display text.
    public var files: [URL] { fileURLs ?? (kind == .files ? text.split(separator: "\n").map { URL(fileURLWithPath: String($0), isDirectory: $0.hasSuffix("/")) } : []) }

    /// First line, short enough for a menu.
    public var title: String { secret ? "Password" : name ?? firstLine(40) }
    public func firstLine(_ max: Int) -> String {
        if secret { return "Password" }
        if kind == .files, let f = files.first { let n = files.count; return f.lastPathComponent + (n > 1 ? " and \(n - 1) more" : "") }
        // A picture is easier to tell apart by what it says than by its size.
        if kind == .image, let w = words?.split(whereSeparator: \.isNewline).first { return Clip(text: (pictures > 1 ? text : "Picture") + ": " + w).firstLine(max) }
        let line = wording.drop(while: \.isWhitespace).prefix(while: { !$0.isNewline })
        if line.isEmpty { return "(blank)" }
        let p = line.prefix(max)
        return p.endIndex < line.endIndex ? p + "…" : String(p)
    }
}

extension Clip {
    /// The web address, when the copy is nothing else.
    public var link: URL? {
        guard kind == .text, inside == 0, !secret, !sensitive, text.unicodeScalars.count == length else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count < 2_100, !t.contains(where: \.isWhitespace), let u = URL(string: t),
              ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host?.isEmpty == false else { return nil }
        return u
    }
    /// Red, green, blue and opacity for a hex color such as #1A2B3C. Without the # it needs both letters and digits, so words don't count.
    public var color: [Double]? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)[...]
        let hash = t.hasPrefix("#"); if hash { t = t.dropFirst() }
        guard kind == .text, inside == 0, t.allSatisfy({ $0.isASCII && $0.isHexDigit }), hash ? [3, 6, 8].contains(t.count) : t.count == 6 && t.contains(where: \.isLetter) && t.contains(where: \.isNumber) else { return nil }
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
    public private(set) var lastUsed: Int64?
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

    /// Put there by an app for a moment, not copied by anyone. Its data must not even be asked for: dictation apps
    /// take that as their paste having arrived, and put the old clipboard back.
    static func isPassing(_ pb: NSPasteboard) -> Bool { pb.types?.contains(ClipSession.autoGenerated) == true }

    static func isSensitive(_ pb: NSPasteboard, app: String?) -> Bool {
        if passwordApps.contains(app ?? "") { return true }
        // The legacy PasswordPboardType name is available on the board, but the item may expose only its UTI.
        if pb.types?.contains(where: { sensitive.contains($0.rawValue) }) == true { return true }
        return (pb.pasteboardItems ?? []).contains { item in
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
        } else {
            store = try! Store(file: nil)
            if let file, FileManager.default.fileExists(atPath: file.path) {
                storageWarning = "Saving is off. An earlier history file remains on disk."
            }
        }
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

    private static let extras = "(SELECT count(*) FROM pictures WHERE clip = clips.id)"
    private static let columns = "id, text, html, rtf, at, kind, app, pin, length(text), page, name, words, files, sensitive, \(extras), inside"
    /// For lists: no formatting, and only the start of long texts.
    private static let brief = "id, substr(text, 1, 1500), NULL, NULL, at, kind, app, pin, length(text), page, name, substr(words, 1, 1500), files, sensitive, \(extras), inside"
    private static func clip(_ s: OpaquePointer) -> Clip {
        func open(_ d: Data?) -> Data? { d.flatMap { try? ($0 as NSData).decompressed(using: .lzfse) as Data } }
        var c = Clip(text: Store.text(s, 1), html: open(Store.data(s, 2)), rtf: open(Store.data(s, 3)))
        c.id = Store.id(s); c.date = Store.date(s, 4)
        c.kind = .init(rawValue: Int(sqlite3_column_int64(s, 5))) ?? .text
        if let files = Store.data(s, 12) { c.fileURLs = try? PropertyListDecoder().decode([URL].self, from: files) }
        c.sensitive = sqlite3_column_int(s, 13) != 0
        c.inside = Int(sqlite3_column_int64(s, 15))
        c.pictures = Int(sqlite3_column_int64(s, 14)) + 1
        c.app = sqlite3_column_type(s, 6) == SQLITE_NULL ? nil : Store.text(s, 6)
        c.pinned = sqlite3_column_type(s, 7) != SQLITE_NULL
        c.length = Int(sqlite3_column_int64(s, 8))
        c.page = sqlite3_column_type(s, 9) == SQLITE_NULL ? nil : Store.text(s, 9)
        c.name = sqlite3_column_type(s, 10) == SQLITE_NULL ? nil : Store.text(s, 10)
        c.words = sqlite3_column_type(s, 11) == SQLITE_NULL ? nil : Store.text(s, 11)
        return c
    }
    private func list(_ sql: String, _ args: [Any?]) -> [Clip] { var o: [Clip] = []; store.run(sql, args) { o.append(Self.clip($0)) }; return o }

    public func contains(_ id: Int64) -> Bool {
        if id < 0 { return secrets.contains { $0.id == id } }
        return store.number("SELECT EXISTS(SELECT 1 FROM clips WHERE id = ?)", [id]) == 1
    }

    /// Queue rows need neither original formatting nor full-resolution images.
    public func listed(_ ids: [Int64]) -> [Clip] {
        ids.compactMap { id in
            if id < 0 { return secrets.first { $0.id == id }.map(masked) }
            return list("SELECT \(Self.brief) FROM clips WHERE id = ?", [id]).first
        }
    }

    public func clip(id: Int64) -> Clip? {
        if id < 0 { return secrets.first { $0.id == id } }
        var c = list("SELECT \(Self.columns) FROM clips WHERE id = ?", [id]).first
        if c?.kind == .image { store.run("SELECT data FROM clips WHERE id = ?", [id]) { c?.image = Store.data($0, 0) } }
        if let n = c?.inside, n > 0 { store.run("SELECT rich FROM clips WHERE id = ?", [id]) { c?.rich = Store.data($0, 0) } }
        if let n = c?.pictures, n > 1 { c?.more = extra(id) }
        return c
    }
    private func extra(_ id: Int64) -> [Data] { var o: [Data] = []; store.run("SELECT data FROM pictures WHERE clip = ? ORDER BY n", [id]) { o.append(Store.data($0, 0) ?? Data()) }; return o }
    /// One full-size picture of a stack, so looking at it doesn't load the others.
    public func picture(_ id: Int64, _ n: Int = 0) -> Data? {
        var d: Data?
        if n == 0 { store.run("SELECT data FROM clips WHERE id = ?", [id]) { d = Store.data($0, 0) } }
        else { store.run("SELECT data FROM pictures WHERE clip = ? AND n = ?", [id, n]) { d = Store.data($0, 0) } }
        return d
    }
    /// What was found at a link: its title and a small picture.
    @discardableResult
    public func setPage(_ id: Int64, _ title: String, _ image: Data?, for url: URL? = nil) -> Bool {
        if let url, clip(id: id)?.link != url { return false }
        return store.change("UPDATE clips SET page = ?, thumb = ? WHERE id = ?", [title, image.flatMap(Self.small), id])
    }

    /// The photos a text item's HTML linked to, now in the text. With none, it only notes that they were looked for.
    /// False when the item has changed since.
    @discardableResult
    public func setPhotos(_ id: Int64, _ rtfd: Data?, for html: Data) -> Bool {
        guard id > 0, let c = clip(id: id), c.kind == .text, c.html == html else { return false }
        let now = rtfd.map(c.holding(rtfd:)) ?? c
        guard now.inside > c.inside else { return store.change("UPDATE clips SET page = '' WHERE id = ?", [id]) }
        return store.change("UPDATE clips SET page = '', rich = ?, inside = ?, thumb = ? WHERE id = ?", [now.rich, now.inside, now.firstPhoto.flatMap(Self.small), id])
    }

    /// Replaces a text item's words with an edited version. The formatting it was copied with no longer matches, so it goes.
    @discardableResult
    public func setText(_ id: Int64, _ text: String) -> Bool {
        guard id > 0, !text.isEmpty, let c = clip(id: id), c.kind == .text else { return false }
        if c.text == text { return true }
        return store.change("UPDATE clips SET text = ?, html = NULL, rtf = NULL, rich = NULL, inside = 0, page = NULL, thumb = NULL WHERE id = ?", [text, id])
    }

    /// The text read from a picture. Empty means it was looked at and has none, so it isn't read again.
    @discardableResult
    public func setWords(_ id: Int64, _ words: String) -> Bool { store.change("UPDATE clips SET words = ? WHERE id = ? AND kind = 1", [words, id]) }
    /// Pictures nobody has read yet, newest first.
    public func unread(_ n: Int) -> [Int64] {
        var ids: [Int64] = []
        store.run("SELECT id FROM clips WHERE kind = 1 AND words IS NULL AND data IS NOT NULL ORDER BY ord DESC LIMIT ?", [n]) { ids.append(Store.id($0)) }
        return ids
    }

    // MARK: Passwords

    /// Kept in memory only. Their ids are negative.
    var removed: ((Int64) -> Void)?
    private var secrets: [Clip] = []
    private var nextSecret: Int64 = -1
    /// The most recently recorded copy.
    public private(set) var latest: Int64?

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

    /// A small version of a picture, or of the one at `n` in a stack.
    public func thumb(_ id: Int64, _ n: Int = 0) -> Data? {
        var d: Data?
        if n > 0 { store.run("SELECT thumb FROM pictures WHERE clip = ? AND n = ?", [id, n]) { d = Store.data($0, 0) }; return d }
        store.run("SELECT thumb FROM clips WHERE id = ?", [id]) { d = Store.data($0, 0) }
        return d
    }

    /// Pinned copies, then the newest, that contain every word of `query`, in their text, page title or picture. Formatting is left out.
    public func search(_ query: String, limit: Int = 200, pinsFirst: Bool = true) -> [Clip] {
        let words = query.split(whereSeparator: \.isWhitespace).map {
            "%" + $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_") + "%"
        }
        let test = words.map { _ in " AND (text LIKE ? ESCAPE '\\' OR page LIKE ? ESCAPE '\\' OR name LIKE ? ESCAPE '\\' OR words LIKE ? ESCAPE '\\')" }.joined(), args = words.flatMap { [$0, $0, $0, $0] }
        // Passwords go where their time puts them. Searching never looks inside them.
        let pins = pinsFirst ? list("SELECT \(Self.brief) FROM clips WHERE pin IS NOT NULL\(test) ORDER BY pin, ord DESC LIMIT ?", args + [limit]) : []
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
    public func record(_ pb: NSPasteboard, app: String? = nil) -> Bool {
        let generation = pb.changeCount
        return record(pb, app: app, sensitive: Self.isSensitive(pb, app: app), generation: generation)
    }

    func record(_ pb: NSPasteboard, app: String?, sensitive: Bool, generation: Int) -> Bool {
        if Self.isPassing(pb) { return false }
        if sensitive, options.passwords != .always {
            guard options.passwords == .once, let t = pb.string(forType: .string), !t.isEmpty, t.count < 10_000, pb.changeCount == generation else { return false }
            addSecret(t, app)
            return true
        }
        let items = (pb.pasteboardItems ?? []).filter { i in
            let types = Set(i.types.map(\.rawValue))
            return types.isDisjoint(with: Self.transient)
        }
        func keep(_ c: Clip) -> Bool {
            guard pb.changeCount == generation else { return false }
            var c = c; c.app = app; c.sensitive = sensitive
            return add(c)
        }
        if options.media {
            let files = items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:)).flatMap { ($0 as NSURL).filePathURL } }
            if !files.isEmpty { return keep(Clip(files: files)) }
        }
        let most = options.ignoreLarge ? 20_000_000 : Int.max
        func words(_ item: NSPasteboardItem) -> String { (item.string(forType: .string) ?? "").replacingOccurrences(of: TextPhotos.mark, with: "") }
        /// Text with the photos in it.
        func rich(_ item: NSPasteboardItem) -> Data? {
            guard options.media else { return nil }
            if let d = item.data(forType: TextPhotos.rich), d.count <= most, !TextPhotos.pictures(d).isEmpty { return d }
            guard let d = item.data(forType: .html), d.count <= most else { return nil }
            return TextPhotos.rtfd(html: String(decoding: d, as: UTF8.self))
        }
        func picture(_ item: NSPasteboardItem) -> Data? {
            let words = words(item)
            // Browsers add the address to a copied picture. Word and Excel add a picture to copied text, which stays text.
            guard options.media, words.allSatisfy(\.isWhitespace) || Clip(text: words).link != nil else { return nil }
            return autoreleasepool { Self.png(item) }
        }
        for (i, item) in items.enumerated() {
            if let png = picture(item) {
                if options.ignoreLarge && png.count > 20_000_000 { continue }
                // Pictures copied together stay together, in one stack.
                let rest = items[(i + 1)...].compactMap(picture).filter { !options.ignoreLarge || $0.count <= 20_000_000 }
                if let c = Clip(images: [png] + rest) { return keep(c) }
            }
            let rich = autoreleasepool { rich(item) }
            // A photo copied out of a document can come as text with nothing else in it.
            if let rich, words(item).allSatisfy(\.isWhitespace), let c = Clip(images: TextPhotos.pictures(rich)) { return keep(c) }
            guard let text = item.string(forType: .string) else { continue }
            if text.isEmpty || !options.allowBlank && text.allSatisfy(\.isWhitespace) { continue }
            if options.ignoreLarge && text.count > 50_000 { continue }
            // Formatting is only worth a lot of room when there are pictures in it, as Word puts in its RTF.
            func extra(_ t: NSPasteboard.PasteboardType) -> Data? {
                item.data(forType: t).flatMap { d in
                    if d.count <= 500_000 { return d }
                    let pictured = t == .html ? rich != nil : d.range(of: Data("\\pict".utf8)) != nil
                    return options.media && pictured && d.count <= most ? d : nil
                }
            }
            let c = Clip(text: text, html: extra(.html), rtf: extra(.rtf))
            return keep(rich.map(c.holding(rtfd:)) ?? c)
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
        if let d = c.image {
            var ids: [Int64] = []
            store.run("SELECT id FROM clips WHERE kind = 1 AND length(data) = ? AND data = ? AND \(Self.extras) = ? ORDER BY ord DESC", [d.count, d, c.more.count]) { ids.append(Store.id($0)) }
            same = c.more.isEmpty ? ids.first : ids.first { extra($0) == c.more }
        }
        else {
            store.run("SELECT id FROM clips WHERE text = ? AND kind = ? AND name IS NULL AND files IS ? AND (rich IS ? OR html = ?) ORDER BY ord DESC LIMIT 1", [c.text, c.kind.rawValue, c.encodedFiles, c.rich, pack(c.html)]) { same = Store.id($0) }
        }
        if let same {
            guard store.change("UPDATE clips SET html = ?, rtf = ?, at = ?, app = ?, sensitive = ?, ord = (SELECT max(ord) + 1 FROM clips) WHERE id = ?",
                               [pack(c.html), pack(c.rtf), Date().timeIntervalSince1970, c.app, c.sensitive ? 1 : 0, same]) else { return false }
            latest = same
            return true
        }
        guard let id = insert(c, "(SELECT coalesce(max(ord), 0) + 1 FROM clips)", Date()) else { return false }
        latest = id
        trim()
        return true
    }

    private func pack(_ d: Data?) -> Data? { d.flatMap { try? ($0 as NSData).compressed(using: .lzfse) as Data } }
    private func insert(_ c: Clip, _ ord: String, _ date: Date?, snippet: String? = nil) -> Int64? {
        let pin = snippet == nil ? "NULL" : Self.nextPin
        guard c.more.isEmpty || store.exec("SAVEPOINT stack") else { return nil }
        func undo() -> Int64? { if !c.more.isEmpty { store.exec("ROLLBACK TO stack"); store.exec("RELEASE stack") }; return nil }
        guard store.run("INSERT INTO clips(ord, at, text, html, rtf, kind, app, thumb, data, files, sensitive, name, rich, inside, pin) VALUES (\(ord), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, \(pin))",
                        [date?.timeIntervalSince1970, c.text, pack(c.html), pack(c.rtf), c.kind.rawValue, c.app, (c.image ?? c.firstPhoto).flatMap(Self.small), c.image, c.encodedFiles, c.sensitive ? 1 : 0, snippet, c.rich, c.inside]) else { return undo() }
        let id = store.insertedID
        for (i, d) in c.more.enumerated() {
            guard autoreleasepool(invoking: { store.run("INSERT INTO pictures(clip, n, data, thumb) VALUES (?, ?, ?, ?)", [id, i + 1, d, Self.small(d)]) }) else { return undo() }
        }
        guard c.more.isEmpty || store.exec("RELEASE stack") else { return undo() }
        count += 1
        return id
    }

    /// Turns a stack of photos into a card for each, in the stack's place and order. All or nothing.
    /// Returns the new cards, first photo first, or nil when nothing changed.
    public func separate(_ id: Int64) -> [Int64]? {
        guard id > 0, let c = clip(id: id), c.isStack else { return nil }
        let parts = c.kind == .files ? c.files.map { Clip(files: [$0]) } : c.images.compactMap(Clip.init(image:))
        guard parts.count == c.photos else { return nil }
        var ord: Int64 = 0, pin: Int64?
        store.run("SELECT ord, pin FROM clips WHERE id = ?", [id]) { ord = Store.id($0); pin = c.pinned ? sqlite3_column_int64($0, 1) : nil }
        let before = count, far: Int64 = 1 << 40, room = Int64(parts.count - 1)
        guard store.exec("BEGIN IMMEDIATE") else { return nil }
        func undo() -> [Int64]? { store.exec("ROLLBACK"); count = before; return nil }
        // No two rows may share a place, even for a moment, so newer copies move well clear and then back to make room.
        guard store.change("DELETE FROM clips WHERE id = ?", [id]),
              store.run("UPDATE clips SET ord = ord + ? WHERE ord > ?", [far, ord]),
              store.run("UPDATE clips SET ord = ord - ? WHERE ord > ?", [far - room, ord + far]) else { return undo() }
        var ids: [Int64] = []
        for (i, part) in parts.enumerated() {
            var part = part; part.app = c.app; part.sensitive = c.sensitive
            guard let new = insert(part, "(SELECT coalesce(max(ord), 0) + 1 FROM clips)", c.date),
                  store.change("UPDATE clips SET ord = ?, pin = ?, name = ? WHERE id = ?", [ord + room - Int64(i), pin, c.name.map { "\($0) \(i + 1)" }, new]) else { return undo() }
            ids.append(new)
        }
        guard store.exec("COMMIT") else { return undo() }
        recount()
        if lastUsed == id { lastUsed = ids[0] }
        if latest == id { latest = ids[0] }
        removed?(id)
        return ids
    }
    /// Adds older copies below everything already here, all or nothing.
    private func append(_ clips: [Clip]) -> Bool {
        let before = count
        guard store.exec("BEGIN IMMEDIATE") else { return false }
        for c in clips where insert(c, "(SELECT coalesce(min(ord), 1) - 1 FROM clips)", nil) == nil { store.exec("ROLLBACK"); count = before; return false }
        guard store.exec("COMMIT") else { store.exec("ROLLBACK"); count = before; return false }
        return true
    }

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
            changes += ", text = ?, html = NULL, rtf = NULL, rich = NULL, inside = 0, page = NULL, thumb = NULL"
            args.append(text)
        }
        return store.change("UPDATE clips SET \(changes) WHERE id = ?", args + [id])
    }
    /// A typed snippet has its own identity, even if another copy has the same words.
    @discardableResult
    public func addSnippet(name: String, text: String) -> Int64? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !text.isEmpty, let id = insert(Clip(text: text), "(SELECT coalesce(max(ord), 0) + 1 FROM clips)", Date(), snippet: n) else { return nil }
        latest = id
        return latest
    }

    private func recount() { count = store.number("SELECT count(*) FROM clips") }

    @discardableResult public func delete(_ id: Int64) -> Bool {
        if id < 0 { secrets.removeAll { $0.id == id }; removed?(id); return true }
        guard store.change("DELETE FROM clips WHERE id = ?", [id]) else { return false }
        if lastUsed == id { lastUsed = nil }
        recount()
        removed?(id)
        return true
    }

    @discardableResult public func clear(pinnedToo: Bool = false) -> Bool {
        guard store.run("DELETE FROM clips" + (pinnedToo ? "" : " WHERE pin IS NULL")) else { return false }
        secrets = []
        if let id = lastUsed, !contains(id) { lastUsed = nil }
        store.exec("VACUUM")
        recount()
        return true
    }

    /// Panels locate this ID in their own ordering, falling back to their first row.
    @discardableResult public func used(_ id: Int64) -> Bool {
        if options.moveUsedToTop, id > 0 {
            guard store.change("UPDATE clips SET ord = (SELECT max(ord) + 1 FROM clips) WHERE id = ?", [id]) else { return false }
        }
        lastUsed = id
        return true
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
