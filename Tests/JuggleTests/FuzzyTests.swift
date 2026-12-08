import Testing
@testable import Juggle

@Suite("Fuzzy matching")
struct FuzzyTests {
    @Test func emptyQueryKeepsEverythingInOrder() {
        #expect(Fuzzy.filter(["b", "a", "c"], query: "  ") { $0 } == ["b", "a", "c"])
    }

    @Test func matchesSubsequencesCaseInsensitively() {
        #expect(Fuzzy.score("sfr", in: "Safari") != nil)
        #expect(Fuzzy.score("SAF", in: "safari") != nil)
        #expect(Fuzzy.score("xyz", in: "Safari") == nil)
        #expect(Fuzzy.score("irafas", in: "Safari") == nil) // order matters
    }

    @Test func everyTokenMustMatch() {
        #expect(Fuzzy.score("chr goo", in: "Chrome Google Search") != nil)
        #expect(Fuzzy.score("chr zzz", in: "Chrome Google Search") == nil)
    }

    @Test func consecutiveAndWordStartMatchesRankHigher() {
        let consecutive = Fuzzy.score("term", in: "Terminal")!
        let scattered = Fuzzy.score("term", in: "The Ears Remember Me")!
        #expect(consecutive > scattered)
        let wordStart = Fuzzy.score("g", in: "Chrome Google")!
        let midWord = Fuzzy.score("g", in: "Chrome Bigsur")!
        #expect(wordStart > midWord)
    }

    @Test func filterSortsByScoreAndKeepsTiesStable() {
        let apps = ["Messages — Mom", "Mail — Inbox", "Music", "Maps"]
        #expect(Fuzzy.filter(apps, query: "mus") { $0 }.first == "Music")
        // Equal scores keep their original (MRU) order.
        let same = ["Code A", "Code B", "Code C"]
        #expect(Fuzzy.filter(same, query: "code") { $0 } == same)
    }

    @Test func distinguishesAppsThatShareALetter() {
        // The reason the ⌘Tab text bar exists: many apps start with "c".
        let apps = ["Calendar", "Chrome", "Code", "Contexts", "Cursor"]
        #expect(Fuzzy.filter(apps, query: "cu") { $0 }.first == "Cursor")
        #expect(Fuzzy.filter(apps, query: "chr") { $0 } == ["Chrome"])
    }
}
