import AppKit
import ApplicationServices
import os

private let log = Logger(subsystem: "io.github.jrafailov.Juggle", category: "minimizer")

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
    private var firstSeen: [String: TimeInterval] = [:]
    /// Paused while the switcher is open, so windows don't vanish under the user.
    var isPaused: () -> Bool = { false }
    /// Reports each check: how many windows were on screen and how many got minimized.
    var onRun: ((_ visible: Int, _ minimized: Int) -> Void)?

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

    /// Tidy up now: keep only the `keep` most recently used windows on screen, minimize the rest.
    /// Works whether or not automatic minimizing is on.
    func tidy(keep: Int) {
        run(force: true, policy: MinimizePolicy(idleLimit: nil, maxVisible: max(keep, 1)))
    }

    /// Minimizes stale windows on the current Space(s).
    /// - Parameter force: run even if disabled or paused (manual commands).
    func run(force: Bool = false, policy: MinimizePolicy? = nil) {
        log.notice("run requested (force: \(force, privacy: .public), enabled: \(self.isEnabled, privacy: .public))")
        guard force || (isEnabled && !isPaused()) else { return }
        guard AX.isTrusted else {
            log.notice("skipped: Accessibility permission not granted")
            onRun?(-1, 0)
            return
        }
        let policy = policy ?? self.policy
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
        var minimized = 0
        for item in items where stale.contains(item.mruKey) && item.windowID != focused {
            if let element = item.element,
               AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success {
                minimized += 1
            }
        }
        log.notice("checked \(items.count, privacy: .public) windows, minimized \(minimized, privacy: .public)")
        onRun?(items.count, minimized)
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
