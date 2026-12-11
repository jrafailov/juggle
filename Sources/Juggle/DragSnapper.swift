import AppKit
import ApplicationServices

/// Drag snapping: drag a window to a screen edge or corner and a preview box shows where it
/// will land; let go and it snaps there.
final class DragSnapper {
    var isEnabled = false {
        didSet { if isEnabled != oldValue { isEnabled ? start() : stop() } }
    }

    private let snapper: Snapper
    private var monitors: [Any] = []
    private lazy var overlay = SnapOverlay()

    private enum State {
        case idle
        /// Mouse is down but hasn't moved far enough to count as a drag.
        case pressed(at: CGPoint)
        case tracking(Drag)
        /// A drag that isn't over a window we can snap.
        case ignored
    }

    private struct Drag {
        let window: AXUIElement
        let startFrame: CGRect
        /// True once the window has been seen to move without resizing.
        var isMove = false
        var lastCheck: TimeInterval = 0
        var target: CGRect?
    }

    private var state = State.idle

    init(snapper: Snapper) { self.snapper = snapper }

    private func start() {
        let handlers: [(NSEvent.EventTypeMask, () -> Void)] = [
            (.leftMouseDown, { [weak self] in self?.mouseDown() }),
            (.leftMouseDragged, { [weak self] in self?.mouseDragged() }),
            (.leftMouseUp, { [weak self] in self?.mouseUp() }),
        ]
        monitors = handlers.compactMap { mask, handler in
            NSEvent.addGlobalMonitorForEvents(matching: mask) { _ in handler() }
        }
    }

    private func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        state = .idle
        overlay.hide()
    }

    // MARK: Events

    private func mouseDown() {
        state = .pressed(at: Self.cursor())
        overlay.hide()
    }

    private func mouseDragged() {
        let cursor = Self.cursor()
        switch state {
        case .idle, .ignored:
            return
        case .pressed(let at):
            guard hypot(cursor.x - at.x, cursor.y - at.y) >= 4 else { return }
            if AX.isTrusted, let window = Self.window(at: cursor), let frame = snapper.frame(of: window) {
                state = .tracking(Drag(window: window, startFrame: frame))
            } else {
                state = .ignored
            }
        case .tracking(var drag):
            defer { state = .tracking(drag) }
            let screens = Snapper.axScreens()
            guard let zone = Self.zone(at: cursor, screens: screens) else {
                drag.target = nil
                overlay.hide()
                return
            }
            if !drag.isMove {
                // Only snap a window that's being moved, not resized (or a drag inside it).
                let now = ProcessInfo.processInfo.systemUptime
                guard now - drag.lastCheck > 0.05 else { return }
                drag.lastCheck = now
                guard let frame = snapper.frame(of: drag.window) else { return }
                drag.isMove = Self.isMove(from: drag.startFrame, to: frame)
                guard drag.isMove else { return }
            }
            let target = Snapper.rect(for: zone.action, in: zone.screen.visible)
            if drag.target != target {
                drag.target = target
                overlay.show(target)
            }
        }
    }

    private func mouseUp() {
        defer {
            state = .idle
            overlay.hide()
        }
        guard case .tracking(let drag) = state, drag.isMove, let target = drag.target else { return }
        // Let the app finish its own drag handling first, so it doesn't move the window back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [snapper] in
            snapper.snap(drag.window, to: target, from: drag.startFrame)
        }
    }

    // MARK: Pure helpers (top-left-origin global coordinates)

    /// How close to a screen edge the cursor must be.
    static let edge: CGFloat = 6
    /// How far along an edge from a corner still counts as the corner.
    static let corner: CGFloat = 110

    /// The snap a cursor position asks for: sides give halves, the top maximizes, corners give
    /// quarters. The middle of the bottom edge does nothing (the Dock usually lives there).
    static func zone(at p: CGPoint, screens: [Snapper.Screen]) -> (action: Snapper.Action, screen: Snapper.Screen)? {
        guard let screen = screens.first(where: { $0.full.insetBy(dx: -1, dy: -1).contains(p) }) else { return nil }
        let f = screen.full
        let left = p.x - f.minX < edge, right = f.maxX - p.x <= edge
        let top = p.y - f.minY < edge, bottom = f.maxY - p.y <= edge
        let nearLeft = p.x - f.minX < corner, nearRight = f.maxX - p.x <= corner
        let nearTop = p.y - f.minY < corner, nearBottom = f.maxY - p.y <= corner

        let action: Snapper.Action?
        if left || right {
            if nearTop { action = left ? .topLeft : .topRight }
            else if nearBottom { action = left ? .bottomLeft : .bottomRight }
            else { action = left ? .leftHalf : .rightHalf }
        } else if top {
            action = nearLeft ? .topLeft : nearRight ? .topRight : .maximize
        } else if bottom {
            action = nearLeft ? .bottomLeft : nearRight ? .bottomRight : nil
        } else {
            action = nil
        }
        return action.map { ($0, screen) }
    }

    /// A window drag moves the window and keeps its size; a resize changes the size.
    static func isMove(from start: CGRect, to now: CGRect) -> Bool {
        let sameSize = abs(now.width - start.width) < 2 && abs(now.height - start.height) < 2
        let moved = abs(now.minX - start.minX) > 2 || abs(now.minY - start.minY) > 2
        return sameSize && moved
    }

    // MARK: Plumbing

    private static func cursor() -> CGPoint {
        let p = NSEvent.mouseLocation
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return CGPoint(x: p.x, y: primaryHeight - p.y)
    }

    /// The standard window under a point, if it belongs to another app.
    private static func window(at p: CGPoint) -> AXUIElement? {
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit) == .success,
              let element = hit else { return nil }
        let isWindow = (AX.get(element, kAXRoleAttribute) as? String) == kAXWindowRole
        guard let window = isWindow ? element : AX.element(element, kAXWindowAttribute) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success, pid != ProcessInfo.processInfo.processIdentifier,
              (AX.get(window, kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole else { return nil }
        return window
    }
}

/// The translucent box that previews where a dragged window will land.
final class SnapOverlay {
    var windowNumber: Int { panel.windowNumber }

    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.borderWidth = 2
        panel.contentView = view
        return panel
    }()

    /// - Parameter rect: target frame in top-left-origin global coordinates.
    func show(_ rect: CGRect) {
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        let frame = CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
            .insetBy(dx: 6, dy: 6)
        let accent = NSColor.controlAccentColor
        panel.contentView?.layer?.backgroundColor = accent.withAlphaComponent(0.22).cgColor
        panel.contentView?.layer?.borderColor = accent.withAlphaComponent(0.75).cgColor
        if panel.isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().setFrame(frame, display: true)
            }
        } else {
            panel.setFrame(frame, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }
}
