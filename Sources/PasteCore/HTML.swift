import Foundation

/// Reads the HTML that browsers and chat apps put on the clipboard. Nothing is ever fetched or executed.
public enum HTML {
    final class Node {
        let tag: String            // "" for text
        var attrs: [String: String]
        var text = ""
        var kids: [Node] = []
        init(_ tag: String, _ attrs: [String: String] = [:], text: String = "") {
            self.tag = tag; self.attrs = attrs; self.text = text
        }
    }

    static let void: Set<String> = ["br", "hr", "img", "input", "meta", "link", "col", "wbr", "source", "area", "base", "embed", "track", "param"]
    static let skip: Set<String> = ["script", "style", "head", "title", "button", "svg", "noscript", "template", "iframe", "select", "textarea"]
    static let blockTags: Set<String> = ["p", "div", "section", "article", "header", "footer", "main", "nav", "aside", "ul", "ol", "li",
        "h1", "h2", "h3", "h4", "h5", "h6", "pre", "blockquote", "table", "hr", "figure", "figcaption", "dl", "dt", "dd",
        "details", "summary", "address", "form", "body", "html", "fieldset"]

    // MARK: Tree

    static func tree(_ html: String) -> Node {
        let root = Node("root")
        var stack = [root]
        let s = Array(html.unicodeScalars)
        var i = 0
        func str(_ a: Int, _ b: Int) -> String { var v = String.UnicodeScalarView(); v.append(contentsOf: s[a..<b]); return String(v) }
        func find(_ needle: String, _ from: Int) -> Int? {
            let n = Array(needle.unicodeScalars); var k = from
            while k + n.count <= s.count {
                if (0..<n.count).allSatisfy({ s[k + $0].properties.lowercaseMapping == String(n[$0]) }) { return k }
                k += 1
            }
            return nil
        }
        func closeTo(_ tags: Set<String>, stop: Set<String>) {
            for k in stride(from: stack.count - 1, to: 0, by: -1) {
                if tags.contains(stack[k].tag) { stack.removeSubrange(k...); return }
                if stop.contains(stack[k].tag) { return }
            }
        }
        while i < s.count {
            if s[i] != "<" {
                var e = i; while e < s.count && s[e] != "<" { e += 1 }
                stack.last!.kids.append(Node("", text: unescape(str(i, e)))); i = e; continue
            }
            if i + 3 < s.count, str(i, i + 4) == "<!--" { i = find("-->", i + 4).map { $0 + 3 } ?? s.count; continue }
            guard i + 1 < s.count, s[i + 1] == "/" || s[i + 1] == "!" || s[i + 1] == "?" || s[i + 1].properties.isAlphabetic else {
                stack.last!.kids.append(Node("", text: "<")); i += 1; continue
            }
            var e = i + 1, quote: Unicode.Scalar?
            while e < s.count {
                if let q = quote { if s[e] == q { quote = nil } }
                else if (s[e] == "\"" || s[e] == "'") && s[e - 1] == "=" { quote = s[e] }
                else if s[e] == ">" { break }
                e += 1
            }
            let raw = str(i + 1, e)
            i = min(e + 1, s.count)
            if raw.hasPrefix("!") || raw.hasPrefix("?") { continue }
            if raw.hasPrefix("/") {
                let name = raw.dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
                if let k = stack.lastIndex(where: { $0.tag == name }), k > 0 { stack.removeSubrange(k...) }
                continue
            }
            let name = raw.prefix(while: { !$0.isWhitespace && $0 != "/" }).lowercased()
            let node = Node(name, attributes(String(raw.dropFirst(name.count))))
            switch name {
            case "li": closeTo(["li"], stop: ["ul", "ol"])
            case "td", "th": closeTo(["td", "th"], stop: ["tr", "table"])
            case "tr": closeTo(["tr"], stop: ["table"])
            default: if blockTags.contains(name) { closeTo(["p"], stop: ["li", "td", "th", "div", "blockquote"]) }
            }
            stack.last!.kids.append(node)
            if void.contains(name) || raw.hasSuffix("/") && name != "a" { continue }
            if name == "script" || name == "style" { i = find("</" + name, i) ?? s.count; continue }
            stack.append(node)
        }
        return root
    }

    private static let attrRE = try! NSRegularExpression(pattern: #"([\w:-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+)))?"#)

    static func attributes(_ s: String) -> [String: String] {
        var out: [String: String] = [:]
        let ns = s as NSString
        attrRE.enumerateMatches(in: s, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            var v = ""
            for g in 2...4 where m.range(at: g).location != NSNotFound { v = ns.substring(with: m.range(at: g)) }
            out[ns.substring(with: m.range(at: 1)).lowercased()] = unescape(v)
        }
        return out
    }

    private static let named: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}",
        "bull": "•", "middot": "·", "ndash": "–", "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”",
        "copy": "©", "reg": "®", "trade": "™", "times": "×", "rarr": "→", "larr": "←", "deg": "°", "euro": "€", "pound": "£"]

    static func unescape(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = "", rest = Substring(s)
        while let a = rest.firstIndex(of: "&") {
            out += rest[..<a]
            let tail = rest[rest.index(after: a)...]
            if let semi = tail.prefix(12).firstIndex(of: ";") {
                let name = String(tail[..<semi])
                var v = named[name]
                if name.hasPrefix("#") {
                    let hex = name.dropFirst().lowercased().hasPrefix("x")
                    if let n = UInt32(name.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10), let u = Unicode.Scalar(n) { v = String(u) }
                }
                if let v { out += v; rest = tail[tail.index(after: semi)...]; continue }
            }
            out += "&"; rest = tail
        }
        return out + rest
    }

    // MARK: Blocks

    public static func parse(_ html: String) -> [Block] {
        var b = Builder()
        b.walk(tree(html), Run(""), pre: false)
        b.flush()
        return Bullets.promote(b.out)
    }

    /// Copies made in Office already carry Office's own formatting.
    public static func isFromOffice(_ html: String) -> Bool {
        html.contains("urn:schemas-microsoft-com:office") || html.range(of: #"name="?(Generator|ProgId)"?\s+content="?(Microsoft|Word|Excel|PowerPoint)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func style(_ n: Node) -> [String: String] {
        var d: [String: String] = [:]
        for part in (n.attrs["style"] ?? "").split(separator: ";") {
            let kv = part.split(separator: ":", maxSplits: 1)
            if kv.count == 2 { d[kv[0].trimmingCharacters(in: .whitespaces).lowercased()] = kv[1].trimmingCharacters(in: .whitespaces).lowercased() }
        }
        return d
    }

    static func rawText(_ n: Node) -> String {
        if n.tag.isEmpty { return n.text }
        if n.tag == "br" { return "\n" }
        if skip.contains(n.tag) { return "" }
        let inner = n.kids.map(rawText).joined()
        return n.tag == "div" && !inner.hasSuffix("\n") ? inner + "\n" : inner
    }

    struct Builder {
        var out: [Block] = []
        var runs: [Run] = []

        mutating func flush() {
            let t = runs.tidied(); runs = []
            if !t.isEmpty { out.append(.paragraph(t)) }
        }

        mutating func add(_ text: String, _ st: Run, pre: Bool) {
            var t = text.replacingOccurrences(of: "\u{A0}", with: " ").replacingOccurrences(of: "\u{200B}", with: "")
            if !pre {
                var o = "", space = runs.last?.text.last?.isWhitespace ?? true
                for ch in t {
                    if ch.isWhitespace { if !space { o.append(" "); space = true } } else { o.append(ch); space = false }
                }
                t = o
            }
            guard !t.isEmpty else { return }
            var r = st; r.text = t; runs.append(r)
        }

        mutating func walk(_ n: Node, _ inherited: Run, pre inheritedPre: Bool) {
            if n.tag.isEmpty { add(n.text, inherited, pre: inheritedPre); return }
            if HTML.skip.contains(n.tag) || n.attrs["aria-hidden"] == "true" && n.tag != "span" { return }
            let css = HTML.style(n)
            if css["display"] == "none" || css["visibility"] == "hidden" { return }
            var st = inherited, pre = inheritedPre
            switch n.tag {
            case "b", "strong": st.bold = true
            case "i", "em", "cite": st.italic = true
            case "s", "del", "strike": st.strike = true
            case "code", "kbd", "samp", "tt": st.code = true
            case "a":
                if let h = n.attrs["href"], h.range(of: #"^(https?|mailto|tel):"#, options: [.regularExpression, .caseInsensitive]) != nil { st.link = h }
            default: break
            }
            if let w = css["font-weight"] { st.bold = w == "bold" || w == "bolder" || (Int(w) ?? 0) >= 600 }
            if let f = css["font-style"] { st.italic = f == "italic" || f == "oblique" }
            if (css["text-decoration"] ?? css["text-decoration-line"] ?? "").contains("line-through") { st.strike = true }
            if let ws = css["white-space"] { pre = ws.hasPrefix("pre") || ws == "break-spaces" }

            switch n.tag {
            case "br": runs.append(Run("\n"))
            case "hr": flush(); out.append(.rule)
            case "img": if let alt = n.attrs["alt"], alt.count <= 4 { add(alt, st, pre: pre) }   // emoji images
            case "h1", "h2", "h3", "h4", "h5", "h6":
                flush()
                var clean = st; clean.bold = inherited.bold
                let r = inline(n, clean)
                if !r.isEmpty { out.append(.heading(Int(n.tag.dropFirst())!, r)) }
            case "pre":
                flush()
                var t = HTML.rawText(n)
                while t.last?.isNewline == true { t.removeLast() }
                while t.first?.isNewline == true { t.removeFirst() }
                if !t.isEmpty { out.append(.code(t.replacingOccurrences(of: "\u{A0}", with: " "))) }
            case "blockquote":
                flush()
                var b = Builder(); for k in n.kids { b.walk(k, st, pre: pre) }; b.flush()
                if !b.out.isEmpty { out.append(.quote(b.out)) }
            case "ul", "ol": flush(); list(n, st, pre)
            case "li": flush(); list(wrap(n), st, pre)      // a selection that starts inside a list
            case "table": flush(); table(n, st)
            default:
                let isBlock = HTML.blockTags.contains(n.tag)
                if isBlock { flush() }
                for k in n.kids { walk(k, st, pre: pre) }
                if isBlock { flush() }
            }
        }

        private func wrap(_ li: Node) -> Node { let u = Node("ul"); u.kids = [li]; return u }

        private func inline(_ n: Node, _ st: Run) -> [Run] {
            var b = Builder(); for k in n.kids { b.walk(k, st, pre: false) }; b.flush()
            var out: [Run] = []
            for block in b.out {
                if !out.isEmpty { out.append(Run("\n")) }
                out += HTML.flatten(block)
            }
            return out.tidied()
        }

        private mutating func list(_ n: Node, _ st: Run, _ pre: Bool) {
            var items: [ListItem] = []
            func visit(_ kids: [Node]) {
                for k in kids {
                    switch k.tag {
                    case "li":
                        var b = Builder(); for x in k.kids { b.walk(x, st, pre: pre) }; b.flush()
                        // "li" wrappers holding only another list belong to the item before them.
                        if case .list? = b.out.first, b.out.count == 1, !items.isEmpty { items[items.count - 1].blocks += b.out }
                        else if !b.out.isEmpty { items.append(ListItem(b.out, checked: checkbox(k))) }
                    case "ul", "ol":
                        var b = Builder(); b.walk(k, st, pre: pre)
                        if items.isEmpty { items.append(ListItem([])) }
                        items[items.count - 1].blocks += b.out
                    case "": break
                    default: visit(k.kids)
                    }
                }
            }
            visit(n.kids)
            guard !items.isEmpty else { return }
            let ordered = n.tag == "ol"
            let start = ordered ? Int(n.attrs["start"] ?? "") ?? 1 : 1
            // Browsers sometimes split one list into neighbours when only part of it was selected.
            out.append(.list(ordered: ordered, start: start, items: items))
        }

        private func checkbox(_ n: Node) -> Bool? {
            for k in n.kids {
                if k.tag == "input", k.attrs["type"]?.lowercased() == "checkbox" { return k.attrs["checked"] != nil }
                if k.tag != "ul", k.tag != "ol", let c = checkbox(k) { return c }
            }
            return nil
        }

        private mutating func table(_ n: Node, _ st: Run) {
            var rows: [[[Run]]] = [], header = false
            func visit(_ kids: [Node]) {
                for k in kids {
                    if k.tag == "tr" {
                        let cells = k.kids.filter { $0.tag == "td" || $0.tag == "th" }
                        if cells.isEmpty { continue }
                        if rows.isEmpty { header = cells.allSatisfy { $0.tag == "th" } }
                        var row: [[Run]] = []
                        for c in cells {
                            row.append(inline(c, st))
                            for _ in 1..<max(1, min(50, Int(c.attrs["colspan"] ?? "") ?? 1)) { row.append([]) }
                        }
                        rows.append(row)
                    } else if !k.tag.isEmpty && k.tag != "table" { visit(k.kids) }
                }
            }
            visit(n.kids)
            guard let w = rows.map(\.count).max() else { return }
            out.append(.table(rows: rows.map { $0 + Array(repeating: [], count: w - $0.count) }, hasHeader: header))
        }
    }

    static func flatten(_ b: Block) -> [Run] {
        func join(_ parts: [[Run]]) -> [Run] { parts.enumerated().flatMap { $0.offset == 0 ? $0.element : [Run("\n")] + $0.element } }
        switch b {
        case .paragraph(let r), .heading(_, let r): return r
        case .code(let s): return [Run(s, code: true)]
        case .quote(let bs): return join(bs.map(flatten))
        case .list(let o, let s, let items):
            return join(items.enumerated().map { [Run(o ? "\(s + $0.offset). " : "• ")] + join($0.element.blocks.map(flatten)) })
        case .table(let rows, _): return join(rows.map { row in row.enumerated().flatMap { $0.offset == 0 ? $0.element : [Run("\t")] + $0.element } })
        case .rule: return []
        }
    }
}
