import AppKit

final class SwitcherController: NSObject, NSWindowDelegate, NSTextFieldDelegate,
                                NSTableViewDataSource, NSTableViewDelegate {
    enum Mode {
        case search      // ⌥S: search field, panel takes keyboard focus
        case allWindows  // hold ⌘, Tab
        case appWindows  // hold ⌘, ` (current app only)
    }

    private let store: WindowStore
    private let panel = SwitcherPanel()
    private let field = NSTextField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let divider = NSBox()
    private var fieldHeight: NSLayoutConstraint!
    private let previews = PreviewProvider()
    private let previewPane = PreviewPane()
    private var previewWidthConstraint: NSLayoutConstraint!

    /// Set from the menu bar toggle.
    var previewsEnabled = true
    private var showPreview: Bool { previewsEnabled && PreviewProvider.isSupported && PreviewProvider.hasPermission }
    private let previewWidth: CGFloat = 520
    private let previewMinHeight: CGFloat = 340

    private var mode: Mode = .search
    private var all: [WindowItem] = []
    private var shown: [WindowItem] = []
    private var previousApp: NSRunningApplication?
    /// True while a hold-⌘ switch is in progress (panel may not be visible yet).
    private var cycling = false
    private var pendingShow: DispatchWorkItem?
    /// Text typed while holding ⌘ (shown in the bar at the top, filters the list).
    private var cycleQuery = ""
    private var screen: NSScreen?
    private var panelTop: CGFloat = 0
    private var listWidth: CGFloat = 600
    private var appColumnWidth: CGFloat = 80

    private let rowHeight: CGFloat = 26
    private let searchHeight: CGFloat = 50
    private let listPadding: CGFloat = 6

    /// Called whenever the switcher is dismissed, so the key tap can reset.
    var onHide: (() -> Void)?

    init(store: WindowStore) {
        self.store = store
        super.init()
        buildUI()
    }

    // MARK: Search mode (⌥S)

    var isVisible: Bool { panel.isVisible }

    func toggleSearch() { panel.isVisible && mode == .search ? hide(restorePrevious: true) : showSearch() }

    func showSearch() {
        if panel.isVisible { panel.orderOut(nil) }
        cycling = false
        mode = .search
        load(store: { $0.snapshot(includeWindowless: true) })
        field.stringValue = ""
        field.placeholderString = AX.isTrusted
            ? "Search windows…"
            : "Juggle needs Accessibility access. Use the menu bar icon to grant it."
        applyFilter()
        select(shown.count > 1 ? 1 : 0)
        layoutPanel(reposition: true)
        WindowStore.activate(NSRunningApplication.current)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    // MARK: Hold-⌘ switching

    func handle(_ action: SwitchTap.Action) {
        switch action {
        case .tab(let shift):
            if cycling { move(shift ? -1 : 1) } else { beginCycle(.allWindows, backward: shift) }
        case .grave(let shift):
            if !cycling {
                beginCycle(.appWindows, backward: shift)
            } else if mode == .allWindows {
                move(shift ? 1 : -1)   // ⌘` steps back in the ⌘Tab switcher
            } else {
                move(shift ? -1 : 1)
            }
        case .move(let delta):
            if cycling { move(delta) }
        case .type(let ch):
            if cycling { updateCycleQuery(cycleQuery + String(ch)) }
        case .deleteBackward:
            if cycling && !cycleQuery.isEmpty { updateCycleQuery(String(cycleQuery.dropLast())) }
        case .commit:
            if cycling { activate(row: table.selectedRow) }
        case .cancel:
            hide(restorePrevious: false)
        }
    }

    /// The panel appears without taking focus, and only after a short delay, so a quick
    /// ⌘Tab flips to the previous window without flashing the panel.
    private func beginCycle(_ newMode: Mode, backward: Bool) {
        // Set state before ordering out: closing the search panel triggers windowDidResignKey.
        let searchPrevious = previousApp
        let wasSearching = mode == .search && panel.isVisible
        mode = newMode
        cycling = true
        if panel.isVisible { panel.orderOut(nil) }
        cycleQuery = ""
        field.stringValue = ""
        var front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        // Juggle itself is never in the list, so when it's frontmost (search panel or settings window)
        // the first row is already "the previous window".
        let fromJuggle = front == getpid()
        if fromJuggle { front = wasSearching ? searchPrevious?.processIdentifier : nil }
        if newMode == .appWindows {
            load(store: { $0.snapshot(onlyPID: front, includeWindowless: false) })
        } else {
            load(store: { $0.snapshot(includeWindowless: true) })
        }
        shown = all
        table.reloadData()
        let firstStep = fromJuggle && !wasSearching ? 0 : 1
        select(backward ? shown.count - 1 : max(0, min(firstStep, shown.count - 1)))
        prefetchPreviews()
        pendingShow?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.cycling, !self.panel.isVisible else { return }
            self.layoutPanel(reposition: true)
            self.panel.orderFrontRegardless()
        }
        pendingShow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// Typing while holding ⌘ filters the list; the panel shows right away with the text bar.
    private func updateCycleQuery(_ query: String) {
        cycleQuery = query
        field.stringValue = query
        applyFilter()
        if query.isEmpty {
            select(shown.count > 1 ? 1 : 0)
        } else {
            select(0)
        }
        if !panel.isVisible {
            pendingShow?.cancel()
            pendingShow = nil
            layoutPanel(reposition: true)
            panel.orderFrontRegardless()
        }
    }

    #if DEBUG
    /// Dev aid: shows the ⌘Tab panel filled with made-up windows and returns its window number.
    func showDemo(_ items: [WindowItem]) -> Int {
        mode = .allWindows
        cycling = true
        previewsEnabled = false
        cycleQuery = ""
        screen = NSScreen.main
        all = items
        shown = items
        measureColumns()
        table.reloadData()
        select(1)
        layoutPanel(reposition: true)
        panel.orderFrontRegardless()
        return panel.windowNumber
    }
    #endif

    // MARK: Shared

    private func load(store snapshot: (WindowStore) -> [WindowItem]) {
        previousApp = NSWorkspace.shared.frontmostApplication
        screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens.first
        all = AX.isTrusted ? snapshot(store) : []
        measureColumns()
    }

    func hide(restorePrevious: Bool) {
        cycling = false
        cycleQuery = ""
        pendingShow?.cancel()
        pendingShow = nil
        onHide?()
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        if restorePrevious, let prev = previousApp, prev.processIdentifier != getpid() {
            WindowStore.activate(prev)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        if mode == .search && !cycling { hide(restorePrevious: false) }
    }

    private func applyFilter() {
        let q = (mode == .search ? field.stringValue : cycleQuery).trimmingCharacters(in: .whitespaces)
        shown = Fuzzy.filter(all, query: q) { $0.searchText }
        table.reloadData()
        if panel.isVisible { layoutPanel(reposition: false) }
    }

    private func select(_ row: Int) {
        guard !shown.isEmpty else { return }
        let r = (row % shown.count + shown.count) % shown.count
        table.selectRowIndexes([r], byExtendingSelection: false)
        table.scrollRowToVisible(r)
    }

    private func move(_ delta: Int) { select(table.selectedRow + delta) }

    private func activate(row: Int) {
        guard shown.indices.contains(row) else { hide(restorePrevious: false); return }
        let item = shown[row]
        hide(restorePrevious: false)
        store.focus(item)
    }

    private func closeSelected() {
        let row = table.selectedRow
        guard shown.indices.contains(row) else { return }
        let item = shown[row]
        guard WindowStore.close(item) else { NSSound.beep(); return }
        all.removeAll { $0.mruKey == item.mruKey }
        applyFilter()
        select(min(row, shown.count - 1))
    }

    // MARK: Keyboard (search mode)

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)): move(1)
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)): move(-1)
        case #selector(NSResponder.insertNewline(_:)): activate(row: table.selectedRow)
        case #selector(NSResponder.cancelOperation(_:)): hide(restorePrevious: true)
        default: return false
        }
        return true
    }

    func controlTextDidChange(_ obj: Notification) {
        applyFilter()
        select(0)
    }

    private func handleKeyEquivalent(_ e: NSEvent) -> Bool {
        guard mode == .search,
              e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let ch = e.charactersIgnoringModifiers else { return false }
        if let n = Int(ch), (1...9).contains(n) {
            activate(row: n - 1)
            return true
        }
        if ch == "w" {
            closeSelected()
            return true
        }
        return false
    }

    @objc private func rowClicked() {
        if table.clickedRow >= 0 { activate(row: table.clickedRow) }
    }

    // MARK: Previews

    private var previewMaxSize: CGSize { CGSize(width: previewWidth - 32, height: 640) }

    func tableViewSelectionDidChange(_ notification: Notification) { updatePreview() }

    private func updatePreview() {
        guard showPreview else { return }
        let row = table.selectedRow
        guard shown.indices.contains(row) else { previewPane.showIcon(nil); return }
        let item = shown[row]
        guard let id = item.windowID, !item.isWindowless else { previewPane.showIcon(item.icon); return }
        if let cached = previews.cached(id) { previewPane.show(image: cached) } else { previewPane.showIcon(item.icon) }
        // Always refresh: the cached image may be stale.
        previews.capture(id, maxSize: previewMaxSize) { [weak self] image in
            guard let self, let image else { return }
            let current = self.table.selectedRow
            if self.shown.indices.contains(current), self.shown[current].windowID == id {
                self.previewPane.show(image: image)
            }
        }
    }

    /// Warm the cache for the next few rows so cycling feels instant.
    private func prefetchPreviews() {
        guard showPreview else { return }
        let start = max(table.selectedRow, 0)
        for row in start..<min(start + 4, shown.count) {
            guard let id = shown[row].windowID, row != table.selectedRow else { continue }
            previews.capture(id, maxSize: previewMaxSize) { _ in }
        }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { SwitcherRowView() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = (tableView.makeView(withIdentifier: WindowCell.id, owner: nil) as? WindowCell) ?? WindowCell()
        cell.configure(shown[row], appColumnWidth: appColumnWidth)
        return cell
    }

    // MARK: Layout

    /// Column and panel widths come from the full list, so the panel doesn't jump while filtering.
    private func measureColumns() {
        func width(_ s: String) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: WindowCell.font]).width) + 4
        }
        appColumnWidth = min(max(all.map { width($0.appName) }.max() ?? 60, 60), 240)
        let titleWidth = min(max(all.map { width($0.displayTitle) }.max() ?? 160, 160), 560)
        let maxWidth = (screen?.visibleFrame.width ?? 1200) * 0.8
        listWidth = min(max(WindowCell.chromeWidth + appColumnWidth + titleWidth, 460), maxWidth)
    }

    private func layoutPanel(reposition: Bool) {
        guard let vf = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let header = (mode == .search || !cycleQuery.isEmpty) ? searchHeight : 0
        let maxList = vf.height * 0.85 - header
        let listHeight = shown.isEmpty ? 0 : min(CGFloat(shown.count) * rowHeight + listPadding * 2, maxList)
        let preview = showPreview && !shown.isEmpty
        let height = header + (preview ? max(listHeight, previewMinHeight) : listHeight)
        let panelWidth = min(listWidth + (preview ? previewWidth : 0), vf.width * 0.92)
        previewWidthConstraint.constant = preview ? previewWidth : 0
        previewPane.isHidden = !preview
        // The top edge stays put after positioning, so the panel doesn't jump while filtering.
        if reposition {
            panelTop = mode == .search ? vf.maxY - vf.height * 0.2 : vf.midY + height / 2
        }
        let y = panelTop - height
        fieldHeight.constant = header
        field.isHidden = header == 0
        divider.isHidden = header == 0 || shown.isEmpty
        panel.setFrame(NSRect(x: vf.midX - panelWidth / 2, y: y, width: panelWidth, height: height), display: true)
        if table.selectedRow >= 0 { table.scrollRowToVisible(table.selectedRow) }
    }

    private func buildUI() {
        panel.delegate = self
        panel.keyEquivalentHandler = { [weak self] in self?.handleKeyEquivalent($0) ?? false }

        let bg = NSVisualEffectView()
        bg.material = .hudWindow
        bg.blendingMode = .behindWindow
        bg.state = .active
        bg.wantsLayer = true
        bg.layer?.cornerRadius = 12
        bg.layer?.masksToBounds = true
        panel.contentView = bg

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 20, weight: .light)
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false

        divider.boxType = .separator

        let col = NSTableColumn(identifier: .init("main"))
        col.resizingMask = .autoresizingMask
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = rowHeight
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.style = .plain
        table.selectionHighlightStyle = .regular
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)

        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: listPadding, left: 0, bottom: listPadding, right: 0)

        let fieldBox = NSView()
        for v in [fieldBox, divider, scroll, previewPane] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            bg.addSubview(v)
        }
        field.translatesAutoresizingMaskIntoConstraints = false
        fieldBox.addSubview(field)
        fieldHeight = fieldBox.heightAnchor.constraint(equalToConstant: searchHeight)
        previewWidthConstraint = previewPane.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            fieldBox.topAnchor.constraint(equalTo: bg.topAnchor),
            fieldBox.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            fieldBox.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            fieldHeight,
            field.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor, constant: 18),
            field.trailingAnchor.constraint(equalTo: fieldBox.trailingAnchor, constant: -18),
            field.centerYAnchor.constraint(equalTo: fieldBox.centerYAnchor),
            divider.bottomAnchor.constraint(equalTo: fieldBox.bottomAnchor),
            divider.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: fieldBox.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            previewPane.leadingAnchor.constraint(equalTo: scroll.trailingAnchor),
            previewPane.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            previewPane.topAnchor.constraint(equalTo: fieldBox.bottomAnchor),
            previewPane.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
            previewWidthConstraint,
        ])
    }
}
