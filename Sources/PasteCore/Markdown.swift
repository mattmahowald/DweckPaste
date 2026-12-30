import Foundation

public enum Markdown {
    // MARK: Detection

    /// True when plain text is clearly Markdown (or typed bullets), so ordinary prose is left alone.
    public static func looksLikeMarkdown(_ text: String) -> Bool {
        let lines = split(text)
        let filled = lines.filter { !isBlank($0) }
        guard let first = filled.first else { return false }
        let items = filled.filter { marker($0) != nil }.count
        if items >= 2 || (items == 1 && marker(first) != nil) { return true }
        for (i, l) in lines.enumerated() {
            if fence(l) != nil { return true }
            if heading(l) != nil && (i + 1 == lines.count || isBlank(lines[i + 1])) { return true }
            if i + 1 < lines.count && l.contains("|") && isTableRule(lines[i + 1]) { return true }
        }
        let r = NSRange(text.startIndex..., in: text)
        return inlineHint.firstMatch(in: text, range: r) != nil
    }

    private static let inlineHint = try! NSRegularExpression(
        pattern: #"\*\*[^\s*][^\n]*?\*\*|\[[^\]\n]+\]\((https?://|mailto:)[^)\s]+\)"#)

    // MARK: Blocks

    public static func parse(_ text: String) -> [Block] { Bullets.promote(blocks(split(text))) }

    static func split(_ t: String) -> [String] {
        t.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }

    static func isBlank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }
    // Measure indentation without expanding tabs or replacing nonbreaking spaces inside code.
    static func indent(_ s: String) -> Int {
        s.prefix(while: \.isWhitespace).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
    }

    struct Marker { var indent: Int; var ordered: Bool; var number: Int; var width: Int; var content: String }

    static func marker(_ line: String) -> Marker? {
        if isRule(line) { return nil }
        let ind = indent(line)
        let rest = line.drop(while: \.isWhitespace)
        guard let c = rest.first else { return nil }
        if "-*+–".contains(c) || Bullets.glyphs.contains(c) {
            let after = rest.dropFirst()
            guard after.first?.isWhitespace == true else { return nil }
            let sp = after.prefix(while: \.isWhitespace).count
            guard after.count > sp else { return nil }
            return Marker(indent: ind, ordered: false, number: 0, width: 1 + sp, content: String(after.dropFirst(sp)))
        }
        let digits = rest.prefix(while: { $0.isASCII && $0.isNumber })
        guard (1...3).contains(digits.count) else { return nil }
        let after = rest.dropFirst(digits.count)
        guard let p = after.first, p == "." || p == ")", after.dropFirst().first?.isWhitespace == true else { return nil }
        let body = after.dropFirst()
        let sp = body.prefix(while: \.isWhitespace).count
        guard body.count > sp else { return nil }
        return Marker(indent: ind, ordered: true, number: Int(digits) ?? 1,
                      width: digits.count + 1 + sp, content: String(body.dropFirst(sp)))
    }

    static func heading(_ line: String) -> (Int, String)? {
        guard indent(line) < 4 else { return nil }
        let t = line.trimmingCharacters(in: .whitespaces)
        let n = t.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(n), t.dropFirst(n).first?.isWhitespace == true else { return nil }
        var body = t.dropFirst(n).trimmingCharacters(in: .whitespaces)
        if let r = body.range(of: #"\s+#+$"#, options: .regularExpression) { body.removeSubrange(r) }
        return body.isEmpty ? nil : (n, body)
    }

    static func isRule(_ line: String) -> Bool {
        let t = line.filter { !$0.isWhitespace }
        guard t.count >= 3, let c = t.first, "-*_".contains(c) else { return false }
        return t.allSatisfy { $0 == c }
    }

    static func fence(_ line: String) -> String? {
        let t = line.drop(while: \.isWhitespace)
        for c in ["`", "~"] as [Character] {
            let n = t.prefix(while: { $0 == c }).count
            if n >= 3 && !t.dropFirst(n).contains(c) { return String(repeating: c, count: n) }
        }
        return nil
    }

    static func isTableRule(_ line: String) -> Bool {
        line.contains("-") && line.range(of: #"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$"#,
                                         options: .regularExpression) != nil && line.contains("|")
    }

    static func cells(_ line: String) -> [[Run]] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var out: [String] = [""], esc = false, code = false
        for c in t {
            if esc { out[out.count - 1] += c == "|" ? "|" : "\\\(c)"; esc = false; continue }
            if c == "\\" { esc = true; continue }
            if c == "`" { code.toggle() }
            if c == "|" && !code { out.append("") } else { out[out.count - 1].append(c) }
        }
        if esc { out[out.count - 1] += "\\" }
        return out.map { cell in
            inline(cell.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)).tidied()
        }
    }

    static func dedent(_ line: String, _ n: Int) -> String {
        var rest = line[...], remaining = n
        while remaining > 0, let c = rest.first, c.isWhitespace {
            remaining -= c == "\t" ? 4 : 1
            rest.removeFirst()
        }
        return String(rest)
    }

    static func blocks(_ lines: [String]) -> [Block] {
        var out: [Block] = [], para: [String] = [], i = 0
        func flush() {
            guard !para.isEmpty else { return }
            let runs = inline(joinSoft(para)).tidied()
            if !runs.isEmpty { out.append(.paragraph(runs)) }
            para = []
        }
        while i < lines.count {
            let line = lines[i]
            if isBlank(line) { flush(); i += 1; continue }
            if let f = fence(line) {
                flush()
                let ind = indent(line)
                var body: [String] = []
                i += 1
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix(f) && t.allSatisfy({ $0 == f.first }) { break }
                    body.append(dedent(lines[i], ind)); i += 1
                }
                i += 1
                out.append(.code(body.joined(separator: "\n")))
                continue
            }
            if let (n, t) = heading(line) { flush(); out.append(.heading(n, inline(t).tidied())); i += 1; continue }
            if isRule(line) { flush(); out.append(.rule); i += 1; continue }
            if line.contains("|"), i + 1 < lines.count, isTableRule(lines[i + 1]) {
                flush()
                var rows = [cells(line)]
                let width = rows[0].count
                i += 2
                while i < lines.count, !isBlank(lines[i]), lines[i].contains("|") { rows.append(cells(lines[i])); i += 1 }
                rows = rows.map { Array(($0 + Array(repeating: [], count: max(0, width - $0.count))).prefix(width)) }
                out.append(.table(rows: rows, hasHeader: true))
                continue
            }
            if line.drop(while: \.isWhitespace).hasPrefix(">") {
                flush()
                var inner: [String] = []
                while i < lines.count, !isBlank(lines[i]) {
                    var t = String(lines[i].drop(while: \.isWhitespace))
                    if t.hasPrefix(">") { t.removeFirst(); if t.hasPrefix(" ") { t.removeFirst() } }
                    else if marker(t) != nil || heading(t) != nil { break }
                    inner.append(t); i += 1
                }
                out.append(.quote(blocks(inner)))
                continue
            }
            if let m = marker(line) { flush(); out.append(list(lines, &i, m)); continue }
            para.append(line); i += 1
        }
        flush()
        return out
    }

    private static func list(_ lines: [String], _ i: inout Int, _ first: Marker) -> Block {
        var items: [ListItem] = []
        while i < lines.count, let m = marker(lines[i]),
              m.ordered == first.ordered, m.indent <= first.indent + 1 {
            var body = [m.content], blank = false
            i += 1
            while i < lines.count {
                let l = lines[i]
                if isBlank(l) { blank = true; body.append(dedent(l, m.indent + m.width)); i += 1; continue }
                let ind = indent(l)
                // Nested content may be indented less than CommonMark asks for: chat apps often use two spaces.
                let nested = ind >= m.indent + 2
                let lazy = !blank && marker(l) == nil && heading(l) == nil && fence(l) == nil && !isRule(l)
                guard nested || lazy else { break }
                body.append(dedent(l, min(ind, m.indent + m.width))); i += 1
                blank = false
            }
            var checked: Bool?
            if let r = body[0].range(of: #"^\[[ xX]\]\s+"#, options: .regularExpression) {
                checked = !body[0].hasPrefix("[ ]"); body[0].removeSubrange(r)
            }
            items.append(ListItem(blocks(body), checked: checked))
        }
        return .list(ordered: first.ordered, start: first.ordered ? first.number : 1, items: items)
    }

    /// Hard-wrapped prose is re-flowed; short lines (addresses, sign-offs) keep their breaks.
    private static func joinSoft(_ lines: [String]) -> String {
        var out = ""
        for (i, l) in lines.enumerated() {
            let t = l.trimmingCharacters(in: .whitespaces)
            if i == 0 { out = t; if l.hasSuffix("  ") { out += "  " }; continue }
            let hard = out.hasSuffix("  ") || out.hasSuffix("\\") || lines[i - 1].count < 60
            while out.last == " " || (hard && out.last == "\\") { out.removeLast() }
            out += (hard ? "\n" : " ") + t
            if l.hasSuffix("  ") { out += "  " }
        }
        return out
    }

    // MARK: Inline

    static func inline(_ s: String) -> [Run] { inline(Array(s), Run("")) }

    private static func inline(_ c: [Character], _ style: Run) -> [Run] {
        var out: [Run] = [], buf = "", i = 0
        func flush() { if !buf.isEmpty { var r = style; r.text = buf; out.append(r); buf = "" } }
        func at(_ k: Int) -> Character? { c.indices.contains(k) ? c[k] : nil }
        func matches(_ d: [Character], _ k: Int) -> Bool { k >= 0 && k + d.count <= c.count && Array(c[k..<k + d.count]) == d }

        func close(_ d: [Character], from: Int) -> Int? {
            var k = from
            while k + d.count <= c.count {
                if c[k] == "\\" { k += 2; continue }
                if c[k] == "`" {
                    if let e = c[(k + 1)...].firstIndex(of: "`") { k = e + 1; continue }
                }
                if d.count == 1, c[k] == d[0], at(k + 1) == d[0] {      // ** inside *…*
                    var e = k; while at(e) == d[0] { e += 1 }
                    if (e - k) % 2 == 0 { k = e; continue }
                    k = e - 1
                }
                if matches(d, k), k > from, !c[k - 1].isWhitespace {
                    if d.count == 2 && at(k + 2) == d[0] { k += 1 } // *** closes the inner * first
                    if d[0] == "_", let n = at(k + d.count), n.isLetter || n.isNumber { k += d.count; continue }
                    return k
                }
                k += 1
            }
            return nil
        }

        while i < c.count {
            let ch = c[i]
            if ch == "\\", let n = at(i + 1), n.isASCII, n.isPunctuation || n.isSymbol { buf.append(n); i += 2; continue }
            if ch == "`" {
                let n = c[i...].prefix(while: { $0 == "`" }).count
                let d = Array(repeating: Character("`"), count: n)
                var k = i + n
                while k < c.count {
                    let m = c[k...].prefix(while: { $0 == "`" }).count
                    if m == d.count { break }
                    k += max(m, 1)
                }
                if k < c.count {
                    flush()
                    var r = style; r.code = true
                    r.text = String(c[(i + n)..<k])
                    if n > 1 { r.text = r.text.trimmingCharacters(in: .whitespaces) }
                    out.append(r); i = k + n; continue
                }
                buf += String(d); i += n; continue
            }
            var handled = false
            for (d, apply) in delimiters where matches(d, i) {
                guard let n = at(i + d.count), !n.isWhitespace else { continue }
                if d[0] == "_", let p = at(i - 1), p.isLetter || p.isNumber { continue }
                if d.count == 1, n == d[0] { continue }
                guard let e = close(d, from: i + d.count) else { continue }
                flush()
                var st = style; apply(&st)
                out += inline(Array(c[(i + d.count)..<e]), st)
                i = e + d.count; handled = true; break
            }
            if handled { continue }
            let isImage = ch == "!" && at(i + 1) == "["
            if ch == "[" || isImage {
                let s = i + (isImage ? 2 : 1)
                if let (label, url, end) = link(c, s) {
                    flush()
                    var st = style; if !isImage { st.link = url }
                    out += inline(label, st); i = end; continue
                }
            }
            if ch == "<", let e = c[i...].firstIndex(of: ">") {
                let u = String(c[(i + 1)..<e])
                if u.range(of: #"^(https?://|mailto:)\S+$"#, options: .regularExpression) != nil {
                    flush(); var r = style; r.text = u; r.link = u; out.append(r); i = e + 1; continue
                }
            }
            buf.append(ch); i += 1
        }
        flush()
        return out
    }

    private static let delimiters: [([Character], (inout Run) -> Void)] = [
        (["*", "*"], { $0.bold = true }), (["_", "_"], { $0.bold = true }),
        (["~", "~"], { $0.strike = true }),
        (["*"], { $0.italic = true }), (["_"], { $0.italic = true }),
    ]

    private static func link(_ c: [Character], _ s: Int) -> ([Character], String, Int)? {
        var depth = 1, k = s
        while k < c.count {
            if c[k] == "[" { depth += 1 } else if c[k] == "]" { depth -= 1; if depth == 0 { break } }
            k += 1
        }
        guard k + 1 < c.count, c[k + 1] == "(" else { return nil }
        var e = k + 2; depth = 1
        while e < c.count {
            if c[e] == "(" { depth += 1 } else if c[e] == ")" { depth -= 1; if depth == 0 { break } }
            e += 1
        }
        guard e < c.count else { return nil }
        let url = String(c[(k + 2)..<e]).split(separator: " ").first.map(String.init) ?? ""
        return url.isEmpty ? nil : (Array(c[s..<k]), url, e + 1)
    }
}
