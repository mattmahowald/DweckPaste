import AppKit
import PasteCore

enum Key {
    static let welcomed = "welcomed", paused = "paused", shortcut = "shortcut", sticky = "sticky", wraps = "wraps", newestFirst = "newestFirst"
    static let panelPastes = "panelPastes", menuPastes = "menuPastes", menuClicks = "menuClicks", moveUsed = "moveUsedToTop"
    static let keep = "keepItems", display = "display", ignoreLarge = "ignoreLarge", ignoreSensitive = "ignoreSensitive"
    static let allowBlank = "allowBlank", save = "saveHistory", askClear = "askBeforeClearing"
    static let icon = "menuIcon", hideIcon = "hideIcon", align = "panelAlignment"
}

/// What a right-click or Shift-click on the menu bar icon does.
enum MenuClicks: String, CaseIterable {
    case none, rightOptions, shiftOptions, rightOptionsShiftSwaps, shiftOptionsRightSwaps
    var title: String {
        switch self {
        case .none: return "Nothing special"
        case .rightOptions: return "Right-click shows item options"
        case .shiftOptions: return "Shift-click shows item options"
        case .rightOptionsShiftSwaps: return "Right-click: options. Shift-click: swap paste and copy"
        case .shiftOptionsRightSwaps: return "Shift-click: options. Right-click: swap paste and copy"
        }
    }
}

enum PanelAlign: String, CaseIterable {
    case center, left, right, smart
    var title: String {
        switch self {
        case .center: return "Center"
        case .left: return "Left"
        case .right: return "Right"
        case .smart: return "Center single lines, left for the rest"
        }
    }
}

enum Prefs {
    static let d = UserDefaults.standard
    static let defaults: [String: Any] = [
        Key.sticky: false, Key.wraps: false, Key.newestFirst: true, Key.panelPastes: true, Key.menuPastes: true,
        Key.menuClicks: MenuClicks.rightOptionsShiftSwaps.rawValue, Key.moveUsed: false, Key.keep: 0, Key.display: 10,
        Key.ignoreLarge: true, Key.ignoreSensitive: true, Key.allowBlank: false, Key.save: true, Key.askClear: true,
        Key.icon: "list.bullet.clipboard", Key.hideIcon: false, Key.align: PanelAlign.smart.rawValue,
        Key.shortcut: Shortcut.standard.stored,
    ]
    static func register() { d.register(defaults: defaults) }
    static func reset() { for k in defaults.keys { d.removeObject(forKey: k) } }

    static var history: HistoryOptions {
        var o = HistoryOptions()
        o.limit = d.integer(forKey: Key.keep); o.ignoreLarge = d.bool(forKey: Key.ignoreLarge)
        o.ignoreSensitive = d.bool(forKey: Key.ignoreSensitive); o.allowBlank = d.bool(forKey: Key.allowBlank)
        o.wraps = d.bool(forKey: Key.wraps); o.newestFirst = d.bool(forKey: Key.newestFirst)
        o.moveUsedToTop = d.bool(forKey: Key.moveUsed); o.save = d.bool(forKey: Key.save)
        return o
    }

    /// Each build (real or test) keeps its history under its own name.
    static let historyFile = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/\(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "DweckPaste")/history.db")
}
