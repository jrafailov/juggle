import AppKit
import ApplicationServices

struct WindowItem {
    let app: NSRunningApplication
    /// nil for an app with no windows (listed so you can still switch to it).
    let element: AXUIElement?
    let windowID: CGWindowID?
    let title: String
    let appName: String
    let icon: NSImage?
    let isMinimized: Bool

    var pid: pid_t { app.processIdentifier }
    var isWindowless: Bool { element == nil }
    var displayTitle: String { isWindowless || title.isEmpty ? appName : title }
    /// First letter, shown in the first column.
    var hint: Character? { appName.lowercased().first }
    var searchText: String { "\(appName) \(displayTitle)" }
    var mruKey: String {
        if let windowID { return "w\(windowID)" }
        return isWindowless ? "p\(pid)" : "p\(pid):\(title)"
    }
}

/// Per-app cache of AX elements for windows on other Spaces (finding them is expensive).
private final class AppWindowCache {
    var elements: [CGWindowID: AXUIElement] = [:]
    /// CG window ids that a complete scan couldn't match to an AX window (helper/offscreen windows).
    var ignored: Set<CGWindowID> = []
    /// Where an unfinished remote-token scan should resume.
    var scanCursor: UInt64 = 0
    /// Skip AX for an app that just timed out, and show its last known windows instead.
    var unresponsiveUntil: DispatchTime = .init(uptimeNanoseconds: 0)
    var lastItems: [WindowItem] = []
}

/// Enumerates windows across all apps and Spaces, ordered most-recently-used first.
/// Apps are queried in parallel; a global AX messaging timeout (set in AppDelegate)
/// keeps a hung app from stalling the list.
final class WindowStore {
    /// MRU keys (see WindowItem.mruKey), newest first.
    private var mru: [String] = []
    /// When each MRU key was last focused, on `clock`.
    private var lastUsedAt: [String: TimeInterval] = [:]
    /// Time source for recency (the minimizer swaps in its active-use clock).
    /// Changing it drops existing timestamps, which were measured on the old clock.
    var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime } {
        didSet { lastUsedAt.removeAll() }
    }
    private var caches: [pid_t: AppWindowCache] = [:]
    private var focusObserver: AXObserver?

    init() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.appActivated(app)
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.caches[app.processIdentifier] = nil
        }
        seedFromScreenOrder()
        if let front = NSWorkspace.shared.frontmostApplication { appActivated(front) }
    }

    // MARK: Recency tracking

    private func touch(_ key: String) {
        mru.removeAll { $0 == key }
        mru.insert(key, at: 0)
        lastUsedAt[key] = clock()
        if mru.count > 1000 {
            for old in mru[1000...] { lastUsedAt[old] = nil }
            mru.removeLast(mru.count - 1000)
        }
    }

    /// When the window with this MRU key was last focused (nil if never seen focused).
    func lastUsed(_ key: String) -> TimeInterval? { lastUsedAt[key] }

    /// Start with the on-screen front-to-back order so the list is sensible right after launch.
    private func seedFromScreenOrder() {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return }
        mru = list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let id = info[kCGWindowNumber as String] as? Int else { return nil }
            return "w\(id)"
        }
    }

    private func appActivated(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard pid != getpid() else { return }
        let axApp = AXUIElementCreateApplication(pid)
        if let window = AX.element(axApp, kAXFocusedWindowAttribute), let id = Private.windowID(of: window) {
            touch("w\(id)")
        } else {
            touch("p\(pid)")
        }
        observeFocusedWindow(pid: pid)
    }

    /// Track window changes inside the frontmost app (clicks, native ⌘`, new windows).
    private func observeFocusedWindow(pid: pid_t, retry: Bool = true) {
        if let old = focusObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(old), .defaultMode)
            focusObserver = nil
        }
        var observer: AXObserver?
        guard AXObserverCreate(pid, { _, element, _, refcon in
            guard let refcon, let id = Private.windowID(of: element) else { return }
            Unmanaged<WindowStore>.fromOpaque(refcon).takeUnretainedValue().touch("w\(id)")
        }, &observer) == .success, let observer else { return }
        let added = AXObserverAddNotification(observer, AXUIElementCreateApplication(pid),
                                              kAXFocusedWindowChangedNotification as CFString,
                                              Unmanaged.passUnretained(self).toOpaque())
        guard added == .success else {
            // Apps that are still launching often refuse at first.
            if retry {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
                    self?.observeFocusedWindow(pid: pid, retry: false)
                }
            }
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        focusObserver = observer
    }

    // MARK: Snapshot

    /// - Parameters:
    ///   - onlyPID: restrict to one app (the ⌘` current-app switcher).
    ///   - includeWindowless: list running apps that have no windows.
    func snapshot(onlyPID: pid_t? = nil, includeWindowless: Bool) -> [WindowItem] {
        let me = getpid()
        var apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated
        }
        if let onlyPID { apps = apps.filter { $0.processIdentifier == onlyPID } }
        let cgIDs = Self.cgWindowIDsByPID()

        // Touch caches and NSRunningApplication properties on this thread; AX queries fan out.
        let jobs = apps.map { app -> (app: NSRunningApplication, name: String, icon: NSImage?,
                                      cache: AppWindowCache, cgIDs: Set<CGWindowID>) in
            let pid = app.processIdentifier
            let cache = caches[pid] ?? AppWindowCache()
            caches[pid] = cache
            return (app, Self.cleanName(app.localizedName ?? "App"), app.icon, cache, cgIDs[pid] ?? [])
        }
        var results = [[WindowItem]](repeating: [], count: jobs.count)
        results.withUnsafeMutableBufferPointer { buf in
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in
                let job = jobs[i]
                var items = Self.windows(app: job.app, name: job.name, icon: job.icon, cache: job.cache, cgIDs: job.cgIDs)
                if items.isEmpty && includeWindowless {
                    items = [WindowItem(app: job.app, element: nil, windowID: nil, title: "",
                                        appName: job.name, icon: job.icon, isMinimized: false)]
                }
                buf[i] = items
            }
        }

        return Self.mruOrder(results, mru: mru, key: \.mruKey)
    }

    /// Orders per-app item lists: window recency first, then the app's most recent window,
    /// then app order, then the app's own (AX) order. Items never used come last.
    static func mruOrder<T>(_ groups: [[T]], mru: [String], key: (T) -> String) -> [T] {
        let rank = Dictionary(mru.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let groupRank = groups.map { items in items.compactMap { rank[key($0)] }.min() ?? .max }
        return groups.enumerated()
            .flatMap { g, items in items.enumerated().map { (item: $1, group: g, index: $0) } }
            .sorted { a, b in
                let ka = (rank[key(a.item)] ?? .max, groupRank[a.group], a.group, a.index)
                let kb = (rank[key(b.item)] ?? .max, groupRank[b.group], b.group, b.index)
                return ka < kb
            }
            .map(\.item)
    }

    private static func windows(app: NSRunningApplication, name: String, icon: NSImage?,
                                cache: AppWindowCache, cgIDs: Set<CGWindowID>) -> [WindowItem] {
        let pid = app.processIdentifier
        if DispatchTime.now() < cache.unresponsiveUntil { return cache.lastItems }
        func markUnresponsive() -> [WindowItem] {
            cache.unresponsiveUntil = .now() + .seconds(5)
            return cache.lastItems
        }

        var ordered: [(element: AXUIElement, id: CGWindowID?)] = []
        var seen = Set<CGWindowID>()

        // 1. Windows on the current Space (public API).
        let axApp = AXUIElementCreateApplication(pid)
        let (windowsValue, windowsError) = AX.copy(axApp, kAXWindowsAttribute)
        if windowsError == .cannotComplete { return markUnresponsive() }
        for window in (windowsValue as? [AXUIElement]) ?? [] {
            let id = Private.windowID(of: window)
            if let id {
                guard seen.insert(id).inserted else { continue }
                cache.elements[id] = window
                cache.ignored.remove(id)
            }
            ordered.append((window, id))
        }

        // Drop cache entries for windows that no longer exist.
        let alive = cgIDs.union(seen)
        cache.elements = cache.elements.filter { alive.contains($0.key) }
        cache.ignored.formIntersection(cgIDs)

        // 2. Windows on other Spaces: from cache, or found by a (bounded) remote-token scan.
        var unresolved = Set<CGWindowID>()
        for id in cgIDs.subtracting(seen).subtracting(cache.ignored) {
            if let element = cache.elements[id] {
                ordered.append((element, id))
            } else {
                unresolved.insert(id)
            }
        }
        if !unresolved.isEmpty {
            let start = cache.scanCursor
            let scan = Private.remoteWindowElements(pid: pid, wanted: unresolved, start: start,
                                                    deadline: .now() + .milliseconds(150))
            cache.scanCursor = scan.next
            for (id, element) in scan.found {
                cache.elements[id] = element
                ordered.append((element, id))
            }
            // Only give up on ids after a full pass from the start of the range.
            if scan.exhausted && start == 0 {
                cache.ignored.formUnion(unresolved.subtracting(scan.found.keys))
            }
        }

        var items: [WindowItem] = []
        for (window, id) in ordered {
            let (subroleValue, subroleError) = AX.copy(window, kAXSubroleAttribute)
            if subroleError == .cannotComplete { return markUnresponsive() }
            let subrole = subroleValue as? String
            guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else { continue }
            items.append(WindowItem(app: app, element: window, windowID: id,
                                    title: (AX.get(window, kAXTitleAttribute) as? String) ?? "",
                                    appName: name, icon: icon,
                                    isMinimized: (AX.get(window, kAXMinimizedAttribute) as? Bool) ?? false))
        }
        cache.lastItems = items
        return items
    }

    /// Normal (layer 0), reasonably sized windows per process, on all Spaces.
    private static func cgWindowIDsByPID() -> [pid_t: Set<CGWindowID>] {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [:] }
        var out: [pid_t: Set<CGWindowID>] = [:]
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? Int,
                  let id = info[kCGWindowNumber as String] as? Int,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 100, bounds.height >= 50 else { continue }
            out[pid_t(pid), default: []].insert(CGWindowID(id))
        }
        return out
    }

    /// Strip invisible characters some apps put in their names (e.g. WhatsApp's leading U+200E).
    static func cleanName(_ name: String) -> String {
        String(String.UnicodeScalarView(name.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint }))
    }

    // MARK: Actions

    func focus(_ item: WindowItem) {
        touch(item.mruKey)
        let app = item.app
        if app.isHidden { app.unhide() }

        guard let element = item.element else {
            // No windows: behave like clicking the Dock icon, so apps can open a window.
            if let url = app.bundleURL {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            } else {
                Self.activate(app)
            }
            return
        }

        if item.isMinimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        if let wid = item.windowID, Private.focus(pid: item.pid, windowID: wid) {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
            return
        }
        // Public-API fallback.
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(item.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        Self.activate(app)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }

    static func activate(_ app: NSRunningApplication) {
        if #available(macOS 14, *) { app.activate() } else { app.activate(options: .activateIgnoringOtherApps) }
    }

    @discardableResult
    static func close(_ item: WindowItem) -> Bool {
        guard let element = item.element, let button = AX.element(element, kAXCloseButtonAttribute) else { return false }
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }
}

enum AX {
    static func get(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        copy(element, attribute).value
    }

    static func copy(_ element: AXUIElement, _ attribute: String) -> (value: CFTypeRef?, error: AXError) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return (error == .success ? value : nil, error)
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = get(element, attribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func promptForTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}
