import AppKit
import Carbon.HIToolbox
import PasteCore
import SwiftUI

/// The plain list for the paste shortcut. A quick press pastes as usual; holding the keys shows the history,
/// and F then turns it into a small search that stays open.
final class SimpleList: NSPanel {
    let model: BarModel
    var choose: ((Int64) -> Void)?
    /// Nothing else was picked, so paste what is on the clipboard.
    var usual: ((_ after: Double) -> Void)?
    /// Esc was pressed, which also stops pasting in order.
    var escaped: (() -> Void)?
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
        contentView = Bar.glass(radius: 16)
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
        Bar.fill(contentView!, with: NSHostingView(rootView: SimpleView(model: model) { [weak self] i in
            guard let self else { return }
            self.model.selected = i; self.moved = true; self.finish()
        }))
        makeKeyAndOrderFront(nil); announce()
    }
    func search() {
        guard holding || isVisible, !model.searching, queue == nil else { return }
        show(); moved = true
        setFrame(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height + SimpleView.field), display: true)
        model.searching = true
        focusSearch()
    }
    func step(_ n: Int) { show(); model.move(n); moved = true; announce() }
    private func announce() {
        guard let c = model.clip else { return }
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: "\(model.selected + 1): \(c.title)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func stop() { timer?.invalidate(); timer = nil; claimed = []; holding = false }
    func cancel() { stop(); queue = nil; model.searching = false; if isVisible { orderOut(nil) } }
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
        case kVK_Escape: escape()
        default:
            guard e.modifierFlags.contains(.command) else { return false }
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
        case kVK_DownArrow, kVK_RightArrow: step(1)
        case kVK_UpArrow, kVK_LeftArrow: step(-1)
        case kVK_PageDown: step(10)
        case kVK_PageUp: step(-10)
        case kVK_Home: step(-model.clips.count)
        case kVK_End: step(model.clips.count)
        case kVK_Return, kVK_ANSI_KeypadEnter: finish()
        case kVK_Escape: escape()
        case kVK_Delete: if let c = model.clip { model.delete(c.id); announce() }
        case let c where c == shortcut?.code: step(e.modifierFlags.contains(.shift) && shortcut?.flags.contains(.shift) == false ? -1 : 1)
        case _ where e.characters(byApplyingModifiers: [])?.lowercased() == "f": search()
        default: NSSound.beep()
        }
    }
}

struct SimpleView: View {
    static let row: CGFloat = 32, field: CGFloat = 44, caption: CGFloat = 26
    @ObservedObject var model: BarModel
    let pick: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if model.searching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField("Type to search", text: $model.query).textFieldStyle(.plain)
                }
                .font(.system(size: 14)).padding(.horizontal, 12).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(0.07)))
                .padding(.horizontal, 8).padding(.top, 8).frame(height: Self.field, alignment: .top)
            }
            if model.only != nil {
                Text("Pasting in order. Press Esc to stop.").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).frame(height: Self.caption, alignment: .bottom)
            }
            if model.searching, model.clips.isEmpty { Text("No matches").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) } else { list }
        }
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.clips.enumerated()), id: \.element.id) { i, c in
                        let on = i == model.selected
                        HStack(spacing: 9) {
                            Image(systemName: c.symbol).font(.system(size: 12)).frame(width: 18).foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)).accessibilityLabel(c.kindName)
                            if let n = c.name { Text(n).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1) }
                            Text(c.firstLine(90)).font(.system(size: 13)).lineLimit(1).opacity(c.name == nil ? 1 : 0.7)
                            Spacer(minLength: 0)
                            if c.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).accessibilityLabel("Pinned") }
                        }
                        .padding(.horizontal, 10).frame(height: Self.row)
                        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color(nsColor: .selectedContentBackgroundColor) : .clear))
                        .contentShape(Rectangle())
                        .onTapGesture { pick(i) }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        .onAppear { if i == model.clips.count - 1 { model.more() } }
                    }
                }
                .padding(8)
            }
            .onAppear { if let id = model.clip?.id { scroll.scrollTo(id) } }
            .onChange(of: model.selected) { if let id = model.clip?.id { scroll.scrollTo(id) } }
        }
    }
}
