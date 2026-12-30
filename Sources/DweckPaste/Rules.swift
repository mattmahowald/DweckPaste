import AppKit
import PasteCore

/// Which format each app receives, and how text is tidied on the way. Apps without a rule keep the copy's own format.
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
    private let key = "rules", usualKey = "cleanups", ownKey = "appCleanups"

    @Published var map: [String: Format] {
        didSet { UserDefaults.standard.set(map.mapValues(\.rawValue), forKey: key) }
    }

    /// Clean-ups for every app that hasn't been given its own.
    @Published var usual: Cleanups { didSet { save(usual, usualKey) } }
    /// Apps with clean-ups of their own. They are listed in `map` too.
    @Published var own: [String: Cleanups] { didSet { save(own, ownKey) } }

    init() {
        let d = UserDefaults.standard, saved = d.dictionary(forKey: key) as? [String: String]
        map = saved?.compactMapValues(Format.init) ?? Self.defaults
        func read<T: Decodable>(_ k: String) -> T? { d.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        usual = read(usualKey) ?? .standard
        own = read(ownKey) ?? [:]
    }
    private func save<T: Encodable>(_ v: T, _ k: String) { UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: k) }

    subscript(id: String?) -> Format { id.flatMap { map[$0] } ?? .original }
    func cleanups(for id: String?) -> Cleanups { id.flatMap { own[$0] } ?? usual }
    func remove(_ id: String) { map[id] = nil; own[id] = nil }
    func reset() { map = Self.defaults; usual = .standard; own = [:] }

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
