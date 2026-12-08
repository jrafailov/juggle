/// Small, fast fuzzy matcher. Each whitespace-separated query token must match
/// as a subsequence; word-start and consecutive matches score higher.
enum Fuzzy {
    /// Items matching `query`, best score first; ties keep their original order.
    static func filter<T>(_ items: [T], query: String, text: (T) -> String) -> [T] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        return items.enumerated()
            .compactMap { i, item in score(q, in: text(item)).map { (item, $0, i) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .map(\.0)
    }

    static func score(_ query: String, in text: String) -> Int? {
        let tokens = query.split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return 0 }
        let original = Array(text)
        let lower = original.map(lowered)
        var total = 0
        for token in tokens {
            guard let s = score(token: token.map(lowered), lower: lower, original: original) else { return nil }
            total += s
        }
        return total
    }

    private static func score(token: [Character], lower: [Character], original: [Character]) -> Int? {
        var qi = 0, score = 0, last = -2, first = -1
        for i in lower.indices where qi < token.count {
            guard lower[i] == token[qi] else { continue }
            var s = 1
            if i == last + 1 { s += 5 }
            if i == 0 || isBoundary(original[i - 1], original[i]) { s += 8 }
            if first < 0 { first = i }
            score += s
            last = i
            qi += 1
        }
        guard qi == token.count else { return nil }
        return score - min(first, 10)
    }

    private static func lowered(_ c: Character) -> Character {
        c.lowercased().first ?? c
    }

    private static func isBoundary(_ prev: Character, _ cur: Character) -> Bool {
        prev.isWhitespace || prev.isPunctuation || prev.isSymbol || (prev.isLowercase && cur.isUppercase)
    }
}
