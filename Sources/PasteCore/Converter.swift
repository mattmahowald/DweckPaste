import Foundation

public enum Format: String, CaseIterable, Codable {
    case word, rich, markdown, plain, original
    public var title: String {
        switch self {
        case .word: return "Word document"
        case .rich: return "Rich text"
        case .markdown: return "Markdown"
        case .plain: return "Clean plain text"
        case .original: return "Keep original format"
        }
    }
}

public enum Converter {
    /// Understands a copy, or returns nil when there is nothing worth changing.
    public static func read(html: String?, plain: String?) -> [Block]? {
        if let html, HTML.isFromOffice(html) { return nil }
        let fromHTML = html.map(HTML.parse) ?? []
        if fromHTML.contains(where: isStructured) { return fromHTML }
        if let plain, Markdown.looksLikeMarkdown(plain) { return Markdown.parse(plain) }
        return fromHTML.isEmpty ? nil : fromHTML
    }

    static func isStructured(_ b: Block) -> Bool {
        switch b {
        case .paragraph(let r): return r.contains { $0.bold || $0.italic || $0.link != nil }
        default: return true
        }
    }

    /// Pasteboard type → contents.
    public static func write(_ blocks: [Block], as f: Format, look: Look) -> [String: String] {
        let html = "public.html", rtf = "public.rtf", text = "public.utf8-plain-text"
        switch f {
        case .word: return [rtf: RTFOut.render(blocks, look: look, native: true), text: TextOut.plain(blocks)]
        case .rich: return [html: HTMLOut.render(blocks), rtf: RTFOut.render(blocks, look: look), text: TextOut.plain(blocks)]
        case .markdown: return [text: TextOut.markdown(blocks)]
        case .plain: return [text: TextOut.plain(blocks)]
        case .original: return [:]
        }
    }
}
