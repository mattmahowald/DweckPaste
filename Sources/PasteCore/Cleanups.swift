import Foundation

/// Tidying done to text on its way into another app. The history keeps what was copied.
/// Code is never changed: fenced blocks, `inline code`, and their HTML equivalents.
public struct Cleanups: Equatable, Codable {
    public enum Quotes: String, Codable, CaseIterable { case keep, straight, curly }
    public var trackers = false     // take tracking parameters out of links
    public var invisibles = false   // zero-width characters and non-breaking spaces
    public var spacing = false      // outer blank space and runs of blank lines
    public var quotes = Quotes.keep

    public init(trackers: Bool = false, invisibles: Bool = false, spacing: Bool = false, quotes: Quotes = .keep) {
        self.trackers = trackers; self.invisibles = invisibles; self.spacing = spacing; self.quotes = quotes
    }
    public static let none = Cleanups()
    /// Only the two that remove what nobody meant to copy.
    public static let standard = Cleanups(trackers: true, invisibles: true)
    public var isEmpty: Bool { self == .none }

    // MARK: Plain text

    /// Text as it was copied, which may be Markdown.
    public func apply(_ text: String) -> String {
        guard !isEmpty else { return text }
        var lines: [(text: String, code: Bool)] = [], prose: [String] = [], fence: String?, context = Context()
        func flush() {
            guard !prose.isEmpty else { return }
            lines += span(prose.joined(separator: "\n"), &context).components(separatedBy: "\n").map { ($0, false) }
            prose = []
        }
        for line in text.components(separatedBy: "\n") {
            if let open = fence {
                lines.append((line, true))
                if let f = Markdown.fence(line), f.hasPrefix(open), line.trimmingCharacters(in: .whitespaces) == f { fence = nil }
            } else if let f = Markdown.fence(line) {
                flush(); fence = f; lines.append((line, true)); context = Context()
            } else { prose.append(line) }
        }
        flush()
        return spacing ? Self.spaced(lines) : lines.map(\.text).joined(separator: "\n")
    }

    /// Prose between code blocks. `inline code` is stepped over.
    private func span(_ s: String, _ context: inout Context) -> String {
        var out = "", rest = s[...]
        while let tick = rest.firstIndex(of: "`") {
            let marks = rest[tick...].prefix(while: { $0 == "`" })
            guard let close = rest[marks.endIndex...].range(of: String(marks)) else { break }
            out += characters(String(rest[..<tick]), &context) + rest[tick..<close.upperBound]
            context.before = "`"
            rest = rest[close.upperBound...]
        }
        return out + characters(String(rest), &context)
    }

    /// What came just before, so quotes know which way to face across styled runs.
    struct Context { var before: Character? }

    func characters(_ s: String, _ context: inout Context) -> String {
        var t = s
        if trackers { t = Self.withoutTrackers(in: t) }
        if invisibles { t = Self.withoutInvisibles(t) }
        switch quotes {
        case .keep: break
        case .straight: t = Self.straightened(t)
        case .curly: t = Self.curled(t, after: context.before)
        }
        if let l = t.last { context.before = l }
        return t
    }

    // MARK: Understood copies

    public func apply(_ blocks: [Block]) -> [Block] {
        guard !isEmpty else { return blocks }
        return blocks.compactMap { b -> Block? in
            switch b {
            case .paragraph(let r): let t = runs(r); return t.isEmpty && !r.isEmpty ? nil : .paragraph(t)
            case .heading(let n, let r): return .heading(n, runs(r))
            case .list(let o, let s, let items): return .list(ordered: o, start: s, items: items.map { ListItem(apply($0.blocks), checked: $0.checked) })
            case .quote(let inner): return .quote(apply(inner))
            case .table(let rows, let header): return .table(rows: rows.map { $0.map(runs) }, hasHeader: header)
            case .code, .rule: return b
            }
        }
    }

    private func runs(_ rs: [Run]) -> [Run] {
        var context = Context()
        let out = rs.map { r -> Run in
            var r = r
            if r.code { context.before = r.text.last ?? context.before; return r }
            if trackers, let l = r.link { r.link = Self.withoutTrackers(l) }
            r.text = characters(r.text, &context)
            if spacing { r.text = r.text.replacingOccurrences(of: #"\n([ \t]*\n){2,}"#, with: "\n\n", options: .regularExpression) }
            return r
        }
        return spacing || invisibles ? out.tidied() : out
    }

    // MARK: HTML

    /// The same page with its words tidied. Tags, styles and code are passed through as they are.
    public func apply(html s: String) -> String {
        guard trackers || invisibles || quotes != .keep else { return s }
        var out = "", i = s.startIndex, code = 0, context = Context()
        while i < s.endIndex {
            guard s[i] == "<" else {
                let end = s[i...].firstIndex(of: "<") ?? s.endIndex, raw = String(s[i..<end])
                let (text, unknown) = Self.decoded(raw), clean = code > 0 ? text : characters(text, &context)
                out += clean == text ? raw : Self.escaped(clean, unknown)
                i = end; continue
            }
            if s[i...].hasPrefix("<!--") {
                let end = s[i...].range(of: "-->")?.upperBound ?? s.endIndex
                out += s[i..<end]; i = end; continue
            }
            guard let close = Self.tagEnd(s, i) else { out += s[i...]; break }
            var tag = String(s[i...close])
            let closing = tag.hasPrefix("</"), name = tag.dropFirst(closing ? 2 : 1).prefix(while: { $0.isLetter || $0.isNumber }).lowercased()
            i = s.index(after: close)
            if ["script", "style"].contains(name), !closing {
                // Their contents aren't HTML, so "<" inside means nothing.
                let end = s[i...].range(of: "</" + name, options: .caseInsensitive)?.lowerBound ?? s.endIndex
                out += tag + s[i..<end]; i = end; continue
            }
            if Self.codeTags.contains(name), !tag.hasSuffix("/>") { code = max(0, code + (closing ? -1 : 1)) }
            if HTML.blockTags.contains(name) || name == "br" { context = Context() }
            if trackers, code == 0, name == "a", !closing { tag = Self.cleanHref(tag) }
            out += tag
        }
        return out
    }

    private static let codeTags: Set<String> = ["pre", "code", "kbd", "samp", "tt", "textarea"]

    /// The ">" that ends the tag starting at `i`, not one inside a quoted attribute.
    private static func tagEnd(_ s: String, _ i: String.Index) -> String.Index? {
        var quote: Character?, k = s.index(after: i)
        while k < s.endIndex {
            let c = s[k]
            if let q = quote { if c == q { quote = nil } }
            else if c == "\"" || c == "'" { quote = c }
            else if c == ">" { return k }
            k = s.index(after: k)
        }
        return nil
    }

    private static let hrefRE = try! NSRegularExpression(pattern: #"(\shref\s*=\s*)(?:"([^"]*)"|'([^']*)')"#, options: .caseInsensitive)
    private static func cleanHref(_ tag: String) -> String {
        guard let m = hrefRE.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
              let value = Range(m.range(at: 2), in: tag) ?? Range(m.range(at: 3), in: tag) else { return tag }
        let url = HTML.unescape(String(tag[value])), clean = withoutTrackers(url)
        return clean == url ? tag : tag.replacingCharacters(in: value, with: escaped(clean).replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&#39;"))
    }

    private static let entityRE = try! NSRegularExpression(pattern: "&#?[A-Za-z0-9]+;")
    private static let placeholder: UInt32 = 0xF0000        // private use, far from anything real
    /// Text with its entities read. Ones this app doesn't know are set aside and put back untouched.
    private static func decoded(_ raw: String) -> (String, [String]) {
        guard raw.contains("&") else { return (raw, []) }
        var out = "", unknown: [String] = [], at = raw.startIndex
        for m in entityRE.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
            guard let r = Range(m.range, in: raw) else { continue }
            let entity = String(raw[r]), value = HTML.unescape(entity)
            out += raw[at..<r.lowerBound]; at = r.upperBound
            if value != entity { out += value } else if let u = Unicode.Scalar(placeholder + UInt32(unknown.count)) { out.unicodeScalars.append(u); unknown.append(entity) }
        }
        return (out + raw[at...], unknown)
    }

    /// Numbers for everything outside ASCII, so the result reads the same whatever encoding the reader assumes.
    private static func escaped(_ s: String, _ unknown: [String] = []) -> String {
        var o = ""
        for u in s.unicodeScalars {
            switch u {
            case "&": o += "&amp;"
            case "<": o += "&lt;"
            case ">": o += "&gt;"
            default:
                if u.isASCII { o.unicodeScalars.append(u) }
                else if u.value >= placeholder, unknown.indices.contains(Int(u.value - placeholder)) { o += unknown[Int(u.value - placeholder)] }
                else { o += "&#\(u.value);" }
            }
        }
        return o
    }

    // MARK: The clean-ups themselves

    /// Parameters that only say where a click came from. Names must match exactly; anything else is the site's own.
    static let trackerNames: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "twclid", "ttclid", "yclid", "li_fat_id", "igshid", "igsh",
        "mc_cid", "mc_eid", "_hsenc", "_hsmi", "__hssc", "__hstc", "__hsfp", "hsctatracking", "mkt_tok", "oly_anon_id", "oly_enc_id",
        "vero_id", "vero_conv", "_openstat", "srsltid", "_ga", "_gl",
    ]
    static func isTracker(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("utm_") && n.count > 4 || trackerNames.contains(n)
    }

    /// One web address without its tracking parameters. Everything else stays exactly as written.
    public static func withoutTrackers(_ url: String) -> String {
        guard url.lowercased().hasPrefix("http://") || url.lowercased().hasPrefix("https://"), let q = url.firstIndex(of: "?") else { return url }
        let hash = url[q...].firstIndex(of: "#") ?? url.endIndex
        if url[..<q].contains("#") { return url }       // the "?" belongs to the fragment
        let parts = url[url.index(after: q)..<hash].split(separator: "&", omittingEmptySubsequences: false)
        let kept = parts.filter { !isTracker(String($0.prefix(while: { $0 != "=" }))) }
        guard kept.count < parts.count else { return url }
        return url[..<q] + (kept.isEmpty ? "" : "?" + kept.joined(separator: "&")) + url[hash...]
    }

    private static let urlRE = try! NSRegularExpression(pattern: #"https?://[^\s<>"“”‘’`]+"#, options: .caseInsensitive)
    /// Every web address in a piece of writing.
    static func withoutTrackers(in text: String) -> String {
        guard text.contains("?"), text.range(of: "http", options: .caseInsensitive) != nil else { return text }
        var out = "", at = text.startIndex
        for m in urlRE.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r = Range(m.range, in: text) else { continue }
            let url = address(text[r])
            out += text[at..<url.startIndex] + withoutTrackers(String(url)); at = url.endIndex
        }
        return out + text[at...]
    }
    /// Leaves off the punctuation that follows an address in a sentence, and a bracket that closes one opened before it.
    private static func address(_ s: Substring) -> Substring {
        var s = s
        while let l = s.last {
            if ".,;:!?'*_~".contains(l) { s = s.dropLast(); continue }
            if let open = [")": "(", "]": "[", "}": "{"][l], s.filter({ $0 == l }).count > s.filter({ String($0) == open }).count { s = s.dropLast(); continue }
            break
        }
        return s
    }

    /// Zero-width characters go, and non-breaking spaces become ordinary ones.
    /// A joiner between two non-ASCII characters is kept: emoji, Arabic, Persian and Indic scripts need it.
    public static func withoutInvisibles(_ s: String) -> String {
        let u = Array(s.unicodeScalars)
        guard u.contains(where: { $0.value == 0xA0 || $0.value == 0xAD || (0x200B...0x200D).contains($0.value) || $0.value == 0x202F || $0.value == 0x2060 || $0.value == 0xFEFF }) else { return s }
        var out = String.UnicodeScalarView()
        for (i, c) in u.enumerated() {
            switch c.value {
            case 0x200B, 0x2060, 0xFEFF, 0xAD: continue
            case 0x200C, 0x200D:
                let needed = i > 0 && i + 1 < u.count && !u[i - 1].isASCII && !u[i + 1].isASCII
                if needed { out.append(c) }
            case 0xA0, 0x202F: out.append(" ")
            default: out.append(c)
            }
        }
        return String(out)
    }

    public static func straightened(_ s: String) -> String {
        String(s.map { c -> Character in "“”„‟".contains(c) ? "\"" : "‘’‚‛".contains(c) ? "'" : c })
    }

    /// Opening after a space, a bracket or a dash; closing, or an apostrophe, anywhere else.
    public static func curled(_ s: String, after before: Character? = nil) -> String {
        var out = "", prev = before
        for c in s {
            let opens = prev.map { $0.isWhitespace || "([{<—–-/“‘".contains($0) } ?? true
            switch c {
            case "\"": out.append(opens ? "“" : "”")
            case "'": out.append(opens ? "‘" : "’")
            default: out.append(c)
            }
            prev = out.last
        }
        return out
    }

    /// No blank space at either end, and never more than one blank line in a row. Lines inside code blocks are left be.
    private static func spaced(_ lines: [(text: String, code: Bool)]) -> String {
        var out: [(text: String, code: Bool)] = [], blank = false
        for line in lines {
            if !line.code, Markdown.isBlank(line.text) { blank = true; continue }
            if blank, !out.isEmpty { out.append(("", false)) }
            blank = false
            out.append(line)
        }
        guard let first = out.first, let last = out.last else { return "" }
        // An indented first line stays indented when the next one is too: that is a block, not stray space.
        let block = out.count > 1 && (out[1].text.first == " " || out[1].text.first == "\t")
        if !first.code, !block { out[0].text = String(first.text.drop(while: { $0 == " " || $0 == "\t" })) }
        if !last.code { while out[out.count - 1].text.last?.isWhitespace == true { out[out.count - 1].text.removeLast() } }
        return out.map(\.text).joined(separator: "\n")
    }
}
