import PasteCore
import ServiceManagement
import SwiftUI

/// Standard Mac settings: tabs with icons in the toolbar, and a window that fits each one.
final class SettingsTabs: NSTabViewController {
    init(rules: Rules, history: History) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        add("General", "gearshape", 660, GeneralTab())
        add("History", "clock", 690, HistoryTab(history: history))
        add("App Rules", "list.bullet", 680, RulesView(rules: rules))
        add("Ignored Apps", "hand.raised", 420, IgnoredView())
    }
    required init?(coder: NSCoder) { fatalError() }

    private func add<V: View>(_ title: String, _ icon: String, _ height: CGFloat, _ view: V) {
        let c = NSHostingController(rootView: view.frame(width: 540, height: height))
        c.title = title
        c.preferredContentSize = NSSize(width: 540, height: height)
        let t = NSTabViewItem(viewController: c)
        t.label = title
        t.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        addTabViewItem(t)
    }
}

struct GeneralTab: View {
    @AppStorage(Key.release) private var release = Release.moved.rawValue
    @AppStorage(Key.wraps) private var wraps = false
    @AppStorage(Key.newestFirst) private var newestFirst = true
    @AppStorage(Key.panelPastes) private var panelPastes = true
    @AppStorage(Key.menuPastes) private var menuPastes = true
    @AppStorage(Key.menuClicks) private var clicks = MenuClicks.rightOptionsShiftSwaps.rawValue
    @AppStorage(Key.icon) private var icon = "list.bullet.clipboard"
    @AppStorage(Key.hideIcon) private var hideIcon = false
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var plainPaste = Shortcut.saved(Key.simple)?.isPlainPaste == true
    @State private var asking = false
    @State private var problem: String?

    var body: some View {
        Form {
            Section("Shortcuts") {
                LabeledContent {
                    ShortcutField(Key.simple, "Simple list")
                } label: {
                    Text("Simple list")
                    Text(plainPaste ? "A quick ⌘V pastes as usual. Hold ⌘ to see your history, and let go to paste. Tap F to search." : "A quick press pastes the latest copy. Hold the keys to see your history, and tap F to search.")
                }
                LabeledContent("Cards") { ShortcutField(Key.shortcut, "Cards") }
                Picker("When I let go of the Cards keys", selection: $release) { ForEach(Release.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }
                Toggle("Paste the item I choose", isOn: $panelPastes)
                Toggle("Wrap around at the ends of the list", isOn: $wraps)
                Picker("After a new copy, start at", selection: $newestFirst) {
                    Text("The newest item").tag(true); Text("The item I last used").tag(false)
                }
            }
            Section("Menu bar") {
                Toggle("Paste the item I choose from the menu", isOn: $menuPastes)
                Picker(selection: $clicks) { ForEach(MenuClicks.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } } label: {
                    Text("Other clicks")
                }
                Picker("Icon", selection: $icon) {
                    Label("Clipboard", systemImage: "list.bullet.clipboard").tag("list.bullet.clipboard")
                    Label("Scissors", systemImage: "scissors").tag("scissors")
                }
                Toggle(isOn: $hideIcon) {
                    Text("Hide the menu bar icon")
                    Text("To get back here, open DweckPaste again from Applications.")
                }
            }
            Section {
                Toggle("Open at login", isOn: Binding(get: { login }, set: { on in
                    do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { problem = error.localizedDescription }
                    login = SMAppService.mainApp.status == .enabled
                }))
                LabeledContent {
                    Button("Reset…") { asking = true }
                } label: {
                    Text("Reset settings")
                    Text("Your history and app rules are kept.")
                }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in plainPaste = Shortcut.saved(Key.simple)?.isPlainPaste == true }
        .confirmationDialog("Reset all settings?", isPresented: $asking) {
            Button("Reset", role: .destructive) { Prefs.reset() }
        } message: { Text("Your history and app rules are kept.") }
        .alert("Couldn’t change Open at Login", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }
}

struct HistoryTab: View {
    let history: History
    @AppStorage(Key.keep) private var keep = 0
    @State private var pending: Int?
    @AppStorage(Key.display) private var display = 10
    @AppStorage(Key.moveUsed) private var moveUsed = false
    @AppStorage(Key.save) private var save = true
    @AppStorage(Key.passwords) private var passwords = HistoryOptions.Passwords.once.rawValue
    @AppStorage(Key.previews) private var previews = true
    @AppStorage(Key.pictureText) private var pictureText = true
    @AppStorage(Key.ignoreLarge) private var ignoreLarge = true
    @AppStorage(Key.allowBlank) private var allowBlank = false
    @AppStorage(Key.askClear) private var askClear = true
    @AppStorage(Key.media) private var media = true
    @State private var result: String?

    var body: some View {
        Form {
            Section("Items") {
                Picker(selection: Binding(get: { keep }, set: { n in
                    if n > 0 && history.unpinned > n { pending = n } else { keep = n }
                })) {
                    Text("Everything").tag(0)
                    ForEach([100, 1_000, 10_000], id: \.self) { Text("The newest \($0.formatted())").tag($0) }
                } label: {
                    Text("Keep")
                    Text(used)
                }
                Stepper("Show \(display) in the menu", value: $display, in: 1...99)
                Toggle("Move an item to the top after I use it", isOn: $moveUsed)
                Toggle("Ask before clearing the history", isOn: $askClear)
            }
            Section("What to keep") {
                Toggle("Pictures and files", isOn: $media)
                Picker(selection: $passwords) {
                    Text("For one paste").tag(HistoryOptions.Passwords.once.rawValue)
                    Text("Never").tag(HistoryOptions.Passwords.never.rawValue)
                    Text("Like other copies").tag(HistoryOptions.Passwords.always.rawValue)
                } label: {
                    Text("Keep passwords")
                    Text(passwords == HistoryOptions.Passwords.always.rawValue ? "Saved to disk, readable by anyone using this account." : passwords == HistoryOptions.Passwords.once.rawValue ? "Never saved to disk. Gone after 5 minutes if not pasted." : "Copies marked as passwords are ignored.")
                }
                Toggle(isOn: $previews) {
                    Text("Show link previews")
                    Text("Visits a copied link’s website to get its title and picture. Private links are skipped.")
                }
                Toggle(isOn: $pictureText) {
                    Text("Find pictures by the words in them")
                    Text("Reads the text in copied pictures so search can find it. This happens on your Mac and nothing is sent anywhere.")
                }
                Toggle(isOn: $ignoreLarge) {
                    Text("Ignore very large copies")
                    Text("Text over 50,000 characters, or pictures over 20 MB.")
                }
                Toggle("Keep copies that are only spaces or blank lines", isOn: $allowBlank)
                Toggle(isOn: $save) {
                    Text("Save history to disk")
                    Text("Stored on this Mac, unencrypted. Turning this off deletes the saved file.")
                }
            }
            if FileManager.default.fileExists(atPath: History.jumpcutFile.path) {
                Section("Jumpcut") {
                    LabeledContent {
                        Button("Import") {
                            do { let n = try history.importJumpcut(); result = n == 0 ? "Nothing new to import." : "Imported \(n) item\(n == 1 ? "" : "s")." }
                            catch { result = "Couldn’t read Jumpcut’s history." }
                        }
                    } label: {
                        Text("Bring over your Jumpcut history")
                        if let result { Text(result) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Delete older items?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { n in
            Button("Delete \((history.unpinned - n).formatted()) Items", role: .destructive) { keep = n }
        } message: { n in Text("Only the newest \(n.formatted()) and your pinned items will be kept. This can’t be undone.") }
    }

    private var used: String {
        let n = history.count == 1 ? "1 item" : "\(history.count.formatted()) items"
        return n + (history.bytes.map { ", " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) + " on disk" } ?? "")
    }
}
