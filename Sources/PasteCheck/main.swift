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
let pb = NSPasteboard.withUniqueName()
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

put([.string: "- auto"])
yes("converted output is marked for other clipboard managers", clip.apply(.word)
    && pb.types?.contains(.init("org.nspasteboard.AutoGeneratedType")) == true
    && pb.types?.contains(.init("local.dweckpaste.converted")) == false)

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

// Deletion, consumption, expiry and clearing all refer to the same clipboard generation.
do {
    let history = History(file: nil)
    history.options.passwords = .once
    let watcher = Watcher(pb, front: "source", history: history, rule: rulesFor)
    func secret(_ t: String) -> Int64 {
        put([.string: t, .init("org.nspasteboard.ConcealedType"): ""])
        watcher.noticeCopy()
        return watcher.current!
    }
    let removed = secret("deleted")
    history.delete(removed)
    yes("deleting current password clears board", pb.string(forType: .string) == nil)
    let used = secret("once")
    let ticket = watcher.generation
    yes("one dispatch consumes password", watcher.consumeSecret() && history.clip(id: used) == nil)
    yes("a second dispatch is blocked before wipe", !watcher.canPaste(ticket) && pb.string(forType: .string) == "once")
    put([.string: "replacement"])
    watcher.forget(ifUnchangedSince: ticket)
    yes("new copy cancels dispatch and survives wipe", !watcher.canPaste(ticket) && pb.string(forType: .string) == "replacement")
    _ = secret("expired"); put([.string: "fresh"])
    _ = history.expireSecrets(olderThan: -1)
    yes("expiry leaves newer copy alone", pb.string(forType: .string) == "fresh")
    watcher.noticeCopy()
    let pinned = watcher.current!
    history.pin(pinned, true)
    put([.string: "older"]); watcher.noticeCopy(); let older = watcher.current!
    put([.string: "latest"]); watcher.noticeCopy()
    watcher.place(history.clip(id: older)!)
    yes("clear removes older recalled copy", watcher.clearHistory(pinnedToo: false) && pb.string(forType: .string) == nil)
    watcher.place(history.clip(id: pinned)!)
    yes("clear preserves current pin", watcher.clearHistory(pinnedToo: false) && pb.string(forType: .string) == "fresh")
    watcher.shouldRecord = { false }
    watcher.cleanups = { _ in .standard }
    put([.string: "https://example.org/?utm_source=skipped"])
    watcher.activated("other")
    yes("clear preserves skipped copy", watcher.clearHistory(pinnedToo: true) && pb.string(forType: .string) == "https://example.org/" && watcher.converted)
}

do {
    put([.string: "initial**copy**"])
    let watcher = Watcher(pb, front: "com.apple.Passwords", rule: rulesFor)
    watcher.activated("word")
    yes("copy present when launching in Passwords is protected", pb.string(forType: .string) == "initial**copy**")
}

// A later writer must win even when a pasteboard provider changes the copy mid-read.
do {
    final class Writer: NSObject, NSPasteboardItemDataProvider {
        func pasteboard(_ board: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            put([.string: "newer"])
            item.setString("data", forType: type)
        }
    }
    let provider = Writer(), item = NSPasteboardItem()
    item.setString("- old", forType: .string)
    item.setDataProvider(provider, forTypes: [.init("check.lazy")])
    let watcher = Watcher(pb, front: "source", rule: rulesFor)
    var notices = 0
    watcher.onCopy = { notices += 1 }
    pb.clearContents(); pb.writeObjects([item]); watcher.activated("word")
    yes("new copy during formatting wins", pb.string(forType: .string) == "newer")
    watcher.noticeCopy()
    yes("new copy is noticed on the next poll", notices == 2)
    withExtendedLifetime(provider) {}
}
for source in ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint"] {
    let watcher = Watcher(pb, front: source, rule: rulesFor)
    watcher.cleanups = { _ in .standard }
    let raw = "k**ab**7\u{a0}x"
    put([.string: raw]); watcher.activated("word")
    yes("protected source \(source)", !watcher.convertNow(.rich) && pb.string(forType: .string) == raw)
    var saved = Clip(text: raw); saved.app = source; watcher.place(saved)
    yes("protected recall \(source)", pb.string(forType: .string) == raw)
}
for type in ["PasswordPboardType", "org.nspasteboard.ConcealedType", "com.agilebits.onepassword"] {
    let watcher = Watcher(pb, front: "source", rule: rulesFor)
    let raw = "k**ab**7"
    put([.string: raw, .init(type): ""]); watcher.activated("word")
    yes("protected marker \(type)", !watcher.convertNow(.rich) && pb.string(forType: .string) == raw)
    let saved = History(file: nil); saved.options.passwords = .always
    put([.string: raw, .init(type): ""]); saved.record(pb)
    watcher.place(saved.clip(id: saved.latest!)!)
    yes("protected opt-in recall \(type)", pb.string(forType: .string) == raw)
}

// History
let hf = FileManager.default.temporaryDirectory.appendingPathComponent("dweck-\(getpid())/history.db")
extension History {
    var clips: [Clip] {
        search("", limit: count + 1, pinsFirst: false).filter { !$0.secret }.compactMap { clip(id: $0.id) }
    }
}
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
h.used(h.clips[2].id); check("no move by default", texts(), "c,b,a")
h.options.moveUsedToTop = true; h.used(h.clips[2].id); yes("used moves to top", texts() == "a,c,b" && h.lastUsed == h.clips[0].id)
h.options.moveUsedToTop = false; h.used(h.clips[1].id); h.add(Clip(text: "n"))
yes("keeps the selected ID after a new copy", h.lastUsed == h.clips[2].id)
h.delete(h.clips[3].id); yes("delete last keeps selection", h.lastUsed == h.clips.last?.id)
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
h.clear(); yes("clear", h.clips.isEmpty && h.lastUsed == nil); h.delete(999)
check("title", Clip(text: "\n  " + String(repeating: "y", count: 50) + "\nz").title, String(repeating: "y", count: 40) + "…")

// Formatting, search, upgrade, damage
h.add(Clip(text: "50% off_now \\ Zoë\nline", html: Data("<b>x</b>".utf8), rtf: Data("{\\rtf1}".utf8)))
h.add(Clip(text: "other line")); h.add(Clip(text: "it's \"quoted\"; DROP TABLE clips"))
yes("formatting round trip", h.clips[2].html == Data("<b>x</b>".utf8) && h.clips[2].rtf != nil)
func found(_ q: String) -> Int { h.search(q).count }
check("search", [found("LINE"), found("line off"), found("50%"), found("%"), found("_"), found("\\"), found("Zoë"), found("quoted\";"), found("zzz"), found("")].map(String.init).joined(separator: ","), "2,1,1,1,1,1,1,1,0,3")
let dir = hf.deletingLastPathComponent(), f2 = dir.appendingPathComponent("up/history.db"), f2old = dir.appendingPathComponent("up/history.plist")
try! FileManager.default.createDirectory(at: dir.appendingPathComponent("up"), withIntermediateDirectories: true)
try! PropertyListSerialization.data(fromPropertyList: [["text": "new", "html": Data("<i>n</i>".utf8)], ["text": "mid"], ["text": "old"]] as [[String: Any]], format: .binary, options: 0).write(to: f2old)
var up: History? = History(file: f2)
check("0.1.0 history carried over", up!.clips.map(\.text).joined(separator: ","), "new,mid,old")
yes("with formatting, old file gone", up!.clips[0].html == Data("<i>n</i>".utf8) && !FileManager.default.fileExists(atPath: f2old.path))
up = nil; check("still there next time", "\(History(file: f2).count)", "3")
try! Data("not a database, just some text that is long enough to be read".utf8).write(to: f2)
up = History(file: f2); up!.add(Clip(text: "ok")); up = nil
yes("damaged file set aside", History(file: f2).count == 1 && FileManager.default.fileExists(atPath: f2.path + ".damaged"))

try! Data("a second damaged file with different contents".utf8).write(to: f2)
_ = History(file: f2)
let recoveries = try! FileManager.default.contentsOfDirectory(at: f2.deletingLastPathComponent(), includingPropertiesForKeys: nil)
yes("a second recovery preserves both files", recoveries.filter { $0.pathExtension == "damaged" }.count == 2)

// A busy file must never be moved aside, or keep accepting copies after saving is disabled.
do {
    let file = dir.appendingPathComponent("locked.db")
    let live = History(file: file)
    live.add(Clip(text: "before"))
    let damaged = file.appendingPathExtension("damaged")
    try! Data("previous recovery".utf8).write(to: damaged)
    var db: OpaquePointer?
    precondition(sqlite3_open(file.path, &db) == SQLITE_OK)
    func sql(_ statement: String) { precondition(sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK) }
    sql("BEGIN EXCLUSIVE")
    live.options.save = false
    sql("ROLLBACK")
    yes("saving off switches to memory even during a lock", live.add(Clip(text: "after off")) && live.bytes == nil)
    check("no disk writes after disabling saving", History(file: file).search("").map(\.text).joined(), "before")
    sql("BEGIN EXCLUSIVE")
    let blocked = History(file: file)
    sql("ROLLBACK")
    yes("busy history does not replace the file", blocked.bytes == nil && History(file: file).clips.first?.text == "before")
    yes("busy history preserves earlier recovery files", (try? String(contentsOf: damaged)) == "previous recovery")
    sqlite3_close(db)
    let disk = History(file: file)
    disk.add(Clip(text: "before"))
    precondition(sqlite3_open(file.path, &db) == SQLITE_OK)
    let firstID = disk.latest!
    disk.add(Clip(text: "second"))
    disk.options.moveUsedToTop = true
    sql("BEGIN IMMEDIATE")
    yes("failed raise leaves order and selection intact", !disk.used(firstID) && disk.lastUsed == nil && disk.search("").first?.text == "second")
    yes("blocked saving and opening are reported", live.storageWarning != nil && blocked.storageWarning != nil)
    yes("a failed clear reports failure and retains copies", !disk.clear() && disk.count > 0)
    yes("a locked duplicate cannot claim success", !disk.add(Clip(text: "before", html: Data("changed".utf8))))
    sql("ROLLBACK")
    yes("retrying the raise succeeds", disk.used(firstID) && disk.lastUsed == firstID && disk.search("").first?.text == "before")
    yes("editing a missing snippet fails", !disk.rename(9876, "Lost"))
    yes("retrying clear succeeds", disk.clear() && disk.count == 0)
    sqlite3_close(db)
}

// Stacks: photos copied together
do {
    func png(_ w: Int) -> Data {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return r.representation(using: .png, properties: [:])!
    }
    func write(_ d: [Data], _ t: NSPasteboard.PasteboardType = .png) { pb.clearContents(); pb.writeObjects(d.map { let i = NSPasteboardItem(); i.setData($0, forType: t); return i }) }
    let f = dir.appendingPathComponent("stacks.db"), a = png(30), b = png(31), c = png(32)
    var h: History? = History(file: f)
    func extras() -> Int32 {
        var db: OpaquePointer?, s: OpaquePointer?; sqlite3_open(f.path, &db); defer { sqlite3_finalize(s); sqlite3_close(db) }
        sqlite3_prepare_v2(db, "SELECT count(*) FROM pictures", -1, &s, nil); sqlite3_step(s); return sqlite3_column_int(s, 0)
    }
    h!.add(Clip(text: "older"))
    write([a, b, c]); yes("photos copied together are one card", h!.record(pb, app: "com.apple.Preview") && h!.count == 2)
    let id = h!.latest!
    check("the card knows how many", "\(h!.clips[0].kind) \(h!.clips[0].text) \(h!.clips[0].photos)", "image 3 pictures 3")
    yes("the list doesn't load them", h!.search("")[0].images.isEmpty && h!.search("")[0].photos == 3)
    h = nil; h = History(file: f)
    yes("all kept, in order, after reopening", h!.clip(id: id)?.images == [a, b, c])
    yes("each can be looked at alone", h!.picture(id, 0) == a && h!.picture(id, 2) == c && h!.picture(id, 3) == nil && h!.thumb(id, 1) != nil && h!.thumb(id, 1) != h!.thumb(id, 2))
    write([a, b, c]); h!.record(pb, app: "com.apple.Preview"); yes("the same stack isn't kept twice", h!.count == 2)
    write([a, c, b]); h!.record(pb); yes("another order is another stack", h!.count == 3); h!.delete(h!.latest!)
    write([a]); h!.record(pb); yes("one of its photos alone is its own card", h!.count == 3 && h!.clips[0].photos == 1); h!.delete(h!.latest!)
    write([a, Data("junk".utf8), b]); h!.record(pb); yes("a broken photo is left out", h!.clips[0].photos == 2)
    check("deleting a stack takes its photos too", "\(extras()) \(h!.delete(h!.latest!)) \(extras())", "3 true 2")
    let w = Watcher(pb, front: "x", history: h) { _ in .word }
    yes("a stack pastes every photo in order", w.place(h!.clip(id: id)!) && pb.pasteboardItems?.compactMap { $0.data(forType: .png) } == [a, b, c] && w.current == id)

    h!.add(Clip(text: "newer")); h!.add(Clip(text: "newest")); h!.setWords(id, "sign")
    let ids = h!.separate(id)
    check("expanding puts the photos where the stack was", h!.clips.map(\.text).joined(separator: ","), "newest,newer,Picture 30 × 20,Picture 31 × 20,Picture 32 × 20,older")
    yes("nothing is lost or left behind", ids?.compactMap { h!.clip(id: $0)?.image } == [a, b, c] && extras() == 0 && h!.count == 6 && h!.clip(id: id) == nil && w.current == nil)
    yes("they remember the app and are read again", h!.clip(id: ids![1])?.app == "com.apple.Preview" && h!.unread(9).count == 3)
    yes("a single picture or text can't be expanded", h!.separate(ids![0]) == nil && h!.separate(h!.clips[0].id) == nil && h!.count == 6)
    h!.add(Clip(text: "after")); yes("new copies still go on top", h!.clips[0].text == "after")

    let s = History(file: nil); s.add(Clip(text: "pin one")); s.pin(s.latest!, true)
    s.add(Clip(images: [a, b])!); s.rename(s.latest!, "Logos"); let named = s.latest!; s.add(Clip(text: "pin two")); s.pin(s.latest!, true)
    _ = s.separate(named)
    check("a pinned, named stack keeps its place and name", s.search("").map { $0.name ?? $0.text }.joined(separator: ","), "pin one,Logos 1,Logos 2,pin two")
    let photos = ["a.jpg", "b.HEIC", "c.png"].map { URL(fileURLWithPath: "/x/" + $0) }
    s.add(Clip(files: photos)); yes("several photo files are a stack", s.clip(id: s.latest!)!.photos == 3)
    yes("other files aren't", !Clip(files: photos + [URL(fileURLWithPath: "/x/d.pdf")]).isStack && !Clip(files: [photos[0]]).isStack)
    yes("and expand to a card for each file", s.separate(s.latest!)?.compactMap { s.clip(id: $0)?.files.first } == photos)

    var db: OpaquePointer?
    h!.add(Clip(images: [b, c])!); let stuck = h!.latest!, n = h!.count
    sqlite3_open(f.path, &db); sqlite3_exec(db, "CREATE TRIGGER refuse BEFORE UPDATE OF name ON clips BEGIN SELECT RAISE(ABORT, 'no'); END", nil, nil, nil)
    yes("a failed expansion changes nothing", h!.separate(stuck) == nil && h!.count == n && h!.clip(id: stuck)?.images == [b, c])
    sqlite3_exec(db, "DROP TRIGGER refuse; CREATE TRIGGER refuse BEFORE INSERT ON pictures BEGIN SELECT RAISE(ABORT, 'no'); END", nil, nil, nil)
    yes("a stack is saved whole or not at all", !h!.add(Clip(images: [c, a])!) && h!.count == n && h!.search("").count == n)
    sqlite3_exec(db, "DROP TRIGGER refuse", nil, nil, nil); sqlite3_close(db)
    yes("clearing removes every photo", h!.clear(pinnedToo: true) && extras() == 0)
}

// Dictation apps lend the clipboard their words for one paste, and take it back once anyone has read them
do {
    final class Lender: NSObject, NSPasteboardItemDataProvider {
        var asked = 0
        func pasteboard(_ p: NSPasteboard?, item: NSPasteboardItem, provideDataForType t: NSPasteboard.PasteboardType) { asked += 1; item.setString("spoken words", forType: t) }
    }
    func lend(_ marks: [String]) -> Lender {
        let l = Lender(), i = NSPasteboardItem()
        i.setDataProvider(l, forTypes: [.string, .html])
        for m in marks { i.setData(Data(), forType: .init(m)) }
        pb.clearContents(); pb.writeObjects([i]); return l
    }
    let auto = "org.nspasteboard.AutoGeneratedType", brief = "org.nspasteboard.TransientType", hidden = "org.nspasteboard.ConcealedType"
    for policy in [HistoryOptions.Passwords.once, .always] {
        let h = History(file: nil); h.options.passwords = policy
        let w = Watcher(pb, front: "notes", history: h) { _ in .word }
        put([.string: "mine"]); w.noticeCopy(); let mine = h.count
        let l = lend([brief, hidden, auto])
        w.noticeCopy(); w.activated("word"); w.activated("notes")
        yes("lent words are neither read nor kept", l.asked == 0 && h.count == mine && h.search("").count == 1 && w.current == nil && !w.converted)
        check("and are there for the app they're meant for", pb.string(forType: .string) ?? "nil", "spoken words")
        put([.string: "mine"]); w.noticeCopy(); yes("the clipboard put back is the same copy as before", h.count == mine && w.current != nil)
    }
}

// Photos inside text
do {
    func png(_ w: Int, _ h: Int = 60) -> Data {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
    }
    func picture(_ d: Data) -> NSAttributedString { let f = FileWrapper(regularFileWithContents: d); f.preferredFilename = "p.png"; return NSAttributedString(attachment: NSTextAttachment(fileWrapper: f)) }
    // Copied by a real text view, as Notes and TextEdit do
    var source: NSTextView?     // hands its data over only when asked
    func copy(_ parts: [Any]) {
        let s = NSMutableAttributedString()
        for p in parts { s.append(p is Data ? picture(p as! Data) : NSAttributedString(string: p as! String, attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])) }
        let t = NSTextView(); t.isRichText = true; t.importsGraphics = true; t.textStorage!.setAttributedString(s); t.selectAll(nil); source = t
        pb.clearContents(); t.writeSelection(to: pb, types: t.writablePasteboardTypes)
    }
    /// What a rich text view gets from the clipboard: its words, and its photos.
    func pasted() -> (String, [Data]) {
        let t = NSTextView(); t.isRichText = true; t.importsGraphics = true; t.readSelection(from: pb)
        let s = t.textStorage!, all = NSRange(location: 0, length: s.length)
        return (s.string.replacingOccurrences(of: "\u{FFFC}", with: ""), s.rtfd(from: all, documentAttributes: [:]).map(TextPhotos.pictures) ?? [])
    }
    func html(_ s: String) { pb.clearContents(); let i = NSPasteboardItem(); i.setString(s, forType: .html); i.setString("Look here now", forType: .string); pb.writeObjects([i]) }
    let a = png(300), b = png(301), icon = png(16, 16), f = dir.appendingPathComponent("inside.db")
    var h: History? = History(file: f)
    copy(["Before ", a, " middle ", b, " after"]); h!.record(pb, app: "com.apple.Notes")
    let id = h!.latest!
    check("text keeps its photos", "\(h!.count) \(h!.clips[0].kind) \(h!.clips[0].inside)", "1 text 2")
    h = nil; h = History(file: f)
    yes("and still has them after reopening", h!.clip(id: id)?.rich.map(TextPhotos.pictures) == [a, b] && h!.thumb(id) != nil)
    yes("the list doesn't load them", h!.search("middle").first?.inside == 2 && h!.search("middle").first?.rich == nil)
    check("titles leave out picture marks", h!.clips[0].title, "Before  middle  after")
    var rule = Format.word
    let w = Watcher(pb, front: "other", history: h) { _ in rule }
    for r in [Format.word, .rich, .original] {
        rule = r; w.place(h!.clip(id: id)!); let got = pasted()
        yes("pastes with its photos where the rule is \(r)", got.0 == "Before  middle  after" && got.1 == [a, b])
    }
    rule = .word; w.place(h!.clip(id: id)!, plain: true); yes("plain paste is just the words", pb.string(forType: .string) == "Before  middle  after" && pb.data(forType: .rtfd) == nil)
    copy(["Direct ", a]); w.noticeCopy(); w.activated("word"); yes("a direct paste keeps them too", !w.converted && pasted().1 == [a])
    copy(["Direct ", b]); w.noticeCopy(); yes("the same words with another photo is another copy", h!.search("Direct").count == 2)
    copy(["Small ", icon]); h!.record(pb); yes("an icon isn't a photo", h!.clips[0].inside == 0 && h!.clips[0].rich == nil)
    copy([a]); h!.record(pb); yes("a photo with no words is a picture", h!.clips[0].kind == .image && h!.clips[0].image == a)

    // Several cards together
    h!.add(Clip(text: "Just words")); let words = h!.latest!, shot = Clip(image: b)!
    w.place([h!.clip(id: id)!, h!.clip(id: words)!, shot]); let mix = pasted()
    yes("mixed with other cards, nothing is dropped", mix.0.contains("Before  middle  after") && mix.0.contains("Just words") && mix.1 == [a, b, b])
    w.place([h!.clip(id: id)!, h!.clip(id: words)!]); let two = pasted()
    yes("also with only text", two.0.contains("Before  middle  after") && two.0.contains("Just words") && two.1 == [a, b])

    // Pictures written into HTML
    let page = "<p>Look <b>here</b> <img alt='x' src=\"data:image/png;base64,\(a.base64EncodedString())\"> now</p><ul><li>one <img src='data:image/png;base64,\(icon.base64EncodedString())'></li></ul>"
    html(page); h!.record(pb, app: "com.google.Chrome"); let web = h!.clip(id: h!.latest!)!
    yes("a picture inside HTML is kept", web.inside == 1 && web.rich.map(TextPhotos.pictures) == [a] && web.html == Data(page.utf8))
    let shown = web.rich.flatMap { TextPhotos.forReading($0, width: 100) }
    yes("in its place, with nothing left over", shown?.string.contains("Look here \u{FFFC} now") == true && shown?.string.unicodeScalars.contains { (0xE000...0xE001).contains($0.value) } == false)
    let bounds = shown?.attribute(.attachment, at: (shown!.string as NSString).range(of: "\u{FFFC}").location, effectiveRange: nil) as? NSTextAttachment
    check("and fitted to the preview", "\(Int(bounds?.bounds.width ?? 0)) × \(Int(bounds?.bounds.height ?? 0))", "100 × 20")
    w.activated("word"); w.noticeCopy(); w.activated("mail"); yes("rules leave it as it was", pb.string(forType: .html) == page)
    let big = Data((0..<700_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    html("<p>x<img src='data:image/png;base64,\((a + big).base64EncodedString())'></p>"); h!.record(pb); yes("a large one keeps its HTML", (h!.clips[0].html?.count ?? 0) > 500_000)
    for (page, kept) in [("<p><b>Look</b> <img width=20 height=20 src='https://x.org/i.png'></p>", false), ("<p><b>Look</b> <img style='width: 640px; height: 480.5px' src='https://x.org/i.png'></p>", true), ("<p><b>Look</b> <img src='https://x.org/i.png'></p>", false)] {
        html(page); let s = ClipSession(pb); check("a web photo is left for the app to load, an icon isn't", "\(!s.apply(.word))", "\(kept)"); s.restore()
        html(page); yes("other formats still convert it", ClipSession(pb).apply(.markdown))
    }
    html("<p>Look <img src='https://x.org/i.png'></p>"); h!.record(pb); yes("a web photo isn't fetched", h!.clips[0].inside == 0)
    let word = "{\\rtf1 {\\pict " + String(repeating: "ab", count: 400_000) + "} x}"
    pb.clearContents(); let wi = NSPasteboardItem(); wi.setString("from word", forType: .string); wi.setString(word, forType: .rtf); pb.writeObjects([wi]); h!.record(pb)
    yes("large RTF is kept when it has pictures", h!.clips[0].rtf == Data(word.utf8))

    // Photos a page only links to
    let far = "https://img.x.org/a.png?w=640&amp;h=480", farURL = URL(string: "https://img.x.org/a.png?w=640&h=480")!
    let story = "<p>Look <img src=\"\(far)\"> now <img src='//cdn.x.org/b.jpg'></p>"
    check("finds the photos a page links to", TextPhotos.links(story).map(\.absoluteString).joined(separator: " "), "https://img.x.org/a.png?w=640&h=480 https://cdn.x.org/b.jpg")
    for (why, tag) in [("icons", "<img width=16 height=16 src='https://x.org/i.png'>"), ("trackers", "<img src='https://x.org/open.gif' style='width:1px;height:1px'>"), ("hidden ones", "<img src='https://x.org/i.png' style='display: none'>"),
                       ("insecure ones", "<img src='http://x.org/i.png'>"), ("local ones", "<img src='https://nas.local/i.png'>"), ("ones by number", "<img src='https://10.0.0.1/i.png'>"),
                       ("ones with a key", "<img src='https://x.org/i.png?token=1'>"), ("ones with a private code", "<img src='https://x.org/a8f3k2l9d0s7g6h5j4k3l2.png'>"), ("files", "<img src='file:///etc/i.png'>")] {
        check("leaves out \(why)", "\(TextPhotos.links(tag).count)", "0")
    }
    check("only so many", "\(TextPhotos.links((0..<40).map { "<img src='https://x.org/\($0).png'>" }.joined()).count)", "12")
    html(story); h!.record(pb, app: "com.google.Chrome"); let far1 = h!.latest!, total = h!.count
    yes("photos found later join the text", h!.setPhotos(far1, TextPhotos.rtfd(html: story, found: [farURL: a]), for: Data(story.utf8)) && h!.clip(id: far1)?.rich.map(TextPhotos.pictures) == [a] && h!.thumb(far1) != nil)
    yes("and paste with it, links and all", w.place(h!.clip(id: far1)!) && pasted().1 == [a] && pb.string(forType: .html) == story)
    html(story); h!.record(pb, app: "com.google.Chrome"); yes("copying it again keeps one card, with its photos", h!.count == total && h!.latest == far1 && h!.clip(id: far1)?.inside == 1)
    yes("photos for other text are refused", !h!.setPhotos(far1, nil, for: Data("other".utf8)))
    html("<p>None <img src='https://x.org/gone.png'></p>"); h!.record(pb); yes("finding none is remembered", h!.setPhotos(h!.latest!, nil, for: Data("<p>None <img src='https://x.org/gone.png'></p>".utf8)) && h!.clip(id: h!.latest!)?.page == "" && h!.clip(id: h!.latest!)?.inside == 0)

    h!.setText(id, "Reworded"); yes("new words replace the photos", h!.clip(id: id)?.rich == nil && h!.clip(id: id)?.inside == 0 && h!.thumb(id) == nil)
    let off = History(file: nil); off.options.media = false; copy(["Words ", a]); off.record(pb); yes("with pictures off, only words are kept", off.clips[0].inside == 0 && off.clips[0].text.hasPrefix("Words"))
    yes("one picture file has a photo to show, others don't", Clip(files: [URL(fileURLWithPath: "/x/a.png")]).photoFiles && !Clip(files: [URL(fileURLWithPath: "/x/a.pdf")]).photoFiles && !Clip(files: [URL(fileURLWithPath: "/x/a.png", isDirectory: true)]).photoFiles)
}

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
    let c = m.search("")[0], whole = m.clip(id: c.id)!
    check("picture card", "\(c.kind) \(c.text) \(c.app ?? "-")", "image Picture 900 × 600 com.apple.Preview")
    yes("queued pictures omit image data", m.listed([c.id]).first?.image == nil)
    yes("picture intact, small version made", whole.image == red && NSBitmapImageRep(data: m.thumb(c.id)!)!.pixelsWide == 480)
    write([(.tiff, NSBitmapImageRep(data: blue)!.tiffRepresentation!)]); yes("tiff kept", m.record(pb) && m.clips[0].text == "Picture 901 × 600")
    write([(.png, red)]); m.record(pb); check("same picture moves up", m.clips.map(\.text).joined(separator: ","), "Picture 900 × 600,Picture 901 × 600")
    write([(.png, blue), (.string, Data("https://a.b/c.png".utf8))]); m.record(pb); yes("browser picture is a picture", m.clips[0].kind == .image)
    write([(.png, blue), (.string, Data("cell text".utf8))]); m.record(pb); yes("text with a picture stays text", m.clips[0].kind == .text)
    write([(.png, red), (.init("org.nspasteboard.ConcealedType"), Data())]); yes("secret picture not kept", !m.record(pb))
    write([(.png, Data("junk".utf8))]); yes("broken picture not kept", !m.record(pb))
    let folder = URL(fileURLWithPath: "/Users/x/My Folder", isDirectory: true), doc = URL(fileURLWithPath: "/Users/x/a b.txt")
    pb.clearContents(); pb.writeObjects([doc as NSURL, folder as NSURL]); m.record(pb)
    let fc = m.clips[0]
    check("files", "\(fc.kind) \(fc.title)", "files a b.txt and 1 more")
    yes("file places survive", fc.files.map(\.path) == [doc.path, folder.path] && fc.files[1].hasDirectoryPath && !fc.files[0].hasDirectoryPath)
    let wm = Watcher(pb, front: "word") { _ in .word }
    wm.place(fc); check("files go back as files", (pb.pasteboardItems ?? []).compactMap { $0.string(forType: .fileURL) }.joined(separator: " "), "file:///Users/x/a%20b.txt file:///Users/x/My%20Folder/")
    let odd = URL(fileURLWithPath: "/tmp/one\ntwo.txt")
    m.add(Clip(files: [odd, folder]))
    yes("newlines in file names survive reopening", History(file: f).clip(id: m.latest!)?.files == [odd, folder])
    wm.place(whole); yes("picture goes back unchanged", pb.data(forType: .png) == red && pb.data(forType: .tiff) != nil)
    wm.place(Clip(text: "- a\n- b", html: Data("<ul><li>a</ul>".utf8)), plain: true)
    yes("plain has no formatting, even for word", pb.string(forType: .string) == "- a\n- b" && pb.data(forType: .html) == nil && pb.data(forType: .rtf) == nil)
    wm.activated("mail"); wm.activated("word"); yes("plain stays plain", pb.data(forType: .rtf) == nil)

    let before = pb.changeCount
    var password = Clip(text: "once"); password.secret = true
    yes("a password cannot be combined with a picture", !wm.place([whole, password]) && pb.changeCount == before)
    yes("a missing full picture cancels the entire write", !wm.place([fc, c]) && pb.changeCount == before)
    let rich = Clip(text: "caption", html: Data("<b>caption</b>".utf8), rtf: Data(#"{\rtf1\b caption}"#.utf8))
    wm.place([rich, whole])
    let batch = wm.generation
    wm.activated("mail"); wm.activated("word")
    let pair = pb.pasteboardItems ?? []
    yes("formatting rules cannot collapse a selection", wm.canPaste(batch) && !wm.converted && pair.count == 2
        && pair[0].data(forType: .html) == rich.html && pair[0].data(forType: .rtf) == rich.rtf
        && pair[1].data(forType: .png) == red && pair[1].data(forType: .tiff) != nil)
    wm.place([whole, rich], plain: true)
    let plainPair = pb.pasteboardItems ?? []
    yes("plain paste keeps a picture without words", plainPair.count == 2 && plainPair[0].data(forType: .png) == red
        && plainPair[1].string(forType: .string) == "caption" && plainPair[1].data(forType: .html) == nil)
    wm.place([fc, Clip(files: [odd])])
    yes("several file cards preserve all file URLs in order", pb.pasteboardItems?.compactMap { $0.string(forType: .fileURL) } == [doc, folder, odd].map(\.absoluteString))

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
    m.add(Clip(text: String(repeating: "é", count: 5000))); yes("lists are shortened, items aren't", m.search("")[0].text.count == 1500 && m.search("")[0].length == 5000 && m.clips[0].text.count == 5000)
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
    yes("but there when chosen", p.clip(id: id)?.text == "hunter2-UNIQUE" && p.clip(id: id)?.secret == true && p.count == 2)
    yes("never on disk", !["", "-journal", "-wal"].contains { (try? Data(contentsOf: URL(fileURLWithPath: f.path + $0)))?.range(of: Data("hunter2".utf8)) != nil })
    let wp = Watcher(pb, front: "word") { _ in .word }
    wp.place(p.clip(id: id)!); yes("goes back marked as a password", pb.string(forType: .string) == "hunter2-UNIQUE" && pb.types!.contains(.init("org.nspasteboard.ConcealedType")))
    let n = wp.generation; wp.forget(ifUnchangedSince: n - 1); yes("newer copy is left alone", pb.string(forType: .string) != nil)
    wp.forget(ifUnchangedSince: n); p.delete(id); yes("gone after use", pb.string(forType: .string) == nil && names() == "after,before" && p.clip(id: id) == nil)
    put([.string: "plainpw"]); p.record(pb, app: "com.apple.Passwords"); yes("password app without a mark", p.clip(id: p.latest!)?.secret == true)
    yes("not old enough", p.expireSecrets(olderThan: 60).isEmpty); check("expires", "\(p.expireSecrets(olderThan: -1).count) \(names())", "1 after,before")
    put([.string: "first", .init("org.nspasteboard.ConcealedType"): ""]); p.record(pb); let first = p.latest!
    put([.string: "second", .init("org.nspasteboard.ConcealedType"): ""]); p.record(pb)
    for pinsFirst in [false, true] {
        yes("secrets count toward the page limit", p.search("", limit: 2, pinsFirst: pinsFirst).map(\.id) == [p.latest!, first])
    }
    put([.string: "x1", .init("org.nspasteboard.ConcealedType"): ""]); p.record(pb); p.clear(); yes("clear drops passwords", p.search("").isEmpty)
    p.options.passwords = .never; yes("never keep", !p.record(pb))
}
// A full first page must leave room to scroll even with pins and temporary passwords.
do {
    let h = History(file: nil)
    h.options.passwords = .once
    for i in 0..<151 { h.add(Clip(text: "row \(i)")) }
    let pin = h.search("row 0").first!.id
    h.pin(pin, true)
    for secrets in 0...2 {
        if secrets > 0 { put([.string: "secret \(secrets)"]); h.record(pb, app: "com.apple.Passwords") }
        for pins in [true, false] {
            let first = h.search("", limit: 100, pinsFirst: pins)
            let all = h.search("", limit: 200, pinsFirst: pins)
            yes("stable second page with \(secrets) secrets and pinsFirst \(pins)",
                first.count == 100 && all.count == 151 + secrets && first.map(\.id) == all.prefix(100).map(\.id))
            if pins { yes("pin retains priority", first.first?.id == pin) }
        }
    }
}
// Link pages
do {
    let b = URL(string: "https://site.com/a/")!
    let r = Page.read("<head><title>Plain &amp; old</title><meta content='Big &quot;News&quot;\n today' property=\"og:title\"><META name=twitter:image content=/pic.png>", at: b)
    check("page title and picture", "\(r.title) \(r.image?.absoluteString ?? "-")", "Big \"News\" today https://site.com/pic.png")
    check("title alone", Page.read("<title>Plain &amp; old</title>", at: b).title, "Plain & old")
    yes("private picture refused", Page.read("<meta property='og:image' content='https://192.168.1.1/x.png'>", at: b).image == nil && Page.read("<meta property='og:image' content='http://a.com/x.png'>", at: b).image == nil)
    let good = ["https://maccy.app/", "https://github.com/p0deje/Maccy", "https://www.nytimes.com/2026/12/29/world/long-story-name-here.html", "https://youtube.com/watch?v=dQw4w9WgXcQ", "https://a.com/keyboards?page=2"]
    let bad = ["http://a.com", "https://localhost/x", "https://10.0.0.1/", "https://nas.local/", "https://wiki.corp/", "https://a.com/reset-password/abc", "https://a.com/x?token=1", "https://a.com/x?access_token=1", "https://a.com/x?apikey=1",
               "https://a.com/login", "https://a.com/i/Zx81Kq0aPw92mZQ7rT55b", "https://u:p@a.com/", "https://a.com:8443/", "https://a.com/x#id=A1b2C3d4E5f6G7h8I9j0K", "https://[::1]/"]
    check("safe links", good.filter { !Page.isSafeToVisit(URL(string: $0)!) }.joined(separator: " "), ""); check("risky links", bad.filter { Page.isSafeToVisit(URL(string: $0)!) }.joined(separator: " "), "")
    let preview = History(file: nil)
    let longURL = "https://example.org/" + String(repeating: "a", count: 1500) + "?token=private"
    preview.add(Clip(text: longURL))
    yes("a shortened URL cannot offer a preview", preview.search("").first?.link == nil)
    yes("sensitive image URL refused", Page.read("<meta property='og:image' content='https://example.org/invite/123'>", at: b).image == nil)
    let l = History(file: nil); l.add(Clip(text: "https://a.com")); l.setPage(l.latest!, "Lovely Title", nil)
    let changed = preview.latest!
    preview.setText(changed, "https://example.org/new")
    yes("late preview discarded after editing", !preview.setPage(changed, "Old", nil, for: URL(string: longURL)!) && preview.clip(id: changed)?.page == nil)
    yes("new preview for same row succeeds", preview.setPage(changed, "New", nil, for: URL(string: "https://example.org/new")!) && preview.clip(id: changed)?.page == "New")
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
    let blank = o!.clips[0].id, id = o!.clips[1].id
    yes("not found before it is read", o!.search("quarterly").isEmpty && o!.clip(id: id)!.words == nil)
    check("unread pictures, newest first", "\(o!.unread(9))", "\([blank, id])")
    yes("missing picture fails cleanly", !o!.setWords(99999, "missing"))
    o!.setWords(id, read); o!.setWords(blank, "")
    let hit = o!.search("thursday QUARTERLY")
    yes("found by its words", hit.count == 1 && hit[0].id == id && hit[0].kind == .image && o!.search("invoice").count == 2 && o!.search("4471 zzz").isEmpty)
    check("named by its first line", "\(hit[0].title) | \(o!.clip(id: blank)!.title)", "Picture: Quarterly invoice 4471 | Picture 900 × 60")
    yes("nothing is read twice", o!.unread(9).isEmpty && o!.clip(id: blank)!.words == "")
    o = nil; o = History(file: f)
    yes("words are saved with the history", o!.search("quarterly").first?.id == id && o!.clip(id: id)!.words == read && o!.clip(id: id)!.image == shot && o!.unread(9).isEmpty)
    let again = Clip(image: shot)!; o!.add(again); yes("copying it again keeps its words", o!.count == 3 && o!.clips[0].words == read)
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
    yes("0.1.2 history carried over", o.search("").map(\.text) == ["z", "newer", "old"] && o.clips[2].kind == .text && o.clips[2].date == Date(timeIntervalSince1970: 5))
    yes("and gains what later versions add", o.clips[2].words == nil && o.search("old").count == 1 && o.unread(9).isEmpty)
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
do {
    let file = dir.appendingPathComponent("capacity.db")
    var options = HistoryOptions()
    options.limit = 100
    let h = History(file: file, options: options)
    h.add(Clip(text: "keep"))
    for i in 1..<100 { h.add(Clip(text: String(i))) }
    let a = h.addSnippet(name: "Home", text: "Thanks")
    yes("a new snippet takes no unpinned slot", h.search("keep").count == 1 && h.pinned == 1)
    let reopened = History(file: file, options: options)
    yes("at capacity, 100 ordinary copies and a snippet survive restart", reopened.unpinned == 100 && reopened.pinned == 1 && reopened.search("keep").count == 1)
    let b = h.addSnippet(name: "Work", text: "Thanks")
    yes("identical snippets have separate names", a != b && h.search("Home").count == 1 && h.search("Work").count == 1)
    h.add(Clip(text: "Thanks", html: Data("<b>Thanks</b>".utf8)))
    yes("copying the same words cannot edit a snippet", h.clip(id: a!)?.html == nil && h.pinned == 2 && h.unpinned == 100)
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

// The renderer must restart a list only for a conflicting style at a level already emitted.
do {
    let mixed = Markdown.parse("- A\n  - item\n- B\n  3. three\n- C\n  - another")
    let rtf = RTFOut.render(mixed, look: Look())
    yes("conflicting nested list starts a new definition", rtf.contains("\\ls2\\ilvl1 ") && rtf.contains("\\levelstartat3") && !rtf.contains("\\ls3"))
    let many = Markdown.parse(String(repeating: "- Outer\n  - Inner\n\nParagraph\n\n", count: 800))
    let start = Date()
    let out = RTFOut.render(many, look: Look(), native: true)
    let duration = Date().timeIntervalSince(start)
    print(String(format: "800 nested lists: %.1f ms", duration * 1000))
    yes("many independent lists render quickly", out.contains("\\ls800\\ilvl1 ") && duration < 1)
}
do {
    let h = History(file: nil)
    let original = "a\u{0}b🧪"
    h.add(Clip(text: original))
    yes("embedded NUL and UTF-8 survive storage", h.clip(id: h.latest!)?.text == original)
}

// Speed with 100,000 copies
do {
    let f = dir.appendingPathComponent("big.db"), n = 100_000
    _ = History(file: f)
    var db: OpaquePointer?
    sqlite3_open(f.path, &db)
    let filler = String(repeating: "lorem ipsum dolor ", count: 15)
    func ms(_ name: String, _ limit: Double, _ work: () -> Void) {
        let t = Date(); work(); let d = Date().timeIntervalSince(t) * 1000
        print(String(format: "  %@: %.1f ms", name, d)); yes("\(name) is quick", d < limit)
    }
    let fixture = """
        WITH RECURSIVE copies(i) AS (VALUES(0) UNION ALL SELECT i+1 FROM copies WHERE i+1 < \(n))
        INSERT INTO clips(ord, text) SELECT -i, 'Copy number ' || i || ' \(filler)' FROM copies
        """
    yes("populate speed fixture", sqlite3_exec(db, fixture, nil, nil, nil) == SQLITE_OK)
    sqlite3_close(db)
    let big = History(file: f)
    check("holds 100,000", "\(big.count)", "\(n)")
    let html = Data(String(repeating: "<p>hello <b>world</b></p>", count: 400).utf8)
    ms("new copy", 60) { big.add(Clip(text: "newest", html: html)) }
    big.pin(1, true)
    ms("menu", 30) { yes("menu includes pinned copies", big.search("", limit: 10).first?.id == 1) }
    ms("middle item", 60) { _ = big.clip(id: Int64(n / 2)) }
    ms("oldest item", 30) { _ = big.clip(id: Int64(n)) }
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
w.forget(ifUnchangedSince: w.generation); yes("forget empties clipboard", pb.string(forType: .string) == nil && !w.converted)
w.activated("slack"); w.activated("word"); yes("stays empty", pb.string(forType: .string) == nil)
// Pasting in order, and several copies as one
do {
    var s = PasteStack()
    s.add(1); yes("nothing waits before it is started", s.ids.isEmpty && !s.active)
    s.start(); for i in [3, 1, 2, 1] as [Int64] { s.add(i) }
    check("oldest first, each once", "\(s.ids)", "[3, 1, 2]")
    s.remove(3); check("then the next", "\(s.ids.first!) \(s.active)", "1 true")
    s.remove(2); s.remove(9); check("one taken out of turn leaves the rest in order", "\(s.ids)", "[1]")
    s.add(7); s.remove(1); check("a copy made meanwhile joins the end", "\(s.ids.first!)", "7")
    s.remove(7); yes("the last one ends it", !s.active && s.ids.first == nil)
    s.add(8); yes("and nothing more is collected", s.ids.isEmpty)
    s.start(); s.add(4); s.stop(); yes("stopping empties it", s.ids.isEmpty && !s.active)

    let list = Clip(text: "- a\n- b\n"), steps = Clip(text: "1. c\n2. d"), words = Clip(text: "2 * 3")
    var pw = Clip(text: "hunter2"); pw.secret = true
    let file = Clip(files: [URL(fileURLWithPath: "/tmp/a.txt")])
    check("joined by a line break, in the order given", Clip.merged([steps, list, words])!.text, "1. c\n2. d\n- a\n- b\n2 * 3")
    yes("plain copies stay plain", Clip.merged([words, words])!.html == nil)
    let long = Clip(text: "**Bold** " + String(repeating: "long ", count: 14) + "line")
    w.activated("slack")
    w.place(Clip.merged([long, words])!)
    yes("hard boundary after long copy", pb.string(forType: .html)?.contains("line</p><p>2 * 3") == true)
    w.place(Clip.merged([list, words])!)
    yes("new copy does not join last list item", pb.string(forType: .html)?.contains("</ul><p>2 * 3") == true)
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

// Whitespace in code must survive parsing, clean-ups and rendering.
do {
    let recipe = "\tmake\u{a0}all"
    let html = "<pre><code>\tmake&nbsp;all</code></pre>"
    for (input, plain) in [(nil as String?, "~~~\n\(recipe)\n~~~"), (html, "")] {
        let blocks = Cleanups.standard.apply(Converter.read(html: input, plain: plain) ?? [])
        let out = Converter.write(blocks, as: .rich, look: Look())
        check("code text survives", out["public.utf8-plain-text"] ?? "", recipe)
        yes("code tab survives in RTF", out["public.rtf"]?.contains("\\tab make") == true)
        yes("code survives HTML round trip", TextOut.plain(HTML.parse(out["public.html"] ?? "")) == recipe)
    }
    let anchor = "<pre><a href='https://x.org/?gclid=3'>url</a></pre>"
    check("code links stay verbatim", Cleanups.standard.apply(html: anchor), anchor)
    check("nested code keeps tabs", md("- a\n  ~~~\n  \(recipe)\n  ~~~"), "<ul><li>a<pre><code>\(recipe)</code></pre></li></ul>")
}

// Clean-ups on the clipboard
let cpb = NSPasteboard.withUniqueName()
func cput(_ d: [NSPasteboard.PasteboardType: String]) { cpb.clearContents(); for (k, v) in d { cpb.setString(v, forType: k) } }
func ctext() -> String { cpb.string(forType: .string) ?? "nil" }
var tidyWith = Cleanups.standard
let cw = Watcher(cpb, front: "chat") { ["word": .word, "notes": .markdown][$0 ?? ""] ?? .original }
cw.cleanups = { _ in tidyWith }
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
cw.activated("com.apple.Passwords"); cput([.string: "pw\u{A0}2"]); cw.noticeCopy(); cw.activated("terminal"); check("password app's copy untouched", ctext(), "pw\u{A0}2")
cw.activated("chat"); cput([.string: "x\u{A0}y", .html: "<html xmlns:o=\"urn:schemas-microsoft-com:office:office\"><p>x&nbsp;y</p>"]); cw.activated("terminal"); check("office copy untouched", ctext(), "x\u{A0}y")
cput([.string: "/tmp/a\u{A0}b", .fileURL: "file:///tmp/a%C2%A0b"]); cw.activated("mail"); check("file untouched", ctext(), "/tmp/a\u{A0}b")
cput([.string: "https://x.org/?utm_source=a", .png: "not really a picture"]); cw.activated("terminal"); check("picture untouched", ctext(), "https://x.org/?utm_source=a")
var kept = Clip(text: "old\u{A0}copy https://x.org/?gclid=1"); kept.app = "chat"
cw.place(kept); check("remembered copy tidied as it is pasted", ctext(), "old copy https://x.org/"); check("the remembered copy itself is as copied", kept.text, "old\u{A0}copy https://x.org/?gclid=1")
cw.place(kept, plain: true); check("plain paste is exact", ctext(), kept.text)
var pw = Clip(text: "pw\u{A0}3"); pw.secret = true; cw.place(pw); check("remembered password untouched", ctext(), "pw\u{A0}3")
kept.app = "com.apple.Passwords"; cw.place(kept); check("so is anything from a password app", ctext(), kept.text)
let ch = History(file: nil); cw.activated("chat"); cput([.string: dirty]); cw.noticeCopy(); ch.record(cpb); cw.activated("terminal")
yes("history keeps what was copied, and skips the tidied version", ctext() != dirty && !ch.record(cpb) && ch.clips.map(\.text) == [dirty])

// Editing an item
ch.add(Clip(text: "- a\n- b", html: Data("<ul><li>a</li><li>b</li></ul>".utf8), rtf: Data("{\\rtf1}".utf8))); let edited = ch.latest!
yes("unchanged text keeps its formatting", ch.setText(edited, "- a\n- b") && ch.clip(id: edited)?.html != nil)
yes("edited text replaces it, without the old formatting", ch.setText(edited, "- a\n- c") && ch.clip(id: edited)?.text == "- a\n- c" && ch.clip(id: edited)?.html == nil && ch.clip(id: edited)?.rtf == nil)
yes("stays where it was", ch.clips.map(\.text) == ["- a\n- c", dirty] && ch.search("c").first?.id == edited)
yes("blank edit refused", !ch.setText(edited, "") && ch.clip(id: edited)?.text == "- a\n- c")
ch.add(Clip(files: [URL(fileURLWithPath: "/tmp/a.txt")])); yes("files can't be edited", !ch.setText(ch.latest!, "x") && ch.clip(id: ch.latest!)?.text == "/tmp/a.txt")
ch.options.passwords = .once; cput([.string: "pw", .init("org.nspasteboard.ConcealedType"): ""]); ch.record(cpb)
yes("passwords can't be edited", ch.clip(id: ch.latest!)?.secret == true && !ch.setText(ch.latest!, "x") && ch.clip(id: ch.latest!)?.text == "pw")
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
