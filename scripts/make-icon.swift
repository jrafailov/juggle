// Draws Juggle's app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift   (run from the repo root)
import AppKit

func draw(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x * s, y: y * s, width: w * s, height: h * s) }

    // Squircle-ish background (macOS icon grid: 824pt body inside 1024 with 100pt margins).
    let body = NSBezierPath(roundedRect: r(100, 100, 824, 824), xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 24 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    NSColor.black.setFill(); body.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor(srgbRed: 0.33, green: 0.20, blue: 0.85, alpha: 1),
                        NSColor(srgbRed: 0.10, green: 0.45, blue: 0.98, alpha: 1)])!.draw(in: body, angle: -60)

    // A switcher panel: dark translucent card with rows, the second one selected.
    let panel = NSBezierPath(roundedRect: r(210, 262, 604, 532), xRadius: 60 * s, yRadius: 60 * s)
    NSColor(white: 0.08, alpha: 0.78).setFill(); panel.fill()
    NSColor(white: 1, alpha: 0.18).setStroke(); panel.lineWidth = 4 * s; panel.stroke()

    let rows: [(CGFloat, Bool)] = [(660, false), (548, true), (436, false), (324, false)]
    for (y, selected) in rows {
        if selected {
            let sel = NSBezierPath(roundedRect: r(236, y - 10, 552, 104), xRadius: 26 * s, yRadius: 26 * s)
            NSColor(srgbRed: 0.18, green: 0.55, blue: 1, alpha: 1).setFill(); sel.fill()
        }
        let alpha: CGFloat = selected ? 1 : 0.55
        NSColor(white: 1, alpha: alpha).setFill()
        NSBezierPath(roundedRect: r(276, y + 14, 56, 56), xRadius: 14 * s, yRadius: 14 * s).fill()   // app icon
        NSColor(white: 1, alpha: alpha * 0.9).setFill()
        NSBezierPath(roundedRect: r(362, y + 30, selected ? 340 : 280, 24), xRadius: 12 * s, yRadius: 12 * s).fill() // title
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Juggle.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(base * scale).representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
try! draw(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
