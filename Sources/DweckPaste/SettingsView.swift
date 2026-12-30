import PasteCore
import ServiceManagement
import SwiftUI

/// Standard Mac settings: tabs with icons in the toolbar, and a window that fits each one.
/// A new setting goes in the pane it belongs to, as one more row in a `Section`. Nothing here has a fixed height.
final class SettingsTabs: NSTabViewController {
    private static let last = "settingsPane"

    init(rules: Rules, history: History) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        add("General", "gearshape", GeneralPane())
        add("Formatting", "textformat", RulesView(rules: rules))
        add("Shortcuts", "keyboard", ShortcutsPane())
        add("History", "clock", HistoryPane(history: history))
        add("Privacy", "hand.raised", PrivacyPane(history: history))
        // Reopens where it was left, as System Settings does.
        let i = Prefs.d.integer(forKey: Self.last)
        if tabViewItems.indices.contains(i) { selectedTabViewItemIndex = i }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func add<V: View>(_ title: String, _ icon: String, _ view: V) {
        let c = NSHostingController(rootView: view.defaultAppStorage(Prefs.d))
        c.sizingOptions = .preferredContentSize      // the window follows the pane as rows come and go
        c.title = title
        let t = NSTabViewItem(viewController: c)
        t.label = title
        t.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        addTabViewItem(t)
    }

    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        if isViewLoaded, view.window != nil { Prefs.d.set(selectedTabViewItemIndex, forKey: Self.last) }
    }
}

/// One pane: a grouped form as tall as its rows, which scrolls once it would outgrow a small screen.
/// `bar` stays in view below the form however long the form gets.
struct Pane<Content: View, Bar: View>: View {
    static var width: CGFloat { 500 }
    static var tallest: CGFloat { 600 }
    @ViewBuilder let content: Content
    @ViewBuilder let bar: Bar

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                form.fixedSize(horizontal: false, vertical: true)
                form
            }
            bar.padding(.horizontal, Theme.Space.xl).padding(.bottom, Theme.Space.xl)
        }
        .frame(width: Self.width)
        .frame(maxHeight: Self.tallest)
    }
    private var form: some View { Form { content }.formStyle(.grouped) }
}

extension Pane where Bar == EmptyView {
    init(@ViewBuilder content: () -> Content) { self.init(content: content) { EmptyView() } }
}

struct GeneralPane: View {
    @AppStorage(Key.menuPastes) private var menuPastes = true
    @AppStorage(Key.menuClicks) private var clicks = MenuClicks.rightOptionsShiftSwaps.rawValue
    @AppStorage(Key.icon) private var icon = "list.bullet.clipboard"
    @AppStorage(Key.hideIcon) private var hideIcon = false
    @AppStorage(Key.display) private var display = 10
    @AppStorage(Key.autoUpdate) private var autoUpdate = true
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var allowed = Keyboard.canPaste
    @State private var asking = false
    @State private var problem: String?
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Pane {
            Section {
                LabeledContent {
                    if allowed {
                        Label { Text("Allowed") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.Colors.success) }
                    } else {
                        Button("Open System Settings…") { Keyboard.openPermission() }
                            .accessibilityHint("Opens Privacy & Security, Accessibility, where you allow DweckPaste to paste")
                    }
                } label: {
                    Text("Paste for you")
                    Text(allowed ? "DweckPaste can press ⌘V for you after you choose a copy."
                         : "Not allowed yet. Turn on DweckPaste under Privacy & Security > Accessibility. If it isn’t listed there, add it with the + button.")
                }
                Toggle("Open at login", isOn: Binding(get: { login }, set: { on in
                    do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { problem = error.localizedDescription }
                    login = SMAppService.mainApp.status == .enabled
                }))
                Toggle(isOn: $autoUpdate) {
                    Text("Check for updates automatically")
                    Text("Asks GitHub once a day whether there is a newer version. Updating is always your choice, from the menu.")
                }
            }
            Section {
                Picker("Icon", selection: $icon) {
                    Label("Clipboard", systemImage: "list.bullet.clipboard").tag("list.bullet.clipboard")
                    Label("Scissors", systemImage: "scissors").tag("scissors")
                }
                Toggle(isOn: $hideIcon) {
                    Text("Hide the menu bar icon")
                    Text("To get back here, open DweckPaste again from Applications.")
                }
                LabeledContent("Copies shown in the menu") {
                    Text("\(display)").monospacedDigit()
                    Stepper("Copies shown in the menu", value: $display, in: 1...99).labelsHidden()
                }
                Toggle("Paste the item I choose from the menu", isOn: $menuPastes)
                Picker("Other clicks", selection: $clicks) { ForEach(MenuClicks.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }
            } header: {
                Text("Menu Bar")
            } footer: {
                Text("Options are Paste, Copy, Pin and Delete for each item. Swap copies an item instead of pasting it, or pastes instead of copying.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                LabeledContent {
                    Button("Reset…") { asking = true }.accessibilityLabel("Reset settings")
                } label: {
                    Text("Reset settings")
                    Text("Your history and formatting rules are kept.")
                }
            }
        }
        .onReceive(timer) { _ in allowed = Keyboard.canPaste }
        .confirmationDialog("Reset all settings?", isPresented: $asking) {
            Button("Reset", role: .destructive) { Prefs.reset() }
        } message: { Text("Your history and formatting rules are kept.") }
        .alert("Couldn’t change Open at Login", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }
}

struct ShortcutsPane: View {
    @AppStorage(Key.release) private var release = Release.moved.rawValue
    @AppStorage(Key.wraps) private var wraps = false
    @AppStorage(Key.newestFirst) private var newestFirst = true
    @AppStorage(Key.panelPastes) private var panelPastes = true
    @State private var plainPaste = Shortcut.saved(Key.simple)?.isPlainPaste == true

    var body: some View {
        Pane {
            Section {
                LabeledContent {
                    ShortcutField(Key.simple, "Simple list")
                } label: {
                    Text("Simple list")
                    Text(plainPaste ? "A quick ⌘V pastes as usual. Hold ⌘ to see your history, and let go to paste. Tap F to search." : "A quick press pastes the latest copy. Hold the keys to see your history, and tap F to search.")
                }
                LabeledContent {
                    ShortcutField(Key.shortcut, "Cards")
                } label: {
                    Text("Cards")
                    Text("Shows everything you copied as a row of cards.")
                }
            }
            Section("Choosing an Item") {
                Picker("When I let go of the Cards keys", selection: $release) { ForEach(Release.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }
                Toggle(isOn: $panelPastes) {
                    Text("Paste the item I choose")
                    Text("When this is off, the item is copied and you press ⌘V yourself.")
                }
                Toggle("Wrap around at the ends of the list", isOn: $wraps)
                Picker("After a new copy, start at", selection: $newestFirst) {
                    Text("The newest item").tag(true); Text("The item I last used").tag(false)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in plainPaste = Shortcut.saved(Key.simple)?.isPlainPaste == true }
    }
}

struct HistoryPane: View {
    let history: History
    @AppStorage(Key.keep) private var keep = 0
    @State private var pending: Int?
    @AppStorage(Key.moveUsed) private var moveUsed = false
    @AppStorage(Key.pictureText) private var pictureText = true
    @AppStorage(Key.ignoreLarge) private var ignoreLarge = true
    @AppStorage(Key.allowBlank) private var allowBlank = false
    @AppStorage(Key.askClear) private var askClear = true
    @AppStorage(Key.media) private var media = true
    @State private var result: String?

    var body: some View {
        Pane {
            Section("What to Keep") {
                Picker(selection: Binding(get: { keep }, set: { n in
                    if n > 0 && history.unpinned > n { pending = n } else { keep = n }
                })) {
                    Text("Everything").tag(0)
                    ForEach([100, 1_000, 10_000], id: \.self) { Text("The newest \($0.formatted())").tag($0) }
                } label: {
                    Text("Keep")
                    Text(used)
                }
                Toggle("Pictures and files", isOn: $media)
                Toggle(isOn: $pictureText) {
                    Text("Find pictures by the words in them")
                    Text("Reads the text in copied pictures so search can find it. This happens on your Mac and nothing is sent anywhere.")
                }
                Toggle(isOn: $ignoreLarge) {
                    Text("Ignore very large copies")
                    Text("Text over 50,000 characters, or pictures over 20 MB.")
                }
                Toggle("Keep copies that are only spaces or blank lines", isOn: $allowBlank)
            }
            Section {
                Toggle("Move an item to the top after I use it", isOn: $moveUsed)
                Toggle("Ask before clearing the history", isOn: $askClear)
            }
            if FileManager.default.fileExists(atPath: History.jumpcutFile.path) {
                Section("Jumpcut") {
                    LabeledContent {
                        Button("Import") {
                            do { let n = try history.importJumpcut(); result = n == 0 ? "Nothing new to import." : "Imported \(n) item\(n == 1 ? "" : "s")." }
                            catch { result = "Couldn’t read Jumpcut’s history." }
                        }
                        .accessibilityLabel("Import your Jumpcut history")
                    } label: {
                        Text("Bring over your Jumpcut history")
                        if let result { Text(result) }
                    }
                }
            }
        }
        .confirmationDialog("Delete older items?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { n in
            Button("Delete \((history.unpinned - n).formatted()) Items", role: .destructive) { keep = n }
        } message: { n in Text("Only the newest \(n.formatted()) and your pinned items will be kept. This can’t be undone.") }
    }

    private var used: String {
        let n = history.count == 1 ? "1 item" : "\(history.count.formatted()) items"
        return n + (history.bytes.map { ", " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) + " on disk" } ?? "")
    }
}

struct PrivacyPane: View {
    @ObservedObject var history: History
    @AppStorage(Key.save) private var save = true
    @AppStorage(Key.passwords) private var passwords = HistoryOptions.Passwords.once.rawValue
    @AppStorage(Key.previews) private var previews = true

    var body: some View {
        Pane {
            Section {
                Picker(selection: $passwords) {
                    Text("For one paste").tag(HistoryOptions.Passwords.once.rawValue)
                    Text("Never").tag(HistoryOptions.Passwords.never.rawValue)
                    Text("Like other copies").tag(HistoryOptions.Passwords.always.rawValue)
                } label: {
                    Text("Keep passwords")
                    Text(passwords == HistoryOptions.Passwords.always.rawValue ? "Visible in history and saved to disk when saving is on." : passwords == HistoryOptions.Passwords.once.rawValue ? "In memory until DweckPaste pastes it or 5 minutes pass. Other pastes can go undetected." : "Copies marked as passwords are ignored.")
                }
                Toggle(isOn: $save) {
                    Text("Save history to disk")
                    Text("Stored on this Mac, unencrypted. Turning this off deletes the active history file. Earlier recovery files are kept.")
                }
                if let warning = history.storageWarning { Text(warning).foregroundStyle(.red) }
                Toggle(isOn: $previews) {
                    Text("Show link previews and web photos")
                    Text("Visits a copied link’s website for its title and picture, and gets the photos in text copied from web pages. Skips links that look private.")
                }
            }
            IgnoredApps()
        }
    }
}
