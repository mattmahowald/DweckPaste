#if DEBUG
import AppKit
import Carbon.HIToolbox
import PasteCore
import SwiftUI

/// Debug builds only: drives the real bar with key events, on its own clipboard, and draws the windows to PNG files.
enum SelfTest {
    static func run(_ app: AppDelegate, _ dir: String) {
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func check(_ n: String, _ ok: Bool) { print(ok ? "ok   \(n)" : "FAIL \(n)"); fflush(stdout) }
        func shot(_ v: NSView, _ n: String, dark: Bool = false) {
            v.layoutSubtreeIfNeeded()
            let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png"))
        }
        func offscreen(_ v: AnyView, _ size: NSSize, _ n: String, dark: Bool = false) {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            w.contentView = NSHostingView(rootView: v.background(Color(nsColor: .windowBackgroundColor)))
            w.setFrameOrigin(NSPoint(x: -9000, y: -9000)); w.orderBack(nil); wait(0.6)
            shot(w.contentView!, n); w.orderOut(nil)
        }
        // A timer, not the main queue: work the app queues there has to run while this waits.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
            let b = app.bar, m = b.model, h = app.history, pb = app.pb, d = UserDefaults.standard
            func hot() {        // the same event macOS sends for the registered shortcut
                var e: EventRef?
                CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
                SendEventToEventTarget(e, GetApplicationEventTarget())
            }
            func key(_ c: Int, _ ch: String = "", _ f: NSEvent.ModifierFlags = []) {
                b.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: b.windowNumber, context: nil,
                                             characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(c))!)
                wait(0.05)
            }
            func copy(_ s: String) { pb.clearContents(); pb.setString(s, forType: .string); wait(0.6) }
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            d.set(false, forKey: Key.panelPastes); h.clear(pinnedToo: true)

            func add(_ c: Clip, _ from: String, _ ago: Double) { var c = c; c.app = from; h.add(c) }
            let pic = NSImage(size: NSSize(width: 640, height: 400), flipped: false) { r in
                NSGradient(colors: [.systemIndigo, .systemPink, .systemOrange])!.draw(in: r, angle: 35); return true
            }
            add(Clip(text: "The meeting moved to Thursday at 2:30. Same room as last time."), "com.apple.Notes", 0)
            add(Clip(files: [URL(fileURLWithPath: "/Users/sample/Budget 2027.xlsx"), URL(fileURLWithPath: "/Users/sample/Notes.pdf")]), "com.apple.finder", 0)
            add(Clip(text: "#2F7F86"), "com.apple.TextEdit", 0)
            add(Clip(text: "https://www.example.com/guides/getting-started?from=home"), "com.apple.Safari", 0)
            add(Clip(image: NSBitmapImageRep(data: pic.tiffRepresentation!)!.representation(using: .png, properties: [:])!)!, "com.apple.Preview", 0)
            add(Clip(text: "Launch plan\n- Draft the brief\n- Review with design\n- Book the room\n- Send invites by Friday"), "com.anthropic.claudefordesktop", 0)
            add(Clip(text: "sample one"), "com.microsoft.Word", 0); add(Clip(text: "sample two"), "com.tinyspeck.slackmacgap", 0)
            let start = h.count

            check("shortcut registered", app.hotKey != nil)
            hot(); check("shortcut opens the bar", b.isVisible && b.holding && m.selected == 0)
            hot(); check("pressing again while held moves along", m.selected == 1)
            let second = m.clip!.text; wait(0.3)
            check("letting go after moving chooses", !b.isVisible && pb.string(forType: .string) == second)
            hot(); wait(0.4); check("a quick press leaves it open", b.isVisible && !b.holding)
            check("bar gets keys, front app stays in front", b.isKeyWindow && NSWorkspace.shared.frontmostApplication?.processIdentifier == front)
            check("typing goes to the search field", b.firstResponder is NSTextView)
            check("fits the screen", NSScreen.main!.visibleFrame.contains(b.frame) && b.alphaValue == 1)
            key(kVK_RightArrow); key(kVK_RightArrow); check("arrows move", m.selected == 2); key(kVK_LeftArrow); check("and back", m.selected == 1)
            key(kVK_End); check("end", m.selected == start - 1); key(kVK_Home); check("home", m.selected == 0)
            key(kVK_ANSI_S, "s"); key(kVK_ANSI_A, "a"); wait(0.2)
            check("typing filters", m.query == "sa" && m.clips.count < start && m.clips.contains { $0.text == "sample one" })
            key(kVK_Escape); check("escape clears the search first", b.isVisible && m.query.isEmpty && m.clips.count == start)
            key(kVK_Space, " "); check("space previews", m.previewing); key(kVK_RightArrow); wait(0.2)
            check("preview follows, bar keeps the keys", m.previewing && b.isKeyWindow)
            key(kVK_Escape); check("escape closes the preview", !m.previewing && b.isVisible)
            key(kVK_Home); let id = m.clips[3].id; m.selected = 3; key(kVK_ANSI_P, "p", .option)
            check("option-P pins to the front", m.clips[0].id == id && m.clips[0].pinned && m.selected == 0)
            key(kVK_ANSI_P, "p", .option); check("and unpins", !m.clips.contains { $0.pinned } && m.clip?.id == id)
            add(Clip(text: "to delete"), "com.apple.Notes", 0); m.reload(); m.selected = 0
            key(kVK_Delete, "\u{7f}"); check("plain delete is only for the search", h.count == start + 1)
            key(kVK_Delete, "\u{7f}", .command); check("command-delete removes it", h.count == start && !m.clips.contains { $0.text == "to delete" })
            let third = m.clips[2].id; key(kVK_ANSI_3, "3", .command)
            check("command-3 chooses the third", !b.isVisible && h.current?.id == third)
            wait(0.5); check("using an item adds no duplicate", h.count == start)
            hot(); wait(0.3); m.query = "getting"; key(kVK_Return, "\r"); check("return after a search", !b.isVisible && pb.string(forType: .string)?.contains("getting-started") == true)
            hot(); wait(0.3); key(kVK_Escape); check("escape closes", !b.isVisible)
            d.set(Release.never.rawValue, forKey: Key.release); hot(); hot(); wait(0.3); check("keep-open setting", b.isVisible); hot(); check("shortcut closes it again", !b.isVisible)
            d.set(Release.always.rawValue, forKey: Key.release); hot(); wait(0.3); check("always-choose setting", !b.isVisible); d.removeObject(forKey: Key.release)

            copy("fresh copy"); check("new copy recorded, with its app", h.clip(at: 0)?.text == "fresh copy" && h.clip(at: 0)?.app == app.watcher.front)
            d.set([app.watcher.front ?? ""], forKey: Key.ignored); copy("from an ignored app"); check("ignored app", h.clip(at: 0)?.text == "fresh copy"); d.removeObject(forKey: Key.ignored)
            d.set(true, forKey: Key.historyPaused); copy("while paused"); check("paused history", h.clip(at: 0)?.text == "fresh copy"); d.removeObject(forKey: Key.historyPaused)
            app.perform(Selector(("skipOne"))); copy("skipped"); let skipped = h.clip(at: 0)?.text; copy("kept"); check("skip the next copy only", skipped == "fresh copy" && h.clip(at: 0)?.text == "kept")
            hot(); wait(0.3); let sel = m.clip!.id; copy("while open"); check("a copy while open keeps the selection", m.clip?.id == sel && m.clips[0].text == "while open"); b.hide()
            check("menu", app.menu(options: false).items.first?.title == "while open" && app.menu(options: true).items.first?.submenu?.items.count == 4)
            let items = app.menu(options: false).items, all = items.firstIndex { $0.title == "Show All…" }!
            check("a line between the copies and the actions", items[all - 1].isSeparatorItem && all - 1 == min(h.count, d.integer(forKey: Key.display)))
            let mine = Shortcut.saved
            Shortcut.save(Shortcut(code: kVK_ANSI_V, flags: .command, key: "V")); wait(0.8)
            check("⌘V left alone without permission", Keyboard.canPaste || app.hotKey == nil); check("⌘V chooses on release", Prefs.release == .always)
            Shortcut.save(mine); wait(0.8); check("other shortcut back", app.hotKey != nil)

            for t in ["fresh copy", "kept", "while open", "sample one", "sample two"] { if let c = h.recent(99).first(where: { $0.text == t }) { h.delete(c.id) } }
            h.pin(h.recent(99).first { $0.text.hasPrefix("The meeting") }!.id, true)
            let wide = NSSize(width: 1500, height: Bar.height)
            m.open(); m.selected = 1
            offscreen(AnyView(BarView(model: m) { _, _ in }), wide, "bar"); offscreen(AnyView(BarView(model: m) { _, _ in }), wide, "bar-dark", dark: true)
            m.query = "zzz"; offscreen(AnyView(BarView(model: m) { _, _ in }), wide, "bar-none"); m.query = ""
            offscreen(AnyView(PreviewView(clip: h.clip(id: m.clips[1].id)!, image: nil)), NSSize(width: 680, height: 460), "preview")
            let tabs = SettingsTabs(rules: app.rules, history: h), sw = NSWindow(contentViewController: tabs)
            sw.styleMask = [.titled, .closable]; sw.toolbarStyle = .preference; sw.isReleasedWhenClosed = false
            sw.setFrameOrigin(NSPoint(x: -9000, y: -9000)); sw.orderBack(nil)
            for i in 0..<4 { tabs.selectedTabViewItemIndex = i; wait(0.7); shot(sw.contentView!.superview!, "settings\(i)") }
            print("finished"); fflush(stdout); pb.releaseGlobally(); NSApp.terminate(nil)
        }
    }
}
#endif
