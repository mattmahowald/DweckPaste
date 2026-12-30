import AppKit
import ImageIO

/// Photos inside copied text. Notes, Pages, Mail and Safari copy them as RTFD: rich text with its pictures in it.
/// Some web pages carry them inside the HTML instead, which is turned into RTFD here. Nothing is fetched here.
public enum TextPhotos {
    /// Smaller pictures are icons, emoji and tracking pixels rather than photos.
    static let smallest = 48
    static let rich = NSPasteboard.PasteboardType.rtfd
    /// Stands for a picture in text. Left out where only words are wanted.
    static let mark = "\u{FFFC}"

    static func isPhoto(_ d: Data) -> Bool {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int else { return false }
        return min(w, h) >= smallest
    }

    static func content(_ a: NSTextAttachment) -> Data? { a.fileWrapper.flatMap { $0.isRegularFile ? $0.regularFileContents : nil } ?? a.contents }

    /// The photos in the text, in order.
    public static func pictures(_ rtfd: Data) -> [Data] {
        guard let text = NSAttributedString(rtfd: rtfd, documentAttributes: nil) else { return [] }
        var out: [Data] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { v, _, _ in
            if let d = (v as? NSTextAttachment).flatMap(content), isPhoto(d) { out.append(d) }
        }
        return out
    }

    /// The text with its photos no wider than `width`, in colors that can be read in light and dark.
    public static func forReading(_ rtfd: Data, width: CGFloat) -> NSAttributedString? {
        guard let text = NSMutableAttributedString(rtfd: rtfd, documentAttributes: nil) else { return nil }
        let all = NSRange(location: 0, length: text.length)
        text.removeAttribute(.backgroundColor, range: all)
        text.addAttribute(.foregroundColor, value: NSColor.textColor, range: all)
        text.enumerateAttribute(.attachment, in: all) { v, r, _ in
            guard let d = (v as? NSTextAttachment).flatMap(content), let image = NSImage(data: d), image.size.width > 0, image.size.height > 0 else { return }
            let scale = min(1, width / image.size.width, 420 / image.size.height)
            let shown = NSTextAttachment()
            shown.image = image
            shown.bounds = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
            text.addAttribute(.attachment, value: shown, range: r)
        }
        return text
    }

    private static let tag = try! NSRegularExpression(pattern: #"<img\b[^>]*>"#, options: .caseInsensitive)
    private static func tags(_ html: String) -> [NSTextCheckingResult] { tag.matches(in: html, range: NSRange(location: 0, length: (html as NSString).length)) }

    /// The photos a web page's text links to, in order. Leaves out icons, hidden pictures and addresses that look private.
    public static func links(_ html: String) -> [URL] {
        guard !HTML.isFromOffice(html) else { return [] }
        var out: [URL] = []
        for m in tags(html) {
            guard let u = link((html as NSString).substring(with: m.range)), !out.contains(u) else { continue }
            out.append(u)
            if out.count == 12 { break }
        }
        return out
    }
    private static func link(_ tag: String) -> URL? {
        for side in ["width", "height"] { if let n = size(side, tag), n < smallest { return nil } }
        let style = (attribute("style", tag) ?? "").lowercased().filter { !$0.isWhitespace }
        guard !style.contains("display:none"), !style.contains("visibility:hidden"), let source = attribute("src", tag) else { return nil }
        let address = HTML.unescape(source)
        guard let u = URL(string: address.hasPrefix("//") ? "https:" + address : address), Page.isSafeToVisit(u) else { return nil }
        return u
    }

    /// Text whose pictures are written into the HTML itself, or were found at the addresses in it. Nil when it has no photo.
    public static func rtfd(html: String, found: [URL: Data] = [:]) -> Data? {
        guard !found.isEmpty || html.range(of: "data:image/", options: .caseInsensitive) != nil, !HTML.isFromOffice(html) else { return nil }
        let page = NSMutableString(string: html)
        var photos: [Int: Data] = [:]
        // From the end, so earlier places stay right. Each photo leaves a mark that comes through as text.
        for (i, m) in tags(html).enumerated().reversed() {
            let tag = (html as NSString).substring(with: m.range)
            guard let d = written(tag) ?? link(tag).flatMap({ found[$0] }), isPhoto(d) else { continue }
            photos[i] = d
            page.replaceCharacters(in: m.range, with: "\u{E000}\(i)\u{E001}")
        }
        guard !photos.isEmpty, page.length < 5_000_000,
              let text = NSMutableAttributedString(rtf: Data(RTFOut.render(HTML.parse(page as String), look: Look(font: "Helvetica")).utf8), documentAttributes: nil) else { return nil }
        for (i, d) in photos {
            let r = (text.string as NSString).range(of: "\u{E000}\(i)\u{E001}")
            guard r.location != NSNotFound else { continue }
            let file = FileWrapper(regularFileWithContents: d)
            file.preferredFilename = "Picture \(i + 1).\(d.starts(with: [0xFF, 0xD8]) ? "jpg" : "png")"
            text.replaceCharacters(in: r, with: NSAttributedString(attachment: NSTextAttachment(fileWrapper: file)))
        }
        return text.rtfd(from: NSRange(location: 0, length: text.length), documentAttributes: [:])
    }

    private static func written(_ tag: String) -> Data? {
        guard let source = attribute("src", tag), source.lowercased().hasPrefix("data:image/"),
              let comma = source.firstIndex(of: ","), source[..<comma].lowercased().hasSuffix(";base64") else { return nil }
        return Data(base64Encoded: String(source[source.index(after: comma)...]), options: .ignoreUnknownCharacters)
    }

    /// Whether the HTML shows a photo, judged by the size the page gives it.
    static func shows(html: String) -> Bool {
        tags(html).contains { m in
            let t = (html as NSString).substring(with: m.range)
            guard let w = size("width", t), let h = size("height", t) else { return false }
            return min(w, h) >= smallest
        }
    }
    private static func size(_ name: String, _ tag: String) -> Int? {
        let style = attribute("style", tag) ?? ""
        if let r = style.range(of: "(^|[;\\s])\(name)\\s*:\\s*[0-9]+(?=[0-9.]*px)", options: [.regularExpression, .caseInsensitive]) { return Int(style[r].drop { !$0.isNumber }) }
        return attribute(name, tag).flatMap { Int($0.prefix(while: \.isNumber)) }
    }
    private static func attribute(_ name: String, _ tag: String) -> String? {
        guard let r = tag.range(of: "\\s\(name)\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)", options: [.regularExpression, .caseInsensitive]),
              let eq = tag[r].firstIndex(of: "=") else { return nil }
        return tag[tag.index(after: eq)..<r.upperBound].trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\"'"))
    }

    /// Whether a copy's rich text or HTML holds a photo that rewriting its format would lose.
    static func wouldLose(_ copy: [NSPasteboard.PasteboardType: Data]) -> Bool {
        if let d = copy[rich], !pictures(d).isEmpty { return true }
        return copy[.html].map { shows(html: String(decoding: $0, as: UTF8.self)) || rtfd(html: String(decoding: $0, as: UTF8.self)) != nil } ?? false
    }
}
