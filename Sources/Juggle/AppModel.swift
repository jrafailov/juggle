import AppKit
import ServiceManagement

/// Settings and live status shared by the menu bar menu and the Juggle window.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    enum Key {
        static let replaceCommandTab = "replaceCommandTab"
        static let showPreviews = "showWindowPreviews"
        static let windowSnapping = "windowSnapping"
        static let dragSnapping = "dragSnapping"
        static let showMenuBarIcon = "showMenuBarIcon"
        static let onboarded = "onboarded"
        static let autoMinimize = "autoMinimize"
        static let minimizeAfterMinutes = "minimizeAfterMinutes"
        static let maxVisibleApps = "maxVisibleApps"
        static let tidyKeep = "tidyKeep"
    }

    private let defaults = UserDefaults.standard
    /// Called after any setting changes so the app can apply it.
    var onChange: (() -> Void)?

    @Published var replaceCommandTab: Bool { didSet { save(replaceCommandTab, Key.replaceCommandTab) } }
    @Published var showPreviews: Bool { didSet { save(showPreviews, Key.showPreviews) } }
    @Published var windowSnapping: Bool { didSet { save(windowSnapping, Key.windowSnapping) } }
    /// Snap by dragging a window to a screen edge, with a preview of where it lands.
    @Published var dragSnapping: Bool { didSet { save(dragSnapping, Key.dragSnapping) } }
    @Published var showMenuBarIcon: Bool { didSet { save(showMenuBarIcon, Key.showMenuBarIcon) } }
    @Published var onboarded: Bool { didSet { save(onboarded, Key.onboarded) } }
    // The first two keep their original stored names so existing settings carry over.
    @Published var autoHide: Bool { didSet { save(autoHide, Key.autoMinimize) } }
    /// 0 = no idle limit.
    @Published var hideAfterMinutes: Int { didSet { save(hideAfterMinutes, Key.minimizeAfterMinutes) } }
    /// 0 = no cap.
    @Published var maxVisibleApps: Int { didSet { save(maxVisibleApps, Key.maxVisibleApps) } }
    /// How many recent apps the ⌃⌥M tidy-up keeps visible.
    @Published var tidyKeep: Int { didSet { save(tidyKeep, Key.tidyKeep) } }

    // Live status, refreshed by `refresh()`.
    @Published private(set) var accessibilityGranted = AX.isTrusted
    @Published private(set) var screenRecordingGranted = PreviewProvider.hasPermission
    @Published private(set) var loginItemStatus = SMAppService.mainApp.status
    @Published var switcherRunning = false
    /// Last tidy result, shown on its settings page.
    @Published var tidyStatus = ""
    /// Tidy up now: hide all but the most recent apps (set by AppDelegate).
    var tidyNow: (() -> Void)?
    @Published var secureInputActive = false
    /// True while a shortcut recorder is capturing keys (global hotkeys are paused).
    @Published var isRecordingShortcut = false { didSet { if isRecordingShortcut != oldValue { onChange?() } } }

    private init() {
        func bool(_ key: String, _ def: Bool) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? def }
        replaceCommandTab = bool(Key.replaceCommandTab, true)
        showPreviews = bool(Key.showPreviews, true)
        windowSnapping = bool(Key.windowSnapping, true)
        dragSnapping = bool(Key.dragSnapping, true)
        showMenuBarIcon = bool(Key.showMenuBarIcon, true)
        onboarded = bool(Key.onboarded, false)
        autoHide = bool(Key.autoMinimize, false)
        func int(_ key: String, _ def: Int) -> Int { UserDefaults.standard.object(forKey: key) as? Int ?? def }
        hideAfterMinutes = int(Key.minimizeAfterMinutes, 30)
        maxVisibleApps = int(Key.maxVisibleApps, 6)
        tidyKeep = int(Key.tidyKeep, 3)
    }

    private func save(_ value: some Any, _ key: String) {
        defaults.set(value, forKey: key)
        onChange?()
    }

    private var lastLoginCheck = Date.distantPast

    func refresh() {
        let ax = AX.isTrusted
        if ax != accessibilityGranted { accessibilityGranted = ax }
        let sr = PreviewProvider.hasPermission
        if sr != screenRecordingGranted { screenRecordingGranted = sr }
        // The login item status is an XPC round trip to the system; it rarely changes, so check it sparingly.
        if Date().timeIntervalSince(lastLoginCheck) > 3 { refreshLoginItem() }
    }

    func refreshLoginItem() {
        lastLoginCheck = Date()
        let login = SMAppService.mainApp.status
        if login != loginItemStatus { loginItemStatus = login }
    }

    // MARK: Launch at login

    var launchAtLogin: Bool { loginItemStatus == .enabled }

    func setLaunchAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            NSLog("Juggle: launch at login failed: \(error)")
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        refreshLoginItem()
    }

    // MARK: Permissions

    func requestAccessibility() {
        AX.promptForTrust()
        openPrivacyPane("Privacy_Accessibility")
    }

    func requestScreenRecording() {
        PreviewProvider.requestPermission()
        openPrivacyPane("Privacy_ScreenCapture")
    }

    func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Screen Recording is only picked up after a restart, so offer one.
    func relaunch() {
        let path = Bundle.main.bundlePath
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }

    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}
