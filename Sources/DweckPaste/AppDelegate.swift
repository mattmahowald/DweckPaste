import AppKit
import Carbon.HIToolbox
import PasteCore
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let rules = Rules()
    lazy var history = History(file: Prefs.historyFile, options: Prefs.history, keys: Prefs.keys)
    lazy var bar = Bar(history: history)
    lazy var simple = SimpleList(history: history)
    lazy var editor = Editor(history: history)
    lazy var snippets = SnippetEditor(history: history)
    lazy var reader = PictureReader(history: history)
    let updater = Updater()
    #if DEBUG
    /// A run that only checks or draws: it keeps to its own clipboard and shows no welcome.
    static let staged = ["DWECK_SELFTEST", "DWECK_PICTURES", "DWECK_SETTINGS", "DWECK_UPDATE_TEST"].contains { ProcessInfo.processInfo.environment[$0] != nil }
    let pb = staged ? NSPasteboard(name: .init("local.dweckpaste.selftest")) : NSPasteboard.general
    #else
    let pb = NSPasteboard.general
    #endif
    lazy var watcher = Watcher(pb, front: front?.bundleIdentifier) { [rules] in rules[$0] }
    private var item: NSStatusItem!
    private var timer: Timer?
    private var window: NSWindow?
    private var welcomeWindow: NSWindow?
    private var front = NSWorkspace.shared.frontmostApplication   // last active app other than this one
    private(set) var hotKeys: [String: HotKey] = [:]
    private var active: [String: Shortcut] = [:]
    private var current: Int64?                                   // the item on the clipboard, when it is in the history
    private var swapped = false                                   // this menu was opened with the swap click
    private var asked = false
    private var pasting = false
    private var recorded = true                                   // the current copy is in the history
    private var skipNext = false
    private(set) var stack = PasteStack()                         // copies waiting to be pasted one after another
    private var stackEscape: HotKey?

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
            let app = self.watcher.front
            // A password manager emptying the clipboard means the password should go too.
            if let c = self.current, self.history.isSecret(c), self.pb.string(forType: .string)?.isEmpty ?? true { self.history.delete(c) }
            let secret = Prefs.passwordApps.contains(app ?? "")
            self.recorded = !Prefs.d.bool(forKey: Key.historyPaused) && !self.skipNext && !(Prefs.d.stringArray(forKey: Key.ignored) ?? []).contains(app ?? "")
                && self.history.record(self.pb, app: app, secret: secret)
            self.current = self.recorded ? self.history.latest : nil
            if self.skipNext { self.skipNext = false; self.updateIcon() }
            if self.stack.active, self.recorded, let id = self.history.latest { self.stack.add(id); self.stackChanged() }
            if self.bar.isVisible { self.bar.model.arrived() }
            self.reader.wake()
        }
        // A picture's text can arrive while a search for it is on screen.
        reader.done = { [weak self] in
            guard let self else { return }
            if self.bar.isVisible { self.bar.model.arrived() }
            if self.simple.isVisible { self.simple.model.arrived() }
        }
        bar.choose = { [weak self] id, u in self?.use(id, paste: u != .copy && Prefs.d.bool(forKey: Key.panelPastes), plain: u == .plain) }
        simple.choose = { [weak self] id in self?.use(id, paste: Prefs.d.bool(forKey: Key.panelPastes)) }
        bar.chooseMany = { [weak self] ids, u in self?.useTogether(ids, paste: u != .copy && Prefs.d.bool(forKey: Key.panelPastes), plain: u == .plain) }
        bar.queue = { [weak self] ids in self?.pasteInOrder(ids) }
        simple.usual = { [weak self] after in self?.pasteUsual(after: after) }
        simple.escaped = { [weak self] in self?.stopStack() }
        bar.settings = { [weak self] in self?.openSettings() }
        bar.edit = { [weak self] id in self?.editor.open(id) }
        editor.saved = { [weak self] id, paste in
            // An edited item that is on the clipboard is put there again, so the old words can't be pasted.
            if paste { self?.use(id, paste: Prefs.d.bool(forKey: Key.panelPastes)) } else if self?.current == id { self?.use(id, paste: false) }
        }
        // Passwords are pasted exactly as they were copied.
        watcher.cleanups = { [rules] front, origin in Prefs.passwordApps.contains(origin ?? "") ? .none : rules.cleanups(for: front) }
        bar.snippet = { [weak self] id in self?.snippets.open(id) }
        // Typing a snippet is not pasting into the last app, so a paste there gets the copy as it was made.
        snippets.opened = { [weak self] in self?.watcher.activated(Bundle.main.bundleIdentifier) }
        recorded = pb.types?.contains(.string) ?? false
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
        updater.changed = { [weak self] in self?.updateIcon() }
        updater.start()
        if ProcessInfo.processInfo.environment["DWECK_PICTURES"] == nil, ProcessInfo.processInfo.environment["DWECK_SETTINGS"] == nil, let t = history.trouble { DispatchQueue.main.async { self.report(t) } }
        #if DEBUG
        if !Prefs.d.bool(forKey: Key.welcomed), !Self.staged { welcome() }
        if let dir = ProcessInfo.processInfo.environment["DWECK_SELFTEST"] { SelfTest.run(self, dir) }
        if let copy = ProcessInfo.processInfo.environment["DWECK_UPDATE_TEST"] { updater.rehearse(copy) }
        if let dir = ProcessInfo.processInfo.environment["DWECK_UPDATE_SHOTS"] { SelfTest.update(self, item, dir) }
        if let dir = ProcessInfo.processInfo.environment["DWECK_PICTURES"] { DispatchQueue.main.async { Showcase.run(dir) } }
        if let dir = ProcessInfo.processInfo.environment["DWECK_SETTINGS"] { DispatchQueue.main.async { let r = Showcase.settings(dir, rules: self.rules); for (n, s) in r.sizes { print(n, s) }; for n in r.unnamed { print("no name:", n) }; print("finished"); exit(0) } }
        #else
        if !Prefs.d.bool(forKey: Key.welcomed) { welcome() }
        #endif
    }

    func applicationWillTerminate(_ n: Notification) { guard item != nil else { return }; watcher.clip.restore() }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { openSettings(); return true }

    // MARK: Settings

    private var jumpcutRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.jumpcut).isEmpty }
    /// Both apps would answer the same keys, so Jumpcut keeps its default shortcut while it is running.
    private var blockedByJumpcut: Bool { Key.shortcuts.contains { Shortcut.saved($0) == .jumpcut } && jumpcutRunning }

    /// Taking over ⌘V without being able to press it would leave no way to paste.
    private var blockedByPermission: Bool { Key.shortcuts.contains { Shortcut.saved($0)?.isPlainPaste == true } && !Keyboard.canPaste }

    private var wanted: [String: Shortcut] {
        var w: [String: Shortcut] = [:]
        for k in Key.shortcuts {
            guard let s = Shortcut.saved(k), !(s.isPlainPaste && !Keyboard.canPaste), !(s == .jumpcut && jumpcutRunning) else { continue }
            w[k] = s
        }
        return w
    }

    @objc private func applyPrefs() {
        DispatchQueue.main.async { [self] in
            history.options = Prefs.history
            let show = !Prefs.d.bool(forKey: Key.hideIcon)
            if item.isVisible != show { item.isVisible = show }     // setting it saves a default, which calls back here
            updateIcon()
            if wanted != active && !pasting { register(wanted) }
            reader.wake()
        }
    }

    private func register(_ w: [String: Shortcut]) {
        hotKeys = [:]; active = w
        for (k, s) in w { hotKeys[k] = HotKey(s) { [weak self] in k == Key.simple ? self?.pressedSimple(s) : self?.pressed(s) } }
    }

    private func pressed(_ s: Shortcut) {
        // Adding Shift while the simple list is up goes back the other way.
        if simple.holding, !simple.model.searching { simple.step(-1); return }
        if s.isPlainPaste, editor.isKeyWindow { editor.pasteIntoSearch(); return }
        watcher.noticeCopy()
        // ⌘V still pastes what isn't in the history.
        if s.isPlainPaste, !bar.isVisible, !recorded || history.count == 0 { pressPaste(after: 0); return }
        bar.pressed(s)
    }

    private func pressedSimple(_ s: Shortcut) {
        if bar.isVisible { bar.pasteIntoSearch(); return }
        if simple.model.searching { simple.pasteIntoSearch(); return }
        if editor.isKeyWindow { editor.pasteIntoSearch(); return }
        watcher.noticeCopy()
        let queue = waiting()
        if !simple.holding, !recorded, queue.isEmpty { pressPaste(after: 0); return }
        simple.pressed(s, current: queue.first ?? current ?? history.current?.id, queue: queue.isEmpty ? nil : queue)
    }

    // MARK: Pasting in order

    /// The copies still waiting, without any that have left the history since.
    private func waiting() -> [Int64] {
        let was = stack
        for id in stack.ids where history.clip(id: id) == nil { stack.remove(id) }
        if stack != was { stackChanged() }
        return stack.ids
    }

    /// What a quick press pastes: the next copy waiting its turn, or else whatever is on the clipboard.
    private func pasteUsual(after delay: Double) {
        if let id = waiting().first { use(id, paste: true, after: delay) } else { pressPaste(after: delay) }
    }

    /// From here each new copy waits its turn, and each press of the paste shortcut pastes the oldest one waiting.
    @objc func toggleStack() {
        if stack.active { stopStack(); return }
        stack.start(); stackChanged()
        if !Keyboard.canPaste { Keyboard.askForPermission() }       // only the shortcut can paste them in turn
    }
    private func pasteInOrder(_ ids: [Int64]) { stack.start(); ids.forEach { stack.add($0) }; stackChanged() }
    func stopStack() {
        guard stack.active else { return }
        stack.stop(); simple.cancel(); stackChanged()
    }
    private func stackChanged() {
        // Esc with the shortcut's other keys held stops it from anywhere, as it does in the list.
        if !stack.active { stackEscape = nil }
        else if stackEscape == nil { stackEscape = Held.claim(kVK_Escape, Shortcut.saved(Key.simple) ?? .paste) { [weak self] in self?.stopStack() } }
        updateIcon()
    }

    /// Several copies as one block. The block is a copy of its own, so it is in the history afterwards.
    private func useTogether(_ ids: [Int64], paste: Bool, plain: Bool) {
        if ids.count == 1 { use(ids[0], paste: paste, plain: plain); return }
        guard let c = Clip.merged(ids.compactMap(history.clip(id:))), history.add(c), let id = history.latest else { NSSound.beep(); return }
        use(id, paste: paste, plain: plain)
    }

    /// The shortcut may itself be ⌘V, so it steps aside while the real one goes through.
    private func pressPaste(after delay: Double) {
        guard Keyboard.canPaste else { NSSound.beep(); return }
        pasting = true; register([:])
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { Keyboard.paste() }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.25) { [self] in pasting = false; applyPrefs() }
        pasted(after: delay)
    }

    /// A password lasts for one paste. The app gets a moment to read it before it leaves the clipboard.
    func pasted(after delay: Double) {
        guard let c = current, history.isSecret(c) else { return }
        let n = watcher.changeCount
        history.delete(c); current = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.8) { [self] in watcher.forget(ifUnchangedSince: n); updateIcon() }
    }

    private static let secretLife = 300.0
    func dropOldPasswords(olderThan s: Double = secretLife) {
        let gone = history.expireSecrets(olderThan: s)
        if let c = current, gone.contains(c) { current = nil; watcher.forgetAll(); updateIcon() }
        if !gone.isEmpty { _ = waiting() }
    }

    @objc private func recording(_ n: Notification) {
        if n.object as? Bool == true { pasting = true; register([:]) } else { pasting = false; applyPrefs() }
    }

    // MARK: Clipboard

    private func tick() {
        let was = watcher.converted
        watcher.noticeCopy()
        if was != watcher.converted { updateIcon() }
        dropOldPasswords()
        if !pasting, wanted != active { applyPrefs() }      // permission changed
    }

    @objc private func activated(_ n: Notification) {
        guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              a.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        front = a
        watcher.activated(a.bundleIdentifier)
        updateIcon()
    }

    private func use(_ id: Int64, paste: Bool, plain: Bool = false, after delay: Double = 0.15) {
        guard var c = history.clip(id: id) else { return }
        // As plain text, a picture is the words in it. One without any stays a picture.
        if plain, c.kind == .image, let t = c.words, !t.isEmpty { c = Clip(text: t) }
        watcher.noticeCopy()
        watcher.place(c, plain: plain)
        recorded = true; current = id
        history.go(toID: id)
        history.used(id)
        updateIcon()
        guard paste else { return }
        guard Keyboard.canPaste else {
            // The item is on the clipboard, so ⌘V works meanwhile.
            if !asked { asked = true; Keyboard.askForPermission() } else { NSSound.beep() }
            return
        }
        if stack.ids.contains(id) { stack.remove(id); stackChanged() }      // pasted, in turn or not
        pressPaste(after: delay)
    }

    private func updateIcon() {
        let base = Prefs.d.string(forKey: Key.icon) ?? "list.bullet.clipboard", n = stack.ids.count
        // While copies wait to be pasted in order, the icon is a stack with how many are left.
        let img = NSImage(systemSymbolName: stack.active ? "square.stack.3d.up.fill" : watcher.converted && base != "scissors" ? base + ".fill" : base,
                          accessibilityDescription: stack.active ? "DweckPaste, pasting in order, \(n) waiting" : "DweckPaste")
        img?.isTemplate = true
        item.button?.image = updater.badged(img)
        let length = stack.active ? NSStatusItem.variableLength : NSStatusItem.squareLength
        if item.length != length { item.length = length }
        item.button?.imagePosition = stack.active ? .imageLeading : .imageOnly
        item.button?.title = stack.active ? "\(n)" : ""
        item.button?.toolTip = stack.active ? "Pasting in order: \(n) waiting. \((Shortcut.saved(Key.simple) ?? .paste).label) pastes the next one." : updater.tip
        item.button?.appearsDisabled = watcher.paused || skipNext || Prefs.d.bool(forKey: Key.historyPaused)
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
        // As in Maccy: Option-click pauses the history, Option-Shift-click skips just the next copy.
        if e?.modifierFlags.contains(.option) == true { if shift { skipOne() } else { pauseHistory() }; return }
        item.menu = menu(options: options)
        item.button?.performClick(nil)
        item.menu = nil         // so the next click comes here again
    }

    func menu(options: Bool) -> NSMenu {
        let menu = NSMenu()
        if let u = updater.updateItem { menu.addItem(u); menu.addItem(.separator()) }
        for c in history.search("", limit: Prefs.d.integer(forKey: Key.display)) {
            let m = add(menu, c.title, #selector(chooseClip(_:)))
            m.representedObject = c.id
            m.toolTip = String(c.text.prefix(500))
            if c.pinned || c.secret || c.kind != .text { m.image = NSImage(systemSymbolName: c.pinned ? "pin" : c.symbol, accessibilityDescription: c.pinned ? "Pinned" : c.kindName) }
            if options {
                let sub = NSMenu()
                for (t, a) in [("Paste", #selector(pasteClip(_:))), ("Copy", #selector(copyClip(_:))), (c.pinned ? "Unpin" : "Pin", #selector(pinClip(_:))), ("Delete", #selector(deleteClip(_:)))] where !(c.secret && t == "Pin") {
                    add(sub, t, a).representedObject = c.id
                }
                m.submenu = sub
            }
        }
        if history.count == 0 { menu.addItem(NSMenuItem(title: "No copies yet", action: nil, keyEquivalent: "")) }
        menu.addItem(.separator())
        if history.count > 0 {
            add(menu, "Show All…", #selector(openBar), "f")
            add(menu, "Clear History…", #selector(clearHistory))
        }
        add(menu, "New Snippet…", #selector(newSnippet))
        add(menu, "Pause History", #selector(pauseHistory)).state = Prefs.d.bool(forKey: Key.historyPaused) ? .on : .off
        add(menu, "Skip the Next Copy", #selector(skipOne)).state = skipNext ? .on : .off
        let queued = waiting().count
        add(menu, "Paste Copies in Order" + (stack.active ? " (\(queued) waiting)" : ""), #selector(toggleStack)).state = stack.active ? .on : .off
        menu.addItem(.separator())

        let converted = watcher.converted
        menu.addItem(NSMenuItem(title: watcher.paused ? "Converting is paused" : converted ? (watcher.clip.current == .original ? "Clipboard tidied for pasting" : "Clipboard converted: \(watcher.clip.current.title)") : "Clipboard is unchanged", action: nil, keyEquivalent: ""))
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

        if blockedByJumpcut { menu.addItem(NSMenuItem(title: "Quit Jumpcut to use \(Shortcut.jumpcut.label) here", action: nil, keyEquivalent: "")) }
        if !Keyboard.canPaste { add(menu, "Allow Pasting from History…", #selector(allowPasting)) }
        if blockedByPermission { menu.addItem(NSMenuItem(title: "⌘V pastes normally until you allow it", action: nil, keyEquivalent: "")) }
        if #available(macOS 15.4, *), [.ask, .alwaysDeny].contains(NSPasteboard.general.accessBehavior) {
            add(menu, "Allow Clipboard Access…", #selector(openPrivacy))
        }
        add(menu, "Settings…", #selector(openSettings), ",")
        add(menu, "About DweckPaste", #selector(about))
        menu.addItem(updater.checkItem)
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
    @objc private func openBar() { bar.open() }
    @objc private func newSnippet() { snippets.open(nil) }

    @objc private func chooseClip(_ s: NSMenuItem) { use(id(s), paste: Prefs.d.bool(forKey: Key.menuPastes) != swapped) }
    @objc private func pasteClip(_ s: NSMenuItem) { use(id(s), paste: true) }
    @objc private func copyClip(_ s: NSMenuItem) { use(id(s), paste: false) }
    @objc private func deleteClip(_ s: NSMenuItem) { history.delete(id(s)); _ = waiting() }

    @objc private func pinClip(_ s: NSMenuItem) { if let c = history.clip(id: id(s)) { history.pin(c.id, !c.pinned) } }
    @objc private func pauseHistory() { Prefs.d.set(!Prefs.d.bool(forKey: Key.historyPaused), forKey: Key.historyPaused); updateIcon() }
    @objc private func skipOne() { skipNext.toggle(); updateIcon() }

    @objc private func clearHistory() {
        let pins = history.pinned, n = history.unpinned
        var all = false
        if Prefs.d.bool(forKey: Key.askClear) {
            let a = NSAlert()
            a.messageText = "Clear the clipboard history?"
            a.informativeText = "This deletes \(n == 1 ? "1 item" : "\(n.formatted()) items") and can’t be undone." + (pins > 0 ? " Pinned items are kept." : "")
            a.addButton(withTitle: "Clear History").hasDestructiveAction = true
            let box = NSButton(checkboxWithTitle: "Delete pinned items too (\(pins.formatted()))", target: nil, action: nil)
            if pins > 0 { a.accessoryView = box }
            a.addButton(withTitle: "Cancel")
            a.showsSuppressionButton = true
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { return }
            all = pins > 0 && box.state == .on
            if a.suppressionButton?.state == .on { Prefs.d.set(false, forKey: Key.askClear) }
        }
        if history.isSecret(current) { watcher.forgetAll() }
        else if let top = history.clip(at: 0), all || !top.pinned { if top.kind == .text { watcher.forget(top.text) } else if recorded { watcher.forgetAll() } }
        history.clear(pinnedToo: all); current = nil; _ = waiting()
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

    @objc private func allowPasting() { Keyboard.openPermission() }
    @objc private func openPrivacy() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!) }

    @objc private func openSettings() {
        bar.hide()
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

    /// The saved history couldn't be used as it was. Nothing is ever deleted over this, so say where things stand.
    private func report(_ t: History.Trouble) {
        let a = NSAlert()
        a.alertStyle = .warning
        switch t {
        case .unreadable(let kept):
            a.messageText = "DweckPaste couldn’t open your saved history"
            a.informativeText = "Its key is missing from your Keychain, or the file was damaged. A new history has been started. The old file is still on your Mac, named “\(kept.lastPathComponent)”, in case its key comes back."
            a.addButton(withTitle: "OK"); a.addButton(withTitle: "Show File")
        case .locked:
            a.messageText = "DweckPaste can’t save your history right now"
            a.informativeText = "macOS didn’t let DweckPaste use its key in your Keychain. Your saved history hasn’t been touched, but it can’t be shown, and new copies are kept only until you quit. To fix it, quit DweckPaste, open it again, and choose Always Allow if macOS asks."
            a.addButton(withTitle: "OK")
        case .stillPlain:
            a.messageText = "Your older history isn’t encrypted yet"
            a.informativeText = "DweckPaste couldn’t bring it over this time, so it is still saved the old way. It will try again the next time it opens."
            a.addButton(withTitle: "OK")
        }
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertSecondButtonReturn, case .unreadable(let kept) = t { NSWorkspace.shared.activateFileViewerSelecting([kept]) }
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
