import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Pictures arrive in many forms. The history keeps every one as a PNG, so each pastes the same way.
public enum Pictures {
    /// Drawings have no dots of their own. They are drawn at twice their size, and no bigger than this along a side.
    static let mostDrawn = 4_000.0

    /// A PNG of anything ImageIO can read: JPEG, HEIC, GIF, WebP, BMP and so on, turned the way it is meant to be seen.
    /// A moving picture gives its first frame. An SVG or a PDF of one page is drawn. Nil for everything else.
    public static func png(_ d: Data) -> Data? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), CGImageSourceGetCount(s) > 0,
              let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int,
              // Asking for a small version the size of the whole is the short way to have a camera's sideways picture turned upright.
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                 kCGImageSourceThumbnailMaxPixelSize: max(w, h)] as CFDictionary) else { return drawn(d) }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(to, i, nil)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }

    private static func drawn(_ d: Data) -> Data? {
        // A PDF of several pages is a document, and a picture of its first page would paste as less than was copied.
        guard let i = NSImage(data: d), let r = i.representations.first, !(r is NSBitmapImageRep), (r as? NSPDFImageRep)?.pageCount ?? 1 == 1,
              i.size.width >= 1, i.size.height >= 1 else { return nil }
        let k = min(2, mostDrawn / max(i.size.width, i.size.height)), w = max(1, Int(i.size.width * k)), h = max(1, Int(i.size.height * k))
        guard let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: b)
        i.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return b.representation(using: .png, properties: [:])
    }

    /// True for a pasteboard type that holds a picture or a PDF. PNG and TIFF are left out: they are read first, as they are.
    static func holds(_ t: NSPasteboard.PasteboardType) -> Bool {
        guard t != .png, t != .tiff, let u = UTType(t.rawValue) else { return false }
        return u.conforms(to: .image) || u.conforms(to: .pdf)
    }
}
