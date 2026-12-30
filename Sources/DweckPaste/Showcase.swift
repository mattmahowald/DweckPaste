#if DEBUG
import AppKit
import ImageIO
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
        h.record(pb, app: "com.apple.Passwords", secret: true); pb.releaseGlobally()
        h.pin(pin, true)
        return h
    }

    static func run(_ dir: String) {
        if ProcessInfo.processInfo.environment["DWECK_PREVIEWS"] != nil {
            // A timer, not the main queue: Quick Look and the link answer there, and have to get through while this waits.
            Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
                for (n, ok) in previews(dir) { print(ok ? "ok  " : "FAIL", n) }
                print("finished"); exit(0)
            }
            return
        }
        let h = sample()
        let bar = BarModel(h); bar.open(); bar.selected = 2
        let list = BarModel(h, pinsFirst: false); list.open(at: nil); list.selected = 1
        let find = BarModel(h, pinsFirst: false); find.open(at: nil); find.searching = true; find.query = "the"
        let cards = NSSize(width: 1190, height: Bar.height)
        for dark in [false, true] {
            let end = dark ? "-dark" : ""
            save(frame(BarView(model: bar) { _, _ in }, cards, 24), dir, "cards" + end, dark)
            save(HStack(spacing: 0) {
                frame(SimpleView(model: list) { _ in }, NSSize(width: 420, height: SimpleView.row * 8 + 16), 16)
                frame(SimpleView(model: find) { _ in }, NSSize(width: 420, height: SimpleView.row * 8 + 16), 16)
            }, dir, "list" + end, dark)
            save(compare(notes), dir, "word" + end, dark)
        }
        print("finished"); exit(0)
    }

    /// Every kind of copy that should show a picture, made up here and drawn off screen into `dir`: files of many types as
    /// Quick Look draws them, pictures offered in other forms than PNG, long and tall pictures, and a link straight to a picture.
    /// The files are written to a temporary folder. Returns what was checked on the way.
    static func previews(_ dir: String) -> [(String, Bool)] {
        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        var checks: [(String, Bool)] = []
        let fm = FileManager.default, folder = (ProcessInfo.processInfo.environment["DWECK_SAMPLES"].map { URL(fileURLWithPath: $0) } ?? fm.temporaryDirectory).appendingPathComponent("DweckPaste samples")
        try? fm.removeItem(at: folder); try? fm.createDirectory(at: folder.appendingPathComponent("Holiday"), withIntermediateDirectories: true)
        func rep(_ c: [NSColor], _ w: Int, _ h: Int) -> NSBitmapImageRep { NSBitmapImageRep(data: art(c, NSSize(width: w, height: h)))! }
        func made(_ type: String, _ frames: [CGImage]) -> Data {
            let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, type as CFString, frames.count, nil)!
            for f in frames { CGImageDestinationAddImage(to, f, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.3]] as CFDictionary) }
            CGImageDestinationFinalize(to); return d as Data
        }
        /// White paper with black writing, as dots or as a PDF page.
        func write(_ lines: [String], _ size: NSSize, _ font: CGFloat) {
            NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
            for (i, l) in lines.enumerated() { (l as NSString).draw(at: NSPoint(x: font, y: size.height - font * 1.6 * CGFloat(i + 2)), withAttributes: [.font: NSFont.systemFont(ofSize: font), .foregroundColor: NSColor.black]) }
        }
        func paper(_ lines: [String], _ w: Int, _ h: Int, _ font: CGFloat) -> Data {
            let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); write(lines, NSSize(width: w, height: h), font); NSGraphicsContext.restoreGraphicsState()
            return r.representation(using: .png, properties: [:])!
        }
        func pdf(_ pages: [[String]], _ size: NSSize) -> Data {
            let d = NSMutableData(); var box = CGRect(origin: .zero, size: size)
            let c = CGContext(consumer: CGDataConsumer(data: d)!, mediaBox: &box, nil)!
            for lines in pages {
                c.beginPDFPage(nil); NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
                write(lines, size, 22); NSGraphicsContext.restoreGraphicsState(); c.endPDFPage()
            }
            c.closePDF(); return d as Data
        }
        func file(_ name: String, _ d: Data) -> URL { let u = folder.appendingPathComponent(name); try? d.write(to: u); return u }
        let coast = rep([.systemTeal, .systemBlue, .systemYellow], 1200, 800), dusk = rep([.systemIndigo, .systemPink, .systemOrange], 900, 1200)
        let plan = ["Launch plan", "", "1. Draft the brief", "2. Review with design", "3. Book the room", "4. Send invites by Friday"]
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' width='300' height='200'><rect width='300' height='200' fill='#2F7F86'/><circle cx='150' cy='100' r='70' fill='#F4B942'/><path d='M40 170 L150 40 L260 170 Z' fill='none' stroke='white' stroke-width='10'/></svg>"
        let spin = made("com.compuserve.gif", [[NSColor.systemRed, .systemOrange], [.systemGreen, .systemTeal], [.systemBlue, .systemPurple]].map { rep($0, 480, 360).cgImage! })

        // Files, copied as Finder would copy them.
        let jpg = file("Harbour.jpg", coast.representation(using: .jpeg, properties: [:])!), heic = file("Dusk.heic", made("public.heic", [dusk.cgImage!]))
        let gif = file("Spinner.gif", spin), doc = file("Report.pdf", pdf([plan, ["Page two"]], NSSize(width: 612, height: 792))), txt = file("Notes.txt", Data(plan.joined(separator: "\n").utf8))
        let csv = file("Budget.csv", Data("Item,Cost\nRoom,400\nLunch,260\nPrinting,85\n".utf8)), web = file("Page.html", Data("<h1>Launch plan</h1><p>Draft the brief, then review with design.</p>".utf8))
        let drawing = file("Logo.svg", Data(svg.utf8)), odd = file("Mystery.xyz", Data("?".utf8)), gone = folder.appendingPathComponent("Gone.png")
        var movie: URL?
        if let m = ["ControlCenter.app/Contents/Resources/BentoGalleryIntroduction.mov"].map({ URL(fileURLWithPath: "/System/Library/CoreServices/" + $0) }).first(where: { fm.fileExists(atPath: $0.path) }) {
            movie = folder.appendingPathComponent("Walkthrough.mov"); try? fm.copyItem(at: m, to: movie!)
        }
        let pb = NSPasteboard(name: .init("local.dweckpaste.showcase"))
        let files = History(file: nil), pictures = History(file: nil)
        func copyFiles(_ u: [URL]) { pb.clearContents(); pb.writeObjects(u.map { $0 as NSURL }); files.record(pb, app: "com.apple.finder"); Thread.sleep(forTimeInterval: 0.01) }
        for u in [[gone], [odd], [folder.appendingPathComponent("Holiday", isDirectory: true)]] + [movie].compactMap { $0 }.map { [$0] } + [[drawing], [web], [csv], [txt], [jpg, doc, txt], [doc], [gif], [heic], [jpg]] { copyFiles(u) }

        // Pictures in the forms some apps offer them, with no PNG or TIFF beside them.
        func copy(_ type: String, _ d: Data, _ app: String) -> Bool {
            let i = NSPasteboardItem(); i.setData(d, forType: .init(type)); pb.clearContents(); pb.writeObjects([i]); Thread.sleep(forTimeInterval: 0.01)
            return pictures.record(pb, app: app)
        }
        pictures.add(Clip(text: "https://www.python.org/static/img/python-logo.png")); let link = pictures.latest!
        pictures.add(Clip(image: paper((1...40).map { "Line \($0) of a long page" }, 700, 3_400, 40))!); let tall = pictures.latest!
        pictures.add(Clip(image: paper(["A single line cut from a wide spreadsheet: Room 400, Lunch 260, Printing 85, Total 745"], 3_600, 150, 44))!); let wide = pictures.latest!
        pictures.add(Clip(text: svg)); let source = pictures.latest!
        let pages = pdf([plan, ["Page two"], ["Page three"]], NSSize(width: 420, height: 300))
        checks.append(("a PDF of several pages is kept whole", copy("com.adobe.pdf", pages, "com.apple.Preview") && pictures.clip(id: pictures.latest!)?.image == pages)); let book = pictures.latest!
        checks.append(("a one-page PDF on the clipboard is a picture", copy("com.adobe.pdf", pdf([plan], NSSize(width: 420, height: 300)), "com.apple.Preview")))
        checks.append(("an SVG on the clipboard is a picture", copy("public.svg-image", Data(svg.utf8), "com.apple.Safari")))
        checks.append(("a WebP is a picture", copy("org.webmproject.webp", Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA")!, "com.apple.Safari")))
        checks.append(("a moving GIF is kept moving", copy("com.compuserve.gif", spin, "com.apple.Safari") && pictures.clip(id: pictures.latest!)?.image == spin)); let moving = pictures.latest!
        // As big as a phone's photo. It is kept as the JPEG it came as, which a PNG of it would be many times the size of.
        let large = rep([.systemGreen, .systemTeal, .systemBlue], 6_000, 4_000).representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
        checks.append(("a photo of 24 million dots is kept as its JPEG", copy("public.jpeg", large, "com.apple.Photos") && pictures.clip(id: pictures.latest!)?.image == large)); let big = pictures.latest!
        checks.append(("a HEIC is a picture", copy("public.heic", made("public.heic", [dusk.cgImage!]), "com.apple.Photos")))
        checks.append(("a JPEG is a picture", copy("public.jpeg", coast.representation(using: .jpeg, properties: [:])!, "com.apple.Photos"))); let photo = pictures.latest!
        pb.releaseGlobally()
        checks.append(("each is kept as a picture", pictures.search("").filter { $0.kind == .image }.count == 10))

        let was = Prefs.d.object(forKey: Key.previews); Prefs.d.set(true, forKey: Key.previews)
        LinkPreviews.shared.load(pictures.clip(id: link)!, into: pictures) {}
        let fileCards = BarModel(files), pictureCards = BarModel(pictures), fileList = BarModel(files, pinsFirst: false), pictureList = BarModel(pictures, pinsFirst: false)
        fileCards.open(); pictureCards.open(); fileList.open(at: nil); pictureList.open(at: nil); fileList.selected = 2; pictureList.selected = 1
        func cards(_ m: BarModel) -> some View { frame(BarView(model: m) { _, _ in }, NSSize(width: CGFloat(m.clips.count) * 228 + 26, height: Bar.height), 24) }
        func list(_ m: BarModel) -> some View { frame(SimpleView(model: m) { _ in }, NSSize(width: 420, height: SimpleView.row * CGFloat(m.clips.count) + 16), 16) }
        // Drawing the cards asks Quick Look for each file. The drawings arrive a moment later.
        save(cards(fileCards), dir, "previews-file-cards", false)
        let shown = [jpg, heic, gif, doc, txt]
        for _ in 0..<20 where !shown.allSatisfy({ FileThumbs.shared.image($0) != nil }) { wait(0.25) }
        for _ in 0..<24 where pictures.clip(id: link)?.page == nil { wait(0.5) }
        wait(1)
        for u in shown { checks.append(("Quick Look draws \(u.pathExtension)", FileThumbs.shared.image(u) != nil)) }
        for u in [csv, web, drawing, movie].compactMap({ $0 }) { print("note: Quick Look \(FileThumbs.shared.image(u) != nil ? "draws" : "has no drawing for") \(u.pathExtension)") }
        checks.append(("a missing file, a folder and an unknown type keep their icons", [gone, odd, folder.appendingPathComponent("Holiday")].allSatisfy { FileThumbs.shared.image($0) == nil }))
        checks.append(("a link straight to a picture shows it (needs the internet)", pictures.clip(id: link)?.page == "" && pictures.thumb(link) != nil))
        Prefs.d.set(was, forKey: Key.previews); pictureCards.reload(); pictureList.reload()
        for dark in [false, true] {
            let end = dark ? "-dark" : ""
            save(cards(fileCards), dir, "previews-file-cards" + end, dark); save(cards(pictureCards), dir, "previews-picture-cards" + end, dark)
            save(HStack(alignment: .top, spacing: 0) { list(fileList); list(pictureList) }, dir, "previews-lists" + end, dark)
        }
        // What Space shows, sized as the real panel sizes it.
        func preview(_ h: History, _ id: Int64, _ n: String) {
            let c = h.clip(id: id)!
            _ = Preview.layout(c, h, width: 680, room: 700); for _ in 0..<12 where c.kind == .files && FileThumbs.shared.image(c.files[0], large: true) == nil { wait(0.25) }
            let (img, tall) = Preview.layout(c, h, width: 680, room: 700)
            save(frame(PreviewView(clip: c, image: img), NSSize(width: 680, height: tall), 18), dir, "previews-space-" + n, false)
        }
        func id(_ u: URL) -> Int64 { files.search("").first { $0.files.first?.path == u.path && $0.files.count == 1 }!.id }
        for (u, n) in [(jpg, "jpg-file"), (heic, "heic-file"), (doc, "pdf-file"), (txt, "text-file"), (gone, "missing-file")] + (movie.map { [($0, "movie-file")] } ?? []) { preview(files, id(u), n) }
        preview(files, files.search("").first { $0.files.count == 3 }!.id, "several-files")
        for (i, n) in [(photo, "jpeg-picture"), (tall, "tall-picture"), (wide, "wide-picture"), (link, "picture-link"), (big, "large-photo"), (book, "pdf-pages"), (source, "svg-text"), (moving, "moving-gif")] { preview(pictures, i, n) }
        // One view of the moving picture, looked at twice.
        let film = NSHostingView(rootView: Moving(image: NSImage(data: spin)!).frame(width: 120, height: 90)); film.setFrameSize(NSSize(width: 120, height: 90))
        let screen = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 120, height: 90), styleMask: [.borderless], backing: .buffered, defer: false)
        screen.isReleasedWhenClosed = false; screen.contentView = film; screen.orderBack(nil)
        func look() -> Data? { let r = film.bitmapImageRepForCachingDisplay(in: film.bounds)!; film.cacheDisplay(in: film.bounds, to: r); return r.tiffRepresentation }
        wait(0.1); let first = look(); var moved = false
        for _ in 0..<20 where !moved { wait(0.1); moved = look() != first }
        screen.orderOut(nil)
        checks.append(("a moving GIF moves on screen", moved))
        checks.append(("the source of an SVG is drawn, and is still text", Thumbs.drawing(pictures.search("").first { $0.id == source }!, pictures) != nil && pictures.clip(id: source)?.kind == .text))
        checks.append(("the large drawing arrives for the preview", FileThumbs.shared.image(jpg, large: true) != nil && FileThumbs.shared.image(doc, large: true) != nil))
        return checks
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
        v.frame(width: s.width, height: s.height).background(Color(nsColor: .windowBackgroundColor)).clipShape(RoundedRectangle(cornerRadius: r))
            .overlay(RoundedRectangle(cornerRadius: r).strokeBorder(.primary.opacity(0.12))).padding(20)
    }

    /// The copied text beside what the converter really makes of it for Word.
    private static func compare(_ text: String) -> some View {
        let rtf = Converter.write(Markdown.parse(text), as: .rich, look: Look(font: "Helvetica Neue", size: 14))["public.rtf"]!
        let made = NSMutableAttributedString(attributedString: NSAttributedString(rtf: Data(rtf.utf8), documentAttributes: nil)!)
        made.addAttribute(.foregroundColor, value: NSColor.textColor, range: NSRange(location: 0, length: made.length))
        return HStack(spacing: 0) {
            frame(VStack(alignment: .leading, spacing: 12) {
                Text("What you copied").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                Text(text).font(.system(size: 14, design: .monospaced)).lineSpacing(3)
                Spacer(minLength: 0)
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading), NSSize(width: 420, height: 300), 16)
            frame(VStack(alignment: .leading, spacing: 12) {
                Text("What you paste").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                RichText(text: made)
                Spacer(minLength: 0)
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading), NSSize(width: 420, height: 300), 16)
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
