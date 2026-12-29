import AppKit
import PasteCore

/// Which format each app receives. Apps without a rule get the copy untouched.
final class Rules: ObservableObject {
    static let defaults: [String: Format] = [
        "com.microsoft.Word": .word,
        "com.microsoft.Outlook": .rich,
        "com.microsoft.Powerpoint": .rich,
        "com.microsoft.teams2": .rich,
        "com.apple.iWork.Pages": .rich,
        "com.apple.mail": .rich,
        "com.apple.Notes": .rich,
        "com.apple.TextEdit": .rich,
        "com.tinyspeck.slackmacgap": .rich,
    ]
    private let key = "rules"

    @Published var map: [String: Format] {
        didSet { UserDefaults.standard.set(map.mapValues(\.rawValue), forKey: key) }
    }

    init() {
        let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: String]
        map = saved?.compactMapValues(Format.init) ?? Self.defaults
    }

    subscript(id: String?) -> Format { id.flatMap { map[$0] } ?? .original }

    static func url(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
    static func name(_ id: String) -> String {
        guard let u = url(id) else { return id }
        return FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
    }

    /// Installed apps only, by name.
    var installed: [String] {
        map.keys.filter { Self.url($0) != nil }.sorted { Self.name($0).localizedCaseInsensitiveCompare(Self.name($1)) == .orderedAscending }
    }
}
