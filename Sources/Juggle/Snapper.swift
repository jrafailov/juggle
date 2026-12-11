import AppKit
import Carbon.HIToolbox

/// Keyboard window snapping using Rectangle-style default shortcuts (⌃⌥ + key).
/// Repeating a left or right half moves the window to the next display, like Rectangle's
/// "move across displays" option.
final class Snapper {
    enum Action: String, CaseIterable, Identifiable {
        case leftHalf, rightHalf, topHalf, bottomHalf
        case topLeft, topRight, bottomLeft, bottomRight
        case firstThird, centerThird, lastThird, firstTwoThirds, lastTwoThirds
        case maximize, center, restore, larger, smaller
        case nextDisplay, previousDisplay

        var id: String { rawValue }

        var title: String {
            switch self {
            case .leftHalf: return "Left Half"
            case .rightHalf: return "Right Half"
            case .topHalf: return "Top Half"
            case .bottomHalf: return "Bottom Half"
            case .topLeft: return "Top Left"
            case .topRight: return "Top Right"
            case .bottomLeft: return "Bottom Left"
            case .bottomRight: return "Bottom Right"
            case .firstThird: return "First Third"
            case .centerThird: return "Center Third"
            case .lastThird: return "Last Third"
            case .firstTwoThirds: return "First Two Thirds"
            case .lastTwoThirds: return "Last Two Thirds"
            case .maximize: return "Maximize"
            case .center: return "Center"
            case .restore: return "Restore"
            case .larger: return "Larger"
            case .smaller: return "Smaller"
            case .nextDisplay: return "Next Display"
            case .previousDisplay: return "Previous Display"
            }
        }

        /// Where the action puts a window, as a fraction of the screen (top-left origin), for diagrams.
        var unitRect: CGRect? {
            switch self {
            case .restore, .larger, .smaller, .nextDisplay, .previousDisplay: return nil
            case .center: return CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
            default: return Snapper.rect(for: self, in: CGRect(x: 0, y: 0, width: 1.6, height: 1), integral: false)
                .applying(CGAffineTransform(scaleX: 1 / 1.6, y: 1))
            }
        }

        var shortcut: Shortcut? { ShortcutStore.shortcut(for: rawValue, default: defaultShortcut) }

        var defaultShortcut: Shortcut { let s = defaultKey; return Shortcut(s.key, s.mods) }

        private var defaultKey: (key: Int, mods: Int) {
            let ca = controlKey | optionKey
            switch self {
            case .leftHalf: return (kVK_LeftArrow, ca)
            case .rightHalf: return (kVK_RightArrow, ca)
            case .topHalf: return (kVK_UpArrow, ca)
            case .bottomHalf: return (kVK_DownArrow, ca)
            case .topLeft: return (kVK_ANSI_U, ca)
            case .topRight: return (kVK_ANSI_I, ca)
            case .bottomLeft: return (kVK_ANSI_J, ca)
            case .bottomRight: return (kVK_ANSI_K, ca)
            case .firstThird: return (kVK_ANSI_D, ca)
            case .centerThird: return (kVK_ANSI_F, ca)
            case .lastThird: return (kVK_ANSI_G, ca)
            case .firstTwoThirds: return (kVK_ANSI_E, ca)
            case .lastTwoThirds: return (kVK_ANSI_T, ca)
            case .maximize: return (kVK_Return, ca)
            case .center: return (kVK_ANSI_C, ca)
            case .restore: return (kVK_Delete, ca)
            case .larger: return (kVK_ANSI_Equal, ca)
            case .smaller: return (kVK_ANSI_Minus, ca)
            case .nextDisplay: return (kVK_RightArrow, ca | cmdKey)
            case .previousDisplay: return (kVK_LeftArrow, ca | cmdKey)
            }
        }
    }

    private var hotKeys: [HotKey] = []
    /// Frame before the first snap, per window, for ⌃⌥⌫.
    private var restoreFrames: [CGWindowID: CGRect] = [:]

    var isEnabled = false {
        didSet { if isEnabled != oldValue { reload() } }
    }

    init() {
        NotificationCenter.default.addObserver(forName: ShortcutStore.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.reload()
        }
    }

    /// Re-registers hotkeys from the current shortcut settings.
    func reload() {
        hotKeys = []
        guard isEnabled else { return }
        hotKeys = Action.allCases.compactMap { action in
            guard let s = action.shortcut else { return nil }
            return HotKey(keyCode: s.keyCode, modifiers: s.modifiers) { [weak self] in self?.perform(action) }
        }
    }

    // MARK: Performing

    func perform(_ action: Action) {
        guard let window = focusedWindow(), let frame = frame(of: window) else { NSSound.beep(); return }
        let id = Private.windowID(of: window) ?? 0
        if action == .restore {
            if let saved = restoreFrames.removeValue(forKey: id) { setFrame(window, saved) }
            return
        }
        guard let target = Self.target(for: action, frame: frame, screens: Self.axScreens()) else { return }
        if restoreFrames[id] == nil { restoreFrames[id] = frame }
        setFrame(window, target)
    }

    /// Snaps a window that was dragged to a screen edge. `original` is where the drag began.
    func snap(_ window: AXUIElement, to target: CGRect, from original: CGRect) {
        let id = Private.windowID(of: window) ?? 0
        if restoreFrames[id] == nil { restoreFrames[id] = original }
        setFrame(window, target)
    }

    /// A display in top-left-origin global coordinates.
    struct Screen: Equatable {
        var full: CGRect
        var visible: CGRect
    }

    /// Where `action` should put a window that's currently at `frame`. Pure, for testing.
    /// `screens` must be sorted left to right. Returns nil when there's nothing to do.
    static func target(for action: Action, frame: CGRect, screens: [Screen]) -> CGRect? {
        guard let current = screens.max(by: { $0.full.intersection(frame).area < $1.full.intersection(frame).area })
        else { return nil }
        let index = screens.firstIndex(of: current)!
        switch action {
        case .restore:
            return nil
        case .larger, .smaller:
            let d: CGFloat = action == .larger ? 30 : -30
            let target = frame.insetBy(dx: -d, dy: -d).intersection(current.visible)
            return target.width < 200 || target.height < 150 ? nil : target
        case .nextDisplay, .previousDisplay:
            guard screens.count > 1 else { return nil }
            let next = screens[(index + (action == .nextDisplay ? 1 : screens.count - 1)) % screens.count]
            return map(frame, from: current.visible, to: next.visible)
        case .center:
            let size = CGSize(width: min(frame.width, current.visible.width), height: min(frame.height, current.visible.height))
            // Round the position, not the rect: .integral would grow the window by a point on odd sizes.
            return CGRect(x: (current.visible.midX - size.width / 2).rounded(),
                          y: (current.visible.midY - size.height / 2).rounded(),
                          width: size.width, height: size.height)
        case .leftHalf, .rightHalf:
            let target = rect(for: action, in: current.visible)
            // Already there: move across to the neighbouring display, landing on the inner half.
            let j = action == .leftHalf ? index - 1 : index + 1
            if close(frame, target), screens.indices.contains(j) {
                return rect(for: action == .leftHalf ? .rightHalf : .leftHalf, in: screens[j].visible)
            }
            return target
        default:
            return rect(for: action, in: current.visible)
        }
    }

    static func rect(for action: Action, in v: CGRect, integral: Bool = true) -> CGRect {
        let w = v.width, h = v.height, x = v.minX, y = v.minY
        func r(_ fx: CGFloat, _ fy: CGFloat, _ fw: CGFloat, _ fh: CGFloat) -> CGRect {
            let r = CGRect(x: x + w * fx, y: y + h * fy, width: w * fw, height: h * fh)
            return integral ? r.integral : r
        }
        let wide = w >= h // thirds run along the long edge, like Rectangle
        switch action {
        case .leftHalf: return r(0, 0, 0.5, 1)
        case .rightHalf: return r(0.5, 0, 0.5, 1)
        case .topHalf: return r(0, 0, 1, 0.5)
        case .bottomHalf: return r(0, 0.5, 1, 0.5)
        case .topLeft: return r(0, 0, 0.5, 0.5)
        case .topRight: return r(0.5, 0, 0.5, 0.5)
        case .bottomLeft: return r(0, 0.5, 0.5, 0.5)
        case .bottomRight: return r(0.5, 0.5, 0.5, 0.5)
        case .firstThird: return wide ? r(0, 0, 1/3, 1) : r(0, 0, 1, 1/3)
        case .centerThird: return wide ? r(1/3, 0, 1/3, 1) : r(0, 1/3, 1, 1/3)
        case .lastThird: return wide ? r(2/3, 0, 1/3, 1) : r(0, 2/3, 1, 1/3)
        case .firstTwoThirds: return wide ? r(0, 0, 2/3, 1) : r(0, 0, 1, 2/3)
        case .lastTwoThirds: return wide ? r(1/3, 0, 2/3, 1) : r(0, 1/3, 1, 2/3)
        default: return v // maximize
        }
    }

    static func map(_ f: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
        let sx = b.width / a.width, sy = b.height / a.height
        return CGRect(x: b.minX + (f.minX - a.minX) * sx, y: b.minY + (f.minY - a.minY) * sy,
                      width: f.width * sx, height: f.height * sy).integral
    }

    static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    // MARK: AX plumbing (top-left-origin global coordinates)

    private func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        return AX.element(axApp, kAXFocusedWindowAttribute) ?? AX.element(axApp, kAXMainWindowAttribute)
    }

    func frame(of window: AXUIElement) -> CGRect? {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p = AX.get(window, kAXPositionAttribute), let s = AX.get(window, kAXSizeAttribute),
              AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func setFrame(_ window: AXUIElement, _ target: CGRect) {
        // Apps with AXEnhancedUserInterface on (set by VoiceOver-ish tools) animate and fight resizes.
        var app: AXUIElement?
        var pid: pid_t = 0
        if AXUIElementGetPid(window, &pid) == .success {
            let a = AXUIElementCreateApplication(pid)
            if (AX.get(a, "AXEnhancedUserInterface") as? Bool) == true {
                AXUIElementSetAttributeValue(a, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
                app = a
            }
        }
        var size = target.size, origin = target.origin
        // Size, move, size again: shrinking first keeps the window from being clamped by screen edges.
        if let s = AXValueCreate(.cgSize, &size), let p = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
        }
        if let app { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) }
    }

    /// Screens in AX coordinates, sorted left to right.
    static func axScreens() -> [Screen] {
        guard let primaryHeight = NSScreen.screens.first?.frame.maxY else { return [] }
        func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height) }
        return NSScreen.screens.map { Screen(full: flip($0.frame), visible: flip($0.visibleFrame)) }
            .sorted { $0.full.minX < $1.full.minX }
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
