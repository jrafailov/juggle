import AppKit
import ApplicationServices

/// Decides which visible windows are stale. Pure, so it can be unit tested.
struct MinimizePolicy {
    /// Minimize windows not focused for this long (active time). nil = no idle limit.
    var idleLimit: TimeInterval?
    /// Keep at most this many windows visible. nil = no cap.
    var maxVisible: Int?

    struct Candidate: Equatable {
        let key: String
        /// When the window was last focused, on the active-time clock.
        let lastUsed: TimeInterval
    }

    /// Keys of the windows to minimize. The most recently used window is always kept.
    func stale(_ candidates: [Candidate], now: TimeInterval) -> [String] {
        let byRecency = candidates.sorted { $0.lastUsed > $1.lastUsed }
        return byRecency.enumerated().compactMap { index, c in
            guard index > 0 else { return nil }
            let overCap = maxVisible.map { index >= max($0, 1) } ?? false
            let idle = idleLimit.map { now - c.lastUsed >= $0 } ?? false
            return overCap || idle ? c.key : nil
        }
    }
}

/// Smart minimizer: tucks away windows you haven't used in a while, or the oldest ones once
/// too many are open. Time only counts while you're at the computer, so stepping away for
/// lunch doesn't minimize everything.
final class Minimizer {
    var policy = MinimizePolicy()
    var isEnabled = false {
        didSet { if isEnabled != oldValue { firstSeen.removeAll() } }
    }

    /// Seconds of active use (user input within the last `idleGrace`) since Juggle started.
    private(set) var activeTime: TimeInterval = 0

    private let store: WindowStore
    private var timer: Timer?
    private var firstSeen: [String: TimeInterval] = [:]
    /// Paused while the switcher is open, so windows don't vanish under the user.
    var isPaused: () -> Bool = { false }

    private static let tick: TimeInterval = 15
    private static let idleGrace: TimeInterval = 60
    /// Check for stale windows every N ticks.
    private static let checkEvery = 4

    init(store: WindowStore) {
        self.store = store
        // The clock runs even while disabled, so turning the feature on uses real recency.
        Timer.scheduledTimer(withTimeInterval: Self.tick, repeats: true) { [weak self] _ in
            self?.advanceClock()
        }
    }

    private var ticks = 0

    private func advanceClock() {
        let sinceInput = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                 eventType: CGEventType(rawValue: ~0)!)
        guard sinceInput < Self.idleGrace else { return }
        activeTime += Self.tick
        ticks += 1
        if isEnabled && ticks % Self.checkEvery == 0 { run() }
    }

    /// Minimizes stale windows on the current Space(s).
    func run() {
        guard isEnabled, AX.isTrusted, !isPaused() else { return }
        guard policy.idleLimit != nil || policy.maxVisible != nil else { return }
        let onScreen = Self.onScreenWindowIDs()
        let items = store.snapshot(includeWindowless: false).filter { item in
            guard let id = item.windowID, onScreen.contains(id), !item.isMinimized, !item.app.isHidden,
                  let element = item.element else { return false }
            return (AX.get(element, "AXFullScreen") as? Bool) != true
        }

        let now = activeTime
        let keys = Set(items.map(\.mruKey))
        firstSeen = firstSeen.filter { keys.contains($0.key) }
        let candidates = items.map { item -> MinimizePolicy.Candidate in
            let key = item.mruKey
            if firstSeen[key] == nil { firstSeen[key] = now }
            return .init(key: key, lastUsed: store.lastUsed(key) ?? firstSeen[key]!)
        }

        // Never minimize the window you're in, even if the recency data says otherwise.
        let focused = Self.focusedWindowID()
        let stale = Set(policy.stale(candidates, now: now))
        for item in items where stale.contains(item.mruKey) && item.windowID != focused {
            if let element = item.element {
                AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            }
        }
    }

    private static func onScreenWindowIDs() -> Set<CGWindowID> {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        return Set(list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? Int else { return nil }
            return CGWindowID(id)
        })
    }

    private static func focusedWindowID() -> CGWindowID? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        return AX.element(axApp, kAXFocusedWindowAttribute).flatMap { Private.windowID(of: $0) }
    }
}
