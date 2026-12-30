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
    /// A selection containing media doesn't belong to any one history card.
    private var currentIDs: [Int64] = []
    public var current: Int64? { currentIDs.count == 1 ? currentIDs.first : nil }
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
            currentIDs = []
            if id < 0 { forget(ifUnchangedSince: generation) }
        }
    }

    private static let office: Set<String> = ["com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint",
                                              "com.microsoft.outlook", "com.microsoft.onenote"]
    public var converted: Bool { clip.changed }

    public func noticeCopy() {
        let n = pb.changeCount
        guard n != generation else { return }
        let passing = History.isPassing(pb)
        if !passing, let id = current, id < 0, pb.string(forType: .string)?.isEmpty ?? true { history?.delete(id) }
        generation = n
        clip.discard()
        source = front; manual = false; consumed = false; currentIDs = []
        let sensitive = History.isSensitive(pb, app: front)
        protected = passing || sensitive || Self.office.contains(front?.lowercased() ?? "")
        if let history, shouldRecord(), history.record(pb, app: front, sensitive: sensitive, generation: n), let id = history.latest {
            currentIDs = [id]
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
        place([c], plain: plain)
    }

    /// Publish every item in pick order in a single clipboard generation.
    @discardableResult
    public func place(_ clips: [Clip], plain: Bool = false) -> Bool {
        guard let first = clips.first, clips.count == 1 || !clips.contains(where: \.secret) else { return false }
        let before = pb.changeCount
        let sensitive = clips.contains { $0.secret || $0.sensitive || History.passwordApps.contains($0.app ?? "") }
        var parts = plain ? clips.map(\.plainCopy) : clips
        if plain, parts.count > 1, parts.allSatisfy({ $0.kind == .text }) {
            parts = [Clip(text: parts.map(\.text).joined(separator: "\n"))]
        }
        let mixed = parts.contains { $0.kind != parts[0].kind }
        var objects: [NSPasteboardWriting] = []
        for part in parts {
            // Release decoded bitmaps between photos, even for a large selection.
            guard let items = autoreleasepool(invoking: { part.pasteboardItems(mixed: mixed, concealed: sensitive) }) else { return false }
            objects += items
        }
        guard let placed = pb.replaceContents(with: objects, ifUnchangedSince: before) else { return false }
        clip.discard()
        generation = placed
        currentIDs = clips.count == 1 && first.id == 0 ? [] : clips.map(\.id)
        source = nil; manual = plain; consumed = false
        protected = clips.count > 1 || sensitive || Self.office.contains(first.app?.lowercased() ?? "")
        prepare()
        return pb.changeCount == generation && (generation == placed || clip.isOurs)
    }

    public func canPaste(_ n: Int) -> Bool { !consumed && generation == n && pb.changeCount == n }

    /// Leave the bytes available to the destination for a moment, but refuse another dispatch.
    public func consumeSecret() -> Bool {
        guard let id = current, id < 0, canPaste(generation) else { return false }
        consumed = true; currentIDs = []
        history?.delete(id)
        return true
    }

    public func clearHistory(pinnedToo: Bool) -> Bool {
        guard let history else { return false }
        noticeCopy()
        let removed = history.listed(currentIDs).contains { pinnedToo || !$0.pinned }
        guard history.clear(pinnedToo: pinnedToo) else { return false }
        if removed { forget(ifUnchangedSince: generation) }
        return true
    }

    public func forget(ifUnchangedSince n: Int) {
        guard generation == n, pb.changeCount == n else { return }
        generation = pb.clearContents()
        clip.discard(); currentIDs = []; consumed = false
    }

    public func restoreNow() {
        clip.restore()
        if clip.isOurs { generation = clip.ownCount }
        manual = true
    }
}

private extension Clip {
    /// A picture with no recognized words stays a picture, even in a plain paste.
    var plainCopy: Clip {
        if kind != .image { return Clip(text: wording) }
        guard let words, !words.isEmpty else { return self }
        return Clip(text: words)
    }

    func pasteboardItems(mixed: Bool, concealed: Bool) -> [NSPasteboardWriting]? {
        switch kind {
        case .text:
            let item = NSPasteboardItem()
            if let rich { item.setData(rich, forType: TextPhotos.rich) }
            item.setString(text, forType: .string)
            if concealed { item.setData(Data(), forType: ClipSession.concealed) }
            if let html { item.setData(html, forType: .html) }
            if let rtf { item.setData(rtf, forType: .rtf) }
            return [item]
        case .image:
            guard image != nil else { return nil }
            return images.map { image in
                autoreleasepool {
                    let item = NSPasteboardItem()
                    item.setData(image, forType: .png)
                    if let tiff = NSBitmapImageRep(data: image)?.tiffRepresentation(using: .lzw, factor: 0) {
                        item.setData(tiff, forType: .tiff)
                    }
                    if mixed {
                        let wrapper = FileWrapper(regularFileWithContents: image)
                        wrapper.preferredFilename = "Picture.png"
                        item.addRichText(NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper)))
                    }
                    return item
                }
            }
        case .files:
            guard !files.isEmpty else { return nil }
            if !mixed { return files.map { $0 as NSURL } }
            return files.map { url in
                let item = NSPasteboardItem()
                item.setString(url.absoluteString, forType: .fileURL)
                item.addRichText(NSAttributedString(string: url.lastPathComponent, attributes: [.link: url]))
                return item
            }
        }
    }
}

private extension NSPasteboardItem {
    /// Rich text views otherwise choose only the files or pictures and drop the surrounding text.
    func addRichText(_ text: NSAttributedString) {
        if let data = text.rtfd(from: NSRange(location: 0, length: text.length), documentAttributes: [:]) {
            setData(data, forType: .rtfd)
        }
    }
}
