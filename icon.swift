// Draws AppIcon.iconset. Run by build.sh when the icon is missing.
import AppKit
let dir = CommandLine.arguments[1]
for (pt, scale) in [16, 32, 128, 256, 512].flatMap({ p in [(p, 1), (p, 2)] }) {
    let px = pt * scale, s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let r = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    NSColor(srgbRed: 0.10, green: 0.36, blue: 0.42, alpha: 1).setFill()
    NSBezierPath(roundedRect: r, xRadius: s * 0.18, yRadius: s * 0.18).fill()
    NSColor.white.setFill()
    for i in 0..<3 {
        let y = s * (0.66 - 0.16 * CGFloat(i)), x = s * (i == 1 ? 0.36 : 0.25)
        NSBezierPath(ovalIn: NSRect(x: x, y: y - s * 0.035, width: s * 0.07, height: s * 0.07)).fill()
        NSBezierPath(roundedRect: NSRect(x: x + s * 0.12, y: y - s * 0.025, width: s * 0.75 - x - s * 0.12, height: s * 0.05), xRadius: s * 0.025, yRadius: s * 0.025).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
}
