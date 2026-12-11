import Testing
@testable import Juggle

@Suite("Tidy policy")
struct TidierTests {
    typealias C = TidyPolicy.Candidate
    let apps = [C(key: "a", lastUsed: 1000), C(key: "b", lastUsed: 900),
                C(key: "c", lastUsed: 100), C(key: "d", lastUsed: 0)]

    @Test func idleLimitHidesOldApps() {
        let p = TidyPolicy(idleLimit: 600, maxVisible: nil)
        #expect(Set(p.stale(apps, now: 1000)) == ["c", "d"])
    }

    @Test func capKeepsTheMostRecent() {
        let p = TidyPolicy(idleLimit: nil, maxVisible: 2)
        #expect(Set(p.stale(apps.shuffled(), now: 1000)) == ["c", "d"])
    }

    @Test func eitherRuleApplies() {
        let p = TidyPolicy(idleLimit: 50, maxVisible: 3)
        #expect(Set(p.stale(apps, now: 1000)) == ["b", "c", "d"])
    }

    @Test func mostRecentAppIsNeverHidden() {
        let p = TidyPolicy(idleLimit: 1, maxVisible: 0)
        #expect(!p.stale(apps, now: 1_000_000).contains("a"))
        #expect(p.stale([C(key: "x", lastUsed: 0)], now: 1_000_000).isEmpty)
    }

    @Test func noRulesMeansNothing() {
        #expect(TidyPolicy().stale(apps, now: 1_000_000).isEmpty)
    }

    @Test func appIsAsRecentAsItsNewestWindow() {
        let got = Tidier.candidates(windows: [(1, 100), (2, 50), (1, 700), (1, nil)],
                                    firstSeen: [1: 5, 2: 5], now: 1000)
        #expect(got == [C(key: "p1", lastUsed: 700), C(key: "p2", lastUsed: 50)])
    }

    @Test func untrackedAppFallsBackToFirstSeen() {
        let got = Tidier.candidates(windows: [(1, nil), (1, nil), (2, nil)],
                                    firstSeen: [1: 40], now: 1000)
        #expect(got == [C(key: "p1", lastUsed: 40), C(key: "p2", lastUsed: 1000)])
    }
}
