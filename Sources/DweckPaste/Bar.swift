import AppKit
import Carbon.HIToolbox
import PasteCore
import SwiftUI

final class BarModel: ObservableObject {
    static let page = 100
    let history: History
    private var limit = page
    private let pinsFirst: Bool
    @Published var query = "" { didSet { if query != oldValue { limit = Self.page; reload(); selected = 0 } } }
    @Published private(set) var clips: [Clip] = []
    @Published var selected = 0
    @Published var previewing = false
    @Published var searching = false        // the simple list's search field is showing
    /// When set, the list is just these copies in this order: the ones waiting to be pasted one after another.
    private(set) var only: [Int64]?
    /// Cards picked to be pasted together, in the order they were picked.
    @Published private(set) var marked: [Int64] = []
    init(_ h: History, pinsFirst: Bool = true) { history = h; self.pinsFirst = pinsFirst }

    var clip: Clip? { clips.indices.contains(selected) ? clips[selected] : nil }
    func reload() { clips = only.map(history.listed) ?? history.search(query, limit: limit, pinsFirst: pinsFirst) }

    /// Adds a card to the ones to paste together, or takes it out again. False when it can't be joined to others:
    /// only text can, and a password never is.
    func mark(_ c: Clip) -> Bool {
        if let i = marked.firstIndex(of: c.id) { marked.remove(at: i); return true }
        guard c.kind == .text, !c.secret else { return false }
        marked.append(c.id); return true
    }
    func unmark() { marked = [] }

    func open() {
        query = ""; limit = Self.page; previewing = false; only = nil; marked = []; reload()
        // Start at the newest copy, or at the one used last.
        selected = history.options.newestFirst ? clips.firstIndex { !$0.pinned } ?? 0 : clips.firstIndex { $0.id == history.current?.id } ?? 0
    }
    /// Starts at one item, or at the top when it isn't near.
    func open(at id: Int64?, only: [Int64]? = nil) {
        self.only = only
        query = ""; limit = Self.page; reload()
        selected = clips.firstIndex { $0.id == id } ?? 0
    }
    func more() { if clips.count == limit { limit += Self.page; reload() } }
    func move(_ n: Int) {
        guard !clips.isEmpty else { return }
        if selected + n >= clips.count - 5 { more() }
        let to = selected + n
        if abs(n) == 1, history.options.wraps, !clips.indices.contains(to) { selected = to < 0 ? clips.count - 1 : 0 }
        else { selected = max(0, min(to, clips.count - 1)) }
    }
    func delete(_ id: Int64) { history.delete(id); marked.removeAll { $0 == id }; reload(); selected = max(0, min(selected, clips.count - 1)) }
    func pin(_ c: Clip) {
        history.pin(c.id, !c.pinned); reload()
        selected = clips.firstIndex { $0.id == c.id } ?? min(selected, max(0, clips.count - 1))
    }
    /// A copy made while the bar is open. Keeps the same card selected.
    func arrived() {
        let id = clip?.id; reload()
        if let id, let i = clips.firstIndex(where: { $0.id == id }) { selected = i }
    }
}

/// What letting go of the shortcut's keys does.
enum Release: String, CaseIterable {
    case moved, always, never
    var title: String {
        switch self {
        case .moved: return "Choose the item, if I moved to it"
        case .always: return "Choose the selected item"
        case .never: return "Keep the bar open"
        }
    }
}

/// The history as a row of cards along the bottom of the screen. The app you are working in stays in front.
final class Bar: NSPanel {
    enum Use { case normal, plain, copy }
    let model: BarModel
    var choose: ((Int64, Use) -> Void)?
    /// Several cards at once, as one block.
    var chooseMany: (([Int64], Use) -> Void)?
    /// Several cards to paste one after another.
    var queue: (([Int64]) -> Void)?
    var settings: (() -> Void)?
    var edit: ((Int64) -> Void)?
    /// Opens the snippet window for one item, or for a new snippet when there is none.
    var snippet: ((Int64?) -> Void)?
    private lazy var preview = Preview(model)
    private var shortcut: Shortcut?
    private var timer: Timer?
    private(set) var holding = false        // the shortcut's keys are still down
    private var moved = false
    private var escape: HotKey?
    static let height: CGFloat = 304

    init(history: History) {
        model = BarModel(history)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 900, height: Self.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Clipboard history"
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        contentView = Self.glass(radius: 24)
    }
    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); hide() }     // clicked elsewhere

    static func glass(radius r: CGFloat) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover; v.state = .active; v.blendingMode = .behindWindow
        let m = NSImage(size: NSSize(width: r * 2 + 1, height: r * 2 + 1), flipped: false) { NSBezierPath(roundedRect: $0, xRadius: r, yRadius: r).fill(); return true }
        m.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        v.maskImage = m
        return v
    }
    static func fill(_ v: NSView, with host: NSView) {
        v.subviews.forEach { $0.removeFromSuperview() }
        host.frame = v.bounds; host.autoresizingMask = [.width, .height]
        v.addSubview(host)
    }

    /// First press opens; pressing again while the keys are held moves along.
    func pressed(_ s: Shortcut) {
        if isVisible {
            if holding { step(1) } else { hide() }
            return
        }
        shortcut = s
        open()
        holding = true; moved = false
        escape = Held.claim(kVK_Escape, s) { [weak self] in self?.hide() }
        timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            if Held.escape() { self?.hide() }
            else if Held.modifiers().intersection(s.flags.subtracting(.shift)).isEmpty { self?.released() }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func open() {
        model.open()
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame.insetBy(dx: 12, dy: 12)
        let end = NSRect(x: area.minX, y: area.minY, width: area.width, height: Self.height)
        setFrame(end, display: false)
        // A fresh view each time, so the search field has the cursor.
        Self.fill(contentView!, with: NSHostingView(rootView: BarView(model: model) { [weak self] c, a in self?.act(c, a) }))
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { alphaValue = 1; makeKeyAndOrderFront(nil) }
        else {
            alphaValue = 0; setFrameOrigin(NSPoint(x: end.minX, y: end.minY - 24)); makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.16; c.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1; animator().setFrame(end, display: true)
            }
        }
        focusSearch()
        announce()
    }

    func hide() {
        timer?.invalidate(); timer = nil; escape = nil; holding = false
        preview.orderOut(nil); model.previewing = false
        if isVisible { orderOut(nil) }
    }

    private func released() {
        timer?.invalidate(); timer = nil; escape = nil; holding = false
        switch Prefs.release {
        case .moved: if moved { pick(.normal) }
        case .always: pick(.normal)
        case .never: break
        }
    }

    private func step(_ n: Int) { model.move(n); if holding { moved = true }; changed() }
    private func changed() { if model.previewing { preview.show(above: frame) } else { preview.orderOut(nil) }; announce() }
    private func announce() {
        guard let c = model.clip else { return }
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: "\(model.selected + 1): \(c.title)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    private func pick(_ u: Use) {
        guard let c = model.clip else { NSSound.beep(); return }
        hide(); choose?(c.id, u)
    }
    /// Return with cards marked: all of them as one block, or with ⌘ one paste at a time.
    private func pickMarked(_ u: Use, inTurn: Bool) {
        let ids = model.marked
        hide()
        if inTurn { queue?(ids) } else { chooseMany?(ids, u) }
    }
    private func mark(_ c: Clip) { if !model.mark(c) { NSSound.beep() }; changed() }

    /// Text can be changed before it is pasted. Pictures, files and passwords can't.
    private func edit(_ c: Clip) {
        guard c.editable else { NSSound.beep(); return }
        hide(); edit?(c.id)
    }

    enum Action { case use(Use), pin, preview, delete, more, edit, mark, snippet, newSnippet }
    private func act(_ c: Clip, _ a: Action) {
        if case .more = a { model.more(); return }
        if case .newSnippet = a { hide(); snippet?(nil); return }
        guard let i = model.clips.firstIndex(where: { $0.id == c.id }) else { return }
        model.selected = i
        switch a {
        case .use(let u): pick(u)
        case .pin: model.pin(c); changed()
        case .preview: model.previewing = true; changed()
        case .delete: model.delete(c.id); changed()
        case .edit: edit(c)
        case .mark: mark(c)
        case .snippet: hide(); snippet?(c.id)
        case .more, .newSnippet: break
        }
    }

    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    /// True when the key was for the bar rather than the search field.
    private func handle(_ e: NSEvent) -> Bool {
        let code = Int(e.keyCode), f = e.modifierFlags.intersection(Shortcut.usable)
        let letter = e.characters(byApplyingModifiers: [])?.lowercased() ?? ""
        // While the shortcut is held its keys are just "still down", so they don't change what a key means.
        let mods = holding ? f.subtracting(shortcut?.flags ?? []) : f
        if holding, code == shortcut?.code { step(f.contains(.shift) && shortcut?.flags.contains(.shift) == false ? -1 : 1); return true }
        switch code {
        case kVK_RightArrow, kVK_DownArrow: step(mods == .command ? model.clips.count : 1)
        case kVK_LeftArrow, kVK_UpArrow: step(mods == .command ? -model.clips.count : -1)
        case kVK_PageDown: step(5)
        case kVK_PageUp: step(-5)
        case kVK_Home: step(-model.clips.count)
        case kVK_End: step(model.clips.count)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            let u: Use = mods == .shift ? .plain : mods == .option ? .copy : .normal
            if model.marked.isEmpty { pick(u) } else { pickMarked(u, inTurn: mods == .command) }
        case kVK_Escape:
            if model.previewing { model.previewing = false; changed() } else if !model.marked.isEmpty { model.unmark() } else if !model.query.isEmpty { model.query = "" } else { hide() }
        case kVK_Space where mods.isEmpty && (model.query.isEmpty || model.previewing): model.previewing.toggle(); changed()
        case kVK_Delete, kVK_ForwardDelete:
            guard mods == .command || mods == .option, let c = model.clip else { return false }
            model.delete(c.id); changed()
        default:
            if let n = Self.digits.firstIndex(of: code), holding ? mods.isEmpty : mods == .command || mods == [.command, .shift] {
                guard model.clips.indices.contains(n) else { NSSound.beep(); return true }
                model.selected = n; pick(mods.contains(.shift) ? .plain : .normal); return true
            }
            if letter == "p", mods == .option || mods == .command, let c = model.clip { model.pin(c); changed(); return true }
            if letter == "s", mods == .option, let c = model.clip { mark(c); return true }
            if letter == "c", mods == .command, (firstResponder as? NSTextView)?.selectedRange().length ?? 0 == 0 { pick(.copy); return true }
            if letter == "e", mods == .command, let c = model.clip { edit(c); return true }
            if letter == ",", mods == .command { hide(); settings?(); return true }
            if letter == "s", mods == .command { if let c = model.clip, !c.secret { hide(); snippet?(c.id) } else { NSSound.beep() }; return true }
            if letter == "n", mods == .command { hide(); snippet?(nil); return true }
            if mods == .command, editSearch(letter) { return true }
            return holding      // a letter with the shortcut held isn't typing
        }
        return true
    }

    override func sendEvent(_ e: NSEvent) {
        // While an input method is composing, keys belong to it.
        if e.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true, handle(e) { return }
        // An ordinary mouse wheel only turns up and down; the cards go sideways.
        if e.type == .scrollWheel, abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX), let c = e.cgEvent?.copy() {
            for (up, side) in [(CGEventField.scrollWheelEventDeltaAxis1, CGEventField.scrollWheelEventDeltaAxis2), (.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2)] {
                c.setIntegerValueField(side, value: c.getIntegerValueField(up)); c.setIntegerValueField(up, value: 0)
            }
            c.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: c.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)); c.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
            if let s = NSEvent(cgEvent: c) { super.sendEvent(s); return }
        }
        super.sendEvent(e)
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { false }
}

extension NSPanel {
    /// SwiftUI doesn't reliably give the field the cursor in panels like these.
    func focusSearch(_ tries: Int = 5) {
        func field(_ v: NSView) -> NSTextField? { (v as? NSTextField).flatMap { $0.isEditable ? $0 : nil } ?? v.subviews.lazy.compactMap(field).first }
        contentView?.layoutSubtreeIfNeeded()
        if let f = contentView.flatMap(field) { if !(firstResponder is NSTextView) { makeFirstResponder(f) } }
        else if tries > 0 { DispatchQueue.main.async { [weak self] in self?.focusSearch(tries - 1) } }
    }
    func pasteIntoSearch() { (firstResponder as? NSTextView)?.pasteAsPlainText(nil) }
    /// There is no menu bar to supply the usual editing keys.
    func editSearch(_ letter: String) -> Bool {
        guard let t = firstResponder as? NSTextView else { return false }
        switch letter {
        case "a": t.selectAll(nil)
        case "x": t.cut(nil)
        case "c": t.copy(nil)
        case "v": t.pasteAsPlainText(nil)
        default: return false
        }
        return true
    }
}

/// The whole of one item, above the bar.
final class Preview: NSPanel {
    private let model: BarModel
    init(_ m: BarModel) {
        model = m
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Preview"
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        contentView = Bar.glass(radius: 18)
    }
    override var canBecomeKey: Bool { false }       // the bar keeps the keys

    func show(above bar: NSRect) {
        guard let id = model.clip?.id, let c = model.history.clip(id: id), let area = NSScreen.screens.first(where: { $0.frame.intersects(bar) })?.visibleFrame else { orderOut(nil); return }
        let w = min(680, area.width - 40)
        let (img, h) = Self.layout(c, model.history, width: w, room: area.maxY - bar.maxY - 24) { [weak self] in if self?.isVisible == true, self?.model.clip?.id == id { self?.show(above: bar) } }
        setFrame(NSRect(x: bar.midX - w / 2, y: bar.maxY + 12, width: w, height: h), display: true)
        Bar.fill(contentView!, with: NSHostingView(rootView: PreviewView(clip: c, image: img)))
        orderFront(nil)
    }

    /// The picture to show for an item, when it has one, and how tall the panel should be. `arrived` runs when a better picture is ready.
    static func layout(_ c: Clip, _ history: History, width w: CGFloat, room: CGFloat, arrived: (() -> Void)? = nil) -> (image: NSImage?, height: CGFloat) {
        var img = (c.image ?? (c.link != nil ? history.thumb(c.id) : nil)).flatMap(NSImage.init(data:))
        // A file is drawn by Quick Look, which takes a moment: the card's small drawing stands in until the large one is here.
        if !c.secret, let f = c.files.first { img = FileThumbs.shared.image(f, large: true, arrived: arrived) ?? FileThumbs.shared.image(f) }
        if img == nil { img = Thumbs.drawing(c, history) }
        // As tall as the text needs, within reason.
        let text = NSAttributedString(string: String(c.text.prefix(5_000)), attributes: [.font: NSFont.systemFont(ofSize: 13)])
            .boundingRect(with: NSSize(width: w - 40, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        var h = min(room, max(120, min(460, text * 1.18 + 76)))
        if c.kind == .files { h = min(room, max(200, min(560, (img?.size.height ?? 64) + min(text, 70) + 86))) }
        else if let s = img?.size, s.width > 0 { h = min(room, max(160, min(560, (w - 32) * s.height / s.width + (c.kind == .image ? 72 : 130)))) }
        return (img, h)
    }
}
