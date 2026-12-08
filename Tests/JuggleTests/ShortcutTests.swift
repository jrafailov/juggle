import AppKit
import Carbon.HIToolbox
import Testing
@testable import Juggle

@Suite("Shortcuts", .serialized)
struct ShortcutTests {
    private func withTemporaryDefaults(_ body: () -> Void) {
        let name = "juggle-tests-\(UUID().uuidString)"
        let saved = ShortcutStore.defaults
        ShortcutStore.defaults = UserDefaults(suiteName: name)!
        body()
        ShortcutStore.defaults.removePersistentDomain(forName: name)
        ShortcutStore.defaults = saved
        // removePersistentDomain leaves an empty plist behind; delete it so test runs don't litter.
        let plist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/\(name).plist")
        try? FileManager.default.removeItem(at: plist)
    }

    @Test func displaysModifiersInMacOrder() {
        #expect(Shortcut(kVK_ANSI_S, optionKey).display == "⌥S")
        #expect(Shortcut(kVK_LeftArrow, cmdKey | shiftKey | optionKey | controlKey).display == "⌃⌥⇧⌘←")
        #expect(Shortcut(kVK_Delete, controlKey | optionKey).display == "⌃⌥⌫")
        #expect(Shortcut(kVK_F5, cmdKey).display == "⌘F5")
    }

    @Test func roundTripsThroughCodable() throws {
        let s = Shortcut(kVK_ANSI_K, controlKey | cmdKey)
        let decoded = try JSONDecoder().decode(Shortcut.self, from: JSONEncoder().encode(s))
        #expect(decoded == s)
    }

    @Test func recordingRequiresARealModifier() {
        func event(_ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                             context: nil, characters: "j", charactersIgnoringModifiers: "j", isARepeat: false,
                             keyCode: UInt16(kVK_ANSI_J))!
        }
        #expect(Shortcut(event: event([])) == nil)
        #expect(Shortcut(event: event(.shift)) == nil) // Shift alone would eat normal typing
        #expect(Shortcut(event: event([.control, .option])) == Shortcut(kVK_ANSI_J, controlKey | optionKey))
        #expect(Shortcut(event: event([.command, .shift])) == Shortcut(kVK_ANSI_J, cmdKey | shiftKey))
    }

    @Test func storeFallsBackToDefaults() {
        withTemporaryDefaults {
            #expect(ShortcutStore.search == ShortcutStore.searchDefault)
            #expect(Snapper.Action.leftHalf.shortcut == Snapper.Action.leftHalf.defaultShortcut)
        }
    }

    @Test func storeSavesClearsAndResets() {
        withTemporaryDefaults {
            let custom = Shortcut(kVK_Space, optionKey)
            ShortcutStore.set(custom, for: "search")
            #expect(ShortcutStore.search == custom)

            ShortcutStore.set(nil, for: "search") // cleared: no shortcut at all
            #expect(ShortcutStore.search == nil)

            ShortcutStore.reset("search")
            #expect(ShortcutStore.search == ShortcutStore.searchDefault)

            ShortcutStore.set(custom, for: Snapper.Action.maximize.rawValue)
            ShortcutStore.resetAll()
            #expect(Snapper.Action.maximize.shortcut == Snapper.Action.maximize.defaultShortcut)
        }
    }

    @Test func storePostsChangeNotifications() {
        withTemporaryDefaults {
            var count = 0
            let token = NotificationCenter.default.addObserver(forName: ShortcutStore.didChange, object: nil, queue: nil) { _ in count += 1 }
            ShortcutStore.set(Shortcut(kVK_ANSI_X, cmdKey), for: "search")
            ShortcutStore.reset("search")
            NotificationCenter.default.removeObserver(token)
            #expect(count == 2)
        }
    }
}
