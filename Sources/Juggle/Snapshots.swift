#if DEBUG
import AppKit
import ApplicationServices

/// Dev aid for README screenshots (run the debug binary with `--snapshot <dir>`). Everything is
/// captured from Juggle's own windows with made-up content, so no real windows end up in a picture.
enum Snapshots {
    /// Writes a PNG of some of Juggle's own windows, composited as they are on screen.
    /// - Parameter bounds: area to capture in top-left-origin global coordinates; `.null` fits the windows.
    static func capture(windows: [Int], bounds: CGRect = .null, to path: String) {
        // The CGWindowList image calls are hidden from Swift in newer SDKs; an app may always capture its own windows.
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        var ids = windows.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray"),
              let array = CFArrayCreate(nil, &ids, ids.count, nil),
              let image = unsafeBitCast(sym, to: Capture.self)(bounds, array, bounds.isNull ? 1 << 0 : 0)?.takeRetainedValue()
        else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: path))
    }

    /// A believable set of windows for the switcher picture.
    static func demoItems() -> [WindowItem] {
        // The real bundle: the one in /Applications is a link, and its icon gets an alias badge.
        let safari = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
        let rows: [(app: String, path: String, title: String)] = [
            ("Terminal", "/System/Applications/Utilities/Terminal.app", "juggle — swift build"),
            ("Safari", safari, "Swift Documentation"),
            ("Notes", "/System/Applications/Notes.app", "Release checklist"),
            ("Safari", safari, "Accessibility API reference"),
            ("Mail", "/System/Applications/Mail.app", "Inbox"),
            ("Terminal", "/System/Applications/Utilities/Terminal.app", "server — tail -f app.log"),
            ("Preview", "/System/Applications/Preview.app", "wireframes.pdf"),
            ("Calendar", "/System/Applications/Calendar.app", "Calendar"),
            ("Finder", "/System/Library/CoreServices/Finder.app", "Downloads"),
            ("Music", "/System/Applications/Music.app", "Music"),
        ]
        let me = NSRunningApplication.current
        let element = AXUIElementCreateApplication(me.processIdentifier)
        return rows.map { row in
            WindowItem(app: me, element: element, windowID: nil, title: row.title, appName: row.app,
                       icon: NSWorkspace.shared.icon(forFile: row.path), isMinimized: false)
        }
    }

    /// Stages a drag to the left edge: a stand-in desktop, the settings window as the window
    /// being dragged, and the real preview box over the left half.
    static func dragToSnap(window: NSWindow, to path: String, done: @escaping () -> Void) {
        guard let screen = NSScreen.main, let primaryHeight = NSScreen.screens.first?.frame.maxY else { return done() }
        let vf = screen.visibleFrame
        let size = CGSize(width: min(1200, vf.width), height: min(720, vf.height))
        let stage = CGRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2, width: size.width, height: size.height)

        let backdrop = NSWindow(contentRect: stage, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.isReleasedWhenClosed = false
        let gradient = CAGradientLayer()
        gradient.colors = [NSColor.systemIndigo.cgColor, NSColor.systemTeal.cgColor]
        gradient.startPoint = CGPoint(x: 0, y: 1)
        gradient.endPoint = CGPoint(x: 1, y: 0)
        let view = NSView()
        view.wantsLayer = true
        view.layer = gradient
        backdrop.contentView = view
        backdrop.orderFrontRegardless()

        let saved = window.frame
        window.setFrame(CGRect(x: stage.minX - 60, y: stage.midY - 280, width: 720, height: 500), display: true)
        window.orderFrontRegardless()

        // Top-left-origin coordinates for the overlay and the capture.
        let area = CGRect(x: stage.minX, y: primaryHeight - stage.maxY, width: stage.width, height: stage.height)
        let overlay = SnapOverlay()
        overlay.show(CGRect(x: area.minX, y: area.minY, width: area.width / 2, height: area.height))

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            // Front to back.
            capture(windows: [overlay.windowNumber, window.windowNumber, backdrop.windowNumber], bounds: area, to: path)
            overlay.hide()
            backdrop.orderOut(nil)
            window.setFrame(saved, display: true)
            done()
        }
    }
}
#endif
