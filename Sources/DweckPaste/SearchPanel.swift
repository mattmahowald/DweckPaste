import AppKit
import Carbon.HIToolbox
import PasteCore
import SwiftUI

final class SearchModel: ObservableObject {
    static let most = 200
    let history: History
    @Published var query = "" { didSet { if query != oldValue { reload() } } }
    @Published private(set) var results: [Clip] = []
    @Published var selected = 0
    init(_ h: History) { history = h }

    func reload() { results = history.search(query, limit: Self.most); selected = 0 }
    func move(_ n: Int) { selected = max(0, min(selected + n, results.count - 1)) }
    var clip: Clip? { results.indices.contains(selected) ? results[selected] : nil }
    func delete() {
        guard let c = clip else { return }
        let keep = selected
        history.delete(c.id); reload(); selected = max(0, min(keep, results.count - 1))
    }
}

/// Search box and results. Like the history panel, it leaves the app you are working in in front.
final class SearchPanel: NSPanel {
    let model: SearchModel
    var choose: ((Int64) -> Void)?

    init(history: History) {
        model = SearchModel(history)
        super.init(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420), styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Search History"
        titleVisibility = .hidden; titlebarAppearsTransparent = true
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
        level = .floating; hidesOnDeactivate = false; isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }
    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); orderOut(nil) }

    func open() {
        model.query = ""; model.reload()
        contentView = NSHostingView(rootView: SearchView(model: model) { [weak self] in self?.pick() })   // fresh, so the field has focus
        let area = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        setFrame(NSRect(x: area.midX - 280, y: area.midY - 160, width: 560, height: 420), display: true)
        makeKeyAndOrderFront(nil)
    }

    private func pick() { guard let c = model.clip else { NSSound.beep(); return }; orderOut(nil); choose?(c.id) }

    override func sendEvent(_ e: NSEvent) {
        // While an input method is composing, these keys belong to it.
        if e.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true {
            switch Int(e.keyCode) {
            case kVK_DownArrow: model.move(1); return
            case kVK_UpArrow: model.move(-1); return
            case kVK_PageDown: model.move(8); return
            case kVK_PageUp: model.move(-8); return
            case kVK_Return, kVK_ANSI_KeypadEnter: pick(); return
            case kVK_Escape: orderOut(nil); return
            case kVK_Delete where e.modifierFlags.contains(.command): model.delete(); return
            default: break
            }
        }
        super.sendEvent(e)
    }
}

private struct SearchView: View {
    @ObservedObject var model: SearchModel
    let pick: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search \(model.history.count.formatted()) items", text: $model.query)
                    .textFieldStyle(.plain).focused($focused)
            }
            .font(.title3).padding(.horizontal, 16).padding(.vertical, 14)
            Divider()
            if model.results.isEmpty {
                Text(model.query.isEmpty ? "No copies yet" : "No matches").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(model.results.enumerated()), id: \.element.id) { i, c in row(i, c) }
                            if model.results.count == SearchModel.most {
                                Text("Showing the newest \(SearchModel.most). Type more to narrow it down.").font(.callout).foregroundStyle(.secondary).padding(10)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: model.selected) { _, i in if model.results.indices.contains(i) { scroll.scrollTo(model.results[i].id) } }
                }
            }
        }
        .ignoresSafeArea()
        .onAppear { focused = true }
    }

    private func row(_ i: Int, _ c: Clip) -> some View {
        let on = i == model.selected
        return HStack {
            Text(c.firstLine(120)).lineLimit(1)
            Spacer(minLength: 12)
            if let d = c.date { Text(d, format: .relative(presentation: .named)).foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)).lineLimit(1).layoutPriority(1) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color(nsColor: .selectedContentBackgroundColor) : .clear))
        .contentShape(Rectangle())
        .onTapGesture { model.selected = i; pick() }
        .help(String(c.text.prefix(500)))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}
