import Testing
@testable import Juggle

@Suite("Auto-minimize policy")
struct MinimizerTests {
    typealias C = MinimizePolicy.Candidate
    let windows = [C(key: "a", lastUsed: 1000), C(key: "b", lastUsed: 900),
                   C(key: "c", lastUsed: 100), C(key: "d", lastUsed: 0)]

    @Test func idleLimitMinimizesOldWindows() {
        let p = MinimizePolicy(idleLimit: 600, maxVisible: nil)
        #expect(Set(p.stale(windows, now: 1000)) == ["c", "d"])
    }

    @Test func capKeepsTheMostRecent() {
        let p = MinimizePolicy(idleLimit: nil, maxVisible: 2)
        #expect(Set(p.stale(windows.shuffled(), now: 1000)) == ["c", "d"])
    }

    @Test func eitherRuleApplies() {
        let p = MinimizePolicy(idleLimit: 50, maxVisible: 3)
        #expect(Set(p.stale(windows, now: 1000)) == ["b", "c", "d"])
    }

    @Test func mostRecentWindowIsNeverMinimized() {
        let p = MinimizePolicy(idleLimit: 1, maxVisible: 0)
        #expect(!p.stale(windows, now: 1_000_000).contains("a"))
        #expect(p.stale([C(key: "x", lastUsed: 0)], now: 1_000_000).isEmpty)
    }

    @Test func noRulesMeansNothing() {
        #expect(MinimizePolicy().stale(windows, now: 1_000_000).isEmpty)
    }
}
