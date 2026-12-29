import Foundation

public struct Look: Equatable {
    public var font: String        // body font written into rich text
    public var size: Double        // points
    public init(font: String = "Aptos", size: Double = 12) { self.font = font; self.size = size }
    static let headingScale: [Double] = [1.6, 1.35, 1.15, 1.0, 1.0, 1.0]
}

func esc(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
}

private func box(_ c: Bool?) -> [Run] { c.map { [Run($0 ? "☑ " : "☐ ")] } ?? [] }

/// Adds a checkbox to the first paragraph of an item.
private func itemBlocks(_ it: ListItem) -> [Block] {
    guard it.checked != nil else { return it.blocks }
    if case .paragraph(let r)? = it.blocks.first { return [.paragraph(box(it.checked) + r)] + it.blocks.dropFirst() }
    return [.paragraph(box(it.checked))] + it.blocks
}

// MARK: - Semantic HTML (Slack, Outlook, Mail, Notes, Google Docs …)

public enum HTMLOut {
    public static func render(_ blocks: [Block]) -> String {
        "<meta charset=\"utf-8\">" + blocks.map(block).joined()
    }

    static func runs(_ rs: [Run]) -> String {
        rs.map { r in
            var t = esc(r.text).replacingOccurrences(of: "\n", with: "<br>")
            if r.code { t = "<code>\(t)</code>" }
            if r.strike { t = "<s>\(t)</s>" }
            if r.italic { t = "<em>\(t)</em>" }
            if r.bold { t = "<strong>\(t)</strong>" }
            if let l = r.link { t = "<a href=\"\(esc(l))\">\(t)</a>" }
            return t
        }.joined()
    }

    static func block(_ b: Block) -> String {
        switch b {
        case .paragraph(let r): return "<p>\(runs(r))</p>"
        case .heading(let n, let r): return "<h\(n)>\(runs(r))</h\(n)>"
        case .rule: return "<hr>"
        case .code(let s): return "<pre><code>\(esc(s))</code></pre>"
        case .quote(let bs): return "<blockquote>\(bs.map(block).joined())</blockquote>"
        case .list(let o, let s, let items):
            let body = items.map { it -> String in
                let inner = itemBlocks(it).enumerated().map { i, b -> String in
                    if i == 0, case .paragraph(let r) = b { return runs(r) }
                    return block(b)
                }.joined()
                return "<li>\(inner)</li>"
            }.joined()
            return o ? "<ol\(s == 1 ? "" : " start=\"\(s)\"")>\(body)</ol>" : "<ul>\(body)</ul>"
        case .table(let rows, let header):
            return "<table>" + rows.enumerated().map { i, row in
                let t = header && i == 0 ? "th" : "td"
                return "<tr>" + row.map { "<\(t)>\(runs($0))</\(t)>" }.joined() + "</tr>"
            }.joined() + "</table>"
        }
    }
}

// MARK: - RTF with native Word lists

public enum RTFOut {
    /// `native` leaves fonts and headings to the destination document's own styles (Word).
    public static func render(_ blocks: [Block], look: Look, native: Bool = false) -> String {
        var w = Writer(look: look, native: native); return w.document(blocks)
    }

    struct Writer {
        let look: Look
        let native: Bool
        var body = ""
        var lists: [(ordered: [Bool], starts: [Int])] = []
        static let step = 360

        init(look: Look, native: Bool) { self.look = look; self.native = native }

        mutating func document(_ blocks: [Block]) -> String {
            emit(blocks, indent: 0)
            var s = "{\\rtf1\\ansi\\ansicpg1252\\uc1\\deff0"
            s += "{\\fonttbl{\\f0\\fnil \(Self.text(look.font));}{\\f1\\fmodern Menlo;}{\\f2\\ftech\\fcharset2 Symbol;}{\\f3\\fmodern Courier New;}{\\f4\\fnil\\fcharset2 Wingdings;}}"
            s += "{\\colortbl;\\red5\\green99\\blue193;\\red242\\green242\\blue242;\\red191\\green191\\blue191;\\red89\\green89\\blue89;}"
            if native {
                s += "{\\stylesheet{\\s0\\f0\\fs\(Int(look.size * 2)) Normal;}"
                for n in 1...6 { s += "{\\s\(n)\\f0\\fs\(Int(look.size * 2))\\outlinelevel\(n - 1)\\sbasedon0\\snext0 heading \(n);}" }
                s += "{\\s7\\f0\\fs\(Int(look.size * 2))\\sbasedon0\\snext7 List Paragraph;}}"
            }
            if !lists.isEmpty {
                s += "{\\*\\listtable" + lists.enumerated().map { Self.definition($0.offset + 1, $0.element) }.joined() + "}"
                s += "{\\*\\listoverridetable" + lists.indices.map { "{\\listoverride\\listid\($0 + 1)\\listoverridecount0\\ls\($0 + 1)}" }.joined() + "}"
            }
            return s + "\n" + body + "}"
        }

        static func text(_ s: String) -> String {
            var o = ""
            for u in s.utf16 {
                switch u {
                case 0x5C: o += "\\\\"
                case 0x7B: o += "\\{"
                case 0x7D: o += "\\}"
                case 0x0A: o += "\\line "
                case 0x09: o += "\\tab "
                case 0x20..<0x7F: o += String(UnicodeScalar(UInt8(u)))
                case 0..<0x20: break
                default: o += "\\u\(Int16(bitPattern: u))?"
                }
            }
            return o
        }

        static func bullet(_ level: Int) -> (font: Int, code: Int, plain: String) {
            [(2, 0xF0B7, "\\'b7"), (3, 0x6F, "o"), (4, 0xF0A7, "\\'a7")][level % 3]
        }

        static func definition(_ id: Int, _ l: (ordered: [Bool], starts: [Int])) -> String {
            var s = "{\\list\\listtemplateid\(id)\\listhybrid"
            for lv in 0..<9 {
                let pos = "\\fi-\(step)\\li\(step * 2 * (lv + 1) - step * lv)\\lin\(step * 2 * (lv + 1) - step * lv)"
                if l.ordered[lv] {
                    let kind = [0, 4, 2][lv % 3]            // 1. a. i.
                    s += "{\\listlevel\\levelnfc\(kind)\\levelnfcn\(kind)\\leveljc0\\leveljcn0\\levelfollow0\\levelstartat\(l.starts[lv])\\levelspace0\\levelindent0"
                    s += "{\\leveltext\\'02\\'0\(lv).;}{\\levelnumbers\\'01;}\(pos)}"
                } else {
                    let b = bullet(lv)
                    let ch = b.code == 0x6F ? "o" : "\\u\(Int(Int16(bitPattern: UInt16(b.code)))) ?"
                    s += "{\\listlevel\\levelnfc23\\levelnfcn23\\leveljc0\\leveljcn0\\levelfollow0\\levelstartat1\\levelspace0\\levelindent0"
                    s += "{\\leveltext\\'01\(ch);}{\\levelnumbers;}\\f\(b.font)\(pos)}"
                }
            }
            return s + "{\\listname ;}\\listid\(id)}"
        }

        func runs(_ rs: [Run], size: Double? = nil, bold: Bool = false) -> String {
            rs.map { r in
                var c = r.code ? "\\f1" : "\\f0"
                if !native || r.code { c += "\\fs\(Int(((size ?? look.size) * (r.code ? 0.9 : 1) * 2).rounded()))" } else { c = "\\fs\(Int(look.size * 2))" }
                if r.bold || bold { c += "\\b" }
                if r.italic { c += "\\i" }
                if r.strike { c += "\\strike" }
                guard let l = r.link else { return "{\(c) \(Self.text(r.text))}" }
                let url = Self.text(l.replacingOccurrences(of: "\"", with: "%22"))
                return "{\\field{\\*\\fldinst{HYPERLINK \"\(url)\"}}{\\fldrslt{\(c)\\cf1\\ul \(Self.text(r.text))}}}"
            }.joined()
        }

        mutating func para(_ props: String, _ content: String) { body += "\\pard\\plain\(props) \(content)\\par\n" }

        mutating func emit(_ blocks: [Block], indent: Int, tight: Bool = false) {
            for (i, b) in blocks.enumerated() {
                // Two tables in a row would merge into one.
                if i > 0, case .table = b, case .table = blocks[i - 1] { para("", "") }
                switch b {
                case .paragraph(let r): para("\\li\(indent)\\sa\(tight ? 60 : 160)", runs(r))
                case .heading(let n, let r) where native:
                    para("\\s\(n)\\outlinelevel\(n - 1)", runs(r))
                case .heading(let n, let r):
                    para("\\li\(indent)\\sb\(n < 3 ? 240 : 160)\\sa80\\keepn\\outlinelevel\(n - 1)", runs(r, size: look.size * Look.headingScale[n - 1], bold: true))
                case .rule: para("\\li\(indent)\\sa160\\brdrb\\brdrs\\brdrw10\\brsp20\\brdrcf3", "")
                case .code(let s):
                    para("\\li\(indent)\\sa160\\cbpat2", runs([Run(s, code: true)]))
                case .quote(let bs): emit(bs, indent: indent + 480)
                case .list(let o, let s, let items):
                    lists.append((ordered: Array(repeating: false, count: 9), starts: Array(repeating: 1, count: 9)))
                    list(o, s, items, level: 0, id: lists.count, base: indent)
                case .table(let rows, let header): table(rows, header)
                }
            }
        }

        private mutating func list(_ ordered: Bool, _ start: Int, _ items: [ListItem], level: Int, id: Int, base: Int) {
            let lv = min(level, 8)
            lists[id - 1].ordered[lv] = ordered
            lists[id - 1].starts[lv] = start
            let li = base + Self.step * (lv + 2)
            for (n, it) in items.enumerated() {
                var bs = itemBlocks(it)[...]
                var first: [Run] = []
                if case .paragraph(let r)? = bs.first { first = r; bs = bs.dropFirst() }
                else if case .heading(_, let r)? = bs.first { first = r.map { var c = $0; c.bold = true; return c }; bs = bs.dropFirst() }
                let b = Self.bullet(lv)
                let label = ordered ? "{\\listtext\\f0 \(Self.number(start + n, lv)).\\tab}" : "{\\listtext\\f\(b.font) \(b.plain)\\tab}"
                let last = n == items.count - 1 && level == 0 && bs.isEmpty
                body += "\\pard\\plain\(native ? "\\s7" : "")\\fi-\(Self.step)\\li\(li)\\lin\(li)\\sa\(last ? 160 : 40)\\ls\(id)\\ilvl\(lv) \(label)\(runs(first))\\par\n"
                for b in bs {
                    if case .list(let o, let s, let sub) = b {
                        // One Word list has one numbering style per level, so a clash starts a new list.
                        let deeper = min(lv + 1, 8)
                        if used(id, deeper) && (lists[id - 1].ordered[deeper] != o || (o && lists[id - 1].starts[deeper] != s)) {
                            lists.append((ordered: Array(repeating: false, count: 9), starts: Array(repeating: 1, count: 9)))
                            list(o, s, sub, level: level + 1, id: lists.count, base: base)
                        } else { list(o, s, sub, level: level + 1, id: id, base: base) }
                    } else { emit([b], indent: li, tight: true) }
                }
            }
        }

        private func used(_ id: Int, _ lv: Int) -> Bool { body.contains("\\ls\(id)\\ilvl\(lv) ") }

        static func number(_ n: Int, _ level: Int) -> String {
            switch level % 3 {
            case 1: return String(repeating: String(UnicodeScalar(UInt8(97 + (max(n, 1) - 1) % 26))), count: (max(n, 1) - 1) / 26 + 1)
            case 2:
                var left = n, o = ""
                for (v, s) in [(1000, "m"), (900, "cm"), (500, "d"), (400, "cd"), (100, "c"), (90, "xc"), (50, "l"), (40, "xl"), (10, "x"), (9, "ix"), (5, "v"), (4, "iv"), (1, "i")] {
                    while left >= v { o += s; left -= v }
                }
                return o
            default: return String(n)
            }
        }

        private mutating func table(_ rows: [[[Run]]], _ header: Bool) {
            guard let cols = rows.first?.count, cols > 0 else { return }
            let width = 9360 / cols
            for (i, row) in rows.enumerated() {
                let head = header && i == 0
                body += "\\trowd\\trgaph108\\trleft0\\trautofit1" + (head ? "\\trhdr" : "")
                for c in 0..<cols {
                    for side in ["t", "l", "b", "r"] { body += "\\clbrdr\(side)\\brdrs\\brdrw10\\brdrcf3" }
                    if head { body += "\\clcbpat2" }
                    body += "\\cellx\(width * (c + 1))"
                }
                body += "\n"
                for cell in row { body += "\\pard\\plain\\intbl\\sb40\\sa40 \(runs(cell, bold: head))\\cell\n" }
                body += "\\row\n"
            }
        }
    }
}

// MARK: - Plain text and Markdown

public enum TextOut {
    /// Readable text without Markdown symbols.
    public static func plain(_ blocks: [Block]) -> String { render(blocks, md: false) }
    public static func markdown(_ blocks: [Block]) -> String { render(blocks, md: true) }

    static func runs(_ rs: [Run], _ md: Bool) -> String {
        guard md else { return rs.map { r in
            if let l = r.link, l != r.text, !l.hasSuffix(r.text) { return "\(r.text) (\(l))" }
            return r.text
        }.joined() }
        return rs.map { r in
            // Markers must hug the words, so outer spaces move outside them.
            let lead = r.text.prefix(while: \.isWhitespace)
            var t = String(r.text.dropFirst(lead.count)), trail = ""
            while let c = t.last, c.isWhitespace { trail = String(c) + trail; t.removeLast() }
            guard !t.isEmpty else { return r.text }
            if r.code { t = "`\(t)`" }
            if r.strike { t = "~~\(t)~~" }
            if r.italic { t = "*\(t)*" }
            if r.bold { t = "**\(t)**" }
            if let l = r.link { t = l == r.text ? l : "[\(t)](\(l))" }
            return lead + t + trail
        }.joined().replacingOccurrences(of: "\n", with: "  \n")
    }

    static func render(_ blocks: [Block], md: Bool) -> String {
        blocks.map { b -> String in
            switch b {
            case .paragraph(let r): return runs(r, md)
            case .heading(let n, let r): return (md ? String(repeating: "#", count: n) + " " : "") + runs(r, md)
            case .rule: return md ? "---" : "———"
            case .code(let s): return md ? "```\n\(s)\n```" : s
            case .quote(let bs):
                return render(bs, md: md).components(separatedBy: "\n").map { (md ? "> " : "    ") + $0 }.joined(separator: "\n")
            case .list(let o, let s, let items):
                return items.enumerated().map { i, it in
                    let mark = o ? "\(s + i). " : (md ? "- " : "• ")
                    let check = it.checked.map { md ? ($0 ? "[x] " : "[ ] ") : ($0 ? "☑ " : "☐ ") } ?? ""
                    let pad = String(repeating: " ", count: md ? mark.count : 4)
                    var text = ""
                    for (k, b) in it.blocks.enumerated() {
                        if k > 0 { if case .list = b { text += "\n" } else { text += md ? "\n\n" : "\n" } }
                        text += render([b], md: md)
                    }
                    let ls = text.components(separatedBy: "\n")
                    return mark + check + ([ls[0]] + ls.dropFirst().map { $0.isEmpty ? "" : pad + $0 }).joined(separator: "\n")
                }.joined(separator: "\n")
            case .table(let rows, let header):
                if !md { return rows.map { $0.map { runs($0, false).replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\t") }.joined(separator: "\n") }
                var ls = rows.map { "| " + $0.map { runs($0, true).replacingOccurrences(of: "  \n", with: "<br>").replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |" }
                let cols = rows.first?.count ?? 0
                if !header { ls.insert("|" + String(repeating: "  |", count: cols), at: 0) }
                ls.insert("|" + String(repeating: " --- |", count: cols), at: 1)
                return ls.joined(separator: "\n")
            }
        }.joined(separator: "\n\n")
    }
}
