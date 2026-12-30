import AppKit
import PasteCore
import SQLite3

// Usage: PasteCheck            run the checks
//        PasteCheck emit word|rich|html|markdown|plain < input.(md|html)
let args = CommandLine.arguments
if args.count >= 3, args[1] == "emit" {
    let s = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    let isHTML = s.hasPrefix("<")
    let blocks = Converter.read(html: isHTML ? s : nil, plain: isHTML ? nil : s) ?? []
    switch args[2] {
    case "html": print(HTMLOut.render(blocks))
    case "markdown": print(TextOut.markdown(blocks))
    case "plain": print(TextOut.plain(blocks))
    default: print(RTFOut.render(blocks, look: Look(), native: args[2] == "word"))
    }
    exit(0)
}

// PasteCheck switch <from> <to>: treat the clipboard as copied in one app, then bring another forward
if args.count == 4, args[1] == "switch" {
    let w = Watcher(front: args[2]) { $0 == "com.microsoft.Word" ? .word : .original }
    w.activated(args[3])
    print("converted:", w.converted, (NSPasteboard.general.types ?? []).map(\.rawValue).filter { $0.hasPrefix("public.") })
    exit(0)
}

var failed = 0, passed = 0
func check(_ name: String, _ got: String, _ want: String) {
    if got == want { passed += 1 } else { failed += 1; print("FAIL \(name)\n  got:  \(got.debugDescription)\n  want: \(want.debugDescription)") }
}
func yes(_ name: String, _ ok: Bool) { check(name, "\(ok)", "true") }
func body(_ s: String) -> String { s.replacingOccurrences(of: "<meta charset=\"utf-8\">", with: "") }
func md(_ s: String) -> String { body(HTMLOut.render(Markdown.parse(s))) }
func ht(_ s: String) -> String { body(HTMLOut.render(HTML.parse(s))) }

// Markdown
check("bullets", md("- one\n- two"), "<ul><li>one</li><li>two</li></ul>")
check("nested 2 spaces", md("- a\n  - b\n    - c\n- d"), "<ul><li>a<ul><li>b<ul><li>c</li></ul></li></ul></li><li>d</li></ul>")
check("nested under number", md("1. a\n   - b\n2. c"), "<ol><li>a<ul><li>b</li></ul></li><li>c</li></ol>")
check("nested tab", md("- a\n\t- b"), "<ul><li>a<ul><li>b</li></ul></li></ul>")
check("loose list", md("1. a\n\n2. b"), "<ol><li>a</li><li>b</li></ol>")
check("list start", md("3. a\n4. b"), "<ol start=\"3\"><li>a</li><li>b</li></ol>")
check("item paragraph", md("1. a\n\n   more\n2. b"), "<ol><li>a<p>more</p></li><li>b</li></ol>")
check("list then text", md("- a\n\nEnd"), "<ul><li>a</li></ul><p>End</p>")
check("text then list", md("Intro:\n- a\n- b"), "<p>Intro:</p><ul><li>a</li><li>b</li></ul>")
check("indented whole list", md("  - a\n  - b"), "<ul><li>a</li><li>b</li></ul>")
check("bold italic", md("**b** and *i* and ***bi***"), "<p><strong>b</strong> and <em>i</em> and <strong><em>bi</em></strong></p>")
check("italic holding bold", md("*a **b** c*"), "<p><em>a </em><strong><em>b</em></strong><em> c</em></p>")
check("snake_case", md("use my_var_name"), "<p>use my_var_name</p>")
check("maths stars", md("2 * 3 * 4"), "<p>2 * 3 * 4</p>")
check("escape", md("\\*not\\*"), "<p>*not*</p>")
check("code literal", md("`a **b** <c>`"), "<p><code>a **b** &lt;c&gt;</code></p>")
check("link parens", md("[w](https://x.org/a_(b))"), "<p><a href=\"https://x.org/a_(b)\">w</a></p>")
check("heading", md("## Hi **x**"), "<h2>Hi <strong>x</strong></h2>")
check("rule", md("a\n\n---\n\nb"), "<p>a</p><hr><p>b</p>")
check("fence", md("```py\n- x\n  y\n```"), "<pre><code>- x\n  y</code></pre>")
check("fence in list", md("- a\n  ```\n  z\n  ```\n- b"), "<ul><li>a<pre><code>z</code></pre></li><li>b</li></ul>")
check("table", md("| A | B |\n|---|---|\n| 1 | `x|y` |"), "<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td><code>x|y</code></td></tr></table>")
check("quote", md("> a\n> - b"), "<blockquote><p>a</p><ul><li>b</li></ul></blockquote>")
check("tasks", md("- [x] a\n- [ ] b"), "<ul><li>☑ a</li><li>☐ b</li></ul>")
check("typed bullets", md("• a\n• b"), "<ul><li>a</li><li>b</li></ul>")
check("unclosed", md("**a and `b"), "<p>**a and `b</p>")

// Detection
yes("prose is not markdown", !Markdown.looksLikeMarkdown("Hello there.\nA - b, 5 * 3 and foo_bar_baz."))
yes("shell comment is not markdown", !Markdown.looksLikeMarkdown("# install\nbrew install x"))
yes("one bullet", Markdown.looksLikeMarkdown("- one"))
yes("bold", Markdown.looksLikeMarkdown("This is **key** stuff"))
yes("prose untouched", Converter.read(html: nil, plain: "Just text") == nil)
yes("office untouched", Converter.read(html: "<html xmlns:o=\"urn:schemas-microsoft-com:office:office\"><p>x</p>", plain: "x") == nil)

// HTML
let claude = """
<meta charset='utf-8'><p class="font-claude" style="color: rgb(20,20,19); font-family: serif;">Here&#39;s the <strong>plan</strong>:</p>
<ul class="list-disc" style="background-color: rgb(250,249,245);">
<li class="whitespace-normal"><strong>First</strong> item
<ul><li>Nested <em>one</em></li></ul>
</li>
<li><p>Second</p></li>
</ul><button>Copy</button>
"""
check("claude selection", ht(claude), "<p>Here's the <strong>plan</strong>:</p><ul><li><strong>First</strong> item<ul><li>Nested <em>one</em></li></ul></li><li>Second</li></ul>")
check("google docs", ht("<b style=\"font-weight:normal;\"><ul><li><p><span style=\"font-weight:700\">A</span></p></li><ul><li><p><span style=\"font-weight:400\">B</span></p></li></ul></ul></b>"), "<ul><li><strong>A</strong><ul><li>B</li></ul></li></ul>")
check("bare li", ht("<li>a</li>"), "<ul><li>a</li></ul>")
check("unclosed li", ht("<ul><li>a<li>b</ul>"), "<ul><li>a</li><li>b</li></ul>")
check("unclosed p", ht("<p>a<p>b"), "<p>a</p><p>b</p>")
check("fake bullets", ht("<p>• a</p><p>•&nbsp;b</p>"), "<ul><li>a</li><li>b</li></ul>")
check("pre", ht("<pre><code><span>if x:</span>\n  y</code></pre>"), "<pre><code>if x:\n  y</code></pre>")
check("script dropped", ht("<p>a</p><script>if (a<b) {}</script><p>b</p>"), "<p>a</p><p>b</p>")
check("js link dropped", ht("<a href=\"javascript:x()\">a</a>"), "<p>a</p>")
check("table", ht("<table><thead><tr><th>A</th></tr></thead><tbody><tr><td><p>1</p></td></tr></tbody></table>"), "<table><tr><th>A</th></tr><tr><td>1</td></tr></table>")
check("editor copy uses its text", body(HTMLOut.render(Converter.read(html: "<div style=\"white-space:pre\"><div><span>- a</span></div><div><span>- b</span></div></div>", plain: "- a\n- b")!)), "<ul><li>a</li><li>b</li></ul>")

// Text
let doc = "# T\n\nHi **b** [l](https://x.y)\n\n- a\n  - b\n- c\n\n1. x\n2. y\n\n| A | B |\n| --- | --- |\n| 1 | 2 |"
check("markdown round trip", TextOut.markdown(Markdown.parse(doc)), doc)
check("plain", TextOut.plain(Markdown.parse("**A**\n- x\n  - y")), "A\n\n• x\n    • y")

// RTF, read back by the system's own parser
func attributed(_ s: String) -> NSAttributedString? { try? NSAttributedString(data: Data(RTFOut.render(Markdown.parse(s), look: Look(font: "Helvetica")).utf8), options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) }
func listDepths(_ a: NSAttributedString) -> String {
    var o: [String] = []
    let s = a.string as NSString
    s.enumerateSubstrings(in: NSRange(location: 0, length: s.length), options: .byParagraphs) { _, r, _, _ in
        guard r.length > 0 else { return }
        let p = a.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) as? NSParagraphStyle
        o.append("\(p?.textLists.count ?? 0)")
    }
    return o.joined()
}
if let a = attributed("Intro\n\n- a\n  - b\n    - c\n- d\n\n1. x\n2. y\n\nEnd {curly} \\\\ é 😀") {
    check("rtf list levels", listDepths(a), "01231110")
    yes("rtf unicode", a.string.contains("End {curly} \\ é 😀"))
} else { check("rtf parses", "nil", "ok") }

// Clipboard session, on a private pasteboard
let pb = NSPasteboard(name: .init("dweckpaste.check"))
func put(_ d: [NSPasteboard.PasteboardType: String]) { pb.clearContents(); for (k, v) in d { pb.setString(v, forType: k) } }
let clip = ClipSession(pb)
put([.string: "- **a**\n- b"])
yes("applies for word", clip.apply(.word) && pb.string(forType: .rtf)!.contains("\\ls1"))
check("plain fallback", pb.string(forType: .string)!, "• a\n• b")
yes("switches format", clip.apply(.rich) && pb.string(forType: .html)!.contains("<li>"))
yes("goes back", !clip.apply(.original))
check("original restored", pb.string(forType: .string)!, "- **a**\n- b")
yes("no leftovers", pb.string(forType: .rtf) == nil && pb.string(forType: .html) == nil)
yes("applies again after restore", clip.apply(.markdown))
put([.string: "plain words"])
yes("new copy replaces old", !clip.apply(.word) && pb.string(forType: .string) == "plain words" && pb.string(forType: .rtf) == nil)
put([.string: "- hunter2", .init("org.nspasteboard.ConcealedType"): ""])
yes("password untouched", !clip.apply(.word))
put([.string: "• a\n• b", .rtf: "{\\rtf1 x}"])
yes("word processor copy untouched", !clip.apply(.word))
put([.string: "- a", .fileURL: "file:///tmp/a"])
yes("file untouched", !clip.apply(.word))

// App switching
let rulesFor: (String?) -> Format = { ["word": .word, "slack": .rich][$0 ?? ""] ?? .original }
put([.string: "old"])
let w = Watcher(pb, front: "claude", rule: rulesFor)
func now() -> String { !w.converted ? "original" : w.clip.current.rawValue }
put([.string: "- a\n- b"]); w.activated("word"); check("copy then quick switch", now(), "word")
w.activated("slack"); check("other app", now(), "rich")
w.activated("terminal"); check("app without rule", now(), "original")
check("…gets the exact copy", pb.string(forType: .string)!, "- a\n- b")
w.activated("word"); check("word again", now(), "word")
w.activated("claude"); check("back at source", now(), "original")
w.activated("word"); put([.string: "- c"]); w.noticeCopy(); check("copy inside word", now(), "original")
w.activated("claude"); w.activated("word"); check("word's own copy pasted in word", now(), "original")
w.convertNow(.markdown); w.activated("slack"); check("menu choice sticks", now(), "markdown")
put([.string: "- d"]); w.activated("word"); check("until the next copy", now(), "word")
w.restoreNow(); w.activated("claude"); w.activated("word"); check("restore sticks", now(), "original")
w.activated("slack"); put([.string: "- e"]); w.activated("word"); w.paused = true; check("pause restores", now(), "original")
w.activated("claude"); w.activated("word"); check("paused stays off", now(), "original")
w.paused = false; check("resume", now(), "word")

// History
let hf = FileManager.default.temporaryDirectory.appendingPathComponent("dweck-\(getpid())/history.db")
extension History { var clips: [Clip] { recent(1_000_000) } }
let h = History(file: hf)
func texts() -> String { h.clips.map(\.text).joined(separator: ",") }
for s in ["a", "b", "c"] { put([.string: s]); h.record(pb) }
check("newest first", texts(), "c,b,a")
put([.string: "c", .html: "<b>c</b>"]); h.record(pb)
yes("repeat is merged", texts() == "c,b,a" && h.clips[0].html != nil)
for (n, t) in [("password", "org.nspasteboard.ConcealedType"), ("transient", "org.nspasteboard.TransientType"), ("own output", "org.nspasteboard.AutoGeneratedType")] {
    put([.string: "x", .init(t): ""]); yes("\(n) not kept", !h.record(pb))
}
put([.string: " \n "]); yes("blank not kept", !h.record(pb))
put([.string: String(repeating: "x", count: 50_001)]); yes("large not kept", !h.record(pb))
h.options.passwords = .always; h.options.allowBlank = true
put([.string: "pw", .init("org.nspasteboard.ConcealedType"): ""]); yes("option keeps password", h.record(pb))
put([.string: " "]); yes("option keeps blank", h.record(pb))
h.delete(h.clips[0].id); h.delete(h.clips[0].id); check("delete", texts(), "c,b,a")
h.step(-1); check("stops at top", "\(h.position)", "0")
h.step(10); check("stops at end", "\(h.position)", "2")
h.options.wraps = true; h.step(1); check("wraps down", "\(h.position)", "0"); h.step(-1); check("wraps up", "\(h.position)", "2")
h.used(h.clips[2].id); check("no move by default", texts(), "c,b,a")
h.options.moveUsedToTop = true; h.used(h.clips[2].id); yes("used moves to top", texts() == "a,c,b" && h.position == 0)
h.options.newestFirst = false; h.go(to: 1); h.add(Clip(text: "n")); check("stays on last used", h.current!.text, "c")
h.go(to: 3); h.delete(h.clips[3].id); check("delete last", h.current!.text, "c")
check("saved", History(file: hf).clips.map(\.text).joined(separator: ","), "n,a,c")
check("private file", "\((try! FileManager.default.attributesOfItem(atPath: hf.path)[.posixPermissions] as! NSNumber).intValue)", "\(0o600)")
let jf = hf.deletingLastPathComponent().appendingPathComponent("jc")
try! PropertyListSerialization.data(fromPropertyList: ["displayNum": 10, "rememberNum": 99, "version": "0.84", "jcList": [["Contents": "j1", "Position": 0, "Type": "s"], ["Contents": "a", "Position": 1, "Type": "s"], ["Contents": "j2", "Position": 2, "Type": "s"]]] as [String: Any], format: .xml, options: 0).write(to: jf)
yes("jumpcut import", try! h.importJumpcut(jf) == 2 && texts() == "n,a,c,j1,j2")
for i in 0..<120 { h.add(Clip(text: "\(i)")) }
check("no limit", "\(h.clips.count)", "125"); h.options.limit = 12; check("lower limit", "\(h.clips.count)", "12")
check("newest kept", h.clips[0].text, "119")
h.options.save = false; check("history survives turning saving off", "\(h.clips.count)", "12"); yes("turning saving off erases the file", !FileManager.default.fileExists(atPath: hf.path))
h.options.save = true; check("and on again", "\(History(file: hf).count)", "12")
h.clear(); yes("clear", h.clips.isEmpty && h.current == nil); h.step(1); h.delete(999)
check("title", Clip(text: "\n  " + String(repeating: "y", count: 50) + "\nz").title, String(repeating: "y", count: 40) + "…")

// Formatting, search, upgrade, damage
h.add(Clip(text: "50% off_now \\ Zoë\nline", html: Data("<b>x</b>".utf8), rtf: Data("{\\rtf1}".utf8)))
h.add(Clip(text: "other line")); h.add(Clip(text: "it's \"quoted\"; DROP TABLE clips"))
yes("formatting round trip", h.clip(at: 2)!.html == Data("<b>x</b>".utf8) && h.clip(at: 2)!.rtf != nil)
func found(_ q: String) -> Int { h.search(q).count }
check("search", [found("LINE"), found("line off"), found("50%"), found("%"), found("_"), found("\\"), found("Zoë"), found("quoted\";"), found("zzz"), found("")].map(String.init).joined(separator: ","), "2,1,1,1,1,1,1,1,0,3")
let dir = hf.deletingLastPathComponent(), f2 = dir.appendingPathComponent("up/history.db"), f2old = dir.appendingPathComponent("up/history.plist")
try! FileManager.default.createDirectory(at: dir.appendingPathComponent("up"), withIntermediateDirectories: true)
try! PropertyListSerialization.data(fromPropertyList: [["text": "new", "html": Data("<i>n</i>".utf8)], ["text": "mid"], ["text": "old"]] as [[String: Any]], format: .binary, options: 0).write(to: f2old)
var up: History? = History(file: f2)
check("0.1.0 history carried over", up!.clips.map(\.text).joined(separator: ","), "new,mid,old")
yes("with formatting, old file gone", up!.clip(at: 0)!.html == Data("<i>n</i>".utf8) && !FileManager.default.fileExists(atPath: f2old.path))
up = nil; check("still there next time", "\(History(file: f2).count)", "3")
try! Data("not a database, just some text that is long enough to be read".utf8).write(to: f2)
up = History(file: f2); up!.add(Clip(text: "ok")); up = nil
yes("damaged file set aside", History(file: f2).count == 1 && FileManager.default.fileExists(atPath: f2.path + ".damaged"))

// Pictures, files, colors, links, pins
do {
    let f = dir.appendingPathComponent("media.db"), m = History(file: f)
    func png(_ w: Int, _ c: NSColor) -> Data {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: 600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); c.setFill(); NSRect(x: 0, y: 0, width: w, height: 600).fill(); NSGraphicsContext.current = nil
        return r.representation(using: .png, properties: [:])!
    }
    func write(_ d: [(NSPasteboard.PasteboardType, Data)]) { let i = NSPasteboardItem(); for (t, v) in d { i.setData(v, forType: t) }; pb.clearContents(); pb.writeObjects([i]) }
    let red = png(900, .red), blue = png(901, .blue)
    write([(.png, red)]); yes("picture kept", m.record(pb, app: "com.apple.Preview"))
    let c = m.clip(at: 0)!, whole = m.clip(id: c.id)!
    check("picture card", "\(c.kind) \(c.text) \(c.app ?? "-")", "image Picture 900 × 600 com.apple.Preview")
    yes("picture intact, small version made", whole.image == red && NSBitmapImageRep(data: m.thumb(c.id)!)!.pixelsWide == 480)
    write([(.tiff, NSBitmapImageRep(data: blue)!.tiffRepresentation!)]); yes("tiff kept", m.record(pb) && m.clip(at: 0)!.text == "Picture 901 × 600")
    write([(.png, red)]); m.record(pb); check("same picture moves up", m.clips.map(\.text).joined(separator: ","), "Picture 900 × 600,Picture 901 × 600")
    write([(.png, blue), (.string, Data("https://a.b/c.png".utf8))]); m.record(pb); yes("browser picture is a picture", m.clip(at: 0)!.kind == .image)
    write([(.png, blue), (.string, Data("cell text".utf8))]); m.record(pb); yes("text with a picture stays text", m.clip(at: 0)!.kind == .text)
    write([(.png, red), (.init("org.nspasteboard.ConcealedType"), Data())]); yes("secret picture not kept", !m.record(pb))
    write([(.png, Data("junk".utf8))]); yes("broken picture not kept", !m.record(pb))
    do {    // Pictures in other forms. The compact ones are kept as they were copied.
        let rep = NSBitmapImageRep(data: png(900, .orange))!, jpeg = rep.representation(using: .jpeg, properties: [:])!, kept = m.count
        func made(_ type: String, turned: Int = 1, frames: Int = 1) -> Data {
            let d = NSMutableData(), to = CGImageDestinationCreateWithData(d, type as CFString, frames, nil)!
            for _ in 0..<frames { CGImageDestinationAddImage(to, rep.cgImage!, [kCGImagePropertyOrientation: turned] as CFDictionary) }
            CGImageDestinationFinalize(to); return d as Data
        }
        func isPNG(_ d: Data?) -> Bool { d?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]) }
        func top() -> String { m.clip(at: 0).map { "\($0.kind) \($0.text)" } ?? "-" }
        func whole() -> Data? { m.clip(id: m.clip(at: 0)!.id)?.image }
        func wide(_ d: Data?) -> Int { d.flatMap { NSBitmapImageRep(data: $0) }?.pixelsWide ?? 0 }
        let w = Watcher(pb, front: "word") { _ in .word }, jpg = NSPasteboard.PasteboardType("public.jpeg"), gif = NSPasteboard.PasteboardType("com.compuserve.gif")
        write([(jpg, jpeg)]); yes("jpeg kept", m.record(pb)); check("jpeg is a picture", top(), "image Picture 900 × 600")
        let j = m.clip(id: m.clip(at: 0)!.id)!
        yes("kept as it was copied, with a small version", j.image == jpeg && wide(m.thumb(j.id)) == 480)
        w.place(j); yes("pastes as the same jpeg, with a png and a tiff for apps that want one", pb.data(forType: jpg) == jpeg && isPNG(pb.data(forType: .png)) && wide(pb.data(forType: .tiff)) == 900)
        write([(jpg, jpeg)]); m.record(pb); yes("same jpeg moves up", m.count == kept + 1 && m.clip(at: 0)!.id == j.id)
        let webp = Data(base64Encoded: "UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA")!, moving = made("com.compuserve.gif", frames: 3), sideways = made("public.jpeg", turned: 6)
        for (n, type, d, want) in [("gif", "com.compuserve.gif", rep.representation(using: .gif, properties: [:])!, "900 × 600"), ("heic", "public.heic", made("public.heic"), "900 × 600"),
                                   ("webp", "org.webmproject.webp", webp, "1 × 1"), ("sideways jpeg, named by how it is seen", "public.jpeg", sideways, "600 × 900")] {
            write([(.init(type), d)]); m.record(pb); check(n, top() + (whole() == d ? "" : " changed"), "image Picture \(want)")
        }
        w.place(m.clip(id: m.clip(at: 0)!.id)!); yes("its png is upright", wide(pb.data(forType: .png)) == 600 && pb.data(forType: jpg) == sideways)
        write([(.init("com.microsoft.bmp"), rep.representation(using: .bmp, properties: [:])!)]); m.record(pb); yes("a bmp is bulky, so it becomes a png", top() == "image Picture 900 × 600" && isPNG(whole()))
        write([(.png, red), (gif, moving)]); m.record(pb); yes("a moving gif is kept, not the still beside it", whole() == moving && Pictures.size(moving)?.parts == 3 && top() == "image Picture 900 × 600")
        w.place(m.clip(id: m.clip(at: 0)!.id)!); yes("and pastes still moving", pb.data(forType: gif) == moving && isPNG(pb.data(forType: .png)))
        write([(.tiff, rep.tiffRepresentation!), (.init("public.heic"), made("public.heic"))]); m.record(pb); yes("a photo is kept as the camera made it, not as the tiff beside it", !isPNG(whole()) && Pictures.type(whole()!)?.rawValue == "public.heic")
        write([(.png, blue), (jpg, jpeg)]); m.record(pb); yes("a png comes before a jpeg", whole() == blue)
        let svg = Data("<svg xmlns='http://www.w3.org/2000/svg' width='120' height='80'><rect width='120' height='80' fill='teal'/></svg>".utf8)
        func pdf(_ pages: Int) -> Data {
            let d = NSMutableData(); var box = CGRect(x: 0, y: 0, width: 200, height: 100)
            let c = CGContext(consumer: CGDataConsumer(data: d)!, mediaBox: &box, nil)!
            for _ in 0..<pages { c.beginPDFPage(nil); c.setFillColor(.black); c.fill(CGRect(x: 20, y: 20, width: 50, height: 50)); c.endPDFPage() }
            c.closePDF(); return d as Data
        }
        write([(Pictures.svg, svg)]); m.record(pb); check("svg", top() + " \(wide(m.thumb(m.latest!)))", "image Picture 120 × 80 240")
        w.place(m.clip(id: m.latest!)!); yes("pastes as the svg, with a png drawn at twice its size", pb.data(forType: Pictures.svg) == svg && wide(pb.data(forType: .png)) == 240)
        write([(.pdf, pdf(1))]); m.record(pb); check("one-page pdf", top() + " \(wide(m.thumb(m.latest!)))", "image Picture 200 × 100 400")
        let book = pdf(3)
        write([(.tiff, rep.tiffRepresentation!), (.pdf, book)]); m.record(pb); check("a pdf of several pages keeps them all", top() + (whole() == book ? "" : " changed"), "image Picture 200 × 100, 3 pages")
        w.place(m.clip(id: m.latest!)!); yes("and pastes whole", pb.data(forType: .pdf) == book && wide(pb.data(forType: .png)) == 400)
        write([(.tiff, rep.tiffRepresentation!), (.pdf, pdf(1))]); m.record(pb); yes("a one-page pdf gives way to the picture beside it", isPNG(whole()))
        write([(jpg, jpeg), (.string, Data("cell text 2".utf8))]); m.record(pb); check("text with a jpeg stays text", top(), "text cell text 2")
        write([(jpg, jpeg), (.init("org.nspasteboard.ConcealedType"), Data())]); yes("secret jpeg not kept", !m.record(pb))
        write([(jpg, jpeg), (.init("org.nspasteboard.TransientType"), Data())]); yes("passing jpeg not kept", !m.record(pb))
        write([(jpg, Data("junk".utf8))]); yes("broken jpeg not kept", !m.record(pb))
        m.options.media = false; write([(gif, moving)]); yes("turned off with the other pictures", !m.record(pb)); m.options.media = true
        let before = m.count, huge = png(2600, .purple) + Data(count: 100_000_000)
        write([(.png, huge)]); yes("too big to keep", !m.record(pb) && m.count == before)
        m.options.ignoreLarge = false; yes("unless big copies are wanted", m.record(pb) && top() == "image Picture 2600 × 600"); m.options.ignoreLarge = true; m.delete(m.latest!)
        let strip = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3000, pixelsHigh: 100, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        m.add(Clip(image: strip.representation(using: .png, properties: [:])!)!)
        let small = NSBitmapImageRep(data: m.thumb(m.latest!)!)!; check("a long strip keeps enough to make out", "\(small.pixelsWide) × \(small.pixelsHigh)", "2400 × 80")
        yes("not a picture at all", [Data("junk".utf8), Data(), Data("<p>hi</p>".utf8)].allSatisfy { Pictures.png($0) == nil && Pictures.kept($0) == nil && Pictures.type($0) == nil && Clip(image: $0) == nil })
    }
    let folder = URL(fileURLWithPath: "/Users/x/My Folder", isDirectory: true), doc = URL(fileURLWithPath: "/Users/x/a b.txt")
    pb.clearContents(); pb.writeObjects([doc as NSURL, folder as NSURL]); m.record(pb)
    let fc = m.clip(at: 0)!
    check("files", "\(fc.kind) \(fc.title)", "files a b.txt and 1 more")
    yes("file places survive", fc.files.map(\.path) == [doc.path, folder.path] && fc.files[1].hasDirectoryPath && !fc.files[0].hasDirectoryPath)
    let wm = Watcher(pb, front: "word") { _ in .word }
    wm.place(fc); check("files go back as files", (pb.pasteboardItems ?? []).compactMap { $0.string(forType: .fileURL) }.joined(separator: " "), "file:///Users/x/a%20b.txt file:///Users/x/My%20Folder/")
    wm.place(whole); yes("picture goes back unchanged", pb.data(forType: .png) == red && pb.data(forType: .tiff) != nil)
    wm.place(Clip(text: "- a\n- b", html: Data("<ul><li>a</ul>".utf8)), plain: true)
    yes("plain has no formatting, even for word", pb.string(forType: .string) == "- a\n- b" && pb.data(forType: .html) == nil && pb.data(forType: .rtf) == nil)
    wm.activated("mail"); wm.activated("word"); yes("plain stays plain", pb.data(forType: .rtf) == nil)

    check("colors", ["#fff", "#1A2B3C", "1a2b3c", "#11223344", "235442", "facade", "#12345", "red", "#fff x"].map { Clip(text: $0).color == nil ? "0" : "1" }.joined(), "111100000")
    check("color value", "\(Clip(text: "#FF000080").color!.map { Int($0 * 255) })", "[255, 0, 0, 128]")
    check("links", ["https://a.b/c?d=1", " http://x.y ", "a.b", "see https://a.b", "file:///x", "https://", "mailto:a@b.c"].map { Clip(text: $0).link == nil ? "0" : "1" }.joined(), "1100000")

    m.options.media = false; write([(.png, png(50, .green))]); yes("pictures can be turned off", !m.record(pb)); m.options.media = true
    m.clear(); for s in ["one", "two", "three", "four"] { m.add(Clip(text: s)) }
    let one = m.clips[3].id, three = m.clips[1].id
    m.pin(three, true); m.pin(one, true)
    func order() -> String { m.search("").map(\.text).joined(separator: ",") }
    check("pins first, in pin order", order(), "three,one,four,two"); check("search keeps pins first", m.search("o").map(\.text).joined(separator: ","), "one,four,two")
    m.options.limit = 1; check("limit spares pins", order(), "three,one,four"); m.options.limit = 0
    m.clear(); check("clear spares pins", order(), "three,one"); m.pin(three, false); check("unpin", order(), "one,three")
    m.add(Clip(text: "x")); m.add(Clip(text: "three")); check("old copy moves up", m.clips.map(\.text).joined(separator: ","), "three,x,one")
    m.clear(pinnedToo: true); check("clear everything", "\(m.count)", "0")
    m.add(Clip(text: String(repeating: "é", count: 5000))); yes("lists are shortened, items aren't", m.search("")[0].text.count == 1500 && m.search("")[0].length == 5000 && m.clip(at: 0)!.text.count == 5000)
}
// Passwords
do {
    let f = dir.appendingPathComponent("pw.db"), p = History(file: f); p.options.passwords = .once
    func names() -> String { p.search("").map(\.title).joined(separator: ",") }
    p.add(Clip(text: "before")); put([.string: "hunter2-UNIQUE", .init("org.nspasteboard.ConcealedType"): "", .init("org.nspasteboard.TransientType"): ""])
    yes("password kept for now", p.record(pb, app: "com.x")); let id = p.latest!
    Thread.sleep(forTimeInterval: 0.01); p.add(Clip(text: "after"))
    check("listed by time, by name only", names(), "after,Password,before")
    yes("text not in lists", p.search("").allSatisfy { !$0.text.contains("hunter2") } && p.search("hunter2").isEmpty && p.search("passw").count == 1)
    yes("but there when chosen", p.clip(id: id)?.text == "hunter2-UNIQUE" && p.isSecret(id) && p.count == 2)
    yes("never on disk", !["", "-journal", "-wal"].contains { (try? Data(contentsOf: URL(fileURLWithPath: f.path + $0)))?.range(of: Data("hunter2".utf8)) != nil })
    let wp = Watcher(pb, front: "word") { _ in .word }
    wp.place(p.clip(id: id)!); yes("goes back marked as a password", pb.string(forType: .string) == "hunter2-UNIQUE" && pb.types!.contains(.init("org.nspasteboard.ConcealedType")))
    let n = wp.changeCount; wp.forget(ifUnchangedSince: n - 1); yes("newer copy is left alone", pb.string(forType: .string) != nil)
    wp.forget(ifUnchangedSince: n); p.delete(id); yes("gone after use", pb.string(forType: .string) == nil && names() == "after,before" && !p.isSecret(id))
    put([.string: "plainpw"]); p.record(pb, secret: true); yes("password app without a mark", p.isSecret(p.latest))
    yes("not old enough", p.expireSecrets(olderThan: 60).isEmpty); check("expires", "\(p.expireSecrets(olderThan: -1).count) \(names())", "1 after,before")
    put([.string: "x1", .init("org.nspasteboard.ConcealedType"): ""]); p.record(pb); p.clear(); yes("clear drops passwords", p.search("").isEmpty)
    p.options.passwords = .never; yes("never keep", !p.record(pb))
}
// Link pages
do {
    let b = URL(string: "https://site.com/a/")!
    let r = Page.read("<head><title>Plain &amp; old</title><meta content='Big &quot;News&quot;\n today' property=\"og:title\"><META name=twitter:image content=/pic.png>", at: b)
    check("page title and picture", "\(r.title) \(r.image?.absoluteString ?? "-")", "Big \"News\" today https://site.com/pic.png")
    check("title alone", Page.read("<title>Plain &amp; old</title>", at: b).title, "Plain & old")
    check("other names for the picture", [("og:image:url", "/a.jpg"), ("twitter:image:src", "b.webp")].map { Page.read("<meta property='\($0.0)' content='\($0.1)'>", at: b).image?.path ?? "-" }.joined(separator: " "), "/a.jpg /a/b.webp")
    yes("private picture refused", Page.read("<meta property='og:image' content='https://192.168.1.1/x.png'>", at: b).image == nil && Page.read("<meta property='og:image' content='http://a.com/x.png'>", at: b).image == nil)
    let good = ["https://maccy.app/", "https://github.com/p0deje/Maccy", "https://www.nytimes.com/2026/12/29/world/long-story-name-here.html", "https://youtube.com/watch?v=dQw4w9WgXcQ", "https://a.com/keyboards?page=2"]
    let bad = ["http://a.com", "https://localhost/x", "https://10.0.0.1/", "https://nas.local/", "https://wiki.corp/", "https://a.com/reset-password/abc", "https://a.com/x?token=1", "https://a.com/x?access_token=1", "https://a.com/x?apikey=1",
               "https://a.com/login", "https://a.com/i/Zx81Kq0aPw92mZQ7rT55b", "https://u:p@a.com/", "https://a.com:8443/", "https://a.com/x#id=A1b2C3d4E5f6G7h8I9j0K", "https://[::1]/"]
    check("safe links", good.filter { !Page.isSafeToVisit(URL(string: $0)!) }.joined(separator: " "), ""); check("risky links", bad.filter { Page.isSafeToVisit(URL(string: $0)!) }.joined(separator: " "), "")
    func kind(_ mime: String?, _ at: String) -> String { "\(Page.kind(mime: mime, at: URL(string: at)!))" }
    check("a link to a picture", [kind("image/jpeg", "https://a.com/x"), kind("IMAGE/WebP; q=1", "https://a.com/x"), kind("application/octet-stream", "https://a.com/x.PNG"), kind(nil, "https://a.com/p/x.heic")].joined(separator: " "), "picture picture picture picture")
    check("a link to a page", kind("text/html; charset=utf-8", "https://a.com/x.png") + " " + kind("application/xhtml+xml", "https://a.com/"), "page page")
    check("a link to neither", [kind("application/zip", "https://a.com/x.png"), kind("application/octet-stream", "https://a.com/x.zip"), kind(nil, "https://a.com/x"), kind("image/svg+xml", "https://a.com/x.svg"),
                                 kind(nil, "https://a.com/x.svg"), kind("text/plain", "https://a.com/x.jpg"), kind("application/pdf", "https://a.com/x.pdf")].joined(separator: " "), "other other other other other other other")
    do {
        let p = History(file: nil), r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 800, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        p.add(Clip(text: "https://a.com/photo.jpg")); let id = p.latest!
        yes("nothing shown before the link is looked up", p.clip(id: id)!.page == nil && p.thumb(id) == nil)
        p.setPage(id, "", r.representation(using: .jpeg, properties: [:]))
        let c = p.search("")[0], t = p.thumb(id).flatMap { NSBitmapImageRep(data: $0) }
        yes("a picture link keeps its picture and stays a link", c.kind == .text && c.link != nil && c.page == "" && t?.pixelsWide == 1200 && t?.pixelsHigh == 800 && p.clip(id: id)!.image == nil)
        yes("a photo is kept as a jpeg, which is small", p.thumb(id)!.prefix(2) == Data([0xFF, 0xD8]) && p.thumb(id)!.count < 60_000)
        let big = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4200, pixelsHigh: 2100, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        p.setPage(id, "", big.representation(using: .png, properties: [:])); let cut = p.thumb(id)!
        yes("a big one is cut to the size of the preview, and one with see-through parts stays a png", NSBitmapImageRep(data: cut)?.pixelsWide == 1400 && cut.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        p.setPage(id, "", Data("<html>not a picture</html>".utf8)); yes("an answer that isn't a picture leaves none", p.thumb(id) == nil && p.clip(id: id)!.page == "")
    }
    let l = History(file: nil); l.add(Clip(text: "https://a.com")); l.setPage(l.latest!, "Lovely Title", nil)
    yes("found by page title", l.search("lovely").count == 1 && l.search("lovely")[0].page == "Lovely Title" && l.search("a.com lovely").count == 1)
}
// The words in pictures
do {
    /// White paper with a few lines of black text, as a screenshot of a document would be.
    func page(_ lines: [String]) -> Data {
        let w = 900, h = 120 * lines.count + 60
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
        for (i, l) in lines.enumerated() { (l as NSString).draw(at: NSPoint(x: 40, y: h - 120 * (i + 1)), withAttributes: [.font: NSFont.systemFont(ofSize: 56), .foregroundColor: NSColor.black]) }
        NSGraphicsContext.current = nil
        return r.representation(using: .png, properties: [:])!
    }
    let shot = page(["Quarterly invoice 4471", "Due on Thursday"]), read = PictureText.read(shot)
    check("reads a picture's text, line by line", read, "Quarterly invoice 4471\nDue on Thursday")
    yes("a picture without text, or not a picture", PictureText.read(page([])).isEmpty && PictureText.read(Data("junk".utf8)).isEmpty)
    check("languages Vision can read, in the user's order", PictureText.usable(["fr-CA", "en-GB", "xx-XX", "en-AU", "de-DE"], among: ["en-US", "fr-FR", "de-DE"]).joined(separator: ","), "fr-FR,en-US,de-DE")

    let f = dir.appendingPathComponent("words.db"); var o: History? = History(file: f)
    o!.add(Clip(text: "an invoice in words")); o!.add(Clip(image: shot)!); o!.add(Clip(image: page([]))!)
    let blank = o!.clip(at: 0)!.id, id = o!.clip(at: 1)!.id
    yes("not found before it is read", o!.search("quarterly").isEmpty && o!.clip(id: id)!.words == nil)
    check("unread pictures, newest first", "\(o!.unread(9))", "\([blank, id])")
    o!.setWords(id, read); o!.setWords(blank, "")
    let hit = o!.search("thursday QUARTERLY")
    yes("found by its words", hit.count == 1 && hit[0].id == id && hit[0].kind == .image && o!.search("invoice").count == 2 && o!.search("4471 zzz").isEmpty)
    check("named by its first line", "\(hit[0].title) | \(o!.clip(id: blank)!.title)", "Picture: Quarterly invoice 4471 | Picture 900 × 60")
    yes("nothing is read twice", o!.unread(9).isEmpty && o!.clip(id: blank)!.words == "")
    o = nil; o = History(file: f)
    yes("words are saved with the history", o!.search("quarterly").first?.id == id && o!.clip(id: id)!.words == read && o!.clip(id: id)!.image == shot && o!.unread(9).isEmpty)
    let again = Clip(image: shot)!; o!.add(again); yes("copying it again keeps its words", o!.count == 3 && o!.clip(at: 0)!.words == read)
    let wt = Watcher(pb, front: "word") { _ in .word }
    wt.place(Clip(text: o!.clip(id: id)!.words!), plain: true); check("its text goes out as plain text", pb.string(forType: .string) ?? "", read)
}
// A 0.1.2 history opens in later versions
do {
    let f = dir.appendingPathComponent("v13.db"); var db: OpaquePointer?
    sqlite3_open(f.path, &db)
    sqlite3_exec(db, "CREATE TABLE clips(id INTEGER PRIMARY KEY AUTOINCREMENT, ord INTEGER NOT NULL, at REAL, text TEXT NOT NULL, html BLOB, rtf BLOB); CREATE UNIQUE INDEX clips_ord ON clips(ord); INSERT INTO clips(ord, at, text) VALUES (1, 5, 'old'), (2, 6, 'newer')", nil, nil, nil)
    sqlite3_close(db)
    let o = History(file: f); o.add(Clip(text: "z"))
    yes("0.1.2 history carried over", o.search("").map(\.text) == ["z", "newer", "old"] && o.clip(at: 2)!.kind == .text && o.clip(at: 2)!.date == Date(timeIntervalSince1970: 5))
    yes("and gains what later versions add", o.clip(at: 2)!.words == nil && o.search("old").count == 1 && o.unread(9).isEmpty)
    sqlite3_open(f.path, &db)
    yes("0.1.2 can still write to it", sqlite3_exec(db, "INSERT INTO clips(ord, at, text, html, rtf) VALUES (9, 1, 'q', NULL, NULL)", nil, nil, nil) == SQLITE_OK); sqlite3_close(db)
}

// Snippets: pinned copies with a name
do {
    let f = dir.appendingPathComponent("snip.db")
    var s: History? = History(file: f)
    func names(_ q: String = "") -> String { s!.search(q).map { $0.name ?? "-" }.joined(separator: ",") }
    for t in ["one", "two", "three"] { s!.add(Clip(text: t, html: Data("<b>\(t)</b>".utf8))) }
    let sig = s!.addSnippet(name: " Sign-off ", text: "Best,\n\n- **Sam**\n- Acme")!
    check("a new snippet is pinned, named and in front", "\(names()) \(s!.search("")[0].pinned) \(s!.pinned)", "Sign-off,-,-,- true 1")
    check("found by name, by words, and by both", "\(s!.search("sign-OFF").count)\(s!.search("acme").count)\(s!.search("sign acme").count)\(s!.search("zzz").count)", "1110")
    yes("the plain list finds it by name too", s!.search("sign", pinsFirst: false).map(\.name) == ["Sign-off"])
    yes("nothing to add without text", s!.addSnippet(name: "empty", text: "") == nil)
    let two = s!.search("two")[0].id
    s!.rename(two, "Second"); yes("naming a copy pins it and keeps its formatting", s!.clip(id: two)!.pinned && s!.clip(id: two)!.html != nil && names() == "Sign-off,Second,-,-")
    s!.setText(two, "two, reworded"); let c2 = s!.clip(id: two)!
    check("rewording keeps the name and drops the old formatting", "\(c2.text) \(c2.name ?? "-") \(c2.html == nil)", "two, reworded Second true")
    check("title is the name", "\(c2.title)|\(c2.firstLine(40))", "Second|two, reworded")
    s!.options.limit = 1; check("the limit spares snippets", names(), "Sign-off,Second,-"); s!.options.limit = 0
    for i in 0..<5 { s!.add(Clip(text: "later \(i)")) }
    s!.clear(); check("clearing spares snippets", "\(names()) \(s!.count)", "Sign-off,Second 2")
    s = nil; s = History(file: f)
    check("still there after reopening", "\(names()) \(s!.clip(id: sig)!.text.hasPrefix("Best,")) \(s!.search("")[0].pinned)", "Sign-off,Second true true")
    s!.rename(two, ""); yes("an empty name takes the name off, not the pin", s!.clip(id: two)!.name == nil && s!.clip(id: two)!.pinned)
    s!.pin(sig, false); yes("unpinned, it keeps its name but the limit applies again", s!.clip(id: sig)!.name == "Sign-off" && !s!.clip(id: sig)!.pinned)
    s!.rename(sig, "Sign-off")
    // Pasting one goes through the same rules as any copy.
    let ws = Watcher(pb, front: "word") { ["word": .word, "mail": .rich][$0 ?? ""] ?? .original }
    ws.place(s!.clip(id: sig)!); yes("pastes into word as a real list", ws.converted && pb.string(forType: .rtf)!.contains("\\ls1"))
    ws.activated("mail"); yes("and into mail as rich text", ws.clip.current == .rich && pb.string(forType: .html)!.contains("<li><strong>Sam</strong></li>"))
    ws.activated("terminal"); check("and untouched where there is no rule", pb.string(forType: .string)!, "Best,\n\n- **Sam**\n- Acme")
    s!.delete(sig); check("deleting is the way to remove one", names(), "-")
}
// A 0.1.5 history, from before snippets had names, keeps its pins
do {
    let f = dir.appendingPathComponent("v15.db"); var db: OpaquePointer?
    sqlite3_open(f.path, &db)
    sqlite3_exec(db, "CREATE TABLE clips(id INTEGER PRIMARY KEY AUTOINCREMENT, ord INTEGER NOT NULL, at REAL, text TEXT NOT NULL, html BLOB, rtf BLOB, kind INTEGER NOT NULL DEFAULT 0, app TEXT, pin INTEGER, thumb BLOB, data BLOB, page TEXT); CREATE UNIQUE INDEX clips_ord ON clips(ord); CREATE INDEX clips_pin ON clips(pin) WHERE pin IS NOT NULL; INSERT INTO clips(ord, at, text, pin) VALUES (1, 5, 'kept', 1), (2, 6, 'plain', NULL), (3, 7, 'also kept', 2)", nil, nil, nil)
    sqlite3_close(db)
    let o = History(file: f)
    check("0.1.5 pins carried over, unnamed", o.search("").map { "\($0.text):\($0.pinned):\($0.name ?? "-")" }.joined(separator: " "), "kept:true:- also kept:true:- plain:false:-")
    o.rename(o.search("")[0].id, "Old pin"); check("and can be named", o.search("old pin").map(\.text).joined(), "kept")
    sqlite3_open(f.path, &db)
    yes("0.1.5 can still write to it", sqlite3_exec(db, "INSERT INTO clips(ord, at, text, pin) VALUES (9, 1, 'q', 3)", nil, nil, nil) == SQLITE_OK); sqlite3_close(db)
}

// Speed with 100,000 copies
do {
    let f = dir.appendingPathComponent("big.db"), n = 100_000
    let big = History(file: f), filler = String(repeating: "lorem ipsum dolor ", count: 15)
    func ms(_ name: String, _ limit: Double, _ work: () -> Void) {
        let t = Date(); work(); let d = Date().timeIntervalSince(t) * 1000
        print(String(format: "  %@: %.1f ms", name, d)); yes("\(name) is quick", d < limit)
    }
    big.seed((0..<n).map { Clip(text: "Copy number \($0) " + filler) })
    check("holds 100,000", "\(big.count)", "\(n)")
    let html = Data(String(repeating: "<p>hello <b>world</b></p>", count: 400).utf8)
    ms("new copy", 60) { big.add(Clip(text: "newest", html: html)) }
    ms("menu", 30) { _ = big.recent(10) }
    ms("middle item", 60) { _ = big.clip(at: n / 2) }
    ms("oldest item", 30) { _ = big.clip(at: n) }
    ms("search, one match", 400) { if big.search("number 99999").count != 1 { failed += 1 } }
    ms("search, none", 400) { _ = big.search("nowhere") }
    ms("open", 200) { _ = History(file: f).count }
    print("  size: \(big.bytes! / 1_000_000) MB")
}
try? FileManager.default.removeItem(at: dir)

// History and conversion together
var copies = 0
w.onCopy = { copies += 1 }
w.activated("word"); copies = 0; w.place(Clip(text: "- a\n- b")); check("old copy converted for word", now(), "word")
w.activated("terminal"); check("old copy raw elsewhere", pb.string(forType: .string)!, "- a\n- b")
check("placing is not a new copy", "\(copies)", "0")
put([.string: "- z"]); w.activated("word"); check("real copy counted once", "\(copies)", "1")
w.forget("- z"); yes("forget empties clipboard", pb.string(forType: .string) == nil && !w.converted)
w.activated("slack"); w.activated("word"); yes("stays empty", pb.string(forType: .string) == nil)
// Pasting in order, and several copies as one
do {
    var s = PasteStack()
    s.add(1); yes("nothing waits before it is started", s.ids.isEmpty && !s.active)
    s.start(); for i in [3, 1, 2, 1] as [Int64] { s.add(i) }
    check("oldest first, each once", "\(s.ids)", "[3, 1, 2]")
    s.remove(3); check("then the next", "\(s.next!) \(s.active)", "1 true")
    s.remove(2); s.remove(9); check("one taken out of turn leaves the rest in order", "\(s.ids)", "[1]")
    s.add(7); s.remove(1); check("a copy made meanwhile joins the end", "\(s.next!)", "7")
    s.remove(7); yes("the last one ends it", !s.active && s.next == nil)
    s.add(8); yes("and nothing more is collected", s.ids.isEmpty)
    s.start(); s.add(4); s.stop(); yes("stopping empties it", s.ids.isEmpty && !s.active)

    let list = Clip(text: "- a\n- b\n"), steps = Clip(text: "1. c\n2. d"), words = Clip(text: "2 * 3")
    var pw = Clip(text: "hunter2"); pw.secret = true
    let file = Clip(files: [URL(fileURLWithPath: "/tmp/a.txt")])
    check("joined by a line break, in the order given", Clip.merged([steps, list, words])!.text, "1. c\n2. d\n- a\n- b\n2 * 3")
    yes("plain copies stay plain", Clip.merged([list, steps])!.html == nil)
    check("passwords and files are left out", Clip.merged([list, pw, file, words])!.text, "- a\n- b\n2 * 3")
    yes("nothing left, nothing made", Clip.merged([pw, file]) == nil && Clip.merged([]) == nil)
    let rich = Clip(text: "Title\nx", html: Data("<p><b>Title</b></p><ul><li>x</li></ul>".utf8))
    let office = Clip(text: "- kept as typed", html: Data("<html xmlns:o=\"urn:schemas-microsoft-com:office:office\"><p>- kept as typed</p></html>".utf8))
    check("each part keeps its own formatting", body(String(decoding: Clip.merged([rich, steps, words, office])!.html!, as: UTF8.self)),
          "<p><strong>Title</strong></p><ul><li>x</li></ul><ol><li>c</li><li>d</li></ol><p>2 * 3</p><p>- kept as typed</p>")
    check("and its plain text", Clip.merged([rich, steps])!.text, "Title\nx\n1. c\n2. d")

    w.activated("word"); w.place(Clip.merged([list, steps])!)
    yes("a block of Markdown copies becomes Word lists", now() == "word" && pb.string(forType: .rtf)!.contains("\\ls1") && pb.string(forType: .rtf)!.contains("\\ls2"))
    w.place(Clip.merged([rich, steps])!); yes("so does a block with rich parts", now() == "word" && pb.string(forType: .rtf)!.contains("\\ls2"))
    w.activated("terminal"); w.place(Clip.merged([list, steps])!); check("the block is left alone where there is no rule", pb.string(forType: .string)!, "- a\n- b\n1. c\n2. d")

    let h = History(file: nil); h.options.passwords = .once
    h.add(Clip(text: "first")); let first = h.latest!
    put([.string: "hunter2", .init("org.nspasteboard.ConcealedType"): ""]); h.record(pb); let secret = h.latest!
    h.add(Clip(text: "second", html: Data("<b>second</b>".utf8))); let second = h.latest!
    let shown = h.listed([second, 999, secret, first])
    check("listed in the order asked, without the missing", shown.map(\.title).joined(separator: ","), "second,Password,first")
    yes("with nothing of the password", shown[1].text.isEmpty && shown[0].html == nil)
}
pb.releaseGlobally()

// Clean-ups: tracking parameters
let strip = Cleanups.withoutTrackers
check("trackers go", strip("https://x.org/a?utm_source=news&id=7&fbclid=AbC#top"), "https://x.org/a?id=7#top")
check("only trackers", strip("https://x.org/a?utm_source=news&utm_medium=email&gclid=1"), "https://x.org/a")
check("only trackers, fragment kept", strip("https://x.org/?UTM_Campaign=a#part"), "https://x.org/#part")
check("order and encoding kept", strip("https://x.org/s?q=a%20b+c&utm_term=x&page=2&&e="), "https://x.org/s?q=a%20b+c&page=2&&e=")
for same in ["https://x.org/a?utm=1&utmost=2&my_utm_source=3&utm_=4", "https://x.org/a?ref=home&source=mail&si=abc&id=fbclid&next=utm_source",
             "https://x.org/a?gclid_backup=1&fbclidx=2&xgclid=3", "https://x.org/utm_source=a/fbclid?id=1", "https://x.org/a#section?utm_source=a",
             "https://x.org/a?redirect=https%3A%2F%2Fy.org%2F%3Futm_source%3Da", "ftp://x.org/a?utm_source=a", "mailto:a@b.c?utm_source=a", "utm_source=a&b=2", "https://x.org/a"] {
    check("left alone: \(same)", strip(same), same)
}
let links = Cleanups(trackers: true)
check("links in a sentence", links.apply("See https://x.org/a?utm_source=a&b=1, or (https://y.org/?fbclid=2). Then <https://z.org/p?gclid=3>!"),
      "See https://x.org/a?b=1, or (https://y.org/). Then <https://z.org/p>!")
check("markdown link", links.apply("[a](https://x.org/w_(b)?utm_source=a) and https://x.org/?b=(1)&utm_id=2"), "[a](https://x.org/w_(b)) and https://x.org/?b=(1)")
let fenced = "Run:\n```\ncurl \"https://x.org/a?utm_source=a\" “x”\u{A0}\n\n\n\n```\nand `https://x.org/?utm_source=b` or https://x.org/?utm_source=c"
check("code keeps its links", links.apply(fenced), fenced.replacingOccurrences(of: "?utm_source=c", with: ""))
check("unclosed code block is all code", links.apply("```\nhttps://x.org/?utm_source=a"), "```\nhttps://x.org/?utm_source=a")
check("tildes and longer fences", links.apply("~~~~\nhttps://x.org/?gclid=1\n~~~\nhttps://x.org/?gclid=2\n~~~~\nhttps://x.org/?gclid=3"), "~~~~\nhttps://x.org/?gclid=1\n~~~\nhttps://x.org/?gclid=2\n~~~~\nhttps://x.org/")

// Clean-ups: invisible characters
let unseen = Cleanups(invisibles: true)
check("zero-width and non-breaking", unseen.apply("a\u{200B}b\u{FEFF} c\u{A0}d\u{202F}e\u{2060}f\u{AD}g\u{200D}h"), "ab c d efgh")
for same in ["👩\u{200D}💻 and 👨\u{200D}👩\u{200D}👧", "می\u{200C}خواهم", "क्\u{200D}ष", "tab\there  two  spaces\n\nline", "em\u{2003}space and ideographic\u{3000}space"] {
    check("left alone: \(same)", unseen.apply(same), same)
}
check("code keeps them", unseen.apply("x\u{A0}y `a\u{A0}b` ``c\u{200B}`d``\n```\ne\u{A0}f\n```"), "x y `a\u{A0}b` ``c\u{200B}`d``\n```\ne\u{A0}f\n```")

// Clean-ups: quotes
check("straighten", Cleanups(quotes: .straight).apply("“It’s” ‘so’ „low“ «kept» 5′ 2″"), "\"It's\" 'so' \"low\" «kept» 5′ 2″")
check("curl", Cleanups(quotes: .curly).apply("\"It's\" a 'test' (\"x\") \"'nested'\" rock 'n' roll—\"dash\""), "“It’s” a ‘test’ (“x”) “‘nested’” rock ‘n’ roll—“dash”")
let codeQuotes = "Say \"hi\" with `print(\"hi\")`:\n```py\nprint(\"it's\")\n```\n“done”"
check("curl leaves code", Cleanups(quotes: .curly).apply(codeQuotes), "Say “hi” with `print(\"hi\")`:\n```py\nprint(\"it's\")\n```\n“done”")
check("straighten leaves code", Cleanups(quotes: .straight).apply("“a” `“b”`\n```\n‘c’\n```"), "\"a\" `“b”`\n```\n‘c’\n```")
check("already curly stays", Cleanups(quotes: .curly).apply("“It’s”"), "“It’s”")

// Clean-ups: blank space
let tidy = Cleanups(spacing: true)
check("trim and collapse", tidy.apply("\n\n  Hello  there \n\n\n \t\nNext\n\nLast  \n\n"), "Hello  there \n\nNext\n\nLast")
check("code block spacing kept", tidy.apply("a\n\n\n```\nx\n\n\n  y  \n```\n\n\n"), "a\n\n```\nx\n\n\n  y  \n```")
check("indented block keeps its shape", tidy.apply("\n    one\n    two\n"), "    one\n    two")
check("single line", tidy.apply("  one  "), "one")
check("only blank", tidy.apply(" \n\t\n"), "")
check("inner spaces and single blank lines stay", tidy.apply("a  b\n\n  c\nd"), "a  b\n\n  c\nd")
check("nothing asked, nothing done", Cleanups.none.apply(" “a”\u{A0}https://x.org/?utm_source=a\n\n\n"), " “a”\u{A0}https://x.org/?utm_source=a\n\n\n")
yes("standard is the two safe ones", Cleanups.standard == Cleanups(trackers: true, invisibles: true))

// Clean-ups on understood copies and on HTML
let every = Cleanups(trackers: true, invisibles: true, spacing: true, quotes: .curly)
// The readers already turn non-breaking spaces into ordinary ones, so code is checked with a zero-width space.
let rich = Markdown.parse("# \"Plan\"\u{200B}\n\nSee [the\u{A0}site](https://x.org/?utm_source=a&p=1) and `\"code\"\u{200B}x` then **\"bold\"** https://y.org/?fbclid=1\n\n- it's\n\n```\n\"q\" https://x.org/?utm_source=a\u{200B}\n```")
check("blocks", TextOut.markdown(every.apply(rich)), "# “Plan”\n\nSee [the site](https://x.org/?p=1) and `\"code\"\u{200B}x` then **“bold”** https://y.org/\n\n- it’s\n\n```\n\"q\" https://x.org/?utm_source=a\u{200B}\n```")
yes("blocks untouched without clean-ups", Cleanups.none.apply(rich) == rich)
check("table and quote", TextOut.markdown(every.apply(Markdown.parse("> \"a\"\n\n| \"h\" |\n|---|\n| x\u{A0}y |"))), "> “a”\n\n| “h” |\n| --- |\n| x y |")
let page = "<meta charset='utf-8'><p style=\"color:red\" title='a > b'>Tom&nbsp;&amp; \"Jerry\" &eacute;&#8203; <a class=x href=\"https://x.org/?utm_source=a&amp;p=1\">go&nbsp;now</a></p><!-- \"c\"&nbsp; --><pre>\"p\"&nbsp;https://x.org/?utm_source=a</pre><p><code>&nbsp;\"c\"</code> it's</p><style>p::before { content: \"x\" }</style>"
check("html", every.apply(html: page), "<meta charset='utf-8'><p style=\"color:red\" title='a > b'>Tom &amp; &#8220;Jerry&#8221; &eacute; <a class=x href=\"https://x.org/?p=1\">go now</a></p><!-- \"c\"&nbsp; --><pre>\"p\"&nbsp;https://x.org/?utm_source=a</pre><p><code>&nbsp;\"c\"</code> it&#8217;s</p><style>p::before { content: \"x\" }</style>")
check("html left alone when clean", every.apply(html: "<p>Caf&eacute; &copy; 2026 &amp; <b>on</b></p>"), "<p>Caf&eacute; &copy; 2026 &amp; <b>on</b></p>")
check("html links only", links.apply(html: "<a href='https://x.org/?gclid=1'>“x”&nbsp;https://x.org/?a=1&amp;gclid=2</a>"), "<a href='https://x.org/'>&#8220;x&#8221;&#160;https://x.org/?a=1</a>")

// Clean-ups on the clipboard
let cpb = NSPasteboard(name: .init("dweckpaste.check.clean"))
func cput(_ d: [NSPasteboard.PasteboardType: String]) { cpb.clearContents(); for (k, v) in d { cpb.setString(v, forType: k) } }
func ctext() -> String { cpb.string(forType: .string) ?? "nil" }
var tidyWith = Cleanups.standard
let cw = Watcher(cpb, front: "chat") { ["word": .word, "notes": .markdown][$0 ?? ""] ?? .original }
cw.cleanups = { _, origin in origin == "passwords" ? .none : tidyWith }
let dirty = "See\u{A0}https://x.org/?utm_source=a\u{200B}"
cput([.string: dirty]); cw.activated("terminal"); check("tidied for an app without a rule", ctext(), "See https://x.org/"); yes("counts as changed", cw.converted && cw.clip.current == .original)
cw.activated("chat"); check("exact again where it was copied", ctext(), dirty); yes("and not marked as changed", !cw.converted)
cw.activated("terminal"); cw.restoreNow(); check("restore gives the copy back", ctext(), dirty)
cput([.string: "Nothing to do"]); let before = cpb.changeCount; cw.activated("terminal"); cw.activated("mail"); yes("clean copy is not rewritten", cpb.changeCount == before && !cw.converted)
cput([.string: "- one\u{A0}“a”\n- https://x.org/?fbclid=1"]); cw.activated("notes"); check("tidied before converting", ctext(), "- one “a”\n- https://x.org/")
tidyWith = Cleanups(quotes: .straight); cw.activated("terminal"); check("each app gets its own clean-ups", ctext(), "- one\u{A0}\"a\"\n- https://x.org/?fbclid=1")
tidyWith = .none; cw.activated("mail"); check("none asked, exact copy", ctext(), "- one\u{A0}“a”\n- https://x.org/?fbclid=1"); tidyWith = .standard
cput([.string: "a\u{A0}b", .html: "<p>a&nbsp;<b>b</b></p>", .rtf: "{\\rtf1 a b}"]); cw.activated("terminal")
yes("rich copy keeps its formatting", ctext() == "a b" && cpb.string(forType: .html) == "<p>a <b>b</b></p>" && cpb.string(forType: .rtf) == "{\\rtf1 a b}")
cput([.string: "pw\u{A0}1\u{200B}", .init("org.nspasteboard.ConcealedType"): ""]); cw.activated("mail"); yes("password untouched", ctext() == "pw\u{A0}1\u{200B}" && !cw.converted)
cw.activated("passwords"); cput([.string: "pw\u{A0}2"]); cw.noticeCopy(); cw.activated("terminal"); check("password app's copy untouched", ctext(), "pw\u{A0}2")
cw.activated("chat"); cput([.string: "x\u{A0}y", .html: "<html xmlns:o=\"urn:schemas-microsoft-com:office:office\"><p>x&nbsp;y</p>"]); cw.activated("terminal"); check("office copy untouched", ctext(), "x\u{A0}y")
cput([.string: "/tmp/a\u{A0}b", .fileURL: "file:///tmp/a%C2%A0b"]); cw.activated("mail"); check("file untouched", ctext(), "/tmp/a\u{A0}b")
cput([.string: "https://x.org/?utm_source=a", .png: "not really a picture"]); cw.activated("terminal"); check("picture untouched", ctext(), "https://x.org/?utm_source=a")
var kept = Clip(text: "old\u{A0}copy https://x.org/?gclid=1"); kept.app = "chat"
cw.place(kept); check("remembered copy tidied as it is pasted", ctext(), "old copy https://x.org/"); check("the remembered copy itself is as copied", kept.text, "old\u{A0}copy https://x.org/?gclid=1")
cw.place(kept, plain: true); check("plain paste is exact", ctext(), kept.text)
var pw = Clip(text: "pw\u{A0}3"); pw.secret = true; cw.place(pw); check("remembered password untouched", ctext(), "pw\u{A0}3")
kept.app = "passwords"; cw.place(kept); check("so is anything from a password app", ctext(), kept.text)
let ch = History(file: nil); cw.activated("chat"); cput([.string: dirty]); cw.noticeCopy(); ch.record(cpb); cw.activated("terminal")
yes("history keeps what was copied, and skips the tidied version", ctext() != dirty && !ch.record(cpb) && ch.recent(9).map(\.text) == [dirty])
cpb.releaseGlobally()

// Editing an item
ch.add(Clip(text: "- a\n- b", html: Data("<ul><li>a</li><li>b</li></ul>".utf8), rtf: Data("{\\rtf1}".utf8))); let edited = ch.latest!
yes("unchanged text keeps its formatting", ch.setText(edited, "- a\n- b") && ch.clip(id: edited)?.html != nil)
yes("edited text replaces it, without the old formatting", ch.setText(edited, "- a\n- c") && ch.clip(id: edited)?.text == "- a\n- c" && ch.clip(id: edited)?.html == nil && ch.clip(id: edited)?.rtf == nil)
yes("stays where it was", ch.recent(9).map(\.text) == ["- a\n- c", dirty] && ch.search("c").first?.id == edited)
yes("blank edit refused", !ch.setText(edited, "") && ch.clip(id: edited)?.text == "- a\n- c")
ch.add(Clip(files: [URL(fileURLWithPath: "/tmp/a.txt")])); yes("files can't be edited", !ch.setText(ch.latest!, "x") && ch.clip(id: ch.latest!)?.text == "/tmp/a.txt")
ch.options.passwords = .once; cput([.string: "pw", .init("org.nspasteboard.ConcealedType"): ""]); ch.record(cpb)
yes("passwords can't be edited", ch.isSecret(ch.latest) && !ch.setText(ch.latest!, "x") && ch.clip(id: ch.latest!)?.text == "pw")
cpb.releaseGlobally()

// Updates
func ver(_ s: String) -> Version { Version(s)! }
yes("versions compare by number", ver("0.10.0") > ver("0.9.9") && ver("1.0.0") > ver("0.99.99") && ver("0.2.1") > ver("0.2.0") && ver("0.1.7") < ver("0.2.0"))
yes("the same version isn't newer", !(ver("0.2.0") > ver("0.2.0")) && ver("v0.2.0") == ver("0.2.0") && ver("0.02.0") == ver("0.2.0"))
check("a version reads back", "\(ver("v1.20.3"))", "1.20.3")
yes("anything else isn't a version", ["", "1", "1.2", "1.2.3.4", "1..3", "1.2.x", "1.2.3-beta", "-1.2.3", "1.2.3 ", "٠.١.٢", "0.1.99999999999999999999"].allSatisfy { Version($0) == nil })
func release(_ tag: String, _ url: String, name: String = "DweckPaste.dmg", extra: String = "") -> Update? {
    Update.read(Data("{\"tag_name\":\"\(tag)\",\(extra)\"assets\":[{\"name\":\"notes.txt\",\"browser_download_url\":\"https://github.com/o/r/releases/download/\(tag)/notes.txt\"},{\"name\":\"\(name)\",\"browser_download_url\":\"\(url)\"}]}".utf8), repo: "o/r")
}
let dmgURL = "https://github.com/o/r/releases/download/v0.2.0/DweckPaste.dmg"
yes("a release is read", release("v0.2.0", dmgURL).map { $0.version == ver("0.2.0") && $0.dmg.absoluteString == dmgURL } == true)
yes("only from this repository's own release, over https", [
    "http://github.com/o/r/releases/download/v0.2.0/DweckPaste.dmg", "https://example.com/o/r/releases/download/v0.2.0/DweckPaste.dmg",
    "https://github.com/x/r/releases/download/v0.2.0/DweckPaste.dmg", "https://github.com/o/r/releases/download/v0.1.0/DweckPaste.dmg",
    "https://github.com.example.com/o/r/releases/download/v0.2.0/DweckPaste.dmg", "https://a@github.com/o/r/releases/download/v0.2.0/DweckPaste.dmg",
    "https://github.com/o/r/releases/download/v0.2.0/../../../../x/DweckPaste.dmg",
].allSatisfy { release("v0.2.0", $0) == nil })
yes("not without the installer, a real version, or while unfinished", release("v0.2.0", dmgURL, name: "Other.dmg") == nil && release("nightly", "https://github.com/o/r/releases/download/nightly/DweckPaste.dmg") == nil
    && release("v0.2.0", dmgURL, extra: "\"prerelease\":true,") == nil && release("v0.2.0", dmgURL, extra: "\"draft\":true,") == nil && Update.read(Data("[]".utf8), repo: "o/r") == nil)
yes("a download stays with GitHub", Update.mayFollow(URL(string: "https://release-assets.githubusercontent.com/x")!) && Update.mayFollow(URL(string: "https://github.com/x")!)
    && !Update.mayFollow(URL(string: "http://github.com/x")!) && !Update.mayFollow(URL(string: "https://githubusercontent.com.evil.org/x")!) && !Update.mayFollow(URL(string: "https://evilgithub.com/x")!))

// Never hang or crash on broken input
for s in ["<", "<a", "<p", "&", "&#99999999;", "</p>", "<ul>", "<li><li>", "<!--", "<script>", "**", "[", "[a](", "```", "|", "|\n|-|", "- ", ">", "\\", "*a **b*", "<b>x</i>"] {
    _ = HTML.parse(s); _ = Markdown.parse(s); passed += 1
}
let big = String(repeating: "- item **bold** with [link](https://a.b) and `code`\n  - nested *x*\n", count: 3000)
var t0 = Date(); let bb = Markdown.parse(big); _ = Converter.write(bb, as: .rich, look: Look())
let mdTime = Date().timeIntervalSince(t0)
t0 = Date(); _ = HTML.parse(HTMLOut.render(bb)); let htTime = Date().timeIntervalSince(t0)
print(String(format: "6,000 bullets: markdown %.2fs, html %.2fs", mdTime, htTime))

print("\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
