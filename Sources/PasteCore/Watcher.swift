import AppKit

/// Decides what belongs on the clipboard as copies happen and apps come to the front.
public final class Watcher {
    private let pb: NSPasteboard
    public let clip: ClipSession
    private let rule: (String?) -> Format
    /// Called for each new copy, before anything is converted.
    public var onCopy: (() -> Void)?
    /// Clean-ups for a paste into `front` of words that came from `origin`. None until the app says otherwise.
    public var cleanups: (_ front: String?, _ origin: String?) -> Cleanups = { _, _ in .none }
    public private(set) var front: String?      // active app
    private var source: String?                 // app the current copy came from
    private var origin: String?                 // app its words came from, which a remembered copy keeps
    private var seen: Int
    private var manual = false                  // chosen from the menu: keep until the next copy
    private var forms: PictureForms?            // makes the other forms of the picture on the clipboard, when asked
    public var paused = false { didSet { paused ? pause() : prepare() } }

    public init(_ pb: NSPasteboard = .general, front: String?, rule: @escaping (String?) -> Format) {
        self.pb = pb; self.front = front; self.rule = rule
        clip = ClipSession(pb); seen = pb.changeCount
    }

    public var converted: Bool { clip.changed }

    public func noticeCopy() {
        guard pb.changeCount != seen else { return }
        seen = pb.changeCount
        if !clip.isOurs { source = front; origin = front; manual = false; onCopy?() }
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
        if front == source { clip.apply(.original) } else { clip.apply(rule(front), cleanups: cleanups(front, origin)) }
        seen = pb.changeCount
    }

    @discardableResult
    public func convertNow(_ f: Format) -> Bool {
        noticeCopy()
        manual = clip.apply(f, cleanups: cleanups(front, origin))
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
                // The picture goes back as it was copied, so a GIF still moves and a PDF keeps its pages. PNG and TIFF are on offer beside it.
                let type = Pictures.type(d) ?? .png
                i.setData(d, forType: type)
                forms = PictureForms(d); i.setDataProvider(forms!, forTypes: [.png, .tiff].filter { $0 != type })
            } else {
                i.setString(c.text, forType: .string)
                if c.secret { i.setData(Data(), forType: ClipSession.concealed) }    // other clipboard apps leave these alone
                if !plain, let h = c.html { i.setData(h, forType: .html) }
                if !plain, let r = c.rtf { i.setData(r, forType: .rtf) }
            }
            pb.writeObjects([i])
        }
        seen = pb.changeCount
        source = nil; origin = c.app; manual = plain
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
