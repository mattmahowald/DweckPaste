import Foundation

/// Copies waiting to be pasted one after another, in the order they were copied.
public struct PasteStack: Equatable {
    /// Oldest first. Each copy is here once.
    public private(set) var ids: [Int64] = []
    /// On from the moment collecting starts until the last copy has been pasted.
    public private(set) var active = false
    public init() {}

    public var next: Int64? { ids.first }
    public mutating func start() { active = true }
    public mutating func stop() { ids = []; active = false }

    /// A new copy joins the end. One already waiting keeps its place.
    public mutating func add(_ id: Int64) {
        guard active, !ids.contains(id) else { return }
        ids.append(id)
    }

    /// Call when a copy has been pasted, in turn or not, or is no longer in the history.
    /// Taking the last one ends the stack, so pasting goes back to normal.
    public mutating func remove(_ id: Int64) {
        guard let i = ids.firstIndex(of: id) else { return }
        ids.remove(at: i)
        if ids.isEmpty { active = false }
    }
}

extension Clip {
    /// Several copies as one, each starting on a new line, in the order given.
    /// Passwords, pictures and files are left out. Nil when nothing is left.
    public static func merged(_ clips: [Clip]) -> Clip? {
        let parts = clips.filter { !$0.secret && $0.kind == .text }
        guard !parts.isEmpty else { return nil }
        func trimmed(_ t: String) -> String { var t = t; while t.last?.isNewline == true { t.removeLast() }; return t }
        var c = Clip(text: parts.map { trimmed($0.text) }.joined(separator: "\n"))
        // Plain copies stay plain. Once one part has formatting, the whole block is written out again,
        // so each part keeps its lists and bold when the block is converted for the app it lands in.
        guard parts.contains(where: { $0.html != nil }) else { return c }
        let blocks = parts.flatMap { p in
            Converter.read(html: p.html.map { String(decoding: $0, as: UTF8.self) }, plain: p.text) ?? paragraphs(trimmed(p.text))
        }
        c.html = Data(HTMLOut.render(blocks).utf8)
        return c
    }

    /// Text as it stands: a blank line starts a new paragraph, and nothing is read as Markdown.
    private static func paragraphs(_ text: String) -> [Block] {
        var out: [[String]] = [[]]
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            if line.allSatisfy(\.isWhitespace) { if out.last?.isEmpty == false { out.append([]) } } else { out[out.count - 1].append(String(line)) }
        }
        return out.filter { !$0.isEmpty }.map { .paragraph([Run($0.joined(separator: "\n"))]) }
    }
}

extension History {
    /// These copies in this order, as lists show them: no formatting, no picture, and nothing of a password.
    /// Ones that are no longer here are left out.
    public func listed(_ ids: [Int64]) -> [Clip] {
        ids.compactMap { id in
            guard var c = clip(id: id) else { return nil }
            c.html = nil; c.rtf = nil; c.image = nil
            c.text = c.secret ? "" : String(c.text.prefix(1500))
            if c.secret { c.length = 0 }
            return c
        }
    }
}
