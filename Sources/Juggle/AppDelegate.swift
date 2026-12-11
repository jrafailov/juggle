import AppKit
import ServiceManagement
import Carbon.HIToolbox

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel.shared
    private var statusItem: NSStatusItem?
    private var searchHotKey: HotKey?
    private var tidyHotKey: HotKey?
    private let store = WindowStore()
    private let tap = SwitchTap()
    private let snapper = Snapper()
    private lazy var dragSnapper = DragSnapper(snapper: snapper)
    private lazy var switcher = SwitcherController(store: store)
    private lazy var tidier = Tidier(store: store)
    private lazy var mainWindow = MainWindowController(model: model)
    private var maintenanceTimer: Timer?
    /// Whether the macOS ⌘Tab/⌘` are currently enabled (they're handed back during Secure Input).
    private var systemSwitcherEnabled = true
    private var signalSources: [DispatchSourceSignal] = []
    private var benchMode = false

    // Menu items whose check marks track settings.
    private var cmdTabItem: NSMenuItem?
    private var previewsItem: NSMenuItem?
    private var snappingItem: NSMenuItem?
    private var autoHideItem: NSMenuItem?
    private var tidyItem: NSMenuItem?
    private var launchAtLoginItem: NSMenuItem?
    private var searchItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Benchmark mode: measure and quit without touching ⌘Tab (another Juggle may be running).
        if let i = CommandLine.arguments.firstIndex(of: "--bench"), i + 1 < CommandLine.arguments.count {
            benchMode = true
            Bench.run(output: CommandLine.arguments[i + 1])
            exit(0) // skip applicationWillTerminate, which would re-enable the system ⌘Tab
        }

        // Recover if a previous run crashed while the system ⌘Tab was disabled.
        SystemSwitcher.setEnabled(true)
        installSignalHandlers()

        // Cap how long any single app can block an AX query (seconds).
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)

        installMainMenu()
        tap.handler = { [weak self] in self?.switcher.handle($0) }
        switcher.onHide = { [weak self] in self?.tap.active = false }
        NotificationCenter.default.addObserver(forName: ShortcutStore.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.applySettings()
        }
        model.onChange = { [weak self] in self?.applySettings() }
        store.clock = { [unowned self] in tidier.activeTime }
        tidier.isPaused = { [weak self] in self?.switcher.isVisible ?? false }
        tidier.onRun = { [weak self] visible, hidden in
            if visible < 0 {
                self?.model.tidyStatus = "Juggle needs Accessibility permission to tidy up."
                return
            }
            let time = Date().formatted(date: .omitted, time: .shortened)
            self?.model.tidyStatus = hidden == 0
                ? "Last check \(time): \(visible) app\(visible == 1 ? "" : "s") visible, none needed hiding."
                : "Last check \(time): hid \(hidden) of \(visible) apps."
        }
        model.tidyNow = { [weak self] in self?.tidyUp() }
        applySettings()

        maintenanceTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.maintain()
        }

        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            let dir = CommandLine.arguments[i + 1]
            mainWindow.snapshotPages(to: dir) { [self] in
                let panel = switcher.showDemo(Snapshots.demoItems())
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in
                    Snapshots.capture(windows: [panel], to: "\(dir)/switcher-panel.png")
                    switcher.hide(restorePrevious: false)
                    mainWindow.show(.welcome)
                    guard let window = mainWindow.debugWindow else { return NSApp.terminate(nil) }
                    Snapshots.dragToSnap(window: window, to: "\(dir)/drag-to-snap.png") { NSApp.terminate(nil) }
                }
            }
            return
        }
        #endif

        // First run, or missing the one permission Juggle can't work without: show the welcome screen.
        if !model.onboarded || !model.accessibilityGranted {
            mainWindow.show(.welcome)
        }
    }

    /// Opening Juggle again (Spotlight, Finder, Launchpad) brings up its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        mainWindow.show()
        return false
    }

    /// Pushes the current settings into every component.
    private func applySettings() {
        let paused = model.isRecordingShortcut
        snapper.isEnabled = model.windowSnapping && !paused
        snapper.reload()
        dragSnapper.isEnabled = model.dragSnapping
        if let s = ShortcutStore.search, !paused {
            searchHotKey = nil
            searchHotKey = HotKey(keyCode: s.keyCode, modifiers: s.modifiers) { [weak self] in
                self?.switcher.toggleSearch()
            }
        } else {
            searchHotKey = nil
        }
        tidyHotKey = nil
        if let t = ShortcutStore.tidy, !paused {
            tidyHotKey = HotKey(keyCode: t.keyCode, modifiers: t.modifiers) { [weak self] in self?.tidyUp() }
        }
        switcher.previewsEnabled = model.showPreviews
        tidier.policy = TidyPolicy(
            idleLimit: model.hideAfterMinutes > 0 ? TimeInterval(model.hideAfterMinutes * 60) : nil,
            maxVisible: model.maxVisibleApps > 0 ? model.maxVisibleApps : nil)
        let turnedOn = model.autoHide && !tidier.isEnabled
        tidier.isEnabled = model.autoHide
        // Apply the rules right away when it's switched on, so the cap takes effect immediately.
        if turnedOn { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.tidier.run() } }
        updateCommandTab()
        updateStatusItem()
    }

    /// Runs twice a second:
    /// - starts ⌘Tab once Accessibility is granted, and hands ⌘Tab back to macOS if it's revoked;
    /// - hands ⌘Tab back to macOS while Secure Input is on (password fields), when Juggle can't see keys.
    private func maintain() {
        // Permission/login status checks cost IPC; only poll while someone is looking at them.
        if mainWindow.isVisible { model.refresh() }
        if (model.replaceCommandTab && AX.isTrusted) != tap.isRunning { updateCommandTab() }
        let secure = tap.isRunning && IsSecureEventInputEnabled()
        if secure != model.secureInputActive { model.secureInputActive = secure }
        guard tap.isRunning else { return }
        setSystemSwitcher(enabled: secure)
    }

    private func setSystemSwitcher(enabled: Bool) {
        guard enabled != systemSwitcherEnabled else { return }
        SystemSwitcher.setEnabled(enabled)
        systemSwitcherEnabled = enabled
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !benchMode else { return }
        tap.stop()
        SystemSwitcher.setEnabled(true)
    }

    /// Never leave the system ⌘Tab disabled: restore it on Ctrl-C / kill, and (best effort) on crashes.
    private func installSignalHandlers() {
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP] {
            signal(sig) { s in
                SystemSwitcher.setEnabled(true)
                signal(s, SIG_DFL)
                raise(s)
            }
        }
        for sig in [SIGINT, SIGTERM, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler {
                SystemSwitcher.setEnabled(true)
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
    }

    private func updateCommandTab() {
        if model.replaceCommandTab, AX.isTrusted, tap.start() {
            setSystemSwitcher(enabled: false)
        } else {
            tap.stop()
            setSystemSwitcher(enabled: true)
        }
        if model.switcherRunning != tap.isRunning { model.switcherRunning = tap.isRunning }
    }

    // MARK: Menu bar icon

    private func updateStatusItem() {
        if model.showMenuBarIcon {
            if statusItem == nil { installStatusItem() }
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Juggle")
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Juggle…", action: #selector(openMainWindow), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        searchItem = add(menu, "Search Windows", #selector(showSwitcher))
        menu.addItem(.separator())
        cmdTabItem = add(menu, "Replace ⌘Tab and ⌘`", #selector(toggleCommandTab))
        previewsItem = add(menu, "Show Window Previews", #selector(togglePreviews))
        previewsItem?.isHidden = !PreviewProvider.isSupported
        snappingItem = add(menu, "Window Snapping", #selector(toggleSnapping))
        autoHideItem = add(menu, "Auto-Hide Unused Apps", #selector(toggleAutoHide))
        tidyItem = add(menu, "Tidy Up Windows", #selector(tidyNow))
        launchAtLoginItem = add(menu, "Launch at Login", #selector(toggleLaunchAtLogin))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Juggle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// App menu (visible while the Juggle window is open) plus an Edit menu so ⌘C/⌘V/⌘A work in text fields.
    private func installMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let app = NSMenu(title: "Juggle")
        app.addItem(withTitle: "About Juggle", action: #selector(openAbout), keyEquivalent: "").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Settings…", action: #selector(openMainWindow), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Juggle", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Juggle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowItem.submenu = window
        main.addItem(windowItem)
        NSApp.windowsMenu = window

        NSApp.mainMenu = main
    }

    // MARK: Actions

    @objc private func openMainWindow() { mainWindow.show() }
    @objc private func openAbout() { mainWindow.show(.about) }
    @objc private func showSwitcher() { switcher.showSearch() }

    @objc private func toggleCommandTab() {
        model.replaceCommandTab.toggle()
        if model.replaceCommandTab && !AX.isTrusted { mainWindow.show(.permissions) }
    }

    @objc private func togglePreviews() {
        model.showPreviews.toggle()
        if model.showPreviews && !PreviewProvider.hasPermission { model.requestScreenRecording() }
    }

    @objc private func toggleSnapping() { model.windowSnapping.toggle() }
    @objc private func toggleAutoHide() { model.autoHide.toggle() }
    @objc private func tidyNow() { tidyUp() }

    /// Keep only the few most recently used apps visible; hide the rest.
    private func tidyUp() {
        if !AX.isTrusted { return mainWindow.show(.permissions) }
        tidier.tidy(keep: model.tidyKeep)
    }

    @objc private func toggleLaunchAtLogin() { model.setLaunchAtLogin(!model.launchAtLogin) }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        model.refresh()
        model.refreshLoginItem()
        cmdTabItem?.state = model.replaceCommandTab ? .on : .off
        previewsItem?.state = model.showPreviews ? .on : .off
        snappingItem?.state = model.windowSnapping ? .on : .off
        autoHideItem?.state = model.autoHide ? .on : .off
        tidyItem?.title = ShortcutStore.tidy.map { "Tidy Up Windows  (\($0.display))" } ?? "Tidy Up Windows"
        let login = model.loginItemStatus
        launchAtLoginItem?.state = login == .enabled ? .on : (login == .requiresApproval ? .mixed : .off)
        searchItem?.title = ShortcutStore.search.map { "Search Windows  (\($0.display))" } ?? "Search Windows"
    }
}
