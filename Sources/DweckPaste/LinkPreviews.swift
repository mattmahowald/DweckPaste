import Foundation
import PasteCore

/// Looks up a link's title and picture the first time its card is shown. No cookies are sent or kept, and nothing on the page is run.
final class LinkPreviews: NSObject, URLSessionTaskDelegate {
    static let shared = LinkPreviews()
    private var tried: [Int64: URL] = [:]
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 15; c.httpMaximumConnectionsPerHost = 2
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) DweckPaste"]
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// `done` runs on the main thread when something was found.
    func load(_ c: Clip, into h: History, done: @escaping () -> Void) {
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
