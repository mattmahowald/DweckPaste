import AppKit

/// Tracks the clipboard generation and the history item it belongs to, if any.
public final class Watcher {
    private let pb: NSPasteboard
    private let history: History?
    public let clip: ClipSession
    private let rule: (String?) -> Format
    public var shouldRecord: () -> Bool = { true }
    public var onCopy: (() -> Void)?
    public var cleanups: (String?) -> Cleanups = { _ in .none }
    public private(set) var front: String?
    public private(set) var current: Int64?
    public private(set) var generation: Int
    private var source: String?
    private var protected = false
    private var consumed = false
    private var manual = false
    public var paused = false { didSet { if paused { restoreNow(); manual = false } else { prepare() } } }

    public init(_ pb: NSPasteboard = .general, front: String?, history: History? = nil, rule: @escaping (String?) -> Format) {
        self.pb = pb; self.front = front; self.rule = rule; self.history = history
        clip = ClipSession(pb); generation = pb.changeCount
        protected = History.passwordApps.contains(front ?? "") || Self.office.contains(front?.lowercased() ?? "")
        history?.removed = { [weak self] id in
            guard let self, current == id else { return }
            current = nil
            if id < 0 { forget(ifUnchangedSince: generation) }
        }
    }

    private static let office: Set<String> = ["com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint",
                                              "com.microsoft.outlook", "com.microsoft.onenote"]
    public var converted: Bool { clip.changed }

    public func noticeCopy() {
        let n = pb.changeCount
        guard n != generation else { return }
        if let id = current, id < 0, pb.string(forType: .string)?.isEmpty ?? true { history?.delete(id) }
        generation = n
        clip.discard()
        source = front; manual = false; consumed = false; current = nil
        let sensitive = History.isSensitive(pb, app: front)
        protected = sensitive || Self.office.contains(front?.lowercased() ?? "")
        if let history, shouldRecord(), history.record(pb, app: front, sensitive: sensitive, generation: n) {
            current = history.latest
        }
        onCopy?()
    }

    public func activated(_ id: String?) {
        noticeCopy()            // A copy made just before switching belongs to the previous app.
        front = id
        prepare()
    }

    public func ruleChanged() { manual = false; prepare() }

    private func prepare() {
        noticeCopy()
        guard !paused, !manual, !protected else { return }
        let returning = front == source
        clip.apply(returning ? .original : rule(front), cleanups: returning ? .none : cleanups(front), ifUnchangedSince: generation)
        if clip.isOurs { generation = clip.ownCount }
    }

    @discardableResult
    public func convertNow(_ f: Format) -> Bool {
        noticeCopy()
        guard !protected else { return false }
        manual = clip.apply(f, cleanups: cleanups(front), ifUnchangedSince: generation)
        if clip.isOurs { generation = clip.ownCount }
        return manual
    }

    /// Puts a remembered copy on the clipboard. A plain paste skips formatting and clean-ups.
    @discardableResult
    public func place(_ c: Clip, plain: Bool = false) -> Bool {
        let before = pb.changeCount
        let objects: [NSPasteboardWriting]
        let sensitive = c.secret || c.sensitive || History.passwordApps.contains(c.app ?? "")
        if c.kind == .files, !plain { objects = c.files.map { $0 as NSURL } }
        else {
            let i = NSPasteboardItem()
            if let d = c.image {
                i.setData(d, forType: .png)
                if let t = NSBitmapImageRep(data: d)?.tiffRepresentation(using: .lzw, factor: 0) { i.setData(t, forType: .tiff) }
            } else {
                i.setString(c.text, forType: .string)
                if sensitive { i.setData(Data(), forType: ClipSession.concealed) }
                if !plain, let h = c.html { i.setData(h, forType: .html) }
                if !plain, let r = c.rtf { i.setData(r, forType: .rtf) }
            }
            objects = [i]
        }
        guard let placed = pb.replaceContents(with: objects, ifUnchangedSince: before) else { return false }
        clip.discard()
        generation = placed
        current = c.id == 0 ? nil : c.id
        source = nil; manual = plain; consumed = false
        protected = sensitive || Self.office.contains(c.app?.lowercased() ?? "")
        prepare()
        return pb.changeCount == generation && (generation == placed || clip.isOurs)
    }

    public func canPaste(_ n: Int) -> Bool { !consumed && generation == n && pb.changeCount == n }

    /// Leave the bytes available to the destination for a moment, but refuse another dispatch.
    public func consumeSecret() -> Bool {
        guard let id = current, id < 0, canPaste(generation) else { return false }
        consumed = true; current = nil
        history?.delete(id)
        return true
    }

    public func clearHistory(pinnedToo: Bool) -> Bool {
        guard let history else { return false }
        noticeCopy()
        let removed = current.flatMap { history.clip(id: $0) }.map { pinnedToo || !$0.pinned } ?? false
        guard history.clear(pinnedToo: pinnedToo) else { return false }
        if removed { forget(ifUnchangedSince: generation) }
        return true
    }

    public func forget(ifUnchangedSince n: Int) {
        guard generation == n, pb.changeCount == n else { return }
        generation = pb.clearContents()
        clip.discard(); current = nil; consumed = false
    }

    public func restoreNow() {
        clip.restore()
        if clip.isOurs { generation = clip.ownCount }
        manual = true
    }
}
