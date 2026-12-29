#if DEBUG
import AppKit
import Carbon.HIToolbox
import PasteCore
import SwiftUI

/// Debug builds only: drives the real panel with key events and draws the windows to PNG files.
enum SelfTest {
    static func run(_ app: AppDelegate, _ dir: String) {
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func check(_ n: String, _ ok: Bool) { print(ok ? "ok   \(n)" : "FAIL \(n)") }
        func shot(_ v: NSView, _ n: String) {
            v.layoutSubtreeIfNeeded()
            let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png"))
        }
        // A timer, not the main queue: work the app queues there has to run while this waits.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
            let p = app.panel, h = app.history, pb = NSPasteboard.general, d = UserDefaults.standard
            func hot() {        // the same event macOS sends for the registered shortcut
                var e: EventRef?
                CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
                SendEventToEventTarget(e, GetApplicationEventTarget()); wait(0.1)
            }
            func key(_ c: Int, _ ch: String = "", _ f: NSEvent.ModifierFlags = []) {
                p.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: p.windowNumber, context: nil,
                                             characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(c))!)
                wait(0.05)
            }
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let start = h.count
            check("shortcut registered", app.hotKey != nil)
            h.go(to: 0); hot()
            check("shortcut opens panel", p.isVisible && h.position == 0)
            check("panel gets keys, front app stays in front", p.isKeyWindow && NSWorkspace.shared.frontmostApplication?.processIdentifier == front)
            hot(); check("again moves down", h.position == 1)
            shot(p.contentView!, "panel")
            key(kVK_DownArrow); check("down", h.position == 2)
            key(kVK_UpArrow); check("up", h.position == 1)
            key(Shortcut.saved!.code, "", .shift); check("shift + key moves up", h.position == 0)
            key(kVK_End); check("end", h.position == start - 1)
            key(kVK_Home); check("home", h.position == 0)
            key(kVK_ANSI_3, "3"); check("number", h.position == 2)
            key(kVK_PageDown); check("page down", h.position == start - 1)
            key(kVK_Delete); check("delete", h.count == start - 1)
            key(kVK_Escape); check("escape closes", !p.isVisible)
            hot(); key(kVK_Home); key(kVK_ANSI_2, "2"); let want = h.current!.text; key(kVK_Return)
            check("return copies the item", !p.isVisible && pb.string(forType: .string) == want)
            wait(0.5); check("using an item adds no duplicate", h.count == start - 1)
            d.set(false, forKey: Key.sticky)
            hot(); wait(0.2); check("releasing the keys picks", !p.isVisible)
            pb.clearContents(); pb.setString("fresh copy", forType: .string); wait(0.7)
            check("new copy recorded", h.clip(at: 0)?.text == "fresh copy")
            check("menu", app.menu(options: false).items.first?.title == "fresh copy" && app.menu(options: true).items.first?.submenu?.items.count == 3)
            d.set(3, forKey: Key.display); check("menu length setting", app.menu(options: false).items[3].title == "Search History…")
            print("menu: " + app.menu(options: false).items.map { $0.isSeparatorItem ? "--" : $0.title }.dropFirst(3).joined(separator: " | "))

            let mine = Shortcut.saved
            Shortcut.save(Shortcut(code: kVK_ANSI_V, flags: .command, key: "V")); wait(0.8)
            check("⌘V left alone without permission", Keyboard.canPaste || app.hotKey == nil)
            Shortcut.save(mine); wait(0.8); check("other shortcut back", app.hotKey != nil)

            app.searchPanel.open(); wait(0.3)
            let sp = app.searchPanel, m = sp.model
            check("search opens with the newest items, front app stays", sp.isKeyWindow && m.results.count == h.count && NSWorkspace.shared.frontmostApplication?.processIdentifier == front)
            check("typing goes to the search field", sp.firstResponder is NSTextView)
            (sp.firstResponder as? NSTextView)?.insertText("sample", replacementRange: NSRange(location: NSNotFound, length: 0)); wait(0.4)
            check("search filters", !m.results.isEmpty && m.results.allSatisfy { $0.text.contains("sample") } && m.results.count < h.count)
            func skey(_ c: Int) { sp.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: sp.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(c))!); wait(0.1) }
            skey(kVK_DownArrow); check("search down", m.selected == 1)
            shot(sp.contentView!, "search")
            let pickText = m.results[1].text; skey(kVK_Return); wait(0.1)
            check("search return copies", !sp.isVisible && pb.string(forType: .string) == pickText)

            for (n, v) in [("general", AnyView(GeneralTab())), ("history", AnyView(HistoryTab(history: h))), ("rules", AnyView(RulesView(rules: app.rules))), ("welcome", AnyView(WelcomeView {}))] {
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: n == "general" ? 640 : 560), styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = NSHostingView(rootView: v.background(Color(nsColor: .windowBackgroundColor)))
                w.setFrameOrigin(NSPoint(x: -5000, y: -5000)); w.orderBack(nil); wait(0.4)
                shot(w.contentView!, n); w.orderOut(nil)
            }
            let tabs = SettingsTabs(rules: app.rules, history: h), sw = NSWindow(contentViewController: tabs)
            sw.styleMask = [.titled, .closable]; sw.toolbarStyle = .preference; sw.isReleasedWhenClosed = false
            sw.setFrameOrigin(NSPoint(x: -5000, y: -5000)); sw.orderBack(nil)
            for i in 0..<3 { tabs.selectedTabViewItemIndex = i; wait(0.7); shot(sw.contentView!.superview!, "settings\(i)") }
            NSApp.terminate(nil)
        }
    }
}
#endif
