import Foundation

/// A stretch of text with one set of styles. "\n" inside `text` is a line break.
public struct Run: Equatable {
    public var text: String
    public var bold = false
    public var italic = false
    public var strike = false
    public var code = false
    public var link: String?

    public init(_ text: String, bold: Bool = false, italic: Bool = false,
                strike: Bool = false, code: Bool = false, link: String? = nil) {
        self.text = text; self.bold = bold; self.italic = italic
        self.strike = strike; self.code = code; self.link = link
    }

    func sameStyle(as o: Run) -> Bool {
        bold == o.bold && italic == o.italic && strike == o.strike && code == o.code && link == o.link
    }
}

public struct ListItem: Equatable {
    public var blocks: [Block]
    public var checked: Bool?
    public init(_ blocks: [Block], checked: Bool? = nil) { self.blocks = blocks; self.checked = checked }
}

public indirect enum Block: Equatable {
    case paragraph([Run])
    case heading(Int, [Run])
    case list(ordered: Bool, start: Int, items: [ListItem])
    case code(String)
    case quote([Block])
    case table(rows: [[[Run]]], hasHeader: Bool)
    case rule
}

extension Array where Element == Run {
    public var plain: String { map(\.text).joined() }

    /// Joins neighbours that share a style and trims the outer whitespace.
    func tidied() -> [Run] {
        var out: [Run] = []
        for r in self where !r.text.isEmpty {
            if let last = out.last, last.sameStyle(as: r) { out[out.count - 1].text += r.text }
            else { out.append(r) }
        }
        while let f = out.first, !f.code {
            let t = String(f.text.drop(while: \.isWhitespace))
            if t.isEmpty { out.removeFirst() } else { out[0].text = t; break }
        }
        while let l = out.last, !l.code {
            var t = l.text
            while t.last?.isWhitespace == true { t.removeLast() }
            if t.isEmpty { out.removeLast() } else { out[out.count - 1].text = t; break }
        }
        return out
    }

    /// Splits at line breaks, keeping styles.
    func lines() -> [[Run]] {
        var out: [[Run]] = [[]]
        for r in self {
            for (i, part) in r.text.components(separatedBy: "\n").enumerated() {
                if i > 0 { out.append([]) }
                if !part.isEmpty { var c = r; c.text = part; out[out.count - 1].append(c) }
            }
        }
        return out
    }

    func droppingPrefix(_ n: Int) -> [Run] {
        var left = n, out: [Run] = []
        for r in self {
            if left >= r.text.count { left -= r.text.count; continue }
            var c = r; c.text = String(r.text.dropFirst(left)); left = 0
            out.append(c)
        }
        return out
    }
}

enum Bullets {
    static let glyphs: Set<Character> = ["•", "◦", "▪", "▫", "‣", "⁃", "●", "○", "■", "·", "∙", "\u{F0B7}"]

    /// Turns paragraphs that merely look like bullets ("• text") into real lists.
    static func promote(_ blocks: [Block]) -> [Block] {
        var out: [Block] = []
        func addItem(_ runs: [Run]) {
            let item = ListItem([.paragraph(runs)])
            if case .list(false, let s, let items)? = out.last {
                out[out.count - 1] = .list(ordered: false, start: s, items: items + [item])
            } else {
                out.append(.list(ordered: false, start: 1, items: [item]))
            }
        }
        for b in blocks {
            switch b {
            case .paragraph(let runs):
                let lines = runs.lines()
                guard lines.contains(where: { isFake($0.plain) }) else { out.append(b); continue }
                var pending: [Run] = []
                func flush() {
                    let t = pending.tidied()
                    if !t.isEmpty { out.append(.paragraph(t)) }
                    pending = []
                }
                for line in lines {
                    if isFake(line.plain) {
                        flush()
                        let s = line.plain
                        let lead = s.prefix(while: \.isWhitespace).count
                        addItem(line.droppingPrefix(lead + 1).tidied())
                    } else {
                        if !pending.isEmpty { pending.append(Run("\n")) }
                        pending += line
                    }
                }
                flush()
            case .list(let o, let s, let items):
                out.append(.list(ordered: o, start: s,
                                 items: items.map { ListItem(promote($0.blocks), checked: $0.checked) }))
            case .quote(let inner): out.append(.quote(promote(inner)))
            default: out.append(b)
            }
        }
        return out
    }

    private static func isFake(_ s: String) -> Bool {
        let t = s.drop(while: \.isWhitespace)
        guard let c = t.first, glyphs.contains(c), let n = t.dropFirst().first else { return false }
        return n.isWhitespace
    }
}
