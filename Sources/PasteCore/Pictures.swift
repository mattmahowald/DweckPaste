import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Pictures arrive in many forms. The history keeps each one as it was copied whenever that form is compact, so a moving GIF
/// still moves, a PDF keeps its pages and its sharp lines, and a camera's photo stays the size the camera made it.
public enum Pictures {
    /// Drawings have no dots of their own. They are drawn at twice their size, and no bigger than this along a side.
    static let mostDrawn = 4_000.0
    public static let svg = NSPasteboard.PasteboardType("public.svg-image")
    /// Forms that are kept as they are. Anything else that can be read, such as BMP, is far bigger than it needs to be and becomes a PNG.
    private static let compact: [UTType] = [.png, .jpeg, .gif, .heic, .heif, .webP, .pdf, .svg] + ["public.avif", "public.heics", "public.jpeg-2000"].compactMap { UTType($0) }

    private static func source(_ d: Data) -> CGImageSource? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), CGImageSourceGetCount(s) > 0,
              (CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any])?[kCGImagePropertyPixelWidth] != nil else { return nil }
        return s
    }
    /// A PDF or an SVG: instructions for drawing rather than dots.
    private static func drawing(_ d: Data) -> NSImage? {
        guard let i = NSImage(data: d), let r = i.representations.first, !(r is NSBitmapImageRep), i.size.width >= 1, i.size.height >= 1 else { return nil }
        return i
    }

    /// The form the bytes are in, as a pasteboard type. Nil when they aren't a picture.
    public static func type(_ d: Data) -> NSPasteboard.PasteboardType? {
        if let s = source(d), let t = CGImageSourceGetType(s) { return .init(t as String) }
        return drawing(d).map { $0.representations.first is NSPDFImageRep ? .pdf : svg }
    }

    /// Width and height as the picture is meant to be seen, and how many parts it has: the frames of a moving picture or the pages of a PDF.
    public static func size(_ d: Data) -> (width: Int, height: Int, parts: Int)? {
        if let s = source(d), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
           let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int {
            let sideways = (p[kCGImagePropertyOrientation] as? Int ?? 1) > 4      // a camera held upright
            return (sideways ? h : w, sideways ? w : h, CGImageSourceGetCount(s))
        }
        return drawing(d).map { (Int($0.size.width.rounded()), Int($0.size.height.rounded()), ($0.representations.first as? NSPDFImageRep)?.pageCount ?? 1) }
    }

    /// The picture as dots, turned upright: the first frame of a moving one, the first page of a PDF.
    public static func image(_ d: Data) -> CGImage? {
        if let s = source(d), let z = size(d) {
            // Asking for a small version the size of the whole is the short way to have a sideways picture turned.
            return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                              kCGImageSourceThumbnailMaxPixelSize: max(z.width, z.height)] as CFDictionary)
        }
        guard let i = drawing(d) else { return nil }
        let k = min(2, mostDrawn / max(i.size.width, i.size.height)), w = max(1, Int(i.size.width * k)), h = max(1, Int(i.size.height * k))
        guard let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), let c = NSGraphicsContext(bitmapImageRep: b) else { return nil }
        // The current context belongs to the thread, so this is safe away from the main one.
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = c
        i.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return b.cgImage
    }

    /// A PNG of the picture, for apps that take nothing else.
    public static func png(_ d: Data) -> Data? {
        guard let i = image(d) else { return nil }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, i, nil)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }

    /// What goes into the history for a copied picture: the bytes themselves when their form is compact, otherwise a PNG. Nil when they aren't a picture.
    public static func kept(_ d: Data) -> Data? {
        guard let t = type(d).flatMap({ UTType($0.rawValue) }) else { return nil }
        return compact.contains(t) ? d : png(d)
    }

    /// True for a pasteboard type that holds a picture or a PDF. PNG and TIFF are left out: they have their own place in the order.
    static func holds(_ t: NSPasteboard.PasteboardType) -> Bool {
        guard t != .png, t != .tiff, let u = UTType(t.rawValue) else { return false }
        return u.conforms(to: .image) || u.conforms(to: .pdf)
    }
}

/// Makes the PNG or TIFF of a picture only when an app asks for one. Making them for every paste would hold up a large photo for nothing.
final class PictureForms: NSObject, NSPasteboardItemDataProvider {
    private let picture: Data
    init(_ d: Data) { picture = d }
    func pasteboard(_ pb: NSPasteboard?, item: NSPasteboardItem, provideDataForType t: NSPasteboard.PasteboardType) {
        guard let png = Pictures.png(picture) else { return }
        if t == .png { item.setData(png, forType: t) }
        else if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation(using: .lzw, factor: 0) { item.setData(tiff, forType: t) }     // older apps want this
    }
}
