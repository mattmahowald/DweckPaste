import PasteCore
import SwiftUI
import UniformTypeIdentifiers

struct RulesView: View {
    @ObservedObject var rules: Rules
    @State private var picking = false

    var body: some View {
        Form {
            Section {
                CleanupOptions(cleanups: $rules.usual)
            } header: {
                Text("Tidy text as you paste")
            } footer: {
                Text("Your history keeps what you copied. Code, passwords, files, pictures and copies from Office apps are never changed.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                ForEach(rules.installed, id: \.self) { RuleRow(rules: rules, id: $0) }
                HStack {
                    Button("Add App…") { picking = true }
                    Spacer()
                    Button("Reset to Defaults") { rules.reset() }
                }
            } header: {
                Text("What each app receives")
                Text("Apps not listed get your copy in its own format.")
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.application]) { r in
            if case .success(let u) = r, let id = Bundle(url: u)?.bundleIdentifier, rules.map[id] == nil { rules.map[id] = .rich }
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
    }
}

private struct RuleRow: View {
    @ObservedObject var rules: Rules
    let id: String
    @State private var tidying = false

    var body: some View {
        let name = Rules.name(id)
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Rules.url(id)?.path ?? ""))
                .resizable().frame(width: 28, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).lineLimit(1)
                Button(rules.own[id].map { "Tidies its own way: \($0.summary)" } ?? "Tidies the usual way") { tidying = true }
                    .buttonStyle(.link).font(.callout).lineLimit(1)
                    .help("Choose how text is tidied for \(name)")
                    .popover(isPresented: $tidying, arrowEdge: .bottom) { AppCleanups(rules: rules, id: id) }
            }
            Spacer()
            Picker("Format for \(name)", selection: Binding(
                get: { rules[id] }, set: { rules.map[id] = $0 })) {
                ForEach(Format.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().frame(width: 170)
            Button { rules.remove(id) } label: { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .help("Remove rule")
                .accessibilityLabel("Remove rule for \(name)")
        }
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

/// Apps whose copies never go into the history.
struct IgnoredView: View {
    @State private var ids = Prefs.d.stringArray(forKey: Key.ignored) ?? []
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Copies made in these apps are never kept in your history.").foregroundStyle(.secondary)
            List {
                ForEach(ids.filter { Rules.url($0) != nil }, id: \.self) { id in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: Rules.url(id)?.path ?? "")).resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                        Text(Rules.name(id)).lineLimit(1)
                        Spacer()
                        Button { save(ids.filter { $0 != id }) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).help("Stop ignoring").accessibilityLabel("Stop ignoring \(Rules.name(id))")
                    }
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            Button("Add App…") { picking = true }
        }
        .padding(16)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.application]) { r in
            if case .success(let u) = r, let id = Bundle(url: u)?.bundleIdentifier, !ids.contains(id) { save(ids + [id]) }
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in ids = Prefs.d.stringArray(forKey: Key.ignored) ?? [] }
    }
    private func save(_ n: [String]) { ids = n; Prefs.d.set(n, forKey: Key.ignored) }
}
