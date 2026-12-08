import AppKit
import ScreenCaptureKit

/// Captures window snapshots with ScreenCaptureKit (macOS 14+, needs Screen Recording permission).
/// All state is main-thread only; captures run in the background and call back on main.
final class PreviewProvider {
    static var isSupported: Bool {
        if #available(macOS 14, *) { return true }
        return false
    }
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    @discardableResult static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    /// Last good snapshot per window. Kept across cycles so windows on other Spaces
    /// (which macOS may not be able to capture right now) still show something.
    private var cache: [CGWindowID: NSImage] = [:]
    private var windows: [CGWindowID: SCWindow] = [:]
    private var contentFetchedAt = Date.distantPast
    private var contentWaiters: [() -> Void]?

    func cached(_ id: CGWindowID) -> NSImage? { cache[id] }

    /// Refresh ScreenCaptureKit's window list (reused for 2 s so rapid cycling doesn't refetch).
    private func refreshContent(then done: @escaping () -> Void) {
        if Date().timeIntervalSince(contentFetchedAt) < 2 { done(); return }
        if contentWaiters != nil { contentWaiters?.append(done); return }
        contentWaiters = [done]
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { [weak self] content, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                if let content {
                    self.windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
                    self.contentFetchedAt = Date()
                }
                let waiters = self.contentWaiters ?? []
                self.contentWaiters = nil
                waiters.forEach { $0() }
            }
        }
    }

    /// Capture a window scaled to fit `maxSize` (points). Calls back on main; nil if unavailable.
    func capture(_ id: CGWindowID, maxSize: CGSize, completion: @escaping (NSImage?) -> Void) {
        guard Self.isSupported, Self.hasPermission else { completion(nil); return }
        refreshContent { [weak self] in
            guard #available(macOS 14, *), let self, let window = self.windows[id],
                  window.frame.width > 1, window.frame.height > 1 else { completion(nil); return }
            let size = Self.fit(window.frame.size, in: maxSize)
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            let config = SCStreamConfiguration()
            config.width = max(1, Int(size.width * scale))
            config.height = max(1, Int(size.height * scale))
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { [weak self] cgImage, _ in
                DispatchQueue.main.async {
                    guard let cgImage else { completion(nil); return }
                    let image = NSImage(cgImage: cgImage, size: size)
                    self?.cache[id] = image
                    completion(image)
                }
            }
        }
    }

    private static func fit(_ size: CGSize, in box: CGSize) -> CGSize {
        let s = min(box.width / size.width, box.height / size.height, 1)
        return CGSize(width: floor(size.width * s), height: floor(size.height * s))
    }
}

/// Right-hand pane: the highlighted window's snapshot, or its app icon as a fallback.
final class PreviewPane: NSView {
    private let imageView = NSImageView()
    private let iconView = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor

        imageView.imageScaling = .scaleProportionallyDown
        imageView.wantsLayer = true
        imageView.layer?.shadowColor = NSColor.black.cgColor
        imageView.layer?.shadowOpacity = 0.45
        imageView.layer?.shadowRadius = 10
        imageView.layer?.shadowOffset = CGSize(width: 0, height: -3)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.alphaValue = 0.55

        for v in [imageView, iconView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            imageView.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 96),
            iconView.heightAnchor.constraint(equalToConstant: 96),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(image: NSImage) {
        imageView.image = image
        imageView.isHidden = false
        iconView.isHidden = true
    }

    func showIcon(_ icon: NSImage?) {
        imageView.image = nil
        imageView.isHidden = true
        iconView.image = icon
        iconView.isHidden = false
    }
}
