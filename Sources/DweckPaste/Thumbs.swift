import AppKit
import PasteCore
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Copied files as Quick Look draws them: photos, PDFs, documents, a frame of a video. They are drawn from where each file is now
/// and kept only in memory, so nothing of a file goes into the history. A file that has changed is drawn again, and one that has
/// gone, or that Quick Look can't draw, shows the icon for its type.
final class FileThumbs: ObservableObject {
    static let shared = FileThumbs()
    private final class Drawn { let image: NSImage?, at = Date(); init(_ i: NSImage?) { image = i } }
    private let cache = NSCache<NSString, Drawn>()
    private var asked = Set<String>()
    /// How long a drawing is shown before the file is looked at again.
    static let fresh = 30.0
    static let card = CGSize(width: 190, height: 96), preview = CGSize(width: 648, height: 430)

    init() { cache.totalCostLimit = 96_000_000 }

    /// The drawing, when there is one yet. The first ask starts the work, away from the main thread.
    /// When it is done the views showing it are drawn again, and `arrived` runs on the main thread.
    func image(_ u: URL, large: Bool = false, arrived: (() -> Void)? = nil) -> NSImage? {
        let key = (large ? "L" : "S") + u.path, had = cache.object(forKey: key as NSString)
        if had.map({ -$0.at.timeIntervalSinceNow > Self.fresh }) ?? true, asked.insert(key).inserted {
            // Only a real drawing is wanted. Without one the card keeps the type's icon, which needs nothing from the disk.
            let q = QLThumbnailGenerator.Request(fileAt: u, size: large ? Self.preview : Self.card, scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
            QLThumbnailGenerator.shared.generateBestRepresentation(for: q) { [weak self] r, _ in
                let i = r?.nsImage, cost = (r?.cgImage).map { $0.bytesPerRow * $0.height } ?? 0
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.asked.remove(key)
                    self.cache.setObject(Drawn(i), forKey: key as NSString, cost: cost)
                    if i != nil || had?.image != nil { self.objectWillChange.send(); arrived?() }
                }
            }
        }
        return had?.image
    }

    /// Photos and videos are known by how they look. Other files are easier to tell apart by their type's icon when small.
    static func pictured(_ u: URL) -> Bool {
        UTType(filenameExtension: u.pathExtension).map { $0.conforms(to: .image) || $0.conforms(to: .audiovisualContent) } ?? false
    }
}

/// The small pictures saved with the history, read once and kept ready.
enum Thumbs {
    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 400; return c }()

    /// A copied picture, or the picture found at a link.
    static func picture(_ c: Clip, _ h: History) -> NSImage? {
        guard !c.secret, c.kind == .image || c.page != nil && c.link != nil else { return nil }
        // A number can be used again after its item is deleted, so the time and the words are part of the name.
        let key = "\(ObjectIdentifier(h).hashValue) \(c.id) \(c.date?.timeIntervalSince1970 ?? 0) \(c.text.hashValue)" as NSString
        if let i = cache.object(forKey: key) { return i }
        guard let i = h.thumb(c.id).flatMap(NSImage.init(data:)), i.size.width > 0, i.size.height > 0 else { return nil }
        cache.setObject(i, forKey: key)
        return i
    }

    /// Text that is the source of an SVG, drawn. It stays text and pastes as text: this only shows what it makes.
    /// Nothing in it is run and nothing it points to is fetched.
    static func drawing(_ c: Clip, _ h: History) -> NSImage? {
        guard c.isSVG else { return nil }
        let key = "svg \(ObjectIdentifier(h).hashValue) \(c.id) \(c.length) \(c.text.hashValue)" as NSString
        if let i = cache.object(forKey: key) { return i.size.width > 0 ? i : nil }
        // Lists carry only the start of a long text.
        let text = c.text.count < c.length ? h.clip(id: c.id)?.text ?? "" : c.text
        let i = Pictures.image(Data(text.utf8)).map { NSImage(cgImage: $0, size: NSSize(width: $0.width / 2, height: $0.height / 2)) }
        cache.setObject(i ?? NSImage(), forKey: key)       // an empty one remembers that it can't be drawn
        return i
    }

    /// For a menu, a line of text high: the picture itself, or a file's icon.
    static func menu(_ c: Clip, _ h: History) -> NSImage? {
        guard !c.secret, let i = c.kind == .image ? picture(c, h) : c.files.first.map(Clip.icon), let m = i.copy() as? NSImage else { return nil }
        let k = min(28 / i.size.width, 16 / i.size.height)
        m.size = NSSize(width: max(1, i.size.width * k), height: max(1, i.size.height * k))
        return m
    }
}

/// A picture shown whole when that leaves something to see. One that would come out thinner than `least` is shown from its
/// start instead: a tall one as wide as there is room, a long one `least` high. `scrolls` lets the rest be reached.
struct Fitted: View {
    let image: NSImage
    var least: CGFloat = 44, scrolls = false

    var body: some View {
        GeometryReader { g in
            let s = image.size, a = g.size, fit = min(a.width / s.width, a.height / s.height), fill = max(a.width / s.width, a.height / s.height)
            let k = fit * min(s.width, s.height) >= least ? fit : min(fill, (s.width < s.height ? a.width : least) / min(s.width, s.height))
            let frames = (image.representations.first as? NSBitmapImageRep)?.value(forProperty: .frameCount) as? Int ?? 1
            let picture = Group { if frames > 1 { Moving(image: image) } else { Image(nsImage: image).resizable() } }.frame(width: s.width * k, height: s.height * k)
            if scrolls { ScrollView([.horizontal, .vertical]) { picture.frame(minWidth: a.width, minHeight: a.height) } }
            else { picture.frame(width: a.width, height: a.height, alignment: s.width * k > a.width + 1 ? .leading : s.height * k > a.height + 1 ? .top : .center).clipped() }
        }
    }
}

/// A picture that moves, such as a GIF. SwiftUI's own picture would show only its first frame.
struct Moving: NSViewRepresentable {
    let image: NSImage
    func makeNSView(context: Context) -> NSImageView {
        let v = NSImageView(); v.imageScaling = .scaleAxesIndependently; v.animates = true
        for a in [NSLayoutConstraint.Orientation.horizontal, .vertical] { v.setContentCompressionResistancePriority(.defaultLow, for: a); v.setContentHuggingPriority(.defaultLow, for: a) }
        return v
    }
    func updateNSView(_ v: NSImageView, context: Context) { if v.image !== image { v.image = image } }
}

/// A copied file: Quick Look's drawing of it, or the icon for its type until that arrives.
struct FileThumb: View {
    let file: URL
    var icon: CGFloat = 56
    @ObservedObject private var thumbs = FileThumbs.shared

    var body: some View {
        if let i = thumbs.image(file) {
            Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 3)).shadow(color: .black.opacity(0.22), radius: 1.5, y: 0.5)
        } else { Image(nsImage: Clip.icon(file)).resizable().frame(width: icon, height: icon) }
    }
}

/// What stands at the start of a row in the list: the picture itself, a file's picture or icon, or a symbol for the kind.
struct Glyph: View {
    let clip: Clip, history: History, on: Bool
    @ObservedObject private var thumbs = FileThumbs.shared

    var body: some View {
        if clip.kind == .image, let i = Thumbs.picture(clip, history) { small(i, fill: true) }
        else if !clip.secret, let f = clip.files.first { small((FileThumbs.pictured(f) ? thumbs.image(f) : nil) ?? Clip.icon(f), fill: false) }
        else { Image(systemName: clip.symbol).font(.system(size: 12)).foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)) }
    }
    private func small(_ i: NSImage, fill: Bool) -> some View {
        Color.clear.frame(width: 18, height: 18).overlay { Image(nsImage: i).resizable().aspectRatio(contentMode: fill ? .fill : .fit) }.clipShape(RoundedRectangle(cornerRadius: 3))
    }
}
