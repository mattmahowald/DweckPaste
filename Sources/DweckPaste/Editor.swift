import AppKit
import Carbon.HIToolbox
import PasteCore

extension Clip {
    /// Text can be edited. Pictures, files and passwords can't, nor text with photos in it, which would lose them.
    var editable: Bool { kind == .text && inside == 0 && !secret && id > 0 }
}

/// A small window for changing a text item before pasting it. Like the cards, it takes the keys while the app you are working in stays in front.
final class Editor: NSPanel {
    private let history: History
    private let scroll = NSTextView.scrollableTextView()
    private let icon = NSImageView(), heading = NSTextField(labelWithString: ""), note = NSTextField(labelWithString: "")
    private let pasteButton = NSButton(title: "", target: nil, action: #selector(saveAndPaste))
    private var id: Int64 = 0
    /// Called after a save; `true` when the item should be pasted as well.
    var saved: ((Int64, Bool) -> Void)?

    var textView: NSTextView { scroll.documentView as! NSTextView }

    init(history: History) {
        self.history = history
        super.init(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Edit Before Pasting"
        titleVisibility = .hidden; titlebarAppearsTransparent = true; isMovableByWindowBackground = true
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        hidesOnDeactivate = false; isReleasedWhenClosed = false
        minSize = NSSize(width: 440, height: 240)

        let t = textView
        t.isRichText = false; t.allowsUndo = true; t.font = .preferredFont(forTextStyle: .body); t.textContainerInset = NSSize(width: Theme.Space.sm, height: Theme.Space.sm)
        // The words are pasted as typed. Tidying in App Rules is where quotes and dashes get changed.
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false; t.isAutomaticTextReplacementEnabled = false
        t.isAutomaticSpellingCorrectionEnabled = false; t.isAutomaticLinkDetectionEnabled = false
        t.setAccessibilityLabel("Text to paste")
        scroll.borderType = .noBorder
        let box = NSBox(); box.boxType = .custom; box.titlePosition = .noTitle; box.cornerRadius = Theme.Radius.control; box.borderWidth = 1
        box.borderColor = .separatorColor; box.fillColor = .textBackgroundColor; box.contentViewMargins = NSSize(width: 1, height: 1); box.contentView = scroll

        heading.font = .preferredFont(forTextStyle: .headline); heading.lineBreakMode = .byTruncatingTail
        note.font = .preferredFont(forTextStyle: .subheadline); note.textColor = .secondaryLabelColor; note.lineBreakMode = .byTruncatingTail
        for l in [heading, note] { l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: Theme.Size.appIcon).isActive = true; icon.heightAnchor.constraint(equalToConstant: Theme.Size.appIcon).isActive = true
        let words = NSStackView(views: [heading, note]); words.orientation = .vertical; words.alignment = .leading; words.spacing = Theme.Space.xxs
        let head = NSStackView(views: [icon, words]); head.spacing = Theme.Space.md

        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel)), save = NSButton(title: "Save", target: self, action: #selector(saveOnly))
        cancel.toolTip = "Esc"; save.toolTip = "⌘S"; pasteButton.toolTip = "⌘↩"; pasteButton.target = self
        pasteButton.keyEquivalent = "\r"; pasteButton.keyEquivalentModifierMask = .command      // for its look; the keys are handled in sendEvent
        let keys = NSTextField(labelWithString: "⌘S saves  ·  Esc cancels")
        keys.font = .preferredFont(forTextStyle: .subheadline); keys.textColor = .tertiaryLabelColor; keys.lineBreakMode = .byTruncatingTail
        keys.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let space = NSView(); space.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = NSStackView(views: [keys, space, cancel, save, pasteButton]); row.spacing = Theme.Space.sm

        let all = NSStackView(views: [head, box, row])
        all.orientation = .vertical; all.alignment = .leading; all.spacing = Theme.Space.md
        all.edgeInsets = NSEdgeInsets(top: 34, left: 18, bottom: 16, right: 18)      // below the window's close button
        for v in [head, box, row] { v.trailingAnchor.constraint(equalTo: all.trailingAnchor, constant: -18).isActive = true }
        contentView = all
    }
    override var canBecomeKey: Bool { true }

    /// Opens on one item from the history. Nothing happens for items that can't be edited.
    func open(_ id: Int64) {
        guard let c = history.clip(id: id), c.editable else { NSSound.beep(); return }
        self.id = id
        textView.string = c.text
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(NSRange(location: (c.text as NSString).length, length: 0))
        pasteButton.title = Prefs.d.bool(forKey: Key.panelPastes) ? "Save and Paste" : "Save and Copy"
        let from = Source.of(c.app)
        icon.image = from.icon ?? NSImage(systemSymbolName: c.symbol, accessibilityDescription: nil)
        heading.stringValue = [from.name.isEmpty ? c.kindName : "\(c.kindName) from \(from.name)", c.ago.isEmpty ? nil : c.ago.lowercased()].compactMap { $0 }.joined(separator: ", ")
        note.stringValue = c.html != nil || c.rtf != nil ? "Saves the words without the copied formatting. Markdown still becomes lists and bold." : "Saving changes this item in your history."
        if !isVisible, let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
        }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(textView)
    }

    @objc private func cancel() { orderOut(nil) }
    @objc private func saveOnly() { save(paste: false) }
    @objc private func saveAndPaste() { save(paste: true) }

    private func save(paste: Bool) {
        // An item with nothing in it would have nothing to paste.
        guard !textView.string.allSatisfy(\.isWhitespace), history.setText(id, textView.string) else { NSSound.beep(); return }
        orderOut(nil)
        saved?(id, paste)
    }

    /// True when the key was for the window rather than the text.
    private func handle(_ e: NSEvent) -> Bool {
        let code = Int(e.keyCode), mods = e.modifierFlags.intersection(Shortcut.usable)
        let letter = e.characters(byApplyingModifiers: [])?.lowercased() ?? ""
        if code == kVK_Escape { cancel(); return true }
        if code == kVK_Return || code == kVK_ANSI_KeypadEnter, mods == .command { save(paste: true); return true }
        if letter == "z", mods == .command || mods == [.command, .shift] {
            if mods.contains(.shift) { textView.undoManager?.redo() } else { textView.undoManager?.undo() }
            return true
        }
        guard mods == .command else { return false }
        switch letter {
        case "s": save(paste: false)
        case "w": cancel()
        default: return editSearch(letter)
        }
        return true
    }

    override func sendEvent(_ e: NSEvent) {
        // While an input method is composing, keys belong to it.
        if e.type == .keyDown, !textView.hasMarkedText(), handle(e) { return }
        super.sendEvent(e)
    }
    override func performKeyEquivalent(with e: NSEvent) -> Bool { false }
}
