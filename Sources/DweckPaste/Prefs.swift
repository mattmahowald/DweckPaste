import AppKit
import PasteCore

enum Key {
    static let welcomed = "welcomed", paused = "paused", shortcut = "shortcut", sticky = "sticky", wraps = "wraps", newestFirst = "newestFirst"
    static let panelPastes = "panelPastes", menuPastes = "menuPastes", menuClicks = "menuClicks", moveUsed = "moveUsedToTop"
    static let keep = "keepItems", display = "display", ignoreLarge = "ignoreLarge", ignoreSensitive = "ignoreSensitive"
    static let allowBlank = "allowBlank", save = "saveHistory", askClear = "askBeforeClearing"
    static let icon = "menuIcon", hideIcon = "hideIcon"
    static let release = "onRelease", media = "keepMedia", ignored = "ignoredApps", historyPaused = "historyPaused"
    static let simple = "simpleShortcut", passwords = "passwords", previews = "linkPreviews", pictureText = "pictureText"
    static let autoUpdate = "checkForUpdates"
    static let shortcuts = [shortcut, simple]
}

/// What a right-click or Shift-click on the menu bar icon does.
enum MenuClicks: String, CaseIterable {
    case none, rightOptions, shiftOptions, rightOptionsShiftSwaps, shiftOptionsRightSwaps
    var title: String {
        switch self {
        case .none: return "Nothing special"
        case .rightOptions: return "Right-click: options"
        case .shiftOptions: return "Shift-click: options"
        case .rightOptionsShiftSwaps: return "Right-click: options, Shift-click: swap"
        case .shiftOptionsRightSwaps: return "Shift-click: options, Right-click: swap"
        }
    }
}

enum Prefs {
    static let d = UserDefaults.standard
    static let defaults: [String: Any] = [
        Key.wraps: false, Key.newestFirst: true, Key.panelPastes: true, Key.menuPastes: true,
        Key.menuClicks: MenuClicks.rightOptionsShiftSwaps.rawValue, Key.moveUsed: false, Key.keep: 0, Key.display: 10,
        Key.ignoreLarge: true, Key.allowBlank: false, Key.save: true, Key.askClear: true,
        Key.icon: "list.bullet.clipboard", Key.hideIcon: false, Key.release: Release.moved.rawValue, Key.media: true,
        Key.ignored: [String](),
        Key.shortcut: Shortcut.cards.stored, Key.simple: Shortcut.paste.stored, Key.passwords: HistoryOptions.Passwords.once.rawValue, Key.previews: true, Key.pictureText: true,
        Key.autoUpdate: true,
    ]
    static func register() {
        d.register(defaults: defaults)
        if d.object(forKey: Key.ignoreSensitive) as? Bool == false { d.set(HistoryOptions.Passwords.always.rawValue, forKey: Key.passwords) }      // a switch before 0.1.5
        d.removeObject(forKey: Key.ignoreSensitive)
        if d.bool(forKey: Key.sticky) { d.set(Release.never.rawValue, forKey: Key.release); d.removeObject(forKey: Key.sticky) }    // its name before 0.1.3
    }
    /// Everything copied in these is treated as a password, marked or not.
    static let passwordApps: Set<String> = ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password"]
    /// With ⌘V as the shortcut, a quick press has to paste.
    static var release: Release {
        let r = Release(rawValue: d.string(forKey: Key.release) ?? "") ?? .moved
        return r == .moved && Shortcut.saved(Key.shortcut)?.isPlainPaste == true ? .always : r
    }
    static func reset() { for k in defaults.keys { d.removeObject(forKey: k) } }

    static var history: HistoryOptions {
        var o = HistoryOptions()
        o.limit = d.integer(forKey: Key.keep); o.ignoreLarge = d.bool(forKey: Key.ignoreLarge)
        o.passwords = .init(rawValue: d.string(forKey: Key.passwords) ?? "") ?? .once; o.allowBlank = d.bool(forKey: Key.allowBlank)
        o.wraps = d.bool(forKey: Key.wraps); o.newestFirst = d.bool(forKey: Key.newestFirst)
        o.moveUsedToTop = d.bool(forKey: Key.moveUsed); o.save = d.bool(forKey: Key.save); o.media = d.bool(forKey: Key.media)
        return o
    }

    private static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "DweckPaste"
    static let selfTest = ProcessInfo.processInfo.environment["DWECK_SELFTEST"] != nil
    /// Each build (real or test) keeps its history under its own name, and its key under its own name in the Keychain.
    /// A self-test keeps both to itself and throws them away, so it never waits for the Keychain to ask about a new build.
    static let historyFile = (selfTest ? FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-selftest-\(getpid())")
                                       : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/\(name)"))
        .appendingPathComponent("history.encrypted")
    static var keys: KeyStore { selfTest ? .memory() : .keychain(service: Bundle.main.bundleIdentifier ?? "local.dweckpaste", label: "\(name) history key") }
}
