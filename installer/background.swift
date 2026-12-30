// Draws the picture behind the icons in the DMG window. Usage: swift background.swift out.png
import AppKit
let size = NSSize(width: 620, height: 300)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1240, pixelsHigh: 600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(white: 0.97, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
let ink = NSColor(white: 0.15, alpha: 1), teal = NSColor(srgbRed: 0.10, green: 0.36, blue: 0.42, alpha: 1)
func text(_ s: String, _ top: CGFloat, _ h: CGFloat, _ pt: CGFloat, _ w: NSFont.Weight) {
    let p = NSMutableParagraphStyle(); p.alignment = .center
    (s as NSString).draw(in: NSRect(x: 0, y: size.height - top - h, width: size.width, height: h),
                         withAttributes: [.font: NSFont.systemFont(ofSize: pt, weight: w), .foregroundColor: ink, .paragraphStyle: p])
}
text("Drag DweckPaste onto Applications", 24, 28, 20, .semibold)
let a = NSBezierPath(); let y = size.height - 150
a.move(to: NSPoint(x: 265, y: y)); a.line(to: NSPoint(x: 350, y: y))
a.move(to: NSPoint(x: 334, y: y + 15)); a.line(to: NSPoint(x: 351, y: y)); a.line(to: NSPoint(x: 334, y: y - 15))
a.lineWidth = 5; a.lineCapStyle = .round; a.lineJoinStyle = .round; teal.setStroke(); a.stroke()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
