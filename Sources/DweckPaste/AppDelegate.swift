import AppKit
import Carbon.HIToolbox
import PasteCore
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let rules = Rules()
    lazy var history: History = {
        #if DEBUG
        if Self.staged { return History(file: nil, options: Prefs.history) }
        #endif
        return History(file: Prefs.historyFile, options: Prefs.history)
    }()
    lazy var bar = Bar(history: history)
    lazy var simple = SimpleList(history: history)
    lazy var editor = Editor(history: history)
    lazy var snippets = SnippetEditor(history: history)
    lazy var reader = PictureReader(history: history)
    let updater = Updater()
    #if DEBUG
    /// A run that only checks or draws: it keeps to its own clipboard and shows no welcome.
    static let staged = ["DWECK_SELFTEST", "DWECK_PICTURES", "DWECK_SETTINGS", "DWECK_GALLERY", "DWECK_GLASS", "DWECK_UPDATE_TEST"].contains { ProcessInfo.processInfo.environment[$0] != nil }
    let pb = staged ? NSPasteboard.withUniqueName() : NSPasteboard.general
    #else
    let pb = NSPasteboard.general
    #endif
    lazy var watcher = Watcher(pb, front: front?.bundleIdentifier, history: history) { [rules] in rules[$0] }
    private var item: NSStatusItem!
    private var timer: Timer?
    private var window: NSWindow?
    private var welcomeWindow: NSWindow?
    private var front = NSWorkspace.shared.frontmostApplication   // last active app other than this one
    private(set) var hotKeys: [String: HotKey] = [:]
    private var attempted: [String: Shortcut] = [:]
    private var swapped = false                                   // this menu was opened with the swap click
    private var asked = false
    private var recordingShortcut = false
    private var skipNext = false
    private(set) var stack = PasteStack()                         // copies waiting to be pasted one after another
    private var stackEscape: HotKey?
    private var simpleTarget: pid_t?

    private static let jumpcut = "net.sf.Jumpcut"

    func applicationDidFinishLaunching(_ n: Notification) {
        #if DEBUG
        if Self.staged {
            Keyboard.trusted = { true }
            Keyboard.press = { _ in true }
            Keyboard.focusedApplication = { AXUIElementCreateApplication(42) }
            Keyboard.frontmostApplication = { 42 }
            Held.modifiers = { [] }; Held.escape = { false }
            Prefs.d.set(false, forKey: Key.previews)
            watcher.activated("local.dweckpaste.source")
        }
        #endif
        Prefs.register()
        if runningFromDisk { return }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        watcher.shouldRecord = { [weak self] in
            guard let self else { return false }
            return !Prefs.d.bool(forKey: Key.historyPaused) && !self.skipNext
                && !(Prefs.d.stringArray(forKey: Key.ignored) ?? []).contains(self.watcher.front ?? "")
        }
        watcher.onCopy = { [weak self] in
            guard let self else { return }
            if self.skipNext { self.skipNext = false; self.updateIcon() }
            if self.stack.active, let id = self.watcher.current { self.stack.add(id); self.stackChanged() }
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
        // Each new card has its own words to find.
        bar.separated = { [weak self] in self?.reader.wake() }
        bar.settings = { [weak self] in self?.openSettings() }
        bar.edit = { [weak self] id in self?.editor.open(id) }
        editor.saved = { [weak self] id, paste in
            // An edited item that is on the clipboard is put there again, so the old words can't be pasted.
            if paste { self?.use(id, paste: Prefs.d.bool(forKey: Key.panelPastes)) } else if self?.watcher.current == id { self?.use(id, paste: false) }
        }
        watcher.cleanups = { [rules] in rules.cleanups(for: $0) }
        bar.snippet = { [weak self] id in self?.snippets.open(id) }
        // Typing a snippet is not pasting into the last app, so a paste there gets the copy as it was made.
        snippets.opened = { [weak self] in self?.watcher.activated(Bundle.main.bundleIdentifier) }
        watcher.paused = Prefs.d.bool(forKey: Key.paused)
        applyPrefs()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(activated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(self, selector: #selector(retryShortcuts), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(applyPrefs), name: UserDefaults.didChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(recording(_:)), name: .recordingShortcut, object: nil)

        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        updater.changed = { [weak self] in self?.updateIcon() }
        updater.start()
        #if DEBUG
        if !Prefs.d.bool(forKey: Key.welcomed), !Self.staged { welcome() }
        if let dir = ProcessInfo.processInfo.environment["DWECK_SELFTEST"] { SelfTest.run(self, dir) }
        if let copy = ProcessInfo.processInfo.environment["DWECK_UPDATE_TEST"] { updater.rehearse(copy) }
        if let dir = ProcessInfo.processInfo.environment["DWECK_UPDATE_SHOTS"] { SelfTest.update(self, item, dir) }
        if let dir = ProcessInfo.processInfo.environment["DWECK_PICTURES"] { DispatchQueue.main.async { Showcase.run(dir) } }
        if let dir = ProcessInfo.processInfo.environment["DWECK_GALLERY"] { Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in Showcase.gallery(dir) } }     // not the main queue, which has to run for photo files to arrive
        if let dir = ProcessInfo.processInfo.environment["DWECK_GLASS"] { DispatchQueue.main.async { Showcase.glass(dir, dark: ProcessInfo.processInfo.environment["DWECK_DARK"] != nil) } }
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
            if wanted != attempted && !recordingShortcut { register(wanted) }
            reader.wake()
        }
    }

    @objc func retryShortcuts() {
        guard !recordingShortcut else { return }
        let w = wanted
        if w != attempted || !HotKey.unavailable.isEmpty { register(w) }
    }

    private func register(_ w: [String: Shortcut]) {
        hotKeys = [:]; attempted = w
        for (k, s) in w { hotKeys[k] = HotKey(s) { [weak self] in k == Key.simple ? self?.pressedSimple(s) : self?.pressed(s) } }
        HotKey.unavailable = Set(w.keys).subtracting(hotKeys.keys)
        if !recordingShortcut, !canQueue { stopStack() }
    }

    private func pressed(_ s: Shortcut) {
        // Adding Shift while the simple list is up goes back the other way.
        if simple.holding, !simple.model.searching { simple.step(-1); return }
        if s.isPlainPaste, editor.isKeyWindow { editor.pasteIntoSearch(from: pb); return }
        if s.isPlainPaste, !bar.isVisible, passOn() { return }
        watcher.noticeCopy()
        // ⌘V still pastes what isn't in the history.
        if s.isPlainPaste, !bar.isVisible, watcher.current == nil { pressPaste(after: 0); return }
        bar.pressed(s)
    }

    /// Another app pressed ⌘V to paste something of its own, as dictation does. It goes straight to the app in use.
    /// The clipboard isn't read first: such apps put the old one back as soon as theirs has been.
    private func passOn() -> Bool {
        guard Keyboard.isAutomated(HotKey.sender), Keyboard.canPaste, let target = Keyboard.destination() else { return false }
        return Keyboard.press(target)
    }

    private func pressedSimple(_ s: Shortcut) {
        if bar.isVisible { bar.pasteIntoSearch(from: pb); return }
        if simple.model.searching { simple.pasteIntoSearch(from: pb); return }
        if editor.isKeyWindow { editor.pasteIntoSearch(from: pb); return }
        if s.isPlainPaste, !simple.holding, passOn() { return }
        // The quick-paste shortcut fires on release. Remember who had focus at key-down.
        if !simple.holding { simpleTarget = Keyboard.canPaste ? Keyboard.destination() : nil }
        watcher.noticeCopy()
        simple.pressed(s, current: watcher.current ?? history.lastUsed, queue: stack.ids.isEmpty ? nil : stack.ids)
    }

    // MARK: Pasting in order

    /// The copies still waiting, without any that have left the history since.
    private func waiting() -> [Int64] {
        let was = stack
        for id in stack.ids where !history.contains(id) { stack.remove(id) }
        if stack != was { stackChanged() }
        return stack.ids
    }

    /// What a quick press pastes: the next copy waiting its turn, or else whatever is on the clipboard.
    private func pasteUsual(after delay: Double) {
        guard let target = simpleTarget else { NSSound.beep(); return }
        while let id = stack.ids.first {
            if history.contains(id) {
                // A queued paste replaces the clipboard before sending the keystroke.
                guard Keyboard.destination() == target else { return }
                use(id, paste: true, after: delay, to: target)
                return
            }
            stack.remove(id); stackChanged()
        }
        pressPaste(after: delay, to: target)
    }

    private var canQueue: Bool { hotKeys[Key.simple] != nil && Keyboard.canPaste }

    @objc func toggleStack() {
        if stack.active { stopStack(); return }
        guard canQueue else { return }
        stack.start(); stackChanged()
    }
    private func pasteInOrder(_ ids: [Int64]) {
        guard canQueue else { NSSound.beep(); return }
        stack.start(); ids.forEach { stack.add($0) }; stackChanged()
    }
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

    /// Text makes a new history entry. Media stays in its original cards.
    private func useTogether(_ ids: [Int64], paste: Bool, plain: Bool) {
        if ids.count == 1 { use(ids[0], paste: paste, plain: plain); return }
        let clips = ids.compactMap(history.clip(id:))
        guard clips.count == ids.count, !clips.contains(where: \.secret) else { NSSound.beep(); return }
        if clips.allSatisfy({ $0.kind == .text && $0.inside == 0 }) {
            guard let c = Clip.merged(clips), history.add(c), let id = history.latest else { NSSound.beep(); return }
            use(id, paste: paste, plain: plain)
        } else {
            place(clips, paste: paste, plain: plain)
        }
    }

    /// Wait for the panel to release focus. A new copy or a different destination cancels the paste.
    func pressPaste(after delay: Double, to destination: pid_t? = nil) {
        guard Keyboard.canPaste, let target = destination ?? Keyboard.destination() else { NSSound.beep(); return }
        let generation = watcher.generation
        let send = { [self] in
            guard Keyboard.canPaste, Keyboard.destination() == target, watcher.canPaste(generation),
                  Keyboard.press(target) else { return }
            if let id = watcher.current, stack.ids.contains(id) { stack.remove(id); stackChanged() }
            if watcher.consumeSecret() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
                    watcher.forget(ifUnchangedSince: generation)
                    updateIcon()
                }
            }
        }
        if delay == 0 { send() } else { Keyboard.schedule(delay, send) }
    }

    private static let secretLife = 300.0
    func dropOldPasswords(olderThan s: Double = secretLife) {
        let gone = history.expireSecrets(olderThan: s)
        if !gone.isEmpty { _ = waiting(); updateIcon() }
    }

    @objc private func recording(_ n: Notification) {
        recordingShortcut = n.object as? Bool == true
        if recordingShortcut { register([:]) } else { retryShortcuts() }
    }

    // MARK: Clipboard

    private func tick() {
        let was = watcher.converted
        watcher.noticeCopy()
        if was != watcher.converted { updateIcon() }
        dropOldPasswords()
        if !recordingShortcut, wanted != attempted { applyPrefs() }      // permission changed
    }

    @objc private func activated(_ n: Notification) {
        #if DEBUG
        if Self.staged { return }
        #endif
        guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              a.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        front = a
        watcher.activated(a.bundleIdentifier)
        updateIcon()
    }

    private func use(_ id: Int64, paste: Bool, plain: Bool = false, after delay: Double = 0.15, to target: pid_t? = nil) {
        guard let c = history.clip(id: id) else { return }
        place([c], paste: paste, plain: plain, after: delay, to: target)
    }

    private func place(_ clips: [Clip], paste: Bool, plain: Bool, after delay: Double = 0.15, to target: pid_t? = nil) {
        watcher.noticeCopy()
        guard watcher.place(clips, plain: plain) else { NSSound.beep(); return }
        if clips.count == 1, !history.used(clips[0].id) { NSSound.beep() }
        updateIcon()
        guard paste else { return }
        guard Keyboard.canPaste else {
            // The item is on the clipboard, so ⌘V works meanwhile.
            if !asked { asked = true; Keyboard.askForPermission() } else { NSSound.beep() }
            return
        }
        pressPaste(after: delay, to: target)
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
        if let warning = history.storageWarning { menu.addItem(NSMenuItem(title: warning, action: nil, keyEquivalent: "")) }
        let copies = history.search("", limit: Prefs.d.integer(forKey: Key.display))
        for c in copies {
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
        if copies.isEmpty { menu.addItem(NSMenuItem(title: "No copies yet", action: nil, keyEquivalent: "")) }
        menu.addItem(.separator())
        if !copies.isEmpty {
            add(menu, "Show All…", #selector(openBar), "f")
            add(menu, "Clear History…", #selector(clearHistory))
        }
        add(menu, "New Snippet…", #selector(newSnippet))
        add(menu, "Pause History", #selector(pauseHistory)).state = Prefs.d.bool(forKey: Key.historyPaused) ? .on : .off
        add(menu, "Skip the Next Copy", #selector(skipOne)).state = skipNext ? .on : .off
        let queued = waiting().count
        if !canQueue {
            menu.addItem(NSMenuItem(title: "To queue copies, enable the list shortcut and allow pasting", action: nil, keyEquivalent: ""))
        } else {
            add(menu, "Paste Copies in Order" + (stack.active ? " (\(queued) waiting)" : ""), #selector(toggleStack)).state = stack.active ? .on : .off
        }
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

        for key in HotKey.unavailable {
            if let shortcut = attempted[key] {
                menu.addItem(NSMenuItem(title: "\(shortcut.label) is unavailable. Choose another shortcut in Settings.", action: nil, keyEquivalent: ""))
            }
        }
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
    @objc private func deleteClip(_ s: NSMenuItem) { if !history.delete(id(s)) { NSSound.beep() }; _ = waiting() }

    @objc private func pinClip(_ s: NSMenuItem) { if let c = history.clip(id: id(s)), !history.pin(c.id, !c.pinned) { NSSound.beep() } }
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
        guard watcher.clearHistory(pinnedToo: all) else {
            let alert = NSAlert()
            alert.messageText = "Couldn’t clear history"
            alert.informativeText = "Your copies are still saved. Please try again."
            alert.runModal()
            return
        }
        _ = waiting()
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
