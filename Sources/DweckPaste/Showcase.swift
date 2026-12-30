#if DEBUG
import AppKit
import PasteCore
import SwiftUI

/// Draws the README's pictures from made-up content, in memory. It never reads the real history or clipboard.
enum Showcase {
    private static let notes = "# Launch plan\n\n- **Draft** the brief\n- Review with design\n  - Icons\n  - Colors\n- Book the room\n\n1. Send invites\n2. Share the *final* deck"
    private static func sample() -> History {
        let h = History(file: nil); h.options.passwords = .once
        func add(_ c: Clip, _ app: String) { var c = c; c.app = app; h.add(c); Thread.sleep(forTimeInterval: 0.01) }
        add(Clip(text: "Thanks for the quick turnaround! I'll send comments by Friday."), "com.apple.mail")
        add(Clip(text: "#2F7F86"), "com.apple.Preview")
        add(Clip(files: [URL(fileURLWithPath: "/tmp/Budget 2027.xlsx"), URL(fileURLWithPath: "/tmp/Notes.docx")]), "com.apple.finder")
        if let c = Clip(image: art([.systemIndigo, .systemPink, .systemOrange], NSSize(width: 640, height: 400))) { add(c, "com.apple.Preview") }
        add(Clip(text: "https://www.example.com/coast"), "com.apple.Safari")
        h.setPage(h.latest!, "A weekend on the coast: where to walk, eat and stay", art([.systemTeal, .systemBlue, .systemYellow], NSSize(width: 640, height: 360)))
        add(Clip(text: "The meeting moved to Thursday at 2:30. Same room as last time."), "com.apple.Notes"); let pin = h.latest!
        add(Clip(text: notes), "com.anthropic.claudefordesktop")
        let pb = NSPasteboard(name: .init("local.dweckpaste.showcase")), i = NSPasteboardItem()
        i.setString("sample", forType: .string); pb.clearContents(); pb.writeObjects([i])
        h.record(pb, app: "com.apple.Passwords"); pb.releaseGlobally()
        h.pin(pin, true)
        _ = h.addSnippet(name: "Email sign-off", text: "Best,\nSam Rivera\nOperations · 555 0100")
        return h
    }

    static func run(_ dir: String) {
        let h = sample()
        let bar = BarModel(h); bar.open(); bar.selected = 3
        let list = BarModel(h, pinsFirst: false); list.open(at: nil); list.selected = 2
        let find = BarModel(h, pinsFirst: false); find.open(at: nil); find.searching = true; find.query = "the"
        let several = BarModel(h); several.open(); several.selected = 3
        for start in ["# Launch", "The meeting"] { if let c = several.clips.first(where: { $0.text.hasPrefix(start) }) { _ = several.mark(c) } }
        let cards = NSSize(width: 1190, height: Bar.height)
        // The hints say Paste, as they do once pasting is allowed, which a test build never is.
        let pastes = Prefs.d.object(forKey: Key.panelPastes); Prefs.d.set(true, forKey: Key.panelPastes)
        defer { Prefs.d.set(pastes, forKey: Key.panelPastes) }
        for dark in [false, true] {
            let end = dark ? "-dark" : ""
            save(frame(BarView(model: bar) { _, _ in }, cards, Theme.Radius.panel), dir, "cards" + end, dark)
            save(frame(BarView(model: several) { _, _ in }, cards, Theme.Radius.panel), dir, "several" + end, dark)
            save(HStack(spacing: 0) {
                frame(SimpleView(model: list) { _ in }, NSSize(width: 420, height: SimpleView.row * 8 + 16), Theme.Radius.list)
                frame(SimpleView(model: find) { _ in }, NSSize(width: 420, height: SimpleView.row * 8 + 16), Theme.Radius.list)
            }, dir, "list" + end, dark)
            save(compare(notes), dir, "word" + end, dark)
        }
        print("finished"); exit(0)
    }

    /// Every surface the design system covers, light and dark, drawn off screen from made-up content.
    /// The pictures on the design system's reference page come from here.
    static func gallery(_ dir: String) {
        let h = sample()
        let bar = BarModel(h); bar.open(); bar.selected = 2
        let picked = BarModel(h); picked.open(); picked.selected = 2
        for c in picked.clips where c.kind == .text && !c.secret && c.color == nil && c.link == nil { _ = picked.mark(c) }
        let none = BarModel(h); none.open(); none.query = "zebra"
        let blank = BarModel(History(file: nil)); blank.open()
        let list = BarModel(h, pinsFirst: false); list.open(at: nil); list.selected = 1
        let find = BarModel(h, pinsFirst: false); find.open(at: nil); find.searching = true; find.query = "the"
        // Stacks: pictures copied together, picture files, and picture files that have since gone.
        let shots = [art([.systemTeal, .systemBlue], NSSize(width: 640, height: 400)), art([.systemPink, .systemOrange], NSSize(width: 400, height: 640)), art([.systemGreen, .systemYellow], NSSize(width: 640, height: 480))]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dweck-gallery-\(getpid())")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let photos = shots.enumerated().map { i, d in let u = folder.appendingPathComponent("Beach \(i + 1).png"); try? d.write(to: u); return u }
        let piles = History(file: nil)
        let note = NSMutableAttributedString(string: "Trip notes\n\nWe walked out to the point before breakfast.\n")
        note.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 18), range: NSRange(location: 0, length: 10))
        for (i, d) in shots.prefix(2).enumerated() {
            let file = FileWrapper(regularFileWithContents: d); file.preferredFilename = "\(i).png"
            note.append(NSAttributedString(attachment: NSTextAttachment(fileWrapper: file))); note.append(NSAttributedString(string: "\nBack by ten, and the light had gone.\n"))
        }
        let noted = Clip(text: note.string).holding(rtfd: note.rtfd(from: NSRange(location: 0, length: note.length), documentAttributes: [:])!)
        for (c, from) in [(Clip(files: [photos[2]]), "com.apple.finder"), (noted, "com.apple.Notes"), (Clip(files: [folder.appendingPathComponent("Gone 1.png"), folder.appendingPathComponent("Gone 2.png")]), "com.apple.finder"), (Clip(files: photos), "com.apple.finder"), (Clip(images: Array(shots.prefix(2)))!, "com.apple.Preview"), (Clip(images: shots)!, "com.apple.Preview")] { var c = c; c.app = from; piles.add(c) }
        let stacks = BarModel(piles); stacks.open(); stacks.selected = 0; stacks.flip(stacks.clips[1], 1); stacks.flip(stacks.clips[2], 1)
        let cards = NSSize(width: 1190, height: Bar.height), wide = NSSize(width: 1500, height: Bar.height), rows = NSSize(width: 420, height: SimpleView.row * 8 + 16)
        let text = h.search("Launch").first!, draft = SnippetDraft(text); draft.name = "Kickoff"
        for dark in [false, true] {
            let end = dark ? "-dark" : ""
            save(frame(BarView(model: bar) { _, _ in }, cards, Theme.Radius.panel), dir, "cards" + end, dark)
            save(frame(BarView(model: picked) { _, _ in }, cards, Theme.Radius.panel), dir, "cards-picked" + end, dark)
            save(frame(BarView(model: stacks) { _, _ in }, wide, Theme.Radius.panel), dir, "cards-stacks" + end, dark)
            save(frame(PreviewView(clip: stacks.clips[2], image: nil, page: 1), NSSize(width: 560, height: 480), Theme.Radius.preview), dir, "preview-stack" + end, dark)
            save(frame(PreviewView(clip: noted, image: nil), NSSize(width: 560, height: 480), Theme.Radius.preview), dir, "preview-text-photos" + end, dark)
            save(frame(BarView(model: none) { _, _ in }, cards, Theme.Radius.panel), dir, "cards-no-match" + end, dark)
            save(frame(BarView(model: blank) { _, _ in }, cards, Theme.Radius.panel), dir, "cards-empty" + end, dark)
            save(frame(SimpleView(model: list) { _ in }, rows, Theme.Radius.list), dir, "list" + end, dark)
            save(frame(SimpleView(model: find) { _ in }, rows, Theme.Radius.list), dir, "list-search" + end, dark)
            save(frame(PreviewView(clip: text, image: nil), NSSize(width: 560, height: 300), Theme.Radius.preview), dir, "preview" + end, dark)
            save(frame(WelcomeView {}, NSSize(width: 500, height: 600), Theme.Radius.control), dir, "welcome" + end, dark)
            save(frame(SnippetView(draft: draft, save: {}, cancel: {}), NSSize(width: 480, height: 340), Theme.Radius.control), dir, "snippet" + end, dark)
            save(HStack(spacing: Theme.Space.lg) { KeyHint("↩", "Paste"); KeyHint("⇧↩", "Plain text"); KeyHint("Space", "Preview"); WellButton(symbol: "plus", title: "New snippet", tip: "") {} }
                .padding(Theme.Space.xl).background(Color(nsColor: .windowBackgroundColor)), dir, "controls" + end, dark)
        }
        try? FileManager.default.removeItem(at: folder)
        print("finished"); exit(0)
    }

    /// Puts the two panels on screen over a made-up backdrop for a few seconds, and photographs them, because
    /// off-screen drawing can't show their glass. Only this app's own windows are in the picture.
    static func glass(_ dir: String, dark: Bool) {
        let h = sample(), screen = NSScreen.main ?? NSScreen.screens[0], area = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        let look = NSAppearance(named: dark ? .darkAqua : .aqua)
        let back = NSRect(x: area.minX, y: area.minY, width: area.width, height: Bar.height + 340)
        let wall = NSWindow(contentRect: back, styleMask: [.borderless], backing: .buffered, defer: false)
        wall.isReleasedWhenClosed = false; wall.level = .floating
        wall.contentView = NSImageView(image: NSImage(data: art(dark ? [.systemIndigo, .black, .systemTeal] : [.systemOrange, .systemPink, .systemTeal, .white], back.size))!)
        (wall.contentView as! NSImageView).imageScaling = .scaleAxesIndependently
        wall.orderFront(nil)
        func panel(_ r: NSRect, _ radius: CGFloat, _ v: some View) -> NSPanel {
            let p = NSPanel(contentRect: r, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isReleasedWhenClosed = false; p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.appearance = look
            p.contentView = Glass.panel(radius: radius); Glass.fill(p.contentView!, with: NSHostingView(rootView: v)); p.orderFront(nil)
            return p
        }
        let bar = BarModel(h); bar.open(); bar.selected = 2
        let list = BarModel(h, pinsFirst: false); list.open(at: nil); list.selected = 1
        let rows = SimpleView.row * 8 + 16
        let shown = [panel(NSRect(x: back.minX + 20, y: back.minY + 20, width: back.width - 40, height: Bar.height), Theme.Radius.panel, BarView(model: bar) { _, _ in }),
                     panel(NSRect(x: back.midX - 210, y: back.minY + Bar.height + 44, width: 420, height: rows), Theme.Radius.list, SimpleView(model: list) { _ in })]
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            try? photograph(wall, above: true)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/glass\(dark ? "-dark" : "").png"))
            _ = shown; print("finished"); exit(0)
        }
    }

    /// A photograph of one of this app's windows as it is on screen, or with `above`, of it and everything in front of it.
    /// Glass can't be drawn off screen, so this is the one way to see a panel as it really looks. It never asks for
    /// the whole screen, so other apps' windows stay out of the picture. Swift hides the call, so it is looked up by name.
    static func photograph(_ w: NSWindow, above: Bool = false, margin: CGFloat = 0) -> NSBitmapImageRep? {
        typealias Shot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let r = w.frame.insetBy(dx: -margin, dy: -margin), including: UInt32 = 1 << 3, inFront: UInt32 = 1 << 1
        let top = CGRect(x: r.minX, y: NSScreen.screens[0].frame.maxY - r.maxY, width: r.width, height: r.height)
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let i = unsafeBitCast(f, to: Shot.self)(top, above ? including | inFront : including, UInt32(w.windowNumber), 0)?.takeRetainedValue() else { return nil }
        return NSBitmapImageRep(cgImage: i)
    }

    /// Every settings pane, light and dark, drawn off screen. Returns each pane's name and the size its window took.
    @discardableResult static func settings(_ dir: String, rules: Rules, history: History? = nil) -> (sizes: [(String, NSSize)], unnamed: [String]) {
        var sizes: [(String, NSSize)] = [], unnamed: [String] = []
        func draw(_ end: String, dark: Bool = false, only: Int? = nil) {
            let tabs = SettingsTabs(rules: rules, history: history ?? sample()), w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]; w.toolbarStyle = .preference; w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            w.setFrameOrigin(NSPoint(x: -9000, y: -9000)); w.orderBack(nil)
            for (i, t) in tabs.tabViewItems.enumerated() where only == nil || only == i {
                tabs.selectedTabViewItemIndex = i; RunLoop.main.run(until: Date().addingTimeInterval(0.8))
                let v = w.contentView!.superview!, r = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
                v.cacheDisplay(in: v.bounds, to: r)
                let n = "settings-" + t.label.lowercased().replacingOccurrences(of: " ", with: "-") + end
                try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png"))
                if end.isEmpty { sizes.append((t.label, w.frame.size)); unnamed += controls(w).filter { $0.1.isEmpty }.map { "\(t.label): \($0.0)" } }
            }
            w.orderOut(nil)
        }
        let last = Prefs.d.object(forKey: "settingsPane")
        // SwiftUI only describes its controls once something asks, as VoiceOver would.
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()), "AXManualAccessibility" as CFString, kCFBooleanTrue)
        draw(""); draw("-dark", dark: true)
        // The permission row as it looks once pasting is allowed, which a test build never is.
        let real = Keyboard.trusted; Keyboard.trusted = { true }
        draw("-allowed", only: 0); draw("-allowed-dark", dark: true, only: 0)
        Keyboard.trusted = real; Prefs.d.set(last, forKey: "settingsPane")
        return (sizes, unnamed)
    }

    /// Every control VoiceOver would stop at, with its role, the name it would speak, and its value. Asked the way VoiceOver asks.
    private static func controls(_ w: NSWindow) -> [(String, String, String)] {
        func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
        func walk(_ e: AXUIElement) -> [(String, String, String)] {
            let role = get(e, kAXRoleAttribute) as? String ?? "", wanted = ["AXButton", "AXCheckBox", "AXPopUpButton", "AXIncrementor", "AXTextField", "AXSwitch", "AXMenuButton"]
            let title = (get(e, kAXTitleUIElementAttribute)).flatMap { get($0 as! AXUIElement, kAXValueAttribute) as? String }
            let name = [get(e, kAXDescriptionAttribute) as? String, get(e, kAXTitleAttribute) as? String, title].compactMap { $0 }.first { !$0.isEmpty } ?? ""
            // The window's own close button, a stepper's arrows and a scroll bar's page areas are named by macOS.
            let system = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton", "AXIncrementArrow", "AXDecrementArrow", "AXIncrementPage", "AXDecrementPage"].contains(get(e, kAXSubroleAttribute) as? String ?? "")
            let own = wanted.contains(role) && !system ? [(role, name, "\(get(e, kAXValueAttribute) ?? "" as AnyObject)")] : []
            return own + ((get(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []).flatMap(walk)
        }
        let all = get(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute) as? [AXUIElement] ?? []
        return all.filter { (get($0, kAXTitleAttribute) as? String) == w.title }.flatMap(walk)
    }

    private static func art(_ c: [NSColor], _ s: NSSize) -> Data {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width), pixelsHigh: Int(s.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        NSGradient(colors: c)!.draw(in: NSRect(origin: .zero, size: s), angle: 35)
        NSGraphicsContext.restoreGraphicsState()
        return r.representation(using: .png, properties: [:])!
    }

    private static func frame<V: View>(_ v: V, _ s: NSSize, _ r: CGFloat) -> some View {
        v.frame(width: s.width, height: s.height).background(Color(nsColor: .windowBackgroundColor)).clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Theme.Colors.hairline)).padding(Theme.Space.xl)
    }

    /// The copied text beside what the converter really makes of it for Word.
    private static func compare(_ text: String) -> some View {
        let rtf = Converter.write(Markdown.parse(text), as: .rich, look: Look(font: "Helvetica Neue", size: 14))["public.rtf"]!
        let made = NSMutableAttributedString(attributedString: NSAttributedString(rtf: Data(rtf.utf8), documentAttributes: nil)!)
        made.addAttribute(.foregroundColor, value: NSColor.textColor, range: NSRange(location: 0, length: made.length))
        return HStack(spacing: 0) {
            frame(VStack(alignment: .leading, spacing: 12) {
                Text("What you copied").font(Theme.Fonts.headline).foregroundStyle(.secondary)
                Text(text).font(Theme.Fonts.mono).lineSpacing(3)
                Spacer(minLength: 0)
            }.padding(Theme.Space.xl).frame(maxWidth: .infinity, alignment: .leading), NSSize(width: 420, height: 300), Theme.Radius.list)
            frame(VStack(alignment: .leading, spacing: 12) {
                Text("What you paste").font(Theme.Fonts.headline).foregroundStyle(.secondary)
                RichText(text: made)
                Spacer(minLength: 0)
            }.padding(Theme.Space.xl).frame(maxWidth: .infinity, alignment: .leading), NSSize(width: 420, height: 300), Theme.Radius.list)
        }
    }
    private struct RichText: NSViewRepresentable {
        let text: NSAttributedString
        func makeNSView(context: Context) -> NSTextView { let t = NSTextView(); t.drawsBackground = false; t.textContainerInset = .zero; t.textContainer?.lineFragmentPadding = 0; t.textStorage?.setAttributedString(text); return t }
        func updateNSView(_ v: NSTextView, context: Context) {}
        func sizeThatFits(_ p: ProposedViewSize, nsView v: NSTextView, context: Context) -> CGSize? {
            // The older layout manager would drop the list markers.
            guard let t = v.textLayoutManager else { return nil }
            let w = p.width ?? 380; t.textContainer?.size = NSSize(width: w, height: 10_000); t.ensureLayout(for: t.documentRange)
            return CGSize(width: w, height: t.usageBoundsForTextContainer.height)
        }
    }

    private static func save<V: View>(_ v: V, _ dir: String, _ n: String, _ dark: Bool) {
        let host = NSHostingView(rootView: v); host.setFrameSize(host.fittingSize)
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.isOpaque = false; w.backgroundColor = .clear
        w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = host
        w.setFrameOrigin(NSPoint(x: -9000, y: -9000)); w.orderBack(nil); RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        let r = host.bitmapImageRepForCachingDisplay(in: host.bounds)!; host.cacheDisplay(in: host.bounds, to: r)
        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png")); w.orderOut(nil)
    }
}
#endif
