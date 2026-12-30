import PasteCore
import SwiftUI
import UniformTypeIdentifiers

/// An app's icon and name, as the label of a row.
struct AppLabel: View {
    let id: String
    var body: some View {
        Label { Text(Rules.name(id)).lineLimit(1) } icon: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Rules.url(id)?.path ?? "")).resizable().frame(width: 24, height: 24)
        }
    }
}

/// The button at the end of a row that takes the row away.
struct RemoveButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "minus.circle").foregroundStyle(.secondary) }
            .buttonStyle(.borderless).help(title).accessibilityLabel(title)
    }
}

extension View {
    /// Picks an app from the Applications folder.
    func appPicker(_ shown: Binding<Bool>, picked: @escaping (String) -> Void) -> some View {
        fileImporter(isPresented: shown, allowedContentTypes: [.application]) { r in
            if case .success(let u) = r, let id = Bundle(url: u)?.bundleIdentifier { picked(id) }
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
    }
}

/// What each app receives when you paste.
struct RulesView: View {
    @ObservedObject var rules: Rules
    @State private var picking = false
    @State private var asking = false
    @State private var query = ""
    /// A search field appears once the list is longer than a glance.
    private static let searchFrom = 9

    var body: some View {
        let all = rules.installed
        let shown = query.isEmpty ? all : all.filter { Rules.name($0).localizedCaseInsensitiveContains(query) }
        Pane {
            Section {
                if all.count >= Self.searchFrom {
                    TextField("Search apps", text: $query, prompt: Text("Search apps")).labelsHidden().textFieldStyle(.roundedBorder)
                }
                ForEach(shown, id: \.self) { id in
                    LabeledContent {
                        Picker("Format for \(Rules.name(id))", selection: Binding(get: { rules[id] }, set: { rules.map[id] = $0 })) {
                            ForEach(Format.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        RemoveButton(title: "Remove the rule for \(Rules.name(id))") { rules.map[id] = nil }
                    } label: { AppLabel(id: id) }
                    .contextMenu { Button("Remove Rule") { rules.map[id] = nil } }
                }
                if shown.isEmpty { Text(all.isEmpty ? "No rules yet." : "No apps match your search.").foregroundStyle(.secondary) }
            } header: {
                Text("When Pasting Into")
            } footer: {
                Text("Apps not listed here get your copy unchanged.").frame(maxWidth: .infinity, alignment: .leading)
            }
        } bar: {
            HStack {
                Button("Add App…") { picking = true }.accessibilityLabel("Add a rule for an app")
                Spacer()
                Button("Reset to Defaults…") { asking = true }.accessibilityLabel("Reset formatting rules to defaults")
            }
        }
        .appPicker($picking) { id in if rules.map[id] == nil { rules.map[id] = .rich } }
        .confirmationDialog("Reset the formatting rules?", isPresented: $asking) {
            Button("Reset", role: .destructive) { rules.map = Rules.defaults }
        } message: { Text("The rules you added or changed will be replaced by the ones DweckPaste started with.") }
    }
}

/// Apps whose copies never go into the history. A section of the Privacy pane.
struct IgnoredApps: View {
    @State private var ids = Prefs.d.stringArray(forKey: Key.ignored) ?? []
    @State private var picking = false

    var body: some View {
        Section {
            ForEach(ids.filter { Rules.url($0) != nil }, id: \.self) { id in
                LabeledContent {
                    RemoveButton(title: "Stop ignoring \(Rules.name(id))") { save(ids.filter { $0 != id }) }
                } label: { AppLabel(id: id) }
                .contextMenu { Button("Stop Ignoring") { save(ids.filter { $0 != id }) } }
            }
            Button("Add App…") { picking = true }.accessibilityLabel("Add an app to ignore")
        } header: {
            Text("Ignored Apps")
        } footer: {
            Text("Copies made in these apps are never kept in your history.").frame(maxWidth: .infinity, alignment: .leading)
        }
        .appPicker($picking) { id in if !ids.contains(id) { save(ids + [id]) } }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in ids = Prefs.d.stringArray(forKey: Key.ignored) ?? [] }
    }
    private func save(_ n: [String]) { ids = n; Prefs.d.set(n, forKey: Key.ignored) }
}
