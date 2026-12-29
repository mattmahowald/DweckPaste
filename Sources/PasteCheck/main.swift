import AppKit
import PasteCore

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
h.options.ignoreSensitive = false; h.options.allowBlank = true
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
check("1.1 history carried over", up!.clips.map(\.text).joined(separator: ","), "new,mid,old")
yes("with formatting, old file gone", up!.clip(at: 0)!.html == Data("<i>n</i>".utf8) && !FileManager.default.fileExists(atPath: f2old.path))
up = nil; check("still there next time", "\(History(file: f2).count)", "3")
try! Data("not a database, just some text that is long enough to be read".utf8).write(to: f2)
up = History(file: f2); up!.add(Clip(text: "ok")); up = nil
yes("damaged file set aside", History(file: f2).count == 1 && FileManager.default.fileExists(atPath: f2.path + ".damaged"))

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
pb.releaseGlobally()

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
