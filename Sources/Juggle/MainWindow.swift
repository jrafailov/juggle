import AppKit
import ServiceManagement
import SwiftUI

// MARK: Window controller

/// The Juggle app window. While it's open Juggle behaves like a normal app (Dock icon, menu bar);
/// when it closes Juggle goes back to living in the menu bar.
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let model: AppModel
    private let navigation = Navigation()

    init(model: AppModel) {
        self.model = model
    }

    var isVisible: Bool { window?.isVisible ?? false }

    func show(_ page: Page? = nil) {
        if let page { navigation.page = page }
        if window == nil {
            let root = MainView().environmentObject(model).environmentObject(navigation)
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 580),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Juggle"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentMinSize = NSSize(width: 720, height: 480)
            w.contentView = NSHostingView(rootView: root)
            w.delegate = self
            w.setFrameAutosaveName("JuggleMainWindow")
            if !w.setFrameUsingName("JuggleMainWindow") { w.center() }
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    #if DEBUG
    var debugWindow: NSWindow? { window }

    /// Dev aid: renders every page to PNGs in `dir` (run the debug binary with `--snapshot <dir>`).
    func snapshotPages(to dir: String, done: @escaping () -> Void) {
        var pages = Page.allCases
        func next() {
            guard let page = pages.first, let view = window?.contentView else { return done() }
            pages.removeFirst()
            navigation.page = page
            // Inactive windows draw greyed-out controls, so make sure we're in front.
            NSApp.activate(ignoringOtherApps: true)
            view.window?.makeKeyAndOrderFront(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                // CGWindowListCreateImage is hidden from Swift in newer SDKs; an app may always capture its own windows.
                typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
                if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
                   let wid = view.window?.windowNumber,
                   let image = unsafeBitCast(sym, to: Capture.self)(.null, 1 << 3, UInt32(wid), 1 << 0)?.takeRetainedValue() {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: "\(dir)/\(page.rawValue).png"))
                }
                next()
            }
        }
        show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { next() }
    }
    #endif

    func windowWillClose(_ notification: Notification) {
        model.isRecordingShortcut = false
        // Back to a menu bar app; hiding hands focus to the previous app.
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
            NSApp.hide(nil)
        }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case welcome, switcher, snapping, tidy, general, permissions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .welcome: return "Welcome"
        case .switcher: return "Switcher"
        case .snapping: return "Window Snapping"
        case .tidy: return "Tidy"
        case .general: return "General"
        case .permissions: return "Permissions"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .welcome: return "hand.wave"
        case .switcher: return "rectangle.stack"
        case .snapping: return "rectangle.split.2x1"
        case .tidy: return "eye.slash"
        case .general: return "gearshape"
        case .permissions: return "lock.shield"
        case .about: return "info.circle"
        }
    }
}

final class Navigation: ObservableObject {
    @Published var page: Page? = .welcome
}

// MARK: Root

struct MainView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigation

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $nav.page) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .safeAreaInset(edge: .bottom) { StatusFooter().padding(12) }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 240)
        } detail: {
            Group {
                switch nav.page ?? .welcome {
                case .welcome: WelcomePage()
                case .switcher: SwitcherPage()
                case .snapping: SnappingPage()
                case .tidy: TidyPage()
                case .general: GeneralPage()
                case .permissions: PermissionsPage()
                case .about: AboutPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// One-line health summary at the bottom of the sidebar.
struct StatusFooter: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let (color, text): (Color, String) = {
            if !model.accessibilityGranted { return (.orange, "Needs Accessibility") }
            if model.secureInputActive { return (.yellow, "Paused for password entry") }
            if model.switcherRunning || model.windowSnapping { return (.green, "Juggle is running") }
            return (.secondary, "Everything is off")
        }()
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
    }
}

// MARK: Shared pieces

struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.largeTitle.weight(.semibold)).foregroundStyle(.primary)
            Text(subtitle).font(.body.weight(.regular)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textCase(nil)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }
}

struct StatusBadge: View {
    let ok: Bool
    let okText: String
    let badText: String

    var body: some View {
        Label(ok ? okText : badText, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
            .foregroundStyle(ok ? .green : .orange)
            .font(.callout.weight(.medium))
    }
}

/// Small key caps like ⌘ Tab.
struct Keys: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(.callout, design: .rounded).weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.primary.opacity(0.15)))
    }
}

struct KeyRow: View {
    let keys: String
    let action: String

    var body: some View {
        LabeledContent { Keys(text: keys) } label: { Text(action) }
    }
}

// MARK: Welcome

struct WelcomePage: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigation
    @State private var askedScreenRecording = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                    Text("Welcome to Juggle").font(.largeTitle.weight(.semibold))
                    Text("A better ⌘Tab that switches between windows, not just apps, plus window search and keyboard window snapping. Free and open source.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 480)
                }
                .padding(.top, 12)

                HStack(alignment: .top, spacing: 12) {
                    FeatureCard(symbol: "rectangle.stack", title: "Every window, one ⌘Tab",
                                text: "Hold ⌘ and press Tab to see every open window on every Space, most recent first. Type to filter.")
                    FeatureCard(symbol: "magnifyingglass", title: "Search with ⌥S",
                                text: "Find any window by app name or title and jump straight to it.")
                    FeatureCard(symbol: "rectangle.split.2x1", title: "Snap with ⌃⌥",
                                text: "⌃⌥← and ⌃⌥→ for halves, ⌃⌥↩ to maximize, and more. Same keys as Rectangle.")
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text("Set up").font(.title3.weight(.semibold)).padding(.bottom, 10)
                    SetupStep(done: model.accessibilityGranted, title: "Allow Accessibility",
                              detail: "Required. Lets Juggle see your windows, switch to them and move them. Turn on Juggle in the list that opens.",
                              button: "Open Settings") { model.requestAccessibility() }
                    Divider().padding(.vertical, 10)
                    SetupStep(done: model.screenRecordingGranted, title: "Allow Screen Recording (optional)",
                              detail: "Only for live window previews in the switcher. Nothing is ever recorded, saved or sent anywhere.",
                              button: "Open Settings") {
                        askedScreenRecording = true
                        model.requestScreenRecording()
                    }
                    if askedScreenRecording && !model.screenRecordingGranted {
                        HStack {
                            Spacer()
                            Text("Already turned it on? macOS needs Juggle to restart first.").font(.callout).foregroundStyle(.secondary)
                            Button("Relaunch Juggle") { model.relaunch() }
                        }
                        .padding(.top, 6)
                    }
                    Divider().padding(.vertical, 10)
                    SetupStep(done: model.launchAtLogin, title: "Start Juggle when you log in",
                              detail: "Recommended, so ⌘Tab always works.",
                              button: "Turn On") { model.setLaunchAtLogin(true) }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))

                HStack {
                    Image(systemName: "keyboard")
                    Text("Try it now: hold **⌘** and tap **Tab**. Let go of ⌘ to switch.")
                }
                .foregroundStyle(.secondary)

                Button(model.accessibilityGranted ? "Done" : "Skip for Now") {
                    model.onboarded = true
                    nav.page = .switcher
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
            }
            .padding(28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }
}

struct FeatureCard: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.accentColor)
            Text(title).font(.headline)
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }
}

struct SetupStep: View {
    let done: Bool
    let title: String
    let detail: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(done ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if done {
                Text("Done").foregroundStyle(.secondary)
            } else {
                Button(button, action: action)
            }
        }
    }
}

// MARK: Switcher

struct SwitcherPage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Replace ⌘Tab and ⌘` with Juggle", isOn: $model.replaceCommandTab)
                LabeledContent("Status") { switcherStatus }
                if PreviewProvider.isSupported {
                    Toggle("Show a preview of the selected window", isOn: $model.showPreviews)
                    if model.showPreviews && !model.screenRecordingGranted {
                        HStack {
                            Text("Previews need Screen Recording permission.").foregroundStyle(.secondary)
                            Spacer()
                            Button("Allow…") { model.requestScreenRecording() }
                        }
                    }
                }
            } header: {
                PageHeader(title: "Switcher",
                           subtitle: "Juggle's ⌘Tab lists every window on every Space, most recently used first, including apps with no open windows.")
                    .padding(.horizontal, -20)
                    .padding(.bottom, 8)
            }

            Section("While holding ⌘") {
                KeyRow(keys: "⌘ Tab", action: "Open the switcher, then move to the next window")
                KeyRow(keys: "⌘ ⇧ Tab  or  ⌘ `", action: "Move to the previous window")
                KeyRow(keys: "Type letters", action: "Filter the list by app or window name")
                KeyRow(keys: "↑ ↓", action: "Move the selection")
                KeyRow(keys: "Let go of ⌘  or  ↩", action: "Switch to the selected window")
                KeyRow(keys: "esc", action: "Cancel")
            }

            Section("Other shortcuts") {
                KeyRow(keys: "⌘ `", action: "Cycle through the current app's windows (⌘⇧` goes back)")
                LabeledContent("Search all windows") {
                    ShortcutRecorder(id: "search", defaultShortcut: ShortcutStore.searchDefault)
                }
            }

            Section("In search") {
                KeyRow(keys: "↑ ↓  or  ⌃N ⌃P", action: "Move the selection")
                KeyRow(keys: "↩", action: "Switch to the window")
                KeyRow(keys: "⌘1 – ⌘9", action: "Switch to that row")
                KeyRow(keys: "⌘W", action: "Close the selected window")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var switcherStatus: some View {
        if !model.replaceCommandTab {
            Text("Off. macOS's own ⌘Tab is in use.").foregroundStyle(.secondary)
        } else if !model.accessibilityGranted {
            HStack {
                StatusBadge(ok: false, okText: "", badText: "Needs Accessibility")
                Button("Allow…") { model.requestAccessibility() }
            }
        } else if model.secureInputActive {
            Text("Paused while a password field is focused").foregroundStyle(.secondary)
        } else {
            StatusBadge(ok: model.switcherRunning, okText: "Active", badText: "Starting…")
        }
    }
}

// MARK: Snapping

struct SnappingPage: View {
    @EnvironmentObject var model: AppModel
    @State private var rectangleRunning = false
    @State private var systemTilingOn = false

    private let groups: [(String, [Snapper.Action])] = [
        ("Halves", [.leftHalf, .rightHalf, .topHalf, .bottomHalf]),
        ("Quarters", [.topLeft, .topRight, .bottomLeft, .bottomRight]),
        ("Thirds", [.firstThird, .centerThird, .lastThird, .firstTwoThirds, .lastTwoThirds]),
        ("Size and position", [.maximize, .center, .larger, .smaller, .restore]),
        ("Displays", [.nextDisplay, .previousDisplay]),
    ]

    var body: some View {
        Form {
            Section {
                Toggle("Snap windows with keyboard shortcuts", isOn: $model.windowSnapping)
                if rectangleRunning && model.windowSnapping {
                    Label("Rectangle is running and uses the same shortcuts. Quit it, or turn snapping off here.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                if !model.accessibilityGranted {
                    HStack {
                        StatusBadge(ok: false, okText: "", badText: "Needs Accessibility to move windows")
                        Spacer()
                        Button("Allow…") { model.requestAccessibility() }
                    }
                }
            } header: {
                PageHeader(title: "Window Snapping",
                           subtitle: "Move and resize the front window from the keyboard. Press a half again to send the window to the next display. Click a shortcut to change it.")
                    .padding(.horizontal, -20)
                    .padding(.bottom, 8)
            }

            Section {
                Toggle("Snap windows by dragging them to a screen edge", isOn: $model.dragSnapping)
                if systemTilingOn && model.dragSnapping {
                    Label("macOS is also tiling windows at screen edges. Turn off \u{201C}Drag windows to screen edges to tile\u{201D} in System Settings, Desktop & Dock, or you'll get both.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("A preview box shows where the window will land. Sides give halves, the top maximizes, and corners give quarters.")
                    .foregroundStyle(.secondary)
            }

            ForEach(groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1) { action in
                        LabeledContent {
                            ShortcutRecorder(id: action.rawValue, defaultShortcut: action.defaultShortcut)
                        } label: {
                            HStack(spacing: 10) {
                                SnapDiagram(action: action)
                                Text(action.title)
                            }
                        }
                    }
                }
                .disabled(!model.windowSnapping)
            }

            Section {
                HStack {
                    Spacer()
                    Button("Reset All Shortcuts") { ShortcutStore.resetAll() }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            rectangleRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.knollsoft.Rectangle").isEmpty
            // macOS 15 added its own edge tiling, on unless the user turned it off.
            if #available(macOS 15, *) {
                systemTilingOn = UserDefaults(suiteName: "com.apple.WindowManager")?
                    .object(forKey: "EnableTilingByEdgeDrag") as? Bool ?? true
            }
        }
    }
}

/// A tiny screen showing where an action puts the window.
struct SnapDiagram: View {
    let action: Snapper.Action

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.6), lineWidth: 1)
            if let r = action.unitRect {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor)
                    .frame(width: max(2, r.width * 28 - 2), height: max(2, r.height * 18 - 2))
                    .offset(x: r.minX * 28 + 1, y: r.minY * 18 + 1)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 18)
            }
        }
        .frame(width: 28, height: 18)
    }

    private var symbol: String {
        switch action {
        case .larger: return "plus"
        case .smaller: return "minus"
        case .restore: return "arrow.uturn.backward"
        case .nextDisplay: return "arrow.right"
        default: return "arrow.left"
        }
    }
}

/// Click to record a new global shortcut. Esc cancels, Delete clears.
struct ShortcutRecorder: View {
    @EnvironmentObject var model: AppModel
    let id: String
    let defaultShortcut: Shortcut
    @State private var recording = false
    @State private var monitor: Any?
    @State private var version = 0

    var body: some View {
        let current = ShortcutStore.shortcut(for: id, default: defaultShortcut)
        HStack(spacing: 6) {
            Button {
                recording ? stop() : start()
            } label: {
                Text(recording ? "Type a shortcut…" : (current?.display ?? "None"))
                    .font(.system(.callout, design: .rounded).weight(.medium))
                    .frame(minWidth: 90)
                    .foregroundStyle(recording ? Color.accentColor : (current == nil ? .secondary : .primary))
            }
            if current != defaultShortcut {
                Button {
                    ShortcutStore.reset(id)
                    version += 1
                } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.borderless)
                .help("Reset to \(defaultShortcut.display)")
            }
        }
        .id(version)
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        model.isRecordingShortcut = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let plain = event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
            if plain && event.keyCode == 53 { // Esc
                stop()
            } else if plain && (event.keyCode == 51 || event.keyCode == 117) { // Delete clears
                ShortcutStore.set(nil, for: id)
                stop()
            } else if let shortcut = Shortcut(event: event) {
                ShortcutStore.set(shortcut, for: id)
                stop()
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            model.isRecordingShortcut = false
        }
        version += 1
    }
}

// MARK: Tidy

struct TidyPage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Hide apps I'm not using", isOn: $model.autoHide)
                if !model.accessibilityGranted {
                    HStack {
                        StatusBadge(ok: false, okText: "", badText: "Needs Accessibility to tidy up")
                        Spacer()
                        Button("Allow…") { model.requestAccessibility() }
                    }
                }
            } header: {
                PageHeader(title: "Tidy",
                           subtitle: "Keeps your screen clear by hiding apps you haven't touched, just like ⌘H. Nothing piles up in the Dock, and they're one ⌘Tab away. Time only counts while you're using the Mac, and the app you're in is never hidden.")
                    .padding(.horizontal, -20)
                    .padding(.bottom, 8)
            }

            Section {
                Picker("Hide after", selection: $model.hideAfterMinutes) {
                    ForEach([5, 10, 15, 30, 60, 120], id: \.self) { m in
                        Text(m < 60 ? "\(m) minutes unused" : "\(m / 60) hour\(m == 60 ? "" : "s") unused").tag(m)
                    }
                    Text("Never (cap only)").tag(0)
                }
                Picker("Keep at most", selection: $model.maxVisibleApps) {
                    ForEach([2, 3, 4, 5, 6, 8, 10], id: \.self) { n in
                        Text("\(n) apps visible").tag(n)
                    }
                    Text("No limit").tag(0)
                }
            } footer: {
                Text("An app is hidden when either rule applies. Checks run every minute while you're using the Mac. Apps with a full-screen window are left alone.")
                    .foregroundStyle(.secondary)
            }
            .disabled(!model.autoHide)

            Section {
                LabeledContent("Tidy up now") {
                    ShortcutRecorder(id: "tidy", defaultShortcut: ShortcutStore.tidyDefault)
                }
                Picker("Keep visible", selection: $model.tidyKeep) {
                    ForEach(1...8, id: \.self) { n in
                        Text(n == 1 ? "Only the app I'm in" : "My \(n) most recent apps").tag(n)
                    }
                }
                HStack {
                    Text(model.tidyStatus.isEmpty ? "No checks yet." : model.tidyStatus)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Tidy Up Now") { model.tidyNow?() }
                        .disabled(!model.accessibilityGranted)
                }
            } header: {
                Text("Tidy up on demand")
            } footer: {
                Text("Press the shortcut any time to hide everything except the apps you used most recently. Works even with automatic hiding off.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: General

struct GeneralPage: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigation

    var body: some View {
        Form {
            Section {
                Toggle("Start Juggle when you log in", isOn: Binding(get: { model.launchAtLogin },
                                                                   set: { model.setLaunchAtLogin($0) }))
                if model.loginItemStatus == .requiresApproval {
                    HStack {
                        Text("Approve Juggle in Login Items to finish.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                Toggle("Show Juggle in the menu bar", isOn: $model.showMenuBarIcon)
                if !model.showMenuBarIcon {
                    Text("To get back here, open Juggle again from Spotlight or your Applications folder.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } header: {
                PageHeader(title: "General", subtitle: "Juggle runs in the background. This window is only for settings.")
                    .padding(.horizontal, -20)
                    .padding(.bottom, 8)
            }

            Section {
                HStack {
                    Button("Show Welcome Screen") { nav.page = .welcome }
                    Spacer()
                    Button("Quit Juggle") { NSApp.terminate(nil) }
                }
            } footer: {
                Text("Quitting Juggle gives ⌘Tab back to macOS right away.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Permissions

struct PermissionsPage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            Section {
                PermissionRow(granted: model.accessibilityGranted, title: "Accessibility", required: true,
                              detail: "Lets Juggle list your windows, switch to them, move them and listen for ⌘Tab.") {
                    model.requestAccessibility()
                }
                PermissionRow(granted: model.screenRecordingGranted, title: "Screen Recording", required: false,
                              detail: "Only used to draw window previews in the switcher. Previews stay in memory and are never saved.") {
                    model.requestScreenRecording()
                }
                if !model.screenRecordingGranted {
                    HStack {
                        Text("Turned it on already? Juggle has to restart before macOS lets it see windows.")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Relaunch Juggle") { model.relaunch() }
                    }
                }
            } header: {
                PageHeader(title: "Permissions", subtitle: "What Juggle asks for, and why.")
                    .padding(.horizontal, -20)
                    .padding(.bottom, 8)
            }

            Section("Privacy") {
                Label("Juggle never connects to the internet.", systemImage: "network.slash")
                Label("Juggle doesn't collect, store or send any data.", systemImage: "hand.raised")
                Label("The code is open source, so you can check for yourself.", systemImage: "chevron.left.forwardslash.chevron.right")
            }
        }
        .formStyle(.grouped)
    }
}

struct PermissionRow: View {
    let granted: Bool
    let title: String
    let required: Bool
    let detail: String
    let request: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title2)
                .foregroundStyle(granted ? Color.green : (required ? Color.orange : Color.secondary))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.headline)
                    Text(required ? "Required" : "Optional")
                        .font(.caption)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(granted ? "Open Settings" : "Allow…", action: request)
        }
        .padding(.vertical, 4)
    }
}

// MARK: About

struct AboutPage: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 112, height: 112)
                Text("Juggle").font(.largeTitle.weight(.semibold))
                Text("Version \(model.version)").foregroundStyle(.secondary)
                Text("A free, open-source window switcher, snapper and tidier for macOS.")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)

                VStack(alignment: .leading, spacing: 10) {
                    Text("How it works").font(.headline)
                    AboutLine(symbol: "keyboard",
                              text: "While Juggle runs it takes over ⌘Tab and ⌘` from macOS. Quit it and macOS's own switcher comes right back.")
                    AboutLine(symbol: "lock",
                              text: "When you type in a password field, macOS hides keystrokes from all apps, so Juggle hands ⌘Tab back until you're done.")
                    AboutLine(symbol: "square.stack.3d.up",
                              text: "Windows on other Spaces and minimized windows are included, and apps with no windows show up at the end.")
                }
                .padding(16)
                .frame(maxWidth: 520, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))

                Text("Inspired by Contexts and Rectangle. Juggle is an independent project, not affiliated with either. MIT License.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }
            .padding(32)
            .frame(maxWidth: .infinity)
        }
    }
}

struct AboutLine: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(Color.accentColor)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
