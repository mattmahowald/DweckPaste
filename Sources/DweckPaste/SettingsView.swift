import PasteCore
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let rules: Rules
    let history: History
    var body: some View {
        TabView {
            GeneralTab().tabItem { Label("General", systemImage: "gearshape") }
            HistoryTab(history: history).tabItem { Label("History", systemImage: "clock") }
            RulesView(rules: rules).tabItem { Label("App Rules", systemImage: "list.bullet") }
        }
        .frame(width: 540, height: 640)
    }
}

struct GeneralTab: View {
    @AppStorage(Key.sticky) private var sticky = false
    @AppStorage(Key.wraps) private var wraps = false
    @AppStorage(Key.newestFirst) private var newestFirst = true
    @AppStorage(Key.panelPastes) private var panelPastes = true
    @AppStorage(Key.menuPastes) private var menuPastes = true
    @AppStorage(Key.menuClicks) private var clicks = MenuClicks.rightOptionsShiftSwaps.rawValue
    @AppStorage(Key.icon) private var icon = "list.bullet.clipboard"
    @AppStorage(Key.hideIcon) private var hideIcon = false
    @AppStorage(Key.align) private var align = PanelAlign.smart.rawValue
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var asking = false
    @State private var problem: String?

    var body: some View {
        Form {
            Section("History shortcut") {
                LabeledContent("Shortcut") { ShortcutField() }
                Toggle("Keep the panel open after I release the keys", isOn: $sticky)
                Toggle("Paste the item I choose", isOn: $panelPastes)
                Toggle("Wrap around at the ends of the list", isOn: $wraps)
                Picker("After a new copy, start at", selection: $newestFirst) {
                    Text("The newest item").tag(true); Text("The item I last used").tag(false)
                }
                Picker("Text alignment", selection: $align) { ForEach(PanelAlign.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }
            }
            Section("Menu bar") {
                Toggle("Paste the item I choose from the menu", isOn: $menuPastes)
                Picker("Other clicks", selection: $clicks) { ForEach(MenuClicks.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) } }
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
                Button("Reset Settings…") { asking = true }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Reset all settings?", isPresented: $asking) {
            Button("Reset", role: .destructive) { Prefs.reset() }
        } message: { Text("Your history and app rules are kept.") }
        .alert("Couldn’t change Open at Login", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }
}

struct HistoryTab: View {
    let history: History
    @AppStorage(Key.remember) private var remember = 99
    @AppStorage(Key.display) private var display = 10
    @AppStorage(Key.moveUsed) private var moveUsed = false
    @AppStorage(Key.save) private var save = true
    @AppStorage(Key.ignoreSensitive) private var ignoreSensitive = true
    @AppStorage(Key.ignoreLarge) private var ignoreLarge = true
    @AppStorage(Key.allowBlank) private var allowBlank = false
    @AppStorage(Key.askClear) private var askClear = true
    @State private var result: String?

    var body: some View {
        Form {
            Section("Items") {
                Stepper("Remember \(remember) items", value: $remember, in: 10...99)
                Stepper("Show \(display) in the menu", value: $display, in: 1...99)
                Toggle("Move an item to the top after I use it", isOn: $moveUsed)
                Toggle("Ask before clearing the history", isOn: $askClear)
            }
            Section("What to keep") {
                Toggle("Ignore passwords and other sensitive copies", isOn: $ignoreSensitive)
                Toggle("Ignore very large copies (over 50,000 characters)", isOn: $ignoreLarge)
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
    }
}
