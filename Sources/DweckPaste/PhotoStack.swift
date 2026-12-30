import AppKit
import ImageIO
import PasteCore
import SwiftUI

/// Decides whether the wheel or a two-finger swipe flips the stack under the pointer or moves the row of cards.
/// A movement belongs to whichever it started on, so passing over a stack doesn't stop the row, and reaching the
/// last photo doesn't suddenly send the row away.
struct StackWheel {
    enum Turn: Equatable { case row, flip(Int64, Int), hold }
    private var owner: Int64?
    private var last = -Double.infinity
    private var sum: CGFloat = 0
    /// A pause this long starts a new movement.
    static let pause = 0.35
    /// How far a swipe goes for one photo. A wheel flips one with each notch.
    static let swipe: CGFloat = 40

    /// `stack` is the one under the pointer; `canFlip` says whether it has a photo that way.
    mutating func turn(_ dy: CGFloat, precise: Bool, momentum: Bool, at t: Double, stack: Int64?, canFlip: (Int) -> Bool) -> Turn {
        let n = dy < 0 ? 1 : -1
        if t - last > Self.pause {
            owner = momentum || !canFlip(n) ? nil : stack
            sum = 0
        }
        last = t
        guard let owner else { return .row }
        if momentum { return .hold }
        if sum * dy < 0 { sum = 0 }
        sum += dy
        guard !precise || abs(sum) >= Self.swipe else { return .hold }
        sum = 0
        return .flip(owner, n)
    }
}

/// Small pictures of copied photo files. Only a stack that is on screen is read, one photo at a time, away from the main thread.
@MainActor final class PhotoFiles {
    static let shared = PhotoFiles()
    private final class Found { let image: NSImage?; init(_ i: NSImage?) { image = i } }
    private let cache: NSCache<NSString, Found> = { let c = NSCache<NSString, Found>(); c.countLimit = 60; return c }()

    /// Files can change or be deleted, so each opening of the cards looks again.
    func forget() { cache.removeAllObjects() }

    func image(_ u: URL, size: Int) async -> NSImage? {
        let key = "\(size) \(u.path)" as NSString
        if let f = cache.object(forKey: key) { return f.image }
        let made = await Task.detached(priority: .userInitiated) { Self.read(u, size) }.value
        let image = made.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        cache.setObject(Found(image), forKey: key)
        return image
    }

    nonisolated private static func read(_ u: URL, _ size: Int) -> CGImage? {
        // A photo that is only in iCloud would have to be downloaded first.
        var s = stat()
        guard stat(u.path, &s) == 0, s.st_flags & UInt32(SF_DATALESS) == 0,
              let source = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                               kCGImageSourceThumbnailMaxPixelSize: size] as CFDictionary)
    }
}

/// A photo from a file, or the file's icon and name when it can't be shown.
struct PhotoFile<Shown: View>: View {
    let url: URL, size: Int
    @ViewBuilder let shown: (NSImage) -> Shown
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image { shown(image) }
            else {
                VStack(spacing: Theme.Space.sm) {
                    Image(nsImage: Clip.icon(url)).resizable().frame(width: 56, height: 56)
                    Text(url.lastPathComponent).font(Theme.Fonts.callout).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
                }
                .padding(.horizontal, Theme.Space.xxl)
            }
        }
        .task(id: url) { image = await PhotoFiles.shared.image(url, size: size) }
    }
}

/// The photos of a stack, one at a time, on top of the others.
struct PhotoStack: View {
    let clip: Clip, page: Int, history: History, selected: Bool
    let flip: (Int) -> Void
    @State private var hovering = false

    var body: some View {
        ZStack {
            if clip.kind == .files {
                if clip.files.indices.contains(page) { PhotoFile(url: clip.files[page], size: 480) { pile($0) }.id(page) }
            } else if let i = history.thumb(clip.id, page).flatMap(NSImage.init(data:)) { pile(i) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            HStack {
                arrow("chevron.left", "Previous photo", -1).opacity(page > 0 ? 1 : 0).disabled(page == 0)
                Spacer()
                arrow("chevron.right", "Next photo", 1).opacity(page < clip.photos - 1 ? 1 : 0).disabled(page >= clip.photos - 1)
            }
            .padding(.horizontal, Theme.Space.xs)
            .opacity(hovering || selected ? 1 : 0)
            .motion(Theme.Motion.hover, value: hovering)
        }
        .onHover { hovering = $0 }
    }

    private func pile(_ i: NSImage) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.key, style: .continuous)
        func under(_ angle: Double) -> some View {
            shape.fill(Theme.Colors.surface).overlay(shape.fill(Theme.Colors.well)).overlay(shape.strokeBorder(Theme.Colors.border)).rotationEffect(.degrees(angle))
        }
        return Image(nsImage: i).resizable().aspectRatio(contentMode: .fit).clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Colors.hairline))
            .background { if clip.photos > 2 { under(-5) } }
            .background { under(4) }
            .padding(.horizontal, Theme.Space.xl).padding(.vertical, Theme.Space.lg)
    }

    private func arrow(_ symbol: String, _ name: String, _ n: Int) -> some View {
        Button { flip(n) } label: {
            Image(systemName: symbol).font(Theme.Fonts.headline).frame(width: Theme.Size.rowIcon, height: Theme.Size.rowIcon)
                .background(Circle().fill(.regularMaterial)).contentShape(Circle())
        }
        .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

/// Text as it was formatted, with its photos in place. It scrolls, but can't be selected or changed.
struct RichText: NSViewRepresentable {
    let rtfd: Data

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView(), t = scroll.documentView as! NSTextView
        scroll.drawsBackground = false
        t.drawsBackground = false; t.isEditable = false; t.isSelectable = false
        t.textContainerInset = .zero; t.textContainer?.lineFragmentPadding = 0
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {}
    func sizeThatFits(_ p: ProposedViewSize, nsView scroll: NSScrollView, context: Context) -> CGSize? {
        guard let w = p.width, w > 0, w.isFinite, let h = p.height, h.isFinite, let t = scroll.documentView as? NSTextView else { return nil }
        // Photos are fitted to the width, which is only known here.
        if context.coordinator.width != w {
            context.coordinator.width = w
            if let text = TextPhotos.forReading(rtfd, width: w) { t.textStorage?.setAttributedString(text) }
        }
        return CGSize(width: w, height: h)
    }
    final class Coordinator { var width: CGFloat = 0 }
    func makeCoordinator() -> Coordinator { Coordinator() }

    static func height(_ rtfd: Data, width: CGFloat) -> CGFloat {
        TextPhotos.forReading(rtfd, width: width)?.boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).height ?? 0
    }
}
