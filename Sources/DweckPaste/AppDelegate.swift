import AppKit
import PasteCore
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let rules = Rules()
    lazy var history = History(file: Prefs.historyFile, options: Prefs.history)
    lazy var panel = HistoryPanel(history: history)
    lazy var searchPanel = SearchPanel(history: history)
    lazy var watcher = Watcher(front: front?.bundleIdentifier) { [rules] in rules[$0] }
    private var item: NSStatusItem!
    private var timer: Timer?
    private var window: NSWindow?
    private var welcomeWindow: NSWindow?
    private var front = NSWorkspace.shared.frontmostApplication   // last active app other than this one
    private(set) var hotKey: HotKey?
    private var active: Shortcut?
    private var swapped = false                                   // this menu was opened with the swap click
    private var asked = false
    private var pasting = false
    private var recorded = true                                   // the current copy is in the history

    private static let jumpcut = "net.sf.Jumpcut"

    func applicationDidFinishLaunching(_ n: Notification) {
        Prefs.register()
        if runningFromDisk { return }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        watcher.onCopy = { [weak self] in
            guard let self else { return }
            self.recorded = self.history.record(.general)
            if self.panel.isVisible { self.panel.refresh() }
        }
        panel.choose = { [weak self] id in self?.use(id, paste: Prefs.d.bool(forKey: Key.panelPastes)) }
        panel.search = { [weak self] in self?.openSearch() }
        searchPanel.choose = panel.choose
        watcher.paused = Prefs.d.bool(forKey: Key.paused)
        applyPrefs()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(self, selector: #selector(applyPrefs), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(applyPrefs), name: UserDefaults.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(recording(_:)), name: .recordingShortcut, object: nil)

        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        if !Prefs.d.bool(forKey: Key.welcomed), ProcessInfo.processInfo.environment["DWECK_SELFTEST"] == nil { welcome() }
        #if DEBUG
        if let dir = ProcessInfo.processInfo.environment["DWECK_SELFTEST"] { SelfTest.run(self, dir) }
        #endif
    }

    func applicationWillTerminate(_ n: Notification) { guard item != nil else { return }; watcher.clip.restore() }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { openSettings(); return true }

    // MARK: Settings

    private var jumpcutRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.jumpcut).isEmpty }
    /// Both apps would answer the same keys, so Jumpcut keeps its default shortcut while it is running.
    private var blockedByJumpcut: Bool { Shortcut.saved == .standard && jumpcutRunning }

    /// Taking over ⌘V without being able to press it would leave no way to paste.
    private var blockedByPermission: Bool { Shortcut.saved?.isPlainPaste == true && !Keyboard.canPaste }

    @objc private func applyPrefs() {
        DispatchQueue.main.async { [self] in
            history.options = Prefs.history
            let show = !Prefs.d.bool(forKey: Key.hideIcon)
            if item.isVisible != show { item.isVisible = show }     // setting it saves a default, which calls back here
            updateIcon()
            let want = blockedByJumpcut || blockedByPermission ? nil : Shortcut.saved
            if want != active && !pasting { register(want) }
        }
    }

    private func register(_ s: Shortcut?) {
        hotKey = nil; active = s
        if let s { hotKey = HotKey(s) { [weak self] in self?.pressed(s) } }
    }

    private func pressed(_ s: Shortcut) {
        watcher.noticeCopy()
        // ⌘V still pastes what the history can't hold: files, pictures, passwords.
        let types = NSPasteboard.general.types ?? []
        if s.isPlainPaste, !panel.isVisible, !recorded || history.count == 0 || types.contains(.fileURL) || !types.contains(.string) { pressPaste(after: 0); return }
        panel.pressed(s)
    }

    /// The shortcut may itself be ⌘V, so it steps aside while the real one goes through.
    private func pressPaste(after delay: Double) {
        pasting = true; register(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Keyboard.paste() }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.25) { [self] in pasting = false; applyPrefs() }
    }

    @objc private func recording(_ n: Notification) {
        if n.object as? Bool == true { pasting = true; register(nil) } else { pasting = false; applyPrefs() }
    }

    // MARK: Clipboard

    private func tick() {
        let was = watcher.converted
        watcher.noticeCopy()
        if was != watcher.converted { updateIcon() }
        if Shortcut.saved?.isPlainPaste == true, !pasting, (active == nil) != (blockedByPermission || blockedByJumpcut) { applyPrefs() }    // permission changed
    }

    @objc private func activated(_ n: Notification) {
        guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              a.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        front = a
        watcher.activated(a.bundleIdentifier)
        updateIcon()
    }

    private func use(_ id: Int64, paste: Bool) {
        guard let c = history.clip(id: id) else { return }
        watcher.noticeCopy()
        watcher.place(c)
        history.used(id)
        updateIcon()
        guard paste else { return }
        guard Keyboard.canPaste else {
            // The item is on the clipboard, so ⌘V works meanwhile.
            if !asked { asked = true; Keyboard.askForPermission() } else { NSSound.beep() }
            return
        }
        pressPaste(after: 0.15)
    }

    private func updateIcon() {
        let base = Prefs.d.string(forKey: Key.icon) ?? "list.bullet.clipboard"
        let img = NSImage(systemSymbolName: watcher.converted && base != "scissors" ? base + ".fill" : base, accessibilityDescription: "DweckPaste")
        img?.isTemplate = true
        item.button?.image = img
        item.button?.appearsDisabled = watcher.paused
    }

    // MARK: Menu

    @objc private func clicked() {
        let e = NSApp.currentEvent
        let right = e?.type == .rightMouseDown, shift = e?.modifierFlags.contains(.shift) ?? false
        var options = false; swapped = false
        switch MenuClicks(rawValue: Prefs.d.string(forKey: Key.menuClicks) ?? "") ?? .none {
        case .none: break
        case .rightOptions: options = right
        case .shiftOptions: options = shift
        case .rightOptionsShiftSwaps: options = right; swapped = shift && !right
        case .shiftOptionsRightSwaps: options = shift; swapped = right && !shift
        }
        watcher.noticeCopy()
        item.menu = menu(options: options)
        item.button?.performClick(nil)
        item.menu = nil         // so the next click comes here again
    }

    func menu(options: Bool) -> NSMenu {
        let menu = NSMenu()
        for c in history.recent(Prefs.d.integer(forKey: Key.display)) {
            let m = add(menu, c.title, #selector(chooseClip(_:)))
            m.representedObject = c.id
            m.toolTip = String(c.text.prefix(500))
            if options {
                let sub = NSMenu()
                for (t, a) in [("Paste", #selector(pasteClip(_:))), ("Copy", #selector(copyClip(_:))), ("Delete", #selector(deleteClip(_:)))] {
                    add(sub, t, a).representedObject = c.id
                }
                m.submenu = sub
            }
        }
        if history.count == 0 { menu.addItem(NSMenuItem(title: "No copies yet", action: nil, keyEquivalent: "")) }
        else {
            add(menu, "Search History…", #selector(openSearch), "f")
            add(menu, "Clear History…", #selector(clearHistory))
        }
        menu.addItem(.separator())

        let converted = watcher.converted
        menu.addItem(NSMenuItem(title: watcher.paused ? "Converting is paused" : converted ? "Clipboard converted: \(watcher.clip.current.title)" : "Clipboard is unchanged", action: nil, keyEquivalent: ""))
        if let id = front?.bundleIdentifier {
            let sub = NSMenu()
            for f in Format.allCases {
                let i = add(sub, f.title, #selector(setRule(_:)))
                i.representedObject = [id, f.rawValue]
                i.state = rules[id] == f ? .on : .off
            }
            menu.addItem(withTitle: "When Pasting into \(front?.localizedName ?? id)", action: nil, keyEquivalent: "").submenu = sub
        }
        let sub = NSMenu()
        for f in Format.allCases where f != .original { add(sub, f.title, #selector(convertNow(_:))).representedObject = f.rawValue }
        menu.addItem(withTitle: "Convert Clipboard Now", action: nil, keyEquivalent: "").submenu = sub
        if converted { add(menu, "Restore Original Copy", #selector(restoreOriginal)) }
        add(menu, "Pause Converting", #selector(togglePause)).state = watcher.paused ? .on : .off
        menu.addItem(.separator())

        if blockedByJumpcut { menu.addItem(NSMenuItem(title: "Quit Jumpcut to use \(Shortcut.standard.label) here", action: nil, keyEquivalent: "")) }
        if !Keyboard.canPaste { add(menu, "Allow Pasting from History…", #selector(allowPasting)) }
        if blockedByPermission { menu.addItem(NSMenuItem(title: "⌘V pastes normally until you allow it", action: nil, keyEquivalent: "")) }
        if #available(macOS 15.4, *), [.ask, .alwaysDeny].contains(NSPasteboard.general.accessBehavior) {
            add(menu, "Allow Clipboard Access…", #selector(openPrivacy))
        }
        add(menu, "Settings…", #selector(openSettings), ",")
        add(menu, "About DweckPaste", #selector(about))
        add(menu, "Quit DweckPaste", #selector(quit), "q")
        return menu
    }

    @discardableResult
    private func add(_ m: NSMenu, _ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        m.addItem(i)
        return i
    }

    private func id(_ s: NSMenuItem) -> Int64 { s.representedObject as? Int64 ?? 0 }
    @objc private func openSearch() { panel.hide(); searchPanel.open() }

    @objc private func chooseClip(_ s: NSMenuItem) { use(id(s), paste: Prefs.d.bool(forKey: Key.menuPastes) != swapped) }
    @objc private func pasteClip(_ s: NSMenuItem) { use(id(s), paste: true) }
    @objc private func copyClip(_ s: NSMenuItem) { use(id(s), paste: false) }
    @objc private func deleteClip(_ s: NSMenuItem) { history.delete(id(s)) }

    @objc private func clearHistory() {
        if Prefs.d.bool(forKey: Key.askClear) {
            let a = NSAlert()
            a.messageText = "Clear the clipboard history?"
            a.informativeText = history.count == 1 ? "This deletes 1 item and can’t be undone." : "This deletes all \(history.count.formatted()) items and can’t be undone."
            a.addButton(withTitle: "Clear History").hasDestructiveAction = true
            a.addButton(withTitle: "Cancel")
            a.showsSuppressionButton = true
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { return }
            if a.suppressionButton?.state == .on { Prefs.d.set(false, forKey: Key.askClear) }
        }
        if let top = history.clip(at: 0) { watcher.forget(top.text) }
        history.clear()
        updateIcon()
    }

    @objc private func setRule(_ s: NSMenuItem) {
        guard let v = s.representedObject as? [String], let f = Format(rawValue: v[1]) else { return }
        rules.map[v[0]] = f
        watcher.ruleChanged()
        updateIcon()
    }

    @objc private func convertNow(_ s: NSMenuItem) {
        guard let r = s.representedObject as? String, let f = Format(rawValue: r) else { return }
        if !watcher.convertNow(f) { NSSound.beep() }
        updateIcon()
    }

    @objc private func restoreOriginal() { watcher.restoreNow(); updateIcon() }

    @objc private func togglePause() {
        watcher.paused.toggle()
        Prefs.d.set(watcher.paused, forKey: Key.paused)
        updateIcon()
    }

    @objc private func allowPasting() { Keyboard.askForPermission() }
    @objc private func openPrivacy() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!) }

    @objc private func openSettings() {
        panel.hide()
        if window == nil {
            let w = NSWindow(contentViewController: SettingsTabs(rules: rules, history: history))
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Opened straight from the DMG, it would vanish when the disk is ejected and lose its permissions.
    private var runningFromDisk: Bool {
        let p = Bundle.main.bundlePath
        guard p.hasPrefix("/Volumes/DweckPaste") || p.contains("/AppTranslocation/") else { return false }
        let a = NSAlert()
        a.messageText = "Move DweckPaste to Applications first"
        a.informativeText = "Drag DweckPaste onto the Applications folder, then open it from there."
        a.addButton(withTitle: "Quit")
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
        DispatchQueue.main.async { NSApp.terminate(nil) }
        return true
    }

    private func welcome() {
        let w = NSWindow(contentViewController: NSHostingController(rootView: WelcomeView { [weak self] in self?.welcomeWindow?.close() }))
        w.title = "Welcome"
        w.styleMask = [.titled, .closable]
        w.isReleasedWhenClosed = false
        w.center()
        welcomeWindow = w
        Prefs.d.set(true, forKey: Key.welcomed)
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    @objc private func about() { NSApp.activate(ignoringOtherApps: true); NSApp.orderFrontStandardAboutPanel(nil) }
    @objc private func quit() { NSApp.terminate(nil) }
}
