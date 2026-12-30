#if DEBUG
import AppKit
import Carbon.HIToolbox
import PasteCore
import SwiftUI

/// Debug builds only: drives the real bar with key events, on its own clipboard, and draws the windows to PNG files.
enum SelfTest {
    static func run(_ app: AppDelegate, _ dir: String) {
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        var failures = 0, checks = 0
        func check(_ n: String, _ ok: Bool) {
            checks += 1
            if !ok { failures += 1 }
            print(ok ? "ok   \(n)" : "FAIL \(n)  [clipboard \(app.pb.string(forType: .string)?.prefix(30) ?? "empty"), list \(app.simple.isVisible) \(app.simple.holding), cards \(app.bar.isVisible) \(app.bar.holding), key window \(NSApp.keyWindow?.title ?? "none")]"); fflush(stdout)
        }
        /// What a floating panel shows. Glass draws nothing when asked for a picture, so photograph what sits on it.
        func face(_ p: NSPanel) -> NSView { Glass.holder(p.contentView!).subviews.first ?? p.contentView! }
        /// The window alone as it is on screen, glass and all, with a margin for its shadow.
        func seen(_ w: NSWindow, _ n: String) {
            try? Showcase.photograph(w, margin: 24)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png"))
        }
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
            let b = app.bar, m = b.model, h = app.history, pb = app.pb, d = Prefs.d
            func hot(_ k: String = Key.shortcut) {        // the same event macOS sends for the registered shortcut
                var e: EventRef?, id = EventHotKeyID(signature: 0, id: app.hotKeys[k]?.id ?? 0)
                CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
                SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
                SendEventToEventTarget(e, GetApplicationEventTarget())
            }
            func key(_ c: Int, _ ch: String = "", _ f: NSEvent.ModifierFlags = []) {
                b.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: b.windowNumber, context: nil,
                                             characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(c))!)
                wait(0.05)
            }
            func copy(_ s: String) { pb.clearContents(); pb.setString(s, forType: .string); app.watcher.noticeCopy() }
            func finish() -> Never {
                Prefs.d.removePersistentDomain(forName: Prefs.testSuite)
                print("\(checks - failures) passed, \(failures) failed"); fflush(stdout)
                pb.releaseGlobally()
                exit(failures == 0 ? 0 : 1)
            }
            let l = app.simple
            func clip() -> String? { pb.string(forType: .string) }
            func press() { hot(Key.simple); l.finish() }
            func picture(_ words: String) -> Data {
                let i = NSImage(size: NSSize(width: 900, height: 200), flipped: false) { r in
                    NSColor.white.setFill(); r.fill()
                    (words as NSString).draw(at: NSPoint(x: 40, y: 60), withAttributes: [.font: NSFont.systemFont(ofSize: 56), .foregroundColor: NSColor.black]); return true
                }
                return NSBitmapImageRep(data: i.tiffRepresentation!)!.representation(using: .png, properties: [:])!
            }

            // These checks run before opening a panel, including in the release workflow.
            var sw = StackWheel()
            func turn(_ dy: CGFloat, _ t: Double, _ s: Int64? = 7, precise: Bool = false, momentum: Bool = false, can: Bool = true) -> StackWheel.Turn { sw.turn(dy, precise: precise, momentum: momentum, at: t, stack: s) { _ in can } }
            check("each wheel notch flips one photo", turn(-1, 1) == .flip(7, 1) && turn(-1, 1.1) == .flip(7, 1) && turn(1, 1.2) == .flip(7, -1))
            check("a swipe flips after a distance, and its glide doesn't", turn(-25, 3, precise: true) == .hold && turn(-25, 3.05, precise: true) == .flip(7, 1) && turn(-90, 3.1, precise: true, momentum: true) == .hold)
            check("a row already moving passes over a stack", turn(-1, 5, nil) == .row && turn(-1, 5.1) == .row)
            check("at the last photo, a new movement goes to the row", turn(-1, 7, can: false) == .row)
            let mine = Shortcut.saved(Key.simple)
            Keyboard.trusted = { false }
            Shortcut.save(.paste, Key.simple); app.retryShortcuts()
            check("⌘V left alone without permission", app.hotKeys[Key.simple] == nil && app.hotKeys[Key.shortcut] != nil)
            Keyboard.trusted = { true }
            Shortcut.save(mine, Key.simple); app.retryShortcuts(); check("other shortcut back", app.hotKeys.count == 2)
            let cards = Shortcut.saved(Key.shortcut); Shortcut.save(cards, Key.simple); check("one set of keys, one job", Shortcut.saved(Key.shortcut) == nil)
            Shortcut.save(mine, Key.simple); Shortcut.save(cards, Key.shortcut); app.retryShortcuts(); check("both back again", app.hotKeys.count == 2)

            Shortcut.save(nil, Key.simple); app.retryShortcuts(); app.toggleStack()
            check("no queue without a simple shortcut", !app.stack.active)
            HotKey.refuse = mine
            Shortcut.save(mine, Key.simple); app.retryShortcuts()
            check("failed registration is visible", app.hotKeys[Key.simple] == nil && HotKey.unavailable.contains(Key.simple))
            HotKey.refuse = nil
            app.retryShortcuts()
            check("registration recovers", app.hotKeys[Key.simple] != nil && HotKey.unavailable.isEmpty)

            do {
                // Spotlight takes keyboard focus without changing the workspace's frontmost app.
                var targets: [pid_t] = []
                Keyboard.press = { targets.append($0); return true }
                copy("spotlight test")
                Keyboard.focusedApplication = { AXUIElementCreateApplication(99) }
                press()
                check("quick paste goes to the focused search overlay", targets == [99])
                hot(Key.simple)
                Keyboard.focusedApplication = { AXUIElementCreateApplication(42) }
                l.finish()
                check("dismissing the overlay before release cannot paste into the background", targets == [99])
                press()
                check("a fresh press pastes into the newly focused app", targets == [99, 42])
                // Slack doesn't say it has the keyboard, so the paste goes to the app in front.
                Keyboard.focusedApplication = { nil }
                press()
                check("quick paste reaches an app that doesn't report focus", targets == [99, 42, 42])
                d.set(true, forKey: Key.panelPastes)
                b.choose?(h.latest!, .normal); wait(0.2)
                d.set(false, forKey: Key.panelPastes)
                check("a chosen card reaches an app that doesn't report focus", targets == [99, 42, 42, 42])
                hot(Key.simple)
                Keyboard.frontmostApplication = { 43 }
                l.finish()
                check("switching away from that app cancels the paste", targets.count == 4)
                Keyboard.frontmostApplication = { 42 }
                Keyboard.focusedApplication = { AXUIElementCreateApplication(99) }
                hot(Key.simple)
                Keyboard.focusedApplication = { nil }
                l.finish()
                check("dismissing the overlay over that app cancels the paste", targets.count == 4)
                Keyboard.frontmostApplication = { nil }
                press()
                check("no paste without any destination", targets.count == 4)
                Keyboard.frontmostApplication = { 42 }
                Keyboard.focusedApplication = { AXUIElementCreateApplication(42) }

                // Dictation puts its words on the clipboard and presses ⌘V itself.
                let held = Held.modifiers
                Held.modifiers = { .command }                       // as macOS reports after a made-up ⌘V
                let generation = app.watcher.generation
                pb.clearContents(); pb.setString("spoken", forType: .string)
                HotKey.pretend = 1; hot(Key.simple)
                let unread = app.watcher.generation == generation
                wait(0.4)
                check("another app's paste goes straight through", targets.count == 5 && targets.last == 42 && !l.holding && !l.isVisible)
                check("without reading its clipboard first", unread && clip() == "spoken")
                HotKey.pretend = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier ?? 0
                hot(Key.simple); wait(0.4)
                check("keys from macOS itself, as in screen sharing, still open the list", l.holding && l.isVisible && targets.count == 5); l.cancel()
                HotKey.pretend = nil; hot(Key.simple); wait(0.4)
                check("and so do your own", l.holding && l.isVisible && targets.count == 5); l.cancel()
                Shortcut.save(.paste, Key.shortcut); app.retryShortcuts()
                HotKey.pretend = 1; hot(); wait(0.2)
                check("the same with the cards on ⌘V", targets.count == 6 && !b.isVisible)
                HotKey.pretend = nil; l.model.open(at: nil, only: [])
                Shortcut.save(.cards, Key.shortcut); Shortcut.save(.paste, Key.simple); app.retryShortcuts()
                Held.modifiers = held
            }

            do {
                var observed: [String] = []
                Keyboard.press = { _ in observed.append(clip() ?? ""); return true }
                var presses: Int { observed.count }
                var pending: (() -> Void)?
                let schedule = Keyboard.schedule
                Keyboard.schedule = { _, f in pending = f }
                copy("pending"); let pendingID = h.latest!
                app.toggleStack(); copy("queued")
                let queuedID = h.latest!
                d.set(true, forKey: Key.panelPastes)
                b.choose?(queuedID, .normal)
                pb.clearContents(); pb.setString("replacement", forType: .string)
                pending?()
                check("a new copy cancels a delayed paste without dropping the queue", presses == 0 && app.stack.ids == [queuedID] && clip() == "replacement")
                b.choose?(queuedID, .normal)
                Keyboard.focusedApplication = { AXUIElementCreateApplication(99) }
                pending?()
                check("a focus change cancels a paste", presses == 0 && app.stack.ids.first == queuedID)
                Keyboard.focusedApplication = { AXUIElementCreateApplication(42) }
                b.choose?(queuedID, .normal)
                pending?()
                check("a dispatched paste advances the queue", presses == 1 && !app.stack.ids.contains(queuedID))
                app.stopStack(); observed = []; Keyboard.schedule = schedule
                d.set(false, forKey: Key.panelPastes)
                h.delete(pendingID); h.delete(queuedID)
                if let c = h.search("replacement").first { h.delete(c.id) }
                app.toggleStack(); copy("first"); copy("second")
                Keyboard.focusedApplication = { AXUIElementCreateApplication(99) }
                hot(Key.simple)
                Keyboard.focusedApplication = { AXUIElementCreateApplication(42) }
                l.finish()
                check("closing Spotlight leaves the queue and clipboard untouched", observed.isEmpty && app.stack.ids.count == 2 && clip() == "second")
                press(); press()
                check("back-to-back presses paste distinct items", observed == ["first", "second"] && !app.stack.active)
                observed = []
                pb.clearContents(); pb.setString("transient", forType: .string)
                pb.setString("", forType: .init("org.nspasteboard.ConcealedType"))
                app.watcher.noticeCopy()
                let id = app.watcher.current!
                m.delete(id)
                app.dropOldPasswords(olderThan: -1)
                check("deleting the current password card clears it", clip() == nil)
                Keyboard.press = { _ in true }
                _ = app.watcher.clearHistory(pinnedToo: true)
            }
            do {
                let first = picture("One"), second = picture("Two")
                h.add(Clip(image: first)!); let one = h.latest!
                h.add(Clip(image: second)!); let two = h.latest!
                h.add(Clip(text: "Caption")); let caption = h.latest!
                let files = [URL(fileURLWithPath: "/tmp/a b.jpg"), URL(fileURLWithPath: "/tmp/c.pdf")]
                h.add(Clip(files: files)); let docs = h.latest!
                func pick(_ id: Int64) {
                    m.selected = m.clips.firstIndex { $0.id == id }!
                    key(kVK_ANSI_S, "s", .option)
                }
                m.open(); pick(two); pick(one); key(kVK_ANSI_C, "c", .command)
                check("copy keeps both original pictures in pick order", pb.pasteboardItems?.compactMap { $0.data(forType: .png) } == [second, first])
                if dir.isEmpty { m.open() } else {
                    Held.modifiers = { [.command, .shift] }
                    hot(); hot(); wait(0.3)
                }
                pick(two); pick(docs); pick(caption); pick(docs); pick(one); pick(docs)
                check("pictures, words and files can be picked and deselected in any order", m.marked == [two, caption, one, docs])
                if !dir.isEmpty {
                    Held.modifiers = { [] }; wait(0.2)
                    check("releasing the shortcut keeps marked cards open", b.isVisible && !b.holding)
                    shot(face(b), "mixed-selection")
                }
                var dispatches = 0
                Keyboard.press = { _ in dispatches += 1; return true }
                d.set(true, forKey: Key.panelPastes)
                key(kVK_Return, "\r"); wait(0.2)
                let items = pb.pasteboardItems ?? []
                check("return sends one paste with every item in place", dispatches == 1 && items.count == 5 && items[0].data(forType: .png) == second
                      && items[1].string(forType: .string) == "Caption" && items[2].data(forType: .png) == first
                      && items.suffix(2).compactMap { $0.string(forType: .fileURL) } == files.map(\.absoluteString))
                app.watcher.noticeCopy()
                check("mixed copy is not recorded as just one of its parts", h.count == 4 && app.watcher.current == nil)
                m.open(); pick(one); pick(caption); pick(two); key(kVK_Return, "\r", .option)
                let view = NSTextView()
                view.isRichText = true; view.importsGraphics = true
                check("a rich text field receives the caption between both pictures",
                      view.readSelection(from: pb) && view.string == "\u{fffc}\nCaption\n\u{fffc}")
                m.open(); pick(two); pick(caption); key(kVK_Return, "\r", .command)
                check("copy and queue don't dispatch another paste", dispatches == 1 && app.stack.ids == [two, caption])
                app.stopStack()
                d.set(false, forKey: Key.panelPastes)
                Keyboard.press = { _ in true }
                h.setWords(one, "One")
                b.chooseMany?([one, caption, docs], .plain)
                check("plain paste joins picture text, words and paths", clip() == "One\nCaption\n/tmp/a b.jpg\n/tmp/c.pdf" && pb.data(forType: .png) == nil)
                check("clearing history clears a recalled group", app.watcher.clearHistory(pinnedToo: true) && clip() == nil)
            }
            if dir.isEmpty { finish() }

            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            // Someone using the Mac meanwhile closes the panels, which is right but upsets the checks.
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { n in
                print("note: \((n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? "?") came to the front, so checks near here don't count"); fflush(stdout)
            }
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in print("note: a real click, so checks near here don't count"); fflush(stdout) }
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

            m.open()
            m.move(-1); check("stops at top", m.selected == 0)
            m.move(100); check("stops at end", m.selected == m.clips.count - 1)
            h.options.wraps = true
            m.move(1); check("wraps down", m.selected == 0)
            m.move(-1); check("wraps up", m.selected == m.clips.count - 1)
            h.options.wraps = false; h.options.newestFirst = false
            let selectedID = m.clips[2].id
            h.used(selectedID); m.open()
            check("reopens at the last selected ID", m.clip?.id == selectedID)
            h.options.newestFirst = true
            check("both shortcuts registered", app.hotKeys.count == 2)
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
            check("command-3 chooses the third", !b.isVisible && h.lastUsed == third)
            wait(0.5); check("using an item adds no duplicate", h.count == start)
            hot(); wait(0.3); m.query = "getting"; key(kVK_Return, "\r"); check("return after a search", !b.isVisible && pb.string(forType: .string)?.contains("getting-started") == true)
            hot(); wait(0.3); key(kVK_Escape); check("escape closes", !b.isVisible)
            d.set(Release.never.rawValue, forKey: Key.release); hot(); hot(); wait(0.3); check("keep-open setting", b.isVisible); hot(); check("shortcut closes it again", !b.isVisible)
            d.set(Release.always.rawValue, forKey: Key.release); hot(); wait(0.3); check("always-choose setting", !b.isVisible); d.removeObject(forKey: Key.release)

            copy("fresh copy"); check("new copy recorded, with its app", h.search("", limit: 1, pinsFirst: false).first?.text == "fresh copy" && h.search("", limit: 1, pinsFirst: false).first?.app == app.watcher.front)
            d.set([app.watcher.front ?? ""], forKey: Key.ignored); copy("from an ignored app"); check("ignored app", h.search("", limit: 1, pinsFirst: false).first?.text == "fresh copy"); d.removeObject(forKey: Key.ignored)
            d.set(true, forKey: Key.historyPaused); copy("while paused"); check("paused history", h.search("", limit: 1, pinsFirst: false).first?.text == "fresh copy"); d.removeObject(forKey: Key.historyPaused)
            app.perform(Selector(("skipOne"))); copy("skipped"); let skipped = h.search("", limit: 1, pinsFirst: false).first?.text; copy("kept"); check("skip the next copy only", skipped == "fresh copy" && h.search("", limit: 1, pinsFirst: false).first?.text == "kept")
            hot(); wait(0.3); let sel = m.clip!.id; copy("while open"); check("a copy while open keeps the selection", m.clip?.id == sel && m.clips[0].text == "while open"); b.hide()
            check("menu", app.menu(options: false).items.first?.title == "while open" && app.menu(options: true).items.first?.submenu?.items.count == 4)
            let items = app.menu(options: false).items, all = items.firstIndex { $0.title == "Show All…" }!
            check("a line between the copies and the actions", items[all - 1].isSeparatorItem && all - 1 == min(h.count, d.integer(forKey: Key.display)))
            // The simple list. Nothing holds the keys down here, so the list closes by itself as if they were let go.
            var usual = 0; let real = l.usual; l.usual = { _ in usual += 1 }
            hot(Key.simple); check("no list on a quick press", l.holding && !l.isVisible); wait(0.1); check("quick press pastes as usual", usual == 1 && !l.isVisible)
            copy("list a"); copy("list b"); hot(Key.simple); check("quick press defers loading rows", l.model.clips.isEmpty)
            let before = NSWorkspace.shared.frontmostApplication?.processIdentifier
            hot(Key.simple); check("second press shows the list, one back", l.isVisible && l.model.clip?.text == "list a"); check("app stays in front", NSWorkspace.shared.frontmostApplication?.processIdentifier == before && before != getpid())
            wait(0.1); check("letting go picks it", !l.isVisible && usual == 1 && pb.string(forType: .string) == "list a")
            hot(Key.simple); l.show(); check("next time starts there", l.model.clip?.text == "list a"); wait(0.1)
            hot(Key.simple); hot(Key.simple); hot(Key.simple); hot(Key.shortcut); check("adding shift goes back up", l.holding && !b.isVisible && l.model.selected == 2); wait(0.1)
            // With the keys really held, and Esc pressed where only the keyboard itself shows it.
            let before2 = usual; pb.clearContents(); pb.setString("untouched", forType: .string); wait(0.6)
            Held.modifiers = { [.command, .control, .option] }
            hot(Key.simple); wait(0.35); check("holding shows the list", l.isVisible && l.holding)
            hot(Key.simple); Held.escape = { true }; wait(0.1)
            check("escape closes the list and pastes nothing", !l.isVisible && !l.holding && usual == before2 && pb.string(forType: .string) == "untouched")
            Held.escape = { false }; hot(Key.simple); Held.escape = { true }; wait(0.1); Held.escape = { false }; wait(0.3)
            check("escape works before the list appears too", !l.isVisible && !l.holding && usual == before2)
            hot(); hot(); check("cards held", b.isVisible && b.holding); Held.escape = { true }; wait(0.1); Held.escape = { false }
            check("escape closes the cards while held", !b.isVisible && pb.string(forType: .string) == "untouched")
            // Search in the simple list.
            func lkey(_ c: Int, _ ch: String = "", _ f: NSEvent.ModifierFlags = []) {
                let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: l.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(c))!
                l.sendEvent(e); wait(0.05)
            }
            copy("findable pear"); copy("other plum"); Held.modifiers = { [.command, .control, .option] }
            hot(Key.simple); wait(0.3); let tall = l.frame.height
            _ = l.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: l.windowNumber, context: nil, characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: UInt16(kVK_ANSI_F))!); wait(0.2)
            check("F opens a small search", l.model.searching && l.frame.height > tall && l.firstResponder is NSTextView)
            Held.modifiers = { [] }; wait(0.15); check("letting go keeps the search open and pastes nothing", l.isVisible && !l.holding && usual == before2 && pb.string(forType: .string) == "other plum")
            for c in "pear" { lkey(0, String(c)) }
            check("typing filters", l.model.query == "pear" && l.model.clips.map(\.text) == ["findable pear"]); shot(face(l), "search")
            lkey(kVK_Return, "\r"); check("return picks the match", !l.isVisible && !l.model.searching && pb.string(forType: .string) == "findable pear")
            hot(Key.simple); l.search(); wait(0.2); check("search opens before the list has appeared", l.isVisible && l.model.searching && l.model.query.isEmpty)
            for c in "zzzz" { lkey(0, String(c)) }; lkey(kVK_Return, "\r"); check("no match, nothing picked", l.isVisible && l.model.clips.isEmpty)
            pb.clearContents(); pb.setString("other plum", forType: .string); wait(0.6)
            lkey(kVK_ANSI_A, "a", .command); hot(Key.simple); wait(0.05); check("the paste shortcut pastes into the search", l.isVisible && l.model.query == "other plum")
            lkey(kVK_Escape, "\u{1b}"); check("escape closes the search", !l.isVisible && !l.model.searching && pb.string(forType: .string) == "other plum")
            hot(Key.simple); wait(0.1); check("and pasting works again after", usual == before2 + 1); l.usual = real

            // Editing before pasting. The test has pasting turned off, so "paste" leaves the item on the clipboard.
            let e = app.editor, formats = app.rules.map; app.rules.map = [:]      // whichever app is in front gets the words as they are
            func ekey(_ c: Int, _ ch: String = "", _ f: NSEvent.ModifierFlags = []) {
                e.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: e.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(c))!); wait(0.05)
            }
            func edit(_ id: Int64) { hot(); wait(0.3); m.selected = m.clips.firstIndex { $0.id == id }!; key(kVK_ANSI_E, "e", .command); wait(0.3) }
            func type(_ t: String) { e.textView.insertText(t, replacementRange: NSRange(location: 0, length: (e.textView.string as NSString).length)) }
            add(Clip(text: "- first\n- secnd", html: Data("<ul><li>first</li><li>secnd</li></ul>".utf8)), "com.apple.Notes", 0); let eid = h.latest!
            copy("on the clipboard"); let working = NSWorkspace.shared.frontmostApplication?.processIdentifier; edit(eid)
            check("command-E opens the item in the editor", !b.isVisible && e.isVisible && e.isKeyWindow && e.textView.string == "- first\n- secnd" && e.firstResponder === e.textView)
            check("the app in front stays in front", NSWorkspace.shared.frontmostApplication?.processIdentifier == working && working != getpid()); shot(e.contentView!.superview!, "editor")
            type("- first\n- second"); ekey(kVK_ANSI_Z, "z", .command); check("command-Z undoes", e.textView.string == "- first\n- secnd")
            ekey(kVK_ANSI_Z, "z", [.command, .shift]); ekey(kVK_ANSI_S, "s", .command)
            check("command-S saves the item and closes", !e.isVisible && h.clip(id: eid)?.text == "- first\n- second" && h.clip(id: eid)?.html == nil)
            check("saving alone leaves the clipboard be", pb.string(forType: .string) == "on the clipboard")
            edit(eid); type("- first\n- third"); ekey(kVK_Return, "\r", .command)
            check("command-return saves and uses it straight away", !e.isVisible && h.clip(id: eid)?.text == "- first\n- third" && pb.string(forType: .string) == "- first\n- third")
            edit(eid); type("- fourth"); ekey(kVK_ANSI_S, "s", .command); check("saving the item on the clipboard updates the clipboard", pb.string(forType: .string) == "- fourth")
            edit(eid); type("thrown away"); ekey(kVK_Escape, "\u{1b}"); check("escape closes without saving", !e.isVisible && h.clip(id: eid)?.text == "- fourth")
            edit(eid); type("  \n"); ekey(kVK_ANSI_S, "s", .command); check("a blank edit isn't saved", e.isVisible && h.clip(id: eid)?.text == "- fourth"); ekey(kVK_ANSI_W, "w", .command)
            for (kind, n) in [(Clip.Kind.files, "files"), (.image, "pictures")] {
                edit(h.search("", limit: 99, pinsFirst: false).first { $0.kind == kind }!.id); check("no editor for \(n)", !e.isVisible && b.isVisible); b.hide()
            }
            h.delete(eid); for t in ["on the clipboard"] { if let c = h.search("", limit: 9, pinsFirst: false).first(where: { $0.text == t }) { h.delete(c.id) } }

            // Tidying, with the settings as they come. The item is chosen from the cards, as a paste would be.
            let wasUsual = app.rules.usual, own = app.rules.own; app.rules.usual = .standard; app.rules.own = [:]
            let messy = "Read\u{A0}this:\u{200B} https://www.example.com/a?utm_source=chat&id=7"
            add(Clip(text: messy), "com.anthropic.claudefordesktop", 0); let mid = h.latest!, held = h.count
            func choose(_ id: Int64, _ f: NSEvent.ModifierFlags = []) { hot(); wait(0.3); m.selected = m.clips.firstIndex { $0.id == id }!; key(kVK_Return, "\r", f); wait(0.2) }
            choose(mid); check("tidied on its way out", pb.string(forType: .string) == "Read this: https://www.example.com/a?id=7")
            check("the history keeps what was copied", h.clip(id: mid)?.text == messy && h.count == held)
            check("the menu says so", app.menu(options: false).items.contains { $0.title == "Clipboard tidied for pasting" })
            choose(mid, .shift); check("plain paste is exact", pb.string(forType: .string) == messy)
            if let id = app.watcher.front {
                app.rules.own[id] = Cleanups(quotes: .curly); add(Clip(text: "say \"hi\"\u{A0}now"), "com.apple.Notes", 0); let q = h.latest!
                choose(q); check("an app's own clean-ups replace the usual ones", pb.string(forType: .string) == "say “hi”\u{A0}now"); h.delete(q)
            }
            app.rules.usual = .none; app.rules.own = [:]; choose(mid); check("nothing tidied when all are off", pb.string(forType: .string) == messy)
            app.rules.usual = wasUsual; app.rules.own = own; app.rules.map = formats; h.delete(mid)

            // Passwords
            func secret(_ t: String) { let i = NSPasteboardItem(); i.setString(t, forType: .string); i.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")); pb.clearContents(); pb.writeObjects([i]); wait(0.6) }
            var dispatched: [String] = []
            Keyboard.press = { _ in dispatched.append(pb.string(forType: .string) ?? ""); return true }
            secret("pa55-one"); hot(); wait(0.3)
            check("password is a card without its text", m.clips.contains { $0.secret && $0.title == "Password" && $0.text.isEmpty } && !m.clips.contains { $0.text.contains("pa55") }); b.hide()
            check("not in the menu either", app.menu(options: true).items.allSatisfy { !($0.toolTip ?? "").contains("pa55") && !$0.title.contains("pa55") } && app.menu(options: false).items[0].title == "Password")
            app.pressPaste(after: 0); check("one paste takes it out of the history", !h.search("").contains { $0.secret }); check("the app gets time to read it", pb.string(forType: .string) == "pa55-one")
            app.pressPaste(after: 0)
            check("rapid dispatch cannot reuse a password", dispatched == ["pa55-one"])
            wait(1.1); check("then it leaves the clipboard", pb.string(forType: .string) == nil)
            secret("pa55-two"); copy("ordinary"); hot(); wait(0.3); m.selected = m.clips.firstIndex { $0.secret }!; key(kVK_Return, "\r")
            check("an older password can be chosen", pb.string(forType: .string) == "pa55-two"); app.pressPaste(after: 0); copy("newer"); wait(0.8); check("a newer copy survives the clean-up", pb.string(forType: .string) == "newer")
            secret("pa55-three"); pb.clearContents(); wait(0.6); check("cleared by its manager, gone here", !h.search("").contains { $0.secret })
            secret("pa55-four"); app.dropOldPasswords(olderThan: 0); check("unused passwords expire", !h.search("").contains { $0.secret } && pb.string(forType: .string) == nil)

            // Pasting in order. No keys are really pressed: each press of ⌘V is counted instead.
            var presses = 0
            Keyboard.press = { _ in presses += 1; return true }
            Held.modifiers = { [] }; copy("copied before"); app.toggleStack()
            check("starting it waits for copies", app.stack.active && app.stack.ids.isEmpty)
            press(); check("with nothing waiting, pasting is as usual", presses == 1 && clip() == "copied before" && app.stack.active)
            copy("in order 1"); copy("in order 2"); copy("in order 3")
            check("copies wait their turn, and the menu says so", app.stack.ids.count == 3 && app.menu(options: false).items.contains { $0.title == "Paste Copies in Order (3 waiting)" && $0.state == .on })
            press(); check("the first press pastes the oldest", presses == 2 && clip() == "in order 1" && app.stack.ids.count == 2)
            press(); check("the next press pastes the next", presses == 3 && clip() == "in order 2" && app.stack.ids.count == 1)
            copy("in order 4"); Held.modifiers = { [.command, .control, .option] }; hot(Key.simple); wait(0.35)
            check("holding shows only what is left, in order", l.isVisible && l.model.clips.map(\.text) == ["in order 3", "in order 4"] && l.model.selected == 0); shot(face(l), "stack"); seen(l, "seen-list"); l.model.selected = 1; wait(0.06); seen(l, "seen-list-moving"); l.model.selected = 0; wait(0.3)
            Held.modifiers = { [] }; wait(0.5); press()
            check("the last one ends it", presses == 5 && clip() == "in order 4" && !app.stack.active)
            press(); check("then pasting is back to normal", presses == 6 && clip() == "in order 4")
            app.toggleStack(); copy("in order 5"); Held.modifiers = { [.command, .control, .option] }; hot(Key.simple); wait(0.35)
            Held.escape = { true }; wait(0.1); Held.escape = { false }; Held.modifiers = { [] }; wait(0.3)
            check("escape stops it and pastes nothing", !app.stack.active && !l.isVisible && presses == 6 && clip() == "in order 5")
            app.toggleStack(); secret("pa55-stack"); copy("after the password"); press()
            check("a password waits its turn too", presses == 7 && clip() == "pa55-stack" && app.stack.ids.count == 1)
            wait(1.0); check("and still lasts for one paste only", !h.search("").contains { $0.secret } && clip() == nil)
            press(); check("the rest follows it", presses == 8 && clip() == "after the password" && !app.stack.active)

            // Several cards as one block.
            copy("- one\n- two"); copy("1. three\n2. four"); secret("pa55-merge"); let before3 = h.count
            func at(_ t: String) { m.selected = m.clips.firstIndex { $0.secret ? t.isEmpty : $0.text == t }!; key(kVK_ANSI_S, "s", .option) }
            hot(); wait(0.3); at(""); check("a password can't be picked", m.marked.isEmpty)
            at("- one\n- two"); at("1. three\n2. four"); check("option-S picks cards, in order", m.marked.count == 2 && m.clips.first { $0.id == m.marked[0] }?.text == "- one\n- two"); wait(0.2); shot(face(b), "picked"); seen(b, "seen-cards")
            key(kVK_Escape); check("escape drops the picks first", b.isVisible && m.marked.isEmpty)
            at("- one\n- two"); at("1. three\n2. four"); key(kVK_Return, "\r")
            check("return gives them as one block", !b.isVisible && clip() == "- one\n- two\n1. three\n2. four" && h.count == before3 + 1 && h.search("", limit: 1, pinsFirst: false).first?.text == clip())
            hot(); wait(0.3); at("1. three\n2. four"); at("- one\n- two"); key(kVK_Return, "\r", .command)
            check("command-return lines them up instead", !b.isVisible && app.stack.active && app.stack.ids.count == 2 && presses == 8)
            press(); let turn = clip(); press(); check("and they paste one at a time, in the order picked", presses == 10 && turn == "1. three\n2. four" && clip() == "- one\n- two" && !app.stack.active)
            for c in h.search("") where c.secret { h.delete(c.id) }
            for c in h.search("", limit: 99, pinsFirst: false) where c.text.hasPrefix("in order") || c.text.hasPrefix("- one") || c.text.hasPrefix("1. three") || ["copied before", "after the password"].contains(c.text) { h.delete(c.id) }
            // The words in pictures
            func copyPicture(_ p: Data) -> Int64 { let i = NSPasteboardItem(); i.setData(p, forType: .png); pb.clearContents(); pb.writeObjects([i]); wait(0.6); return h.latest! }
            func read(_ id: Int64) -> String? { for _ in 0..<24 where h.clip(id: id)?.words == nil { wait(0.25) }; return h.clip(id: id)?.words }
            let png = picture("Marmalade recipe 7731"), shotID = copyPicture(png), pictures = h.count
            check("a copied picture is kept", h.clip(id: shotID)?.kind == .image)
            check("its text is read in the background", read(shotID) == "Marmalade recipe 7731")
            check("a picture without text is settled too", read(m.history.search("Picture 640").first?.id ?? 0) == "")
            hot(); wait(0.3); m.query = "marmalade 7731"; wait(0.2)
            check("cards find the picture by its words", m.clips.map(\.id) == [shotID]); shot(face(b), "picture-text-cards")
            key(kVK_Return, "\r", .shift); check("shift-return gives its text, not the picture", !b.isVisible && pb.string(forType: .string) == "Marmalade recipe 7731" && pb.data(forType: .png) == nil)
            wait(0.5); check("which adds nothing to the history", h.count == pictures)
            hot(); wait(0.3); m.query = "marmalade"; key(kVK_Return, "\r"); check("return still gives the picture", !b.isVisible && pb.data(forType: .png) == png)
            l.model.open(at: nil); l.model.query = "recipe"
            check("the list finds it too, and names it", l.model.clips.map(\.id) == [shotID] && l.model.clips[0].firstLine(90) == "Picture: Marmalade recipe 7731")
            l.model.searching = true; offscreen(AnyView(SimpleView(model: l.model) { _ in }), NSSize(width: 420, height: 2 * SimpleView.row + 16 + SimpleView.field), "picture-text-list"); l.model.searching = false; l.model.query = ""
            check("the menu names it", app.menu(options: false).items.contains { $0.title.hasPrefix("Picture: Marmalade") })
            d.set(false, forKey: Key.pictureText); let quiet = copyPicture(picture("Quiet gooseberry")); wait(1.5)
            check("turned off, pictures aren't read", h.clip(id: quiet)?.words == nil && h.search("gooseberry").isEmpty)
            d.removeObject(forKey: Key.pictureText); check("turned on again, it catches up", read(quiet) == "Quiet gooseberry" && h.search("gooseberry").first?.id == quiet)
            h.delete(quiet); h.delete(shotID)
            // Stacks of photos
            func copyStack(_ p: [Data]) -> Int64 { pb.clearContents(); pb.writeObjects(p.map { let i = NSPasteboardItem(); i.setData($0, forType: .png); return i }); wait(0.6); return h.latest! }
            let trio = [picture("First plum"), picture("Second fig"), picture("Third pear")], pile = copyStack(trio), beforePile = h.count
            check("a stack is found by words in any photo", read(pile) == "First plum\nSecond fig\nThird pear")
            hot(); wait(0.3); m.selected = m.clips.firstIndex { $0.id == pile }!; wait(0.2); shot(face(b), "photo-stack")
            func showing() -> Int { m.clips.first { $0.id == pile }.map(m.page) ?? -1 }
            func wheel(_ lines: Int32) { b.sendEvent(NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)!)!); wait(0.05) }
            m.hovered = m.clip; wait(0.4); wheel(-1); check("the wheel over a stack flips it", showing() == 1)
            wheel(-1); wheel(-1); check("and stops at the last photo", showing() == 2); shot(face(b), "photo-stack-last")
            key(kVK_UpArrow); check("the up arrow goes back", showing() == 1 && m.clip?.id == pile)
            key(kVK_Space, " "); wait(0.2); check("preview keeps the photo", m.previewing && showing() == 1); key(kVK_Escape)
            key(kVK_Return, "\r"); check("return pastes the whole stack", !b.isVisible && pb.pasteboardItems?.compactMap { $0.data(forType: .png) } == trio)
            hot(); wait(0.3); m.selected = m.clips.firstIndex { $0.id == pile }!; check("reopening starts at the first photo", showing() == 0)
            let split = m.separate(m.clip!); app.bar.separated?(); wait(0.2); shot(face(b), "photo-stack-expanded")
            let nextThree: [Clip] = Array(m.clips.dropFirst(m.selected).prefix(3))
            var singles = 0
            for c in nextThree where c.kind == .image && c.pictures == 1 { singles += 1 }
            let grown: Bool = h.count == beforePile + 2
            check("expanding shows a card for each", split && grown && singles == 3)
            check("and selects the first", h.picture(m.clip!.id) == trio[0])
            check("each new card is read", read(m.clips[m.selected + 2].id) == "Third pear"); b.hide()
            for p in trio { if let c = h.search("", limit: 99, pinsFirst: false).first(where: { h.picture($0.id) == p }) { h.delete(c.id) } }

            // Photo files, read from disk only for a stack that is showing
            let album = FileManager.default.temporaryDirectory.appendingPathComponent("dweck-photos-\(getpid())")
            try? FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
            let shotFiles = trio.prefix(2).enumerated().map { i, d in let u = album.appendingPathComponent("\(i).png"); try? d.write(to: u); return u }
            var loaded: [Bool] = []
            Task { @MainActor in for u in shotFiles + [album.appendingPathComponent("gone.png")] { loaded.append(await PhotoFiles.shared.image(u, size: 480) != nil) } }
            wait(0.6); check("photo files show their picture, and a missing one doesn't", loaded == [true, true, false])
            pb.clearContents(); pb.writeObjects(shotFiles.map { $0 as NSURL }); wait(0.6); let filed = h.latest!
            hot(); wait(0.3); m.selected = m.clips.firstIndex { $0.id == filed }!; key(kVK_DownArrow); wait(0.4); shot(face(b), "photo-files")
            check("copied photo files flip too", m.clip?.isStack == true && m.page(m.clip!) == 1)
            if m.separate(m.clip!) {
                check("and expand to a file each", m.clip?.files == [shotFiles[0]])
                wait(0.4); shot(face(b), "photo-files-expanded"); check("each still shows its photo", m.clip?.photoFiles == true && m.clip?.kindName == "Picture file")
                key(kVK_Space, " "); wait(0.4); if let p = NSApp.windows.first(where: { $0.title == "Preview" && $0.isVisible }) { shot(face(p as! NSPanel), "photo-file-preview"); check("and has a preview", p.frame.height > 200) } else { check("and has a preview", false) }
                key(kVK_Escape)
            } else { check("and expand to a file each", false) }
            b.hide(); for c in h.search("", limit: 99, pinsFirst: false) where c.kind == .files && c.files.first?.path.contains("dweck-photos-") == true { h.delete(c.id) }
            try? FileManager.default.removeItem(at: album)

            // Space in the list. With the shortcut held, keys come as key equivalents.
            func hkey(_ c: Int, again: Bool = false) {
                _ = l.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: l.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: again, keyCode: UInt16(c))!); wait(0.05)
            }
            func panel() -> NSWindow? { NSApp.windows.first { $0.title == "Preview" && $0.isVisible } }
            func clear(_ p: NSWindow?) -> Bool {
                guard let p, let area = p.screen?.visibleFrame else { return false }
                return p.frame.minX >= l.frame.maxX && area.contains(p.frame)
            }
            copy("a note")
            let duo = copyStack(Array(trio.prefix(2))), unpasted = l.usual
            var pasted = 0
            l.usual = { _ in pasted += 1 }
            Held.modifiers = { [.command, .control, .option] }; hot(Key.simple); wait(0.35)
            check("the list opens without a preview", l.isVisible && l.model.clip?.id == duo && panel() == nil)
            hkey(kVK_ANSI_V, again: true); check("the held shortcut repeating doesn't move the list", l.model.selected == 0)
            hkey(kVK_Space); check("space previews beside the list", l.holding && clear(panel()))
            if let p = panel() { wait(0.3); shot(face(p as! NSPanel), "list-preview"); shot(face(l), "list-previewing") }
            hkey(kVK_Space, again: true); check("holding space doesn't flicker", panel() != nil)
            hkey(kVK_RightArrow); check("the right arrow flips the photo", l.model.selected == 0 && l.model.page(l.model.clip!) == 1)
            hkey(kVK_DownArrow); check("moving on previews the next item", l.model.clip?.text == "a note" && panel() != nil)
            hkey(kVK_RightArrow); check("arrows still move from other items", l.model.selected == 2)
            hkey(kVK_Space); check("space again closes it", panel() == nil && l.isVisible)
            hkey(kVK_Space); Held.escape = { true }; wait(0.1); Held.escape = { false }; Held.modifiers = { [] }; wait(0.1)
            check("escape closes both and pastes nothing", panel() == nil && !l.isVisible && pasted == 0 && pb.data(forType: .png) == trio[0])
            Held.modifiers = { [.command, .control, .option] }; hot(Key.simple); wait(0.35); hkey(kVK_Space); Held.modifiers = { [] }; wait(0.1)
            check("letting go closes both and pastes as usual", panel() == nil && !l.isVisible && pasted == 1)
            Held.modifiers = { [.command, .control, .option] }; hot(Key.simple); wait(0.3); l.search(); Held.modifiers = { [] }; wait(0.15)
            func skey(_ c: Int, _ ch: String) { l.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: l.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: UInt16(c))!); wait(0.05) }
            skey(kVK_Space, " "); check("space previews from an empty search", l.model.searching && panel() != nil && l.model.query.isEmpty)
            skey(kVK_Escape, "\u{1b}"); check("escape closes the preview first", panel() == nil && l.isVisible); l.cancel(); l.usual = unpasted
            h.delete(duo); if let c = h.search("a note").first { h.delete(c.id) }

            // Snippets. The window brings this app forward, so these come after everything that needs another app in front.
            let s = app.snippets
            hot(); wait(0.3); m.selected = m.clips.firstIndex { $0.text.hasPrefix("Launch plan") }!; let plan = m.clip!.id
            key(kVK_ANSI_S, "s", .command); wait(0.4)
            check("command-S opens the snippet window for that card", !b.isVisible && s.isOpen && s.draft?.clip?.id == plan && s.draft?.text.hasPrefix("Launch plan") == true)
            check("a copy can be saved as it is", s.draft?.canSave == true)
            s.draft?.name = "Kickoff"; wait(0.3); shot(NSApp.windows.first { $0.title == "Save as Snippet" }!.contentView!, "snippet")
            s.save(); check("saving names and pins it", !s.isOpen && h.clip(id: plan)?.name == "Kickoff" && h.clip(id: plan)?.pinned == true)
            m.open(); check("its card is in front, under its name", m.clips[0].id == plan && m.clips[0].name == "Kickoff" && m.clips[0].title == "Kickoff")
            m.query = "kick"; check("cards find it by name", m.clips.map(\.id) == [plan]); m.query = ""
            l.model.open(at: nil); l.model.query = "kick"; check("the list finds it by name", l.model.clips.map(\.id) == [plan]); l.model.query = ""
            hot(); wait(0.3); key(kVK_ANSI_N, "n", .command); wait(0.4)
            check("command-N starts a new one", !b.isVisible && s.isOpen && s.draft?.clip == nil && s.draft?.canSave == false)
            s.draft?.name = "Thanks"; check("a new one needs text", s.draft?.canSave == false)
            s.draft?.text = "Thank you!\n\n- First point\n- Second point"; s.save()
            let made = h.search("thanks").first
            check("a snippet made from nothing is kept, pinned", !s.isOpen && made?.name == "Thanks" && made?.pinned == true && made?.text.hasPrefix("Thank you!") == true)
            s.open(made?.id); s.draft?.name = "Thank-you note"; s.draft?.text = "Thank you so much!"; s.save()
            check("editing changes its name and words", h.clip(id: made!.id)?.name == "Thank-you note" && h.clip(id: made!.id)?.text == "Thank you so much!" && h.search("thanks").isEmpty)
            b.choose?(made!.id, .normal); check("choosing a snippet puts it on the clipboard", pb.string(forType: .string) == "Thank you so much!")
            check("the menu shows the name and can start one", app.menu(options: false).items.contains { $0.title == "Thank-you note" } && app.menu(options: false).items.contains { $0.title == "New Snippet…" })

            for t in ["findable pear", "other plum", "untouched", "list a", "list b", "ordinary", "newer", "fresh copy", "kept", "while open", "sample one", "sample two"] { if let c = h.search("", limit: 99, pinsFirst: false).first(where: { $0.text == t }) { h.delete(c.id) } }
            h.pin(h.search("", limit: 99, pinsFirst: false).first { $0.text.hasPrefix("The meeting") }!.id, true)
            let wide = NSSize(width: 1500, height: Bar.height)
            add(Clip(text: "https://example.org/guide"), "com.apple.Safari", 0); let link = h.latest!
            h.setPage(link, "Guide", pic.tiffRepresentation)
            secret("pa55-shown")
            m.open(); offscreen(AnyView(BarView(model: m) { _, _ in }), wide, "warm")
            check("link preview found", h.clip(id: link)?.page?.contains("Guide") == true && h.thumb(link) != nil)
            m.open(); m.selected = 1; l.model.open(at: nil); l.model.selected = 2
            offscreen(AnyView(SimpleView(model: l.model) { _ in }), NSSize(width: 420, height: 8 * SimpleView.row + 16), "simple")
            offscreen(AnyView(BarView(model: m) { _, _ in }), wide, "bar"); offscreen(AnyView(BarView(model: m) { _, _ in }), wide, "bar-dark", dark: true)
            m.query = "zzz"; offscreen(AnyView(BarView(model: m) { _, _ in }), wide, "bar-none"); m.query = ""
            offscreen(AnyView(PreviewView(clip: h.clip(id: m.clips[1].id)!, image: nil)), NSSize(width: 680, height: 460), "preview")
            let drawn = Showcase.settings(dir, rules: app.rules, history: h), panes = drawn.sizes
            check("every control in settings has a name for VoiceOver\(drawn.unnamed.isEmpty ? "" : ": " + drawn.unnamed.joined(separator: ", "))", drawn.unnamed.isEmpty)
            check("settings has its five panes", panes.map(\.0) == ["General", "Formatting", "Shortcuts", "History", "Privacy"])
            check("each pane is one width, and fits a small screen", panes.allSatisfy { $0.1.width == panes[0].1.width && $0.1.height > 150 && $0.1.height <= 700 })
            let word = app.rules.installed.first ?? "com.apple.Notes", had = app.rules.own[word]; app.rules.own[word] = Cleanups(trackers: true, invisibles: true, quotes: .curly)
            offscreen(AnyView(AppCleanups(rules: app.rules, id: word)), NSSize(width: 440, height: 300), "cleanups"); app.rules.own[word] = had
            finish()
        }
    }

    /// DWECK_UPDATE_SHOTS=<folder> draws what the updater shows, from the real answer GitHub gives: what "Check for Updates…" says,
    /// and with DWECK_UPDATE_FROM=0.1.0 as well, first the menu bar icon in each of its states and the open menu.
    static func update(_ app: AppDelegate, _ item: NSStatusItem, _ dir: String) {
        func write(_ r: NSBitmapImageRep, _ n: String) { try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png")) }
        // The menu bar is see-through, so the icon gets a plain colour behind it.
        func icon(_ v: NSView, _ n: String, dark: Bool) {
            let r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: r)
            let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: r.pixelsWide, pixelsHigh: r.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
            let all = NSRect(x: 0, y: 0, width: r.pixelsWide, height: r.pixelsHigh)
            NSColor(white: dark ? 0.16 : 0.9, alpha: 1).setFill(); all.fill()
            r.draw(in: all, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
            write(out, n)
        }
        // A menu draws nothing into a view's own picture, so this asks the window server for one of this app's own windows.
        func window(_ w: NSWindow?, _ n: String) {
            typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
            guard let w, let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
                  let i = unsafeBitCast(f, to: Capture.self)(.null, 1 << 3, UInt32(w.windowNumber), 1)?.takeRetainedValue() else { print("no picture of \(n)"); return }
            write(NSBitmapImageRep(cgImage: i), n)
        }
        // A menu or an alert holds the main thread while it is open, so its picture is taken from a timer inside it.
        func later(_ s: Double, _ f: @escaping () -> Void) { RunLoop.main.add(Timer(timeInterval: s, repeats: false) { _ in f() }, forMode: .common) }
        func check() {
            later(5) { window(NSApp.modalWindow, "check"); print("finished"); fflush(stdout); exit(0) }
            let i = app.updater.checkItem
            NSApp.sendAction(i.action!, to: i.target, from: i)
        }
        guard ProcessInfo.processInfo.environment["DWECK_UPDATE_FROM"] != nil else { later(1, check); return }
        let redraw = app.updater.changed
        app.updater.changed = {
            redraw()
            guard app.updater.available != nil, let b = item.button else { return }
            print("icon: \(b.image?.accessibilityDescription ?? "")\ntooltip: \(b.toolTip ?? "")")
            // The dot is part of the picture, so it goes with every state the icon has: here, pasting in order and paused.
            let real = b.image, stack = NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: nil); stack?.isTemplate = true
            for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                b.appearance = NSAppearance(named: look)
                for (state, image, off) in [("", real, false), ("-pasting-in-order", app.updater.badged(stack), false), ("-paused", real, true)] {
                    b.image = image; b.appearsDisabled = off; b.display(); icon(b, "icon\(state)-\(name)", dark: look == .darkAqua)
                }
            }
            b.appearance = nil; b.image = real; b.appearsDisabled = false
            later(1) {
                print("menu: " + app.menu(options: false).items.map(\.title).filter { !$0.isEmpty }.joined(separator: " | "))
                window(NSApp.windows.filter { $0.isVisible && $0.className.contains("Menu") }.max { $0.frame.height < $1.frame.height }, "menu")
                item.menu?.cancelTracking(); later(0.5, check)
            }
            b.performClick(nil)
        }
    }
}
#endif
