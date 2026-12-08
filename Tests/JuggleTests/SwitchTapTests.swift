import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import Juggle

@Suite("⌘Tab key handling")
struct SwitchTapTests {
    typealias D = SwitchTap.Decision
    private func decide(_ key: Int, _ flags: CGEventFlags = [], active: Bool, char: Character? = nil) -> D {
        SwitchTap.decide(key: key, flags: flags, active: active, character: { char })
    }

    @Test func commandTabOpensAndSteps() {
        #expect(decide(kVK_Tab, .maskCommand, active: false) == D(active: true, action: .tab(shift: false), swallow: true))
        #expect(decide(kVK_Tab, [.maskCommand, .maskShift], active: true) == D(active: true, action: .tab(shift: true), swallow: true))
    }

    @Test func commandGraveOpensAppWindows() {
        #expect(decide(kVK_ANSI_Grave, .maskCommand, active: false) == D(active: true, action: .grave(shift: false), swallow: true))
        #expect(decide(kVK_ANSI_Grave, [.maskCommand, .maskShift], active: false).action == .grave(shift: true))
    }

    @Test func otherModifiersAreLeftAlone() {
        // ⌃⌘Tab and ⌥⌘Tab belong to other apps; plain Tab is typing.
        #expect(decide(kVK_Tab, [.maskCommand, .maskControl], active: false) == D(active: false, action: nil, swallow: false))
        #expect(decide(kVK_Tab, [.maskCommand, .maskAlternate], active: false).swallow == false)
        #expect(decide(kVK_Tab, [], active: false).swallow == false)
    }

    @Test func keysPassThroughWhenIdle() {
        #expect(decide(kVK_ANSI_A, .maskCommand, active: false, char: "a") == D(active: false, action: nil, swallow: false))
        #expect(decide(kVK_Escape, active: false).swallow == false)
    }

    @Test func escapeCancelsAndReturnCommits() {
        #expect(decide(kVK_Escape, .maskCommand, active: true) == D(active: false, action: .cancel, swallow: true))
        #expect(decide(kVK_Return, .maskCommand, active: true) == D(active: false, action: .commit, swallow: true))
        #expect(decide(kVK_ANSI_KeypadEnter, .maskCommand, active: true).action == .commit)
    }

    @Test func arrowsMoveTheSelection() {
        #expect(decide(kVK_UpArrow, .maskCommand, active: true).action == .move(-1))
        #expect(decide(kVK_LeftArrow, .maskCommand, active: true).action == .move(-1))
        #expect(decide(kVK_DownArrow, .maskCommand, active: true).action == .move(1))
        #expect(decide(kVK_RightArrow, .maskCommand, active: true).action == .move(1))
    }

    @Test func typingFiltersWhileActive() {
        #expect(decide(kVK_ANSI_C, .maskCommand, active: true, char: "c") == D(active: true, action: .type("c"), swallow: true))
        #expect(decide(kVK_ANSI_1, .maskCommand, active: true, char: "1").action == .type("1"))
        #expect(decide(kVK_Space, .maskCommand, active: true, char: " ").action == .type(" "))
        #expect(decide(kVK_Delete, .maskCommand, active: true).action == .deleteBackward)
        #expect(decide(kVK_ForwardDelete, .maskCommand, active: true).action == .deleteBackward)
    }

    @Test func unprintableKeysAreSwallowedButIgnored() {
        // e.g. F-keys or control characters while the switcher is open shouldn't leak to the app.
        #expect(decide(kVK_F5, .maskCommand, active: true, char: "\u{10}") == D(active: true, action: nil, swallow: true))
        #expect(decide(kVK_F5, .maskCommand, active: true, char: nil) == D(active: true, action: nil, swallow: true))
    }

    @Test func characterIsOnlyReadWhenNeeded() {
        var reads = 0
        _ = SwitchTap.decide(key: kVK_Tab, flags: .maskCommand, active: false) { reads += 1; return nil }
        _ = SwitchTap.decide(key: kVK_ANSI_A, flags: [], active: false) { reads += 1; return nil }
        #expect(reads == 0)
    }
}
