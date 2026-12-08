import Testing
@testable import Juggle

@Suite("Window ordering and names")
struct WindowStoreTests {
    // Items are (key, label); each inner array is one app's windows in AX order.
    private func order(_ groups: [[String]], mru: [String]) -> [String] {
        WindowStore.mruOrder(groups, mru: mru, key: { $0 })
    }

    @Test func mostRecentlyUsedWindowsComeFirst() {
        let groups = [["a1", "a2"], ["b1"], ["c1"]]
        #expect(order(groups, mru: ["b1", "a2", "c1", "a1"]) == ["b1", "a2", "c1", "a1"])
    }

    @Test func unusedWindowsFollowTheirAppsRecency() {
        // b was used more recently than a, so b's unused windows sort ahead of a's.
        let groups = [["a1", "a2"], ["b1", "b2"]]
        #expect(order(groups, mru: ["b1", "a1"]) == ["b1", "a1", "b2", "a2"])
    }

    @Test func neverUsedAppsKeepTheirOriginalOrderAtTheEnd() {
        let groups = [["x1"], ["y1", "y2"], ["z1"]]
        #expect(order(groups, mru: ["z1"]) == ["z1", "x1", "y1", "y2"])
        #expect(order(groups, mru: []) == ["x1", "y1", "y2", "z1"])
    }

    @Test func duplicateMRUEntriesUseTheMostRecent() {
        #expect(order([["a"], ["b"]], mru: ["b", "a", "b"]) == ["b", "a"])
    }

    @Test func cleanNameStripsInvisibleCharacters() {
        #expect(WindowStore.cleanName("\u{200E}WhatsApp") == "WhatsApp")
        #expect(WindowStore.cleanName("Zoom\u{200B}") == "Zoom")
        #expect(WindowStore.cleanName("Visual Studio Code") == "Visual Studio Code")
        #expect(WindowStore.cleanName("日本語 App") == "日本語 App")
    }
}
