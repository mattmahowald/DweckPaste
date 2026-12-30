import Foundation

/// The title and picture a web page offers for link previews.
public enum Page {
    public static func read(_ html: String, at base: URL) -> (title: String, image: URL?) {
        var meta: [String: String] = [:]
        for m in tagRE.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            let a = HTML.attributes(String(html[Range(m.range(at: 1), in: html)!]))
            if let k = (a["property"] ?? a["name"])?.lowercased(), let v = a["content"], !v.isEmpty, meta[k] == nil { meta[k] = v }
        }
        var title = meta["og:title"] ?? meta["twitter:title"] ?? ""
        if title.isEmpty, let m = titleRE.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)) { title = HTML.unescape(String(html[Range(m.range(at: 1), in: html)!])) }
        title = String(title.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200))
        let image = (meta["og:image:secure_url"] ?? meta["og:image"] ?? meta["twitter:image"]).flatMap { URL(string: $0, relativeTo: base)?.absoluteURL }
        return (title, image.flatMap { isSafeToVisit($0) ? $0 : nil })
    }
    private static let tagRE = try! NSRegularExpression(pattern: #"<meta\s([^>]*)>"#, options: .caseInsensitive)
    private static let titleRE = try! NSRegularExpression(pattern: #"<title[^>]*>([^<]*)</title"#, options: .caseInsensitive)

    /// Secure, and on the public internet as far as its name shows.
    private static func isPublic(_ u: URL) -> Bool {
        guard u.scheme?.lowercased() == "https", u.user == nil, u.password == nil, u.port == nil || u.port == 443, let h = u.host?.lowercased() else { return false }
        let end = h.split(separator: ".").last.map(String.init) ?? ""
        return h.contains(".") && !h.contains(":") && !end.isEmpty && !end.allSatisfy(\.isNumber)
            && !["local", "localhost", "internal", "intranet", "lan", "home", "corp", "private", "test", "invalid", "example", "arpa"].contains(end)
    }

    /// Looking at some links uses them up or gives something away: sign-in, reset and invitation links, or ones with a key inside.
    public static func isSafeToVisit(_ u: URL) -> Bool {
        guard isPublic(u) else { return false }
        let risky = ["token", "key", "code", "sig", "signature", "auth", "oauth", "password", "passwd", "pwd", "secret", "session", "otp", "invite", "invitation", "ticket",
                     "magic", "reset", "verify", "verification", "confirm", "confirmation", "activate", "unsubscribe", "login", "signin", "logout", "sso", "hash", "credential", "jwt"]
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter }.map(String.init) }
        let c = URLComponents(url: u, resolvingAgainstBaseURL: false), parts = u.path.split(separator: "/").map(String.init), values = (c?.queryItems ?? []).compactMap(\.value) + [u.fragment ?? ""]
        if parts.contains(where: { !Set(words($0)).isDisjoint(with: risky) && $0.count < 40 }) { return false }
        if (c?.queryItems ?? []).contains(where: { i in words(i.name).contains(where: risky.contains) || risky.contains { i.name.lowercased().hasSuffix($0) } }) { return false }
        // Long runs of mixed letters and digits are usually private codes.
        return !(parts + values).flatMap { $0.split { !$0.isLetter && !$0.isNumber } }.contains { $0.count >= 20 && $0.contains(where: \.isNumber) && $0.contains(where: \.isLetter) }
    }
}
