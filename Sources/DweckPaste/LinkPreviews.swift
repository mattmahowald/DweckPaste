import Foundation
import PasteCore

/// Looks up a link's title and picture the first time its card is shown. A link straight to a picture gives that picture.
/// No cookies are sent or kept, and nothing on the page is run.
final class LinkPreviews: NSObject, URLSessionTaskDelegate {
    static let shared = LinkPreviews()
    private var tried = Set<Int64>()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCredentialStorage = nil
        c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 15; c.httpMaximumConnectionsPerHost = 2
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) DweckPaste"]
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// `done` runs on the main thread when something was found.
    func load(_ c: Clip, into h: History, done: @escaping () -> Void) {
        guard Prefs.d.bool(forKey: Key.previews), c.page == nil, let u = c.link, Page.isSafeToVisit(u), tried.insert(c.id).inserted else { return }
        Task {
            // Offline or refused: try again next time the app runs.
            guard let (d, r, kind) = try? await get(u), let at = r.url else { return }
            var title = "", picture: Data?
            if r.statusCode == 200, kind == .picture { picture = d }
            else if r.statusCode == 200, kind == .page {
                let found = Page.read(String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self), at: at)
                title = found.title
                if let i = found.image, let (p, ir, k) = try? await get(i), ir.statusCode == 200, k == .picture { picture = p }
            }
            await MainActor.run { [title, picture] in h.setPage(c.id, title, picture); done() }
        }
    }

    /// A page is read as far as the end of its head. A picture has to arrive whole, and one that is too big is refused.
    /// Anything else is not read at all.
    private func get(_ u: URL) async throws -> (Data, HTTPURLResponse, Page.Kind) {
        let (bytes, r) = try await session.bytes(from: u)
        guard let r = r as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let kind = Page.kind(mime: r.mimeType, at: r.url ?? u), most = kind == .picture ? 20_000_000 : 600_000
        var d = Data(); let stop = kind == .page ? Data("</head>".utf8) : nil
        if kind == .other { bytes.task.cancel(); return (d, r, kind) }
        for try await b in bytes {
            d.append(b)
            if let stop, b == stop.last, d.suffix(stop.count) == stop { break }
            if d.count >= most { if stop == nil { throw URLError(.dataLengthExceedsMaximum) }; break }
        }
        bytes.task.cancel()
        return (d, r, kind)
    }

    /// A public link mustn't lead to something on the local network.
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
        done(q.url.map(Page.isPublic) == true ? q : nil)
    }
}
