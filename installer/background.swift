// Draws the picture behind the icons in the DMG window. Usage: swift background.swift out.png
import AppKit
let size = NSSize(width: 620, height: 470)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1240, pixelsHigh: 940, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor(white: 0.97, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
let ink = NSColor(white: 0.15, alpha: 1), teal = NSColor(srgbRed: 0.10, green: 0.36, blue: 0.42, alpha: 1)
func text(_ s: String, _ top: CGFloat, _ h: CGFloat, _ pt: CGFloat, _ w: NSFont.Weight = .regular, x: CGFloat = 0, width: CGFloat = 620, center: Bool = true, color: NSColor = ink) {
    let p = NSMutableParagraphStyle(); p.alignment = center ? .center : .left; p.lineSpacing = 3
    (s as NSString).draw(in: NSRect(x: x, y: size.height - top - h, width: width, height: h),
                         withAttributes: [.font: NSFont.systemFont(ofSize: pt, weight: w), .foregroundColor: color, .paragraphStyle: p])
}
text("Drag DweckPaste onto Applications", 24, 28, 20, .semibold)
let a = NSBezierPath(); let y = size.height - 150
a.move(to: NSPoint(x: 265, y: y)); a.line(to: NSPoint(x: 350, y: y))
a.move(to: NSPoint(x: 334, y: y + 15)); a.line(to: NSPoint(x: 351, y: y)); a.line(to: NSPoint(x: 334, y: y - 15))
a.lineWidth = 5; a.lineCapStyle = .round; a.lineJoinStyle = .round; teal.setStroke(); a.stroke()
NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: 40, y: 26, width: 540, height: 188), xRadius: 12, yRadius: 12).fill()
text("The first time you open it, macOS will say it can’t check the app", 272, 22, 14, .semibold, x: 60, width: 500, center: false)
text("1.  Open DweckPaste from Applications, then click Done on the warning.\n2.  Open System Settings and choose Privacy & Security.\n3.  Scroll down to Security and click Open Anyway next to DweckPaste.\n4.  Confirm with your password or Touch ID. You only do this once.", 300, 100, 13, x: 60, width: 500, center: false)
text("This happens because DweckPaste isn’t registered with Apple.", 412, 20, 12, x: 60, width: 500, center: false, color: NSColor(white: 0.4, alpha: 1))
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
