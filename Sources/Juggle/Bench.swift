import AppKit

/// `Juggle --bench <file>`: times the work behind opening the switcher and writes a report.
/// Launch it as its own app (`open -n Juggle.app --args --bench out.txt`) so it has Juggle's
/// Accessibility permission. It never touches ⌘Tab, so it's safe to run next to a normal Juggle.
enum Bench {
    static func run(output: String) {
        var out = ""
        func line(_ s: String) { out += s + "\n" }

        line("Juggle benchmark  \(Date())")
        line("macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(ProcessInfo.processInfo.activeProcessorCount) cores")
        guard AX.isTrusted else {
            line("ERROR: no Accessibility permission, so window timings would be meaningless.")
            write(out, to: output)
            return
        }

        let store = WindowStore()
        let all = store.snapshot(includeWindowless: true) // warm caches, like a running Juggle
        let windows = all.filter { $0.element != nil }.count
        line("Windows: \(windows), apps without windows: \(all.count - windows)")
        line("")

        let front = NSWorkspace.shared.runningApplications
            .first { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }?.processIdentifier

        let cold = measure(1) { _ = WindowStore().snapshot(includeWindowless: true) }
        line(row("⌘Tab list, cold start", cold))
        line(row("⌘Tab list (all windows)", measure(40) { _ = store.snapshot(includeWindowless: true) }))
        line(row("⌘` list (one app)", measure(40) { _ = store.snapshot(onlyPID: front, includeWindowless: false) }))

        let texts = all.map(\.searchText)
        let queries = ["s", "sa", "saf", "term", "chr goo", "xyz"]
        line(row("Filter as you type (\(texts.count) rows)", measure(200) {
            for q in queries { _ = texts.compactMap { Fuzzy.score(q, in: $0) } }
        }, divisor: Double(queries.count)))

        line("")
        line("Times are per operation: median / p95 / worst. The switcher panel appears 120 ms after ⌘Tab,")
        line("so anything well under that is invisible.")
        write(out, to: output)
    }

    private static func measure(_ n: Int, _ block: () -> Void) -> [Double] {
        (0..<n).map { _ in
            let t = DispatchTime.now().uptimeNanoseconds
            block()
            return Double(DispatchTime.now().uptimeNanoseconds - t) / 1_000_000
        }.sorted()
    }

    private static func row(_ name: String, _ ms: [Double], divisor: Double = 1) -> String {
        let v = ms.map { $0 / divisor }
        func f(_ x: Double) -> String { String(format: x < 1 ? "%.3f" : "%.1f", x) }
        let median = v[v.count / 2], p95 = v[min(v.count - 1, Int(Double(v.count) * 0.95))], worst = v.last!
        let label = name.padding(toLength: 38, withPad: " ", startingAt: 0)
        return v.count == 1 ? "\(label) \(f(median)) ms"
                            : "\(label) \(f(median)) / \(f(p95)) / \(f(worst)) ms"
    }

    private static func write(_ s: String, to path: String) {
        try? s.write(toFile: path, atomically: true, encoding: .utf8)
    }
}
