import AppKit
import Carbon.HIToolbox

/// A global key combination: a virtual key code plus Carbon modifier flags.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    init(_ keyCode: Int, _ modifiers: Int) {
        self.keyCode = UInt32(keyCode)
        self.modifiers = UInt32(modifiers)
    }

    init?(event: NSEvent) {
        let f = event.modifierFlags
        var m = 0
        if f.contains(.control) { m |= controlKey }
        if f.contains(.option) { m |= optionKey }
        if f.contains(.shift) { m |= shiftKey }
        if f.contains(.command) { m |= cmdKey }
        // Require a real modifier (Shift alone would steal ordinary typing).
        guard m & ~shiftKey != 0 else { return nil }
        self.init(Int(event.keyCode), m)
    }

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(Int(keyCode))
    }

    static func keyName(_ code: Int) -> String {
        let special: [Int: String] = [
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_Tab: "⇥", kVK_Space: "Space", kVK_Escape: "Esc", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let name = special[code] { return name }
        return translate(code)?.uppercased() ?? "#\(code)"
    }

    /// The character a key produces on the current keyboard layout (so AZERTY etc. show correctly).
    private static func translate(_ code: Int) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}

/// User overrides for global shortcuts, keyed by an id ("search" or a snap action's raw value).
/// A stored `nil` (encoded as an empty entry) means the user cleared the shortcut.
enum ShortcutStore {
    private static let key = "shortcuts"
    /// Swappable for tests.
    static var defaults = UserDefaults.standard
    static let didChange = Notification.Name("JuggleShortcutsDidChange")

    private static var all: [String: Data] {
        get { defaults.dictionary(forKey: key) as? [String: Data] ?? [:] }
        set { defaults.set(newValue, forKey: key) }
    }

    static func shortcut(for id: String, default def: Shortcut?) -> Shortcut? {
        guard let data = all[id] else { return def }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(Shortcut.self, from: data)) ?? def
    }

    static func set(_ shortcut: Shortcut?, for id: String) {
        var dict = all
        dict[id] = shortcut.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        all = dict
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func reset(_ id: String) {
        var dict = all
        dict[id] = nil
        all = dict
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func resetAll() {
        all = [:]
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static var searchDefault: Shortcut { Shortcut(kVK_ANSI_S, optionKey) }
    static var search: Shortcut? { shortcut(for: "search", default: searchDefault) }

    static var tidyDefault: Shortcut { Shortcut(kVK_ANSI_M, controlKey | optionKey) }
    static var tidy: Shortcut? { shortcut(for: "tidy", default: tidyDefault) }
}
