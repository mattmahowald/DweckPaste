import AppKit
import Carbon.HIToolbox
import PasteCore
import SwiftUI

/// The plain list for the paste shortcut. A quick press pastes as usual; holding the keys shows the history,
/// Space shows the whole of an item, and F turns it into a small search that stays open.
final class SimpleList: NSPanel {
    let model: BarModel
    var choose: ((Int64) -> Void)?
    /// Nothing else was picked, so paste what is on the clipboard.
    var usual: ((_ after: Double) -> Void)?
    /// Esc was pressed, which also stops pasting in order.
    var escaped: (() -> Void)?
    private lazy var preview = Preview(model)
    private var paused: SystemShortcutsPaused?
    private var shortcut: Shortcut?
    private var timer: Timer?
    private var since = Date()
    private var claimed: [HotKey?] = []
    private(set) var holding = false
    private var moved = false
    private var current: Int64?
    private var queue: [Int64]?
    static let delay = 0.2      // long enough that ordinary pasting never flashes the list

    init(history: History) {
        model = BarModel(history, pinsFirst: false)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 420, height: 340), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Clipboard history"
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false; isReleasedWhenClosed = false
        contentView = Glass.panel(radius: Theme.Radius.list)
    }
    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); if isVisible { cancel() } }     // clicked elsewhere

    /// `queue` is the copies waiting to be pasted in order; the list then shows only those.
    func pressed(_ s: Shortcut, current: Int64?, queue: [Int64]? = nil) {
        if holding { step(1); return }
        shortcut = s; holding = true; moved = false; since = Date()
        self.current = current; self.queue = queue
        claimed = [Held.claim(kVK_Escape, s) { [weak self] in self?.escape() }, Held.claim(kVK_ANSI_F, s) { [weak self] in self?.search() }]
        timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in self?.watch() }
        RunLoop.main.add(timer!, forMode: .common)
    }
    private func watch() {
        guard let s = shortcut else { return }
        if Held.escape() { escape() }
        else if Held.modifiers().intersection(s.flags.subtracting(.shift)).isEmpty {
            if model.searching { stop() } else { finish() }     // letting go to type mustn't paste
        }
        else if !isVisible, Date().timeIntervalSince(since) > Self.delay { show() }
    }

    func show() {
        guard !isVisible else { return }
        model.open(at: queue?.first ?? current, only: queue)
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let h = CGFloat(min(max(model.clips.count, 1), 10)) * SimpleView.row + 16 + (model.only == nil ? 0 : SimpleView.caption)
        setFrame(NSRect(x: area.midX - 210, y: area.midY - h / 2, width: 420, height: h), display: false)
        Glass.fill(contentView!, with: NSHostingView(rootView: SimpleView(model: model) { [weak self] i in
            guard let self else { return }
            self.model.selected = i; self.moved = true; self.finish()
        }))
        makeKeyAndOrderFront(nil); announce()
        if holding { paused = SystemShortcutsPaused() }
    }
    private func showPreview() { if model.previewing { preview.show(above: frame, beside: true) } else { preview.orderOut(nil) } }
    func togglePreview() { guard model.clip != nil else { NSSound.beep(); return }; model.previewing.toggle(); showPreview() }
    /// Left and right flip through the photos of a stack while it is previewed. False when there is nothing to flip.
    private func flip(_ n: Int) -> Bool {
        guard model.previewing, let c = model.clip, c.isStack else { return false }
        if model.flip(c, n) {
            showPreview()
            NSAccessibility.post(element: self, notification: .announcementRequested,
                                 userInfo: [.announcement: "Photo \(model.page(c) + 1) of \(c.photos)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        return true
    }
    func search() {
        guard holding || isVisible, !model.searching, queue == nil else { return }
        show(); moved = true
        setFrame(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height + SimpleView.field), display: true)
        model.searching = true
        showPreview()
        focusSearch()
    }
    func step(_ n: Int) { show(); model.move(n); moved = true; showPreview(); announce() }
    private func announce() {
        guard let c = model.clip else { return }
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: "\(model.selected + 1): \(c.title)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func stop() { timer?.invalidate(); timer = nil; claimed = []; paused = nil; holding = false }
    func cancel() { stop(); queue = nil; model.searching = false; model.previewing = false; preview.orderOut(nil); if isVisible { orderOut(nil) } }
    private func escape() { cancel(); escaped?() }
    func finish() {
        guard holding || model.searching else { return }
        if model.searching, model.clip == nil { NSSound.beep(); return }
        let shown = isVisible, id = moved ? model.clip?.id : nil
        cancel()
        if let id { choose?(id) } else { usual?(shown ? 0.1 : 0) }      // the app needs a moment to get its cursor back
    }

    /// True when the key was for the list rather than the search field.
    private func handleSearch(_ e: NSEvent) -> Bool {
        switch Int(e.keyCode) {
        case kVK_DownArrow: step(1)
        case kVK_UpArrow: step(-1)
        case kVK_PageDown: step(10)
        case kVK_PageUp: step(-10)
        case kVK_Return, kVK_ANSI_KeypadEnter: finish()
        case kVK_Escape: if model.previewing { togglePreview() } else { escape() }
        // A space can start no search, so an empty field gives it to the preview.
        case kVK_Space where model.query.isEmpty || model.previewing: if !e.isARepeat { togglePreview() }
        case kVK_LeftArrow, kVK_RightArrow: return flip(Int(e.keyCode) == kVK_RightArrow ? 1 : -1)
        default:
            guard e.modifierFlags.contains(.command) else {
                if model.previewing { togglePreview() }     // typing changes what is listed
                return false
            }
            let letter = e.characters(byApplyingModifiers: [])?.lowercased() ?? ""
            return editSearch(letter) || holding || letter == "f"
        }
        return true
    }
    override func sendEvent(_ e: NSEvent) {
        // While an input method is composing, keys belong to it.
        if e.type == .keyDown, model.searching, (firstResponder as? NSTextView)?.hasMarkedText() != true, handleSearch(e) { return }
        super.sendEvent(e)
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if model.searching { return false }
        keyDown(with: e); return true
    }
    override func keyDown(with e: NSEvent) {
        switch Int(e.keyCode) {
        case kVK_Space: if !e.isARepeat { togglePreview() }
        case kVK_RightArrow where flip(1), kVK_LeftArrow where flip(-1): break
        case kVK_DownArrow, kVK_RightArrow: step(1)
        case kVK_UpArrow, kVK_LeftArrow: step(-1)
        case kVK_PageDown: step(10)
        case kVK_PageUp: step(-10)
        case kVK_Home: step(-model.clips.count)
        case kVK_End: step(model.clips.count)
        case kVK_Return, kVK_ANSI_KeypadEnter: finish()
        case kVK_Escape: escape()
        case kVK_Delete: if let c = model.clip { model.delete(c.id); if model.clip == nil { model.previewing = false }; showPreview(); announce() }
        // The key that opened the list may still be down, and repeating.
        case let c where c == shortcut?.code: if !e.isARepeat { step(e.modifierFlags.contains(.shift) && shortcut?.flags.contains(.shift) == false ? -1 : 1) }
        case _ where e.characters(byApplyingModifiers: [])?.lowercased() == "f": search()
        default: NSSound.beep()
        }
    }
}

struct SimpleView: View {
    static let row = Theme.Size.control, field: CGFloat = 44, caption: CGFloat = 26
    @ObservedObject var model: BarModel
    let pick: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if model.searching {
                SearchWell(text: $model.query, capsule: false, clears: false)
                    .padding(.horizontal, Theme.Space.sm).padding(.top, Theme.Space.sm).frame(height: Self.field, alignment: .top)
            }
            if model.only != nil {
                Label("Pasting in order. Press Esc to stop.", systemImage: "list.number").font(Theme.Fonts.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.xl).frame(height: Self.caption, alignment: .bottom)
            }
            if model.searching, model.clips.isEmpty { Text("No matches").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) } else { list }
        }
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.clips.enumerated()), id: \.element.id) { i, c in
                        SimpleRow(clip: c, on: i == model.selected)
                            .onTapGesture { pick(i) }
                            .onAppear { if i == model.clips.count - 1 { model.more() } }
                    }
                }
                // One highlight that glides from row to row, rather than one that blinks off and on.
                .background(alignment: .top) {
                    RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.Colors.selection)
                        .frame(height: Self.row).offset(y: CGFloat(model.selected) * Self.row)
                        .opacity(model.clips.isEmpty ? 0 : 1)
                        .motion(Theme.Motion.select, value: model.selected)
                }
                .padding(Theme.Space.sm)
            }
            .onAppear { if let id = model.clip?.id { scroll.scrollTo(id) } }
            .onChange(of: model.selected) { if let id = model.clip?.id { scroll.scrollTo(id) } }
        }
    }
}

/// One copy in the simple list: what kind it is, and its first line.
private struct SimpleRow: View {
    let clip: Clip, on: Bool

    var body: some View {
        HStack(spacing: Theme.Space.sm) {
            Image(systemName: clip.symbol).font(Theme.Fonts.callout).frame(width: 18).foregroundStyle(on ? AnyShapeStyle(Theme.Colors.onAccent) : AnyShapeStyle(.secondary)).accessibilityLabel(clip.kindName)
            if let n = clip.name { Text(n).font(Theme.Fonts.headline).lineLimit(1).layoutPriority(1) }
            Text(clip.firstLine(90)).font(Theme.Fonts.body).lineLimit(1).opacity(clip.name == nil ? 1 : 0.7)
            Spacer(minLength: 0)
            if clip.pinned { Image(systemName: "pin.fill").font(Theme.Fonts.micro).accessibilityLabel("Pinned") }
        }
        .padding(.horizontal, Theme.Space.md).frame(height: SimpleView.row)
        .foregroundStyle(on ? AnyShapeStyle(Theme.Colors.onAccent) : AnyShapeStyle(.primary))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
