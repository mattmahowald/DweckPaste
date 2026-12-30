import AppKit
import PasteCore
import SwiftUI

/// What is being typed in the snippet window.
final class SnippetDraft: ObservableObject {
    let clip: Clip?         // nil for a new snippet
    @Published var name: String
    @Published var text: String
    init(_ c: Clip?) { clip = c; name = c?.name ?? ""; text = c?.text ?? "" }

    /// Pictures and files can be named, but only text can be reworded.
    var hasText: Bool { clip.map { $0.kind == .text } ?? true }
    var canSave: Bool {
        let named = !name.allSatisfy(\.isWhitespace)
        return clip == nil ? named && !text.allSatisfy(\.isWhitespace) : !hasText || !text.isEmpty
    }
}

/// A small window that names a copy, rewords it, or makes a snippet from nothing.
final class SnippetEditor {
    private let history: History
    private var window: NSWindow?
    private(set) var draft: SnippetDraft?
    /// Called as the window opens, so the clipboard can be put back the way it was copied.
    var opened: (() -> Void)?
    init(history: History) { self.history = history }

    var isOpen: Bool { window?.isVisible ?? false }

    func open(_ id: Int64?) {
        let clip = id.flatMap { history.clip(id: $0) }
        if id != nil, clip == nil || clip?.secret == true { NSSound.beep(); return }
        close()
        let d = SnippetDraft(clip)
        let w = EditingWindow(contentViewController: NSHostingController(rootView: SnippetView(draft: d, save: { [weak self] in self?.save() }, cancel: { [weak self] in self?.close() })))
        w.title = clip == nil ? "New Snippet" : clip?.name == nil ? "Save as Snippet" : "Edit Snippet"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        draft = d; window = w
        opened?()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func save() {
        guard let d = draft, d.canSave else { NSSound.beep(); return }
        if let c = d.clip {
            let edited = d.hasText && d.text != c.text ? d.text : nil
            guard history.rename(c.id, d.name, text: edited) else { NSSound.beep(); return }
        } else if history.addSnippet(name: d.name, text: d.text) == nil { NSSound.beep(); return }
        close()
    }

    func close() { window?.close(); window = nil; draft = nil }
}

/// The app has no menu bar, so nothing else supplies the usual editing keys.
private final class EditingWindow: NSWindow {
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: e) { return true }
        let f = e.modifierFlags.intersection(Shortcut.usable)
        let action: Selector
        switch (e.charactersIgnoringModifiers?.lowercased() ?? "", f) {
        case ("x", .command): action = #selector(NSText.cut(_:))
        case ("c", .command): action = #selector(NSText.copy(_:))
        case ("v", .command): action = #selector(NSText.paste(_:))
        case ("a", .command): action = #selector(NSText.selectAll(_:))
        case ("z", .command): action = Selector(("undo:"))
        case ("z", [.command, .shift]): action = Selector(("redo:"))
        case ("w", .command): close(); return true
        default: return false
        }
        return NSApp.sendAction(action, to: nil, from: self)
    }
}

struct SnippetView: View {
    @ObservedObject var draft: SnippetDraft
    let save: () -> Void, cancel: () -> Void
    @FocusState private var naming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Name, such as “Email signature”", text: $draft.name).textFieldStyle(.roundedBorder).focused($naming).accessibilityLabel("Name")
            if draft.hasText {
                TextEditor(text: $draft.text).font(.system(size: 13)).scrollContentBackground(.hidden).padding(6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.15)))
                    .frame(height: 190).accessibilityLabel("Text")
                Text(verbatim: "Type or paste the text. Lines that start with “- ” or “1. ” and words in **stars** paste as real lists and bold in Word, Mail and your other apps with a rule.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if let c = draft.clip {
                Label(c.firstLine(60), systemImage: c.symbol).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                Text("Snippets stay pinned until you delete them.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction).disabled(!draft.canSave)
            }
        }
        .padding(20).frame(width: 480)
        .onAppear { naming = true }
    }
}
