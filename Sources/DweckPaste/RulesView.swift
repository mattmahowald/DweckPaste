import PasteCore
import SwiftUI
import UniformTypeIdentifiers

/// An app's icon and name, as the label of a row. `below` sits under the name, in line with it.
struct AppLabel<Below: View>: View {
    let id: String
    @ViewBuilder var below: Below
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) { Text(Rules.name(id)).lineLimit(1); below }
        } icon: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Rules.url(id)?.path ?? "")).resizable().frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
        }
    }
}
extension AppLabel where Below == EmptyView {
    init(id: String) { self.init(id: id) { EmptyView() } }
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

/// What each app receives when you paste, and how text is tidied on the way.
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
                CleanupOptions(cleanups: $rules.usual)
            } header: {
                Text("Tidy Text as You Paste")
            } footer: {
                Text("Your history keeps what you copied. Code, passwords, files, pictures and copies from Office apps are never changed.").frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                if all.count >= Self.searchFrom {
                    TextField("Search apps", text: $query, prompt: Text("Search apps")).labelsHidden().textFieldStyle(.roundedBorder)
                }
                ForEach(shown, id: \.self) { RuleRow(rules: rules, id: $0) }
                if shown.isEmpty { Text(all.isEmpty ? "No rules yet." : "No apps match your search.").foregroundStyle(.secondary) }
            } header: {
                Text("When Pasting Into")
            } footer: {
                Text("Other apps keep the original format. The clean-ups above still apply to text, HTML and links. RTF and web archives keep their original contents.").frame(maxWidth: .infinity, alignment: .leading)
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
            Button("Reset", role: .destructive) { rules.reset() }
        } message: { Text("The rules and tidying choices you changed will be replaced by the ones DweckPaste started with.") }
    }
}

/// One app: the format it receives, and a link to how text is tidied for it.
private struct RuleRow: View {
    @ObservedObject var rules: Rules
    let id: String
    @State private var tidying = false

    var body: some View {
        let name = Rules.name(id)
        LabeledContent {
            Picker("Format for \(name)", selection: Binding(get: { rules[id] }, set: { rules.map[id] = $0 })) {
                ForEach(Format.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize()
            RemoveButton(title: "Remove the rule for \(name)") { rules.remove(id) }
        } label: {
            AppLabel(id: id) {
                Button(rules.own[id].map { "Tidies its own way: \($0.summary)" } ?? "Tidies the usual way") { tidying = true }
                    // The link style draws in the system's link blue, so the color is set here.
                    .buttonStyle(.plain).font(Theme.Fonts.callout).foregroundStyle(Theme.Colors.accent).lineLimit(1)
                    .help("Choose how text is tidied for \(name)")
                    .accessibilityLabel("How text is tidied for \(name)")
                    .popover(isPresented: $tidying, arrowEdge: .bottom) { AppCleanups(rules: rules, id: id) }
            }
        }
        .contextMenu { Button("Remove Rule") { rules.remove(id) } }
    }
}

extension Cleanups {
    /// A few words for a row, such as "links, curly quotes".
    var summary: String {
        let on = [trackers ? "links" : nil, invisibles ? "invisible characters" : nil, spacing ? "blank space" : nil,
                  quotes == .straight ? "straight quotes" : quotes == .curly ? "curly quotes" : nil].compactMap { $0 }
        return on.isEmpty ? "nothing" : on.joined(separator: ", ")
    }
}

/// The four clean-ups, for every app or for one. Meant for a form.
struct CleanupOptions: View {
    @Binding var cleanups: Cleanups

    var body: some View {
        Toggle(isOn: $cleanups.trackers) {
            Text("Remove tracking from links")
            Text("Such as utm_source and fbclid. The rest of the link stays.")
        }
        Toggle(isOn: $cleanups.invisibles) {
            Text("Remove invisible characters")
            Text("Zero-width characters and non-breaking spaces left by chats and web pages.")
        }
        Toggle(isOn: $cleanups.spacing) {
            Text("Trim blank space")
            Text("At the start and end, and where blank lines pile up.")
        }
        Picker("Quotes", selection: $cleanups.quotes) {
            Text("Leave as they are").tag(Cleanups.Quotes.keep)
            Text("Make straight  \" '").tag(Cleanups.Quotes.straight)
            Text("Make curly  “ ” ‘ ’").tag(Cleanups.Quotes.curly)
        }
    }
}

/// One app's own clean-ups, when the usual ones don't suit it.
struct AppCleanups: View {
    @ObservedObject var rules: Rules
    let id: String

    var body: some View {
        Form {
            Picker("Tidy text for \(Rules.name(id))", selection: Binding(get: { rules.own[id] != nil }, set: { rules.own[id] = $0 ? rules.usual : nil })) {
                Text("The usual way").tag(false)
                Text("Its own way").tag(true)
            }
            .pickerStyle(.segmented)
            if rules.own[id] != nil {
                Section { CleanupOptions(cleanups: Binding(get: { rules.own[id] ?? rules.usual }, set: { rules.own[id] = $0 })) }
            }
        }
        .formStyle(.grouped).scrollDisabled(true)
        .frame(width: 440, height: rules.own[id] == nil ? 84 : 300)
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
