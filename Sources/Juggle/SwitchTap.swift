import AppKit
import Carbon.HIToolbox

/// Keyboard event tap for hold-⌘ switching:
/// ⌘Tab / ⌘⇧Tab and ⌘` / ⌘⇧` start or step a switcher; releasing ⌘ commits.
/// While a switcher is active every key press is swallowed (typing filters the list).
/// Needs Accessibility permission.
final class SwitchTap {
    enum Action: Equatable {
        case tab(shift: Bool)
        case grave(shift: Bool)
        case move(Int)
        case type(Character)
        case deleteBackward
        case commit
        case cancel
    }

    var handler: ((Action) -> Void)?

    // The tap runs on its own thread so key handling never waits on the main thread
    // (which can be busy querying a slow app). State shared with main is lock-protected.
    private let lock = NSLock()
    private var _active = false
    private var _tap: CFMachPort?

    /// True between the first ⌘Tab/⌘` and ⌘ release / Esc / Enter.
    var active: Bool {
        get { lock.withLock { _active } }
        set { lock.withLock { _active = newValue } }
    }
    private var tap: CFMachPort? {
        get { lock.withLock { _tap } }
        set { lock.withLock { _tap = newValue } }
    }

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        if tap != nil { return true }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<SwitchTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        tap = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun() // returns once the port is invalidated in stop()
        }
        thread.name = "Juggle.SwitchTap"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        active = false
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // We may have missed the ⌘ release while disabled.
            if active && !CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand) {
                active = false
                send(.commit)
            }
            return pass

        case .flagsChanged:
            if active && !event.flags.contains(.maskCommand) {
                active = false
                send(.commit)
            }
            return pass

        case .keyDown:
            let decision = Self.decide(key: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                                       flags: event.flags, active: active,
                                       character: { Self.character(of: event) })
            if decision.active != active { active = decision.active }
            if let action = decision.action { send(action) }
            return decision.swallow ? nil : pass

        default:
            return pass
        }
    }

    struct Decision: Equatable {
        var active: Bool
        var action: Action?
        var swallow: Bool
    }

    /// What a key press does, given whether a switcher is already open. Pure, for testing.
    /// `character` is only evaluated for keys that might type into the filter.
    static func decide(key: Int, flags: CGEventFlags, active: Bool, character: () -> Character?) -> Decision {
        let commandOnly = flags.contains(.maskCommand)
            && !flags.contains(.maskControl) && !flags.contains(.maskAlternate)
        let shift = flags.contains(.maskShift)
        if commandOnly && (key == kVK_Tab || key == kVK_ANSI_Grave) {
            return Decision(active: true, action: key == kVK_Tab ? .tab(shift: shift) : .grave(shift: shift), swallow: true)
        }
        guard active else { return Decision(active: false, action: nil, swallow: false) }
        switch key {
        case kVK_Escape: return Decision(active: false, action: .cancel, swallow: true)
        case kVK_Return, kVK_ANSI_KeypadEnter: return Decision(active: false, action: .commit, swallow: true)
        case kVK_UpArrow, kVK_LeftArrow: return Decision(active: true, action: .move(-1), swallow: true)
        case kVK_DownArrow, kVK_RightArrow: return Decision(active: true, action: .move(1), swallow: true)
        case kVK_Delete, kVK_ForwardDelete: return Decision(active: true, action: .deleteBackward, swallow: true)
        default:
            if let ch = character(), ch.isLetter || ch.isNumber || ch.isPunctuation || ch.isSymbol || ch == " " {
                return Decision(active: true, action: .type(ch), swallow: true)
            }
            return Decision(active: true, action: nil, swallow: true)
        }
    }

    /// Thread-safe (unlike NSEvent): the typed character, lowercased.
    private static func character(of event: CGEvent) -> Character? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        guard length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length).lowercased().first
    }

    private func send(_ action: Action) {
        let h = handler
        DispatchQueue.main.async { h?(action) }
    }
}
