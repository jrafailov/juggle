import AppKit
import ApplicationServices
import os

private let log = Logger(subsystem: "io.github.jrafailov.Juggle", category: "tidier")

/// Decides which visible apps are stale. Pure, so it can be unit tested.
struct TidyPolicy {
    /// Hide apps not used for this long (active time). nil = no idle limit.
    var idleLimit: TimeInterval?
    /// Keep at most this many apps visible. nil = no cap.
    var maxVisible: Int?

    struct Candidate: Equatable {
        let key: String
        /// When the app was last used, on the active-time clock.
        let lastUsed: TimeInterval
    }

    /// Keys of the apps to hide. The most recently used app is always kept.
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

/// Tidier: hides apps you haven't used in a while, or the least recently used ones once too
/// many are visible. Hiding works like ⌘H, so nothing piles up in the Dock. Time only counts
/// while you're at the computer, so stepping away for lunch doesn't hide everything.
final class Tidier {
    var policy = TidyPolicy()
    var isEnabled = false {
        didSet { if isEnabled != oldValue { firstSeen.removeAll() } }
    }

    /// Seconds of active use (user input within the last `idleGrace`) since Juggle started.
    private(set) var activeTime: TimeInterval = 0

    private let store: WindowStore
    private var firstSeen: [pid_t: TimeInterval] = [:]
    /// Paused while the switcher is open, so apps don't vanish under the user.
    var isPaused: () -> Bool = { false }
    /// Reports each check: how many apps were visible and how many got hidden.
    var onRun: ((_ visible: Int, _ hidden: Int) -> Void)?

    private static let tick: TimeInterval = 15
    private static let idleGrace: TimeInterval = 60
    /// Check for stale apps every N ticks.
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

    /// Tidy up now: keep only the `keep` most recently used apps visible, hide the rest.
    /// Works whether or not automatic hiding is on.
    func tidy(keep: Int) {
        run(force: true, policy: TidyPolicy(idleLimit: nil, maxVisible: max(keep, 1)))
    }

    static func key(_ pid: pid_t) -> String { "p\(pid)" }

    /// One candidate per app. An app is as recent as its most recently used window; an app
    /// with no tracked window counts from when it was first seen.
    static func candidates(windows: [(pid: pid_t, lastUsed: TimeInterval?)],
                           firstSeen: [pid_t: TimeInterval], now: TimeInterval) -> [TidyPolicy.Candidate] {
        var order: [pid_t] = []
        var newest: [pid_t: TimeInterval] = [:]
        for window in windows {
            if !order.contains(window.pid) { order.append(window.pid) }
            if let used = window.lastUsed { newest[window.pid] = max(newest[window.pid] ?? used, used) }
        }
        return order.map { .init(key: key($0), lastUsed: newest[$0] ?? firstSeen[$0] ?? now) }
    }

    /// Hides stale apps that have windows on the current Space(s).
    /// - Parameter force: run even if disabled or paused (manual commands).
    func run(force: Bool = false, policy: TidyPolicy? = nil) {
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
        let own = ProcessInfo.processInfo.processIdentifier
        let items = store.snapshot(includeWindowless: false).filter { item in
            guard let id = item.windowID, onScreen.contains(id), !item.isMinimized, !item.app.isHidden,
                  item.element != nil else { return false }
            return item.pid != own
        }
        // Apps with a full-screen window are left alone.
        let fullScreen = Set(items.filter { item in
            item.element.map { (AX.get($0, "AXFullScreen") as? Bool) == true } ?? false
        }.map(\.pid))
        let windows = items.filter { !fullScreen.contains($0.pid) }

        let now = activeTime
        var apps: [pid_t: NSRunningApplication] = [:]
        for item in windows { apps[item.pid] = item.app }
        firstSeen = firstSeen.filter { apps[$0.key] != nil }
        for pid in apps.keys where firstSeen[pid] == nil { firstSeen[pid] = now }
        let candidates = Self.candidates(windows: windows.map { ($0.pid, store.lastUsed($0.mruKey)) },
                                         firstSeen: firstSeen, now: now)

        // Never hide the app you're in, even if the recency data says otherwise.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let stale = Set(policy.stale(candidates, now: now))
        var hidden = 0
        for (pid, app) in apps where stale.contains(Self.key(pid)) && pid != front {
            if app.hide() || AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid),
                                                          kAXHiddenAttribute as CFString, kCFBooleanTrue) == .success {
                hidden += 1
            }
        }
        log.notice("checked \(apps.count, privacy: .public) apps, hid \(hidden, privacy: .public)")
        onRun?(apps.count, hidden)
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
}
