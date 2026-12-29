import AppKit
import Carbon.HIToolbox
import PasteCore

/// The floating history view. It never takes focus from the app you are working in.
final class HistoryPanel: NSPanel {
    private let history: History
    private let label = NSTextField(wrappingLabelWithString: "")
    private let count = NSTextField(labelWithString: "")
    private var timer: Timer?
    private var shortcut: Shortcut?
    var choose: ((Int64) -> Void)?
    var search: (() -> Void)?

    init(history: History) {
        self.history = history
        super.init(contentRect: NSRect(x: 0, y: 0, width: 360, height: 300), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false
        isReleasedWhenClosed = false
        appearance = NSAppearance(named: .darkAqua)
        title = "Clipboard history"

        let back = NSVisualEffectView()
        back.material = .hudWindow; back.state = .active; back.blendingMode = .behindWindow
        back.maskImage = NSImage(size: NSSize(width: 41, height: 41), flipped: false) { r in
            NSBezierPath(roundedRect: r, xRadius: 20, yRadius: 20).fill(); return true
        }
        back.maskImage?.capInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        contentView = back
        label.font = .systemFont(ofSize: 14); label.textColor = .labelColor
        label.maximumNumberOfLines = 13; label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        count.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium); count.textColor = .secondaryLabelColor
        for v in [label, count] { v.translatesAutoresizingMaskIntoConstraints = false; back.addSubview(v) }
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 22),
            label.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -22),
            label.centerYAnchor.constraint(equalTo: back.centerYAnchor, constant: -10),
            label.topAnchor.constraint(greaterThanOrEqualTo: back.topAnchor, constant: 20),
            count.centerXAnchor.constraint(equalTo: back.centerXAnchor),
            count.bottomAnchor.constraint(equalTo: back.bottomAnchor, constant: -14),
            label.bottomAnchor.constraint(lessThanOrEqualTo: count.topAnchor, constant: -10),
        ])
    }

    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); hide() }     // clicked elsewhere

    /// First press opens; further presses go down the list.
    func pressed(_ s: Shortcut) {
        shortcut = s
        guard history.count > 0 else { NSSound.beep(); return }
        if isVisible { history.step(1); refresh(); return }
        refresh()
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
        makeKeyAndOrderFront(nil)
        guard !Prefs.d.bool(forKey: Key.sticky) else { return }
        // Letting go of the shortcut's modifier keys picks the item shown.
        timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            guard let self, let s = self.shortcut else { return }
            if NSEvent.modifierFlags.intersection(s.flags.subtracting(.shift)).isEmpty { self.pick() }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func hide() { timer?.invalidate(); timer = nil; if isVisible { orderOut(nil) } }
    private func pick() { let id = history.current?.id; hide(); if let id { choose?(id) } }

    func refresh() {
        guard let c = history.current else { hide(); return }
        let t = String(c.text.prefix(2000)).trimmingCharacters(in: .newlines)
        label.stringValue = t
        switch PanelAlign(rawValue: Prefs.d.string(forKey: Key.align) ?? "") ?? .center {
        case .center: label.alignment = .center
        case .left: label.alignment = .left
        case .right: label.alignment = .right
        case .smart: label.alignment = t.contains("\n") ? .left : .center
        }
        count.stringValue = "\((history.position + 1).formatted()) of \(history.count.formatted())"
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: "\(history.position + 1): \(c.title)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    override func performKeyEquivalent(with e: NSEvent) -> Bool { keyDown(with: e); return true }
    override func keyDown(with e: NSEvent) {
        let code = Int(e.keyCode)
        if code == shortcut?.code { history.step(e.modifierFlags.contains(.shift) ? -1 : 1); refresh(); return }
        switch code {
        case kVK_Escape: hide(); return
        case kVK_Return, kVK_ANSI_KeypadEnter: pick(); return
        case kVK_DownArrow, kVK_RightArrow: history.step(1)
        case kVK_UpArrow, kVK_LeftArrow: history.step(-1)
        case kVK_PageDown: history.step(10)
        case kVK_PageUp: history.step(-10)
        case kVK_Home: history.go(to: 0)
        case kVK_End: history.go(to: history.count - 1)
        case kVK_Delete, kVK_ForwardDelete: if let id = history.current?.id { history.delete(id) }
        default:
            if e.characters(byApplyingModifiers: [])?.lowercased() == "f" { hide(); search?(); return }
            // charactersIgnoringModifiers keeps Shift, which only matters on layouts that shift for digits.
            guard let ch = e.characters(byApplyingModifiers: [])?.first, let n = ch.wholeNumberValue else { return }
            history.go(to: n == 0 ? 9 : n - 1)
        }
        refresh()
    }
}
