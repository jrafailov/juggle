import AppKit

final class SwitcherPanel: NSPanel {
    var keyEquivalentHandler: ((NSEvent) -> Bool)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
                   styleMask: [.borderless, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .modalPanel
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        hidesOnDeactivate = false
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        keyEquivalentHandler?(event) == true || super.performKeyEquivalent(with: event)
    }
}

/// Full-width rounded highlight in the system accent color.
final class SwitcherRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 6, yRadius: 6).fill()
    }

    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

/// Row layout:  [hint]  [app name, right-aligned]  [icon]  [window title]
final class WindowCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("WindowCell")
    static let font = NSFont.systemFont(ofSize: 15)
    static let hintWidth: CGFloat = 18
    static let iconSize: CGFloat = 20
    static let leading: CGFloat = 14
    static let gap: CGFloat = 10
    static let trailing: CGFloat = 16

    let hint = NSTextField(labelWithString: "")
    let app = NSTextField(labelWithString: "")
    let icon = NSImageView()
    let title = NSTextField(labelWithString: "")
    private var appWidth: NSLayoutConstraint!
    private var dimmed = false

    init() {
        super.init(frame: .zero)
        identifier = WindowCell.id
        for v in [hint, app, icon, title] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        for label in [hint, app, title] {
            label.font = Self.font
            label.lineBreakMode = .byTruncatingTail
            label.cell?.truncatesLastVisibleLine = true
        }
        app.alignment = .right
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        appWidth = app.widthAnchor.constraint(equalToConstant: 80)
        NSLayoutConstraint.activate([
            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.leading),
            hint.widthAnchor.constraint(equalToConstant: Self.hintWidth),
            hint.centerYAnchor.constraint(equalTo: centerYAnchor),
            app.leadingAnchor.constraint(equalTo: hint.trailingAnchor, constant: 8),
            appWidth,
            app.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.leadingAnchor.constraint(equalTo: app.trailingAnchor, constant: Self.gap),
            icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
            icon.heightAnchor.constraint(equalToConstant: Self.iconSize),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: Self.gap),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.trailing),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func configure(_ item: WindowItem, appColumnWidth: CGFloat) {
        hint.stringValue = item.hint.map(String.init) ?? ""
        app.stringValue = item.appName
        icon.image = item.icon
        title.stringValue = item.displayTitle
        appWidth.constant = appColumnWidth
        dimmed = item.isMinimized || item.app.isHidden
        applyColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    private func applyColors() {
        let selected = backgroundStyle == .emphasized
        let primary: NSColor = selected ? .white : (dimmed ? .secondaryLabelColor : .labelColor)
        app.textColor = primary
        title.textColor = primary
        hint.textColor = selected ? .white : .tertiaryLabelColor
    }

    /// Fixed horizontal space used by everything except the app-name and title columns.
    static var chromeWidth: CGFloat { leading + hintWidth + 8 + gap + iconSize + gap + trailing }
}
