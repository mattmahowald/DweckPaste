import Foundation
import PasteCore

/// Looks up a link's title and picture, and the photos that text copied from a web page links to, the first time the card is shown. No cookies are sent or kept, and nothing on the page is run.
final class LinkPreviews: NSObject, URLSessionTaskDelegate {
    static let shared = LinkPreviews()
    private var tried: [Int64: URL] = [:]
    private var looked: Set<Int64> = []
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 15; c.httpMaximumConnectionsPerHost = 2
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) DweckPaste"]
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// Pictures in email are often there to tell the sender it was opened.
    private static let mail: Set<String> = ["com.apple.mail", "com.microsoft.outlook", "com.readdle.sparkdesktop", "com.readdle.smartemail-mac", "com.superhuman.electron",
                                            "org.mozilla.thunderbird", "it.bloop.airmail2", "com.mimestream.mimestream", "com.canarymail.mac"]
    static func mayHavePhotos(_ c: Clip) -> Bool {
        c.kind == .text && c.id > 0 && c.page == nil && c.link == nil && !c.secret && !c.sensitive && !mail.contains(c.app?.lowercased() ?? "")
    }

    /// Puts the photos that copied web text only links to into the text.
    private func loadPhotos(_ c: Clip, into h: History, done: @escaping () -> Void) {
        guard Self.mayHavePhotos(c), !looked.contains(c.id) else { return }
        looked.insert(c.id)
        guard let html = h.clip(id: c.id)?.html else { return }
        Task {
            let page = String(decoding: html, as: UTF8.self)
            let links = TextPhotos.links(page)
            guard !links.isEmpty else { return }
            var found: [URL: Data] = [:], answered = false, room = 20_000_000
            for u in links where room > 0 {
                guard let (d, r) = try? await get(u, most: min(room, 8_000_000)) else { continue }
                answered = true
                if r.statusCode == 200, r.mimeType?.hasPrefix("image/") == true { found[u] = d; room -= d.count }
            }
            // Offline: try again next time the app runs.
            guard answered else { return }
            let text = found.isEmpty ? nil : TextPhotos.rtfd(html: page, found: found)
            await MainActor.run {
                guard Prefs.d.bool(forKey: Key.previews), h.setPhotos(c.id, text, for: html), text != nil else { return }
                done()
            }
        }
    }

    /// `done` runs on the main thread when something was found.
    func load(_ c: Clip, into h: History, done: @escaping () -> Void) {
        if Prefs.d.bool(forKey: Key.previews), Prefs.history.media { loadPhotos(c, into: h, done: done) }
        guard Prefs.d.bool(forKey: Key.previews), c.page == nil, let u = c.link, Page.isSafeToVisit(u), tried[c.id] != u else { return }
        tried[c.id] = u
        Task {
            // Offline or refused: try again next time the app runs.
            guard let (d, r) = try? await get(u, most: 600_000, until: "</head>"), let at = r.url else { return }
            var title = "", picture: Data?
            if r.statusCode == 200, r.mimeType?.contains("html") == true {
                let found = Page.read(String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self), at: at)
                title = found.title
                if let i = found.image, let (p, ir) = try? await get(i, most: 5_000_000), ir.statusCode == 200, ir.mimeType?.hasPrefix("image/") == true { picture = p }
            }
            await MainActor.run { [title, picture] in
                guard tried[c.id] == u else { return }
                tried[c.id] = nil
                guard Prefs.d.bool(forKey: Key.previews), h.setPage(c.id, title, picture, for: u) else { return }
                done()
            }
        }
    }

    private func get(_ u: URL, most: Int, until end: String? = nil) async throws -> (Data, HTTPURLResponse) {
        guard Page.isSafeToVisit(u) else { throw URLError(.badURL) }
        let (bytes, r) = try await session.bytes(from: u)
        guard let r = r as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var d = Data(); let stop = end.map { Data($0.utf8) }
        for try await b in bytes {
            d.append(b)
            if let stop, b == stop.last, d.suffix(stop.count) == stop { break }
            if d.count >= most { if stop == nil { throw URLError(.dataLengthExceedsMaximum) }; break }
        }
        bytes.task.cancel()
        return (d, r)
    }

    /// A public link mustn't lead to something on the local network.
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
        done(q.url.map(Page.isSafeToVisit) == true ? q : nil)
    }
}
