import AppKit

/// Decides what belongs on the clipboard as copies happen and apps come to the front.
public final class Watcher {
    private let pb: NSPasteboard
    public let clip: ClipSession
    private let rule: (String?) -> Format
    /// Called for each new copy, before anything is converted.
    public var onCopy: (() -> Void)?
    public private(set) var front: String?      // active app
    private var source: String?                 // app the current copy came from
    private var seen: Int
    private var manual = false                  // chosen from the menu: keep until the next copy
    public var paused = false { didSet { paused ? pause() : prepare() } }

    public init(_ pb: NSPasteboard = .general, front: String?, rule: @escaping (String?) -> Format) {
        self.pb = pb; self.front = front; self.rule = rule
        clip = ClipSession(pb); seen = pb.changeCount
    }

    public var converted: Bool { clip.isOurs && clip.current != .original }

    public func noticeCopy() {
        guard pb.changeCount != seen else { return }
        seen = pb.changeCount
        if !clip.isOurs { source = front; manual = false; onCopy?() }
    }

    public func activated(_ id: String?) {
        noticeCopy()            // a copy made just before switching still belongs to the previous app
        front = id
        prepare()
    }

    public func ruleChanged() { manual = false; prepare() }

    private func prepare() {
        noticeCopy()
        guard !paused, !manual else { return }
        // Pasting back where it came from needs no help.
        clip.apply(front == source ? .original : rule(front))
        seen = pb.changeCount
    }

    @discardableResult
    public func convertNow(_ f: Format) -> Bool {
        noticeCopy()
        manual = clip.apply(f)
        seen = pb.changeCount
        return manual
    }

    /// Puts a remembered copy on the clipboard, in the right format for the app in front.
    /// `plain` leaves out all formatting and isn't converted.
    public func place(_ c: Clip, plain: Bool = false) {
        pb.clearContents()
        if c.kind == .files, !plain { pb.writeObjects(c.files.map { $0 as NSURL }) }
        else {
            let i = NSPasteboardItem()
            if let d = c.image {
                i.setData(d, forType: .png)
                if let t = NSBitmapImageRep(data: d)?.tiffRepresentation(using: .lzw, factor: 0) { i.setData(t, forType: .tiff) }     // older apps want this
            } else {
                i.setString(c.text, forType: .string)
                if c.secret { i.setData(Data(), forType: ClipSession.concealed) }    // other clipboard apps leave these alone
                if !plain, let h = c.html { i.setData(h, forType: .html) }
                if !plain, let r = c.rtf { i.setData(r, forType: .rtf) }
            }
            pb.writeObjects([i])
        }
        seen = pb.changeCount
        source = nil; manual = plain
        prepare()
    }

    /// Empties the clipboard if it still holds `text`, in either form.
    public func forget(_ text: String) {
        guard clip.isOurs || pb.string(forType: .string) == text else { return }
        clip.discard()
        pb.clearContents()
        seen = pb.changeCount
    }

    public var changeCount: Int { pb.changeCount }
    /// Empties the clipboard unless something else has been copied since.
    public func forget(ifUnchangedSince n: Int) { if pb.changeCount == n { forgetAll() } }
    public func forgetAll() { clip.discard(); pb.clearContents(); seen = pb.changeCount }

    public func restoreNow() { clip.restore(); seen = pb.changeCount; manual = true }
    private func pause() { clip.restore(); seen = pb.changeCount; manual = false }
}
