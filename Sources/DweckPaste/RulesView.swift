import PasteCore
import SwiftUI
import UniformTypeIdentifiers

struct RulesView: View {
    @ObservedObject var rules: Rules
    @State private var picking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose what each app receives when you paste. Apps not listed get your copy unchanged.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List {
                ForEach(rules.installed, id: \.self) { id in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: Rules.url(id)?.path ?? ""))
                            .resizable().frame(width: 24, height: 24).accessibilityHidden(true)
                        Text(Rules.name(id)).lineLimit(1)
                        Spacer()
                        Picker("Format for \(Rules.name(id))", selection: Binding(
                            get: { rules[id] }, set: { rules.map[id] = $0 })) {
                            ForEach(Format.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden().frame(width: 170)
                        Button { rules.map[id] = nil } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help("Remove rule")
                            .accessibilityLabel("Remove rule for \(Rules.name(id))")
                    }
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            HStack {
                Button("Add App…") { picking = true }
                Spacer()
                Button("Reset to Defaults") { rules.map = Rules.defaults }
            }
        }
        .padding(16)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.application]) { r in
            if case .success(let u) = r, let id = Bundle(url: u)?.bundleIdentifier, rules.map[id] == nil { rules.map[id] = .rich }
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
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
