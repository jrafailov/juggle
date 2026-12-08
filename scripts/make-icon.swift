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

    // The juggle: a dotted arc, with three little windows tossed along it.
    let arc = NSBezierPath(ovalIn: NSRect(x: 252 * s, y: 222 * s, width: 520 * s, height: 520 * s))
    arc.lineWidth = 16 * s
    arc.lineCapStyle = .round
    arc.setLineDash([0.1, 44 * s], count: 2, phase: 0)
    NSColor(white: 1, alpha: 0.5).setStroke(); arc.stroke()

    // (center x, center y, size, tilt in degrees, accent color, highlighted)
    let windows: [(CGFloat, CGFloat, CGFloat, CGFloat, NSColor, Bool)] = [
        (300, 352, 210, 16, NSColor(srgbRed: 1.00, green: 0.45, blue: 0.40, alpha: 1), false),
        (512, 712, 250, 0, NSColor(srgbRed: 1.00, green: 0.78, blue: 0.20, alpha: 1), true),
        (724, 352, 210, -16, NSColor(srgbRed: 0.30, green: 0.85, blue: 0.55, alpha: 1), false),
    ]
    for (cx, cy, size, tilt, accent, highlighted) in windows {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: cx * s, yBy: cy * s)
        t.rotate(byDegrees: tilt)
        t.concat()
        let w = size, h = size * 0.78
        let frame = NSRect(x: -w / 2 * s, y: -h / 2 * s, width: w * s, height: h * s)

        let sh = NSShadow()
        sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
        sh.shadowBlurRadius = 30 * s
        sh.shadowOffset = NSSize(width: 0, height: -14 * s)
        NSGraphicsContext.saveGraphicsState()
        sh.set()
        let win = NSBezierPath(roundedRect: frame, xRadius: 0.13 * w * s, yRadius: 0.13 * w * s)
        NSColor.white.setFill(); win.fill()
        NSGraphicsContext.restoreGraphicsState()

        // Title bar in the window's accent color, with traffic lights.
        NSGraphicsContext.saveGraphicsState()
        win.addClip()
        accent.setFill()
        NSRect(x: frame.minX, y: frame.maxY - 0.26 * h * s, width: frame.width, height: 0.26 * h * s).fill()
        NSGraphicsContext.restoreGraphicsState()
        let dot = 0.07 * w * s
        for i in 0..<3 {
            NSColor(white: 1, alpha: 0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: frame.minX + 0.09 * w * s + CGFloat(i) * dot * 1.6,
                                        y: frame.maxY - 0.13 * h * s - dot / 2, width: dot, height: dot)).fill()
        }
        // Content lines.
        for (i, frac) in [0.72, 0.5].enumerated() {
            NSColor(white: 0.82, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: frame.minX + 0.11 * w * s,
                                             y: frame.minY + (0.42 - CGFloat(i) * 0.2) * h * s,
                                             width: CGFloat(frac) * w * s, height: 0.09 * h * s),
                         xRadius: 0.045 * h * s, yRadius: 0.045 * h * s).fill()
        }
        if highlighted {
            NSColor(white: 1, alpha: 0.95).setStroke()
            let ring = NSBezierPath(roundedRect: frame.insetBy(dx: -14 * s, dy: -14 * s),
                                    xRadius: 0.13 * w * s + 14 * s, yRadius: 0.13 * w * s + 14 * s)
            ring.lineWidth = 9 * s; ring.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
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
