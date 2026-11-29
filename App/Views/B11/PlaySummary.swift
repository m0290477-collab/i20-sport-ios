import Foundation

// MARK: - Build 11: readable one-line play summaries for Moments cards (owner, IMG_8902)
//
// The feeds send long commentary sentences ("(Shotgun) J.Burrow pass short right to J.Chase for 12 yards,
// TOUCHDOWN. E.McPherson extra point is GOOD, Center-C.Adomitis, Holder-R.Rehkow."). Cards show our own short
// line instead ("J.Burrow 12-yd TD pass to J.Chase · XP good"): formation / clock parentheticals stripped, kicker
// crew and tacklers dropped, and never cut mid-sentence (a long line ends at a clause boundary).
// Pure Foundation (no UI), so it can be checked on Linux.

enum PlaySummary {
    struct Result: Equatable {
        var text: String
        var actor: String?
        /// A score (touchdown, field goal, safety, goal, run, try …).
        var scoring: Bool
        /// Touchdowns, field goals, turnovers, long gains, home runs: the "Big plays" chip.
        var big: Bool
    }

    private static func re(_ p: String) -> NSRegularExpression? { try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) }

    private static func groups(_ pattern: String, _ s: String) -> [String]? {
        guard let r = re(pattern), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }

    private static func replace(_ pattern: String, in s: String, with t: String = "") -> String {
        guard let r = re(pattern) else { return s }
        return r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }

    /// Leading "(Shotgun)", "(No Huddle, Shotgun)", "(9:42 - 1st)" … any number of them; crew and tackler notes.
    static func clean(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("("), let close = s.firstIndex(of: ")") {
            s = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        s = replace(",?\\s*(?:Center|Holder)-[A-Z]{0,3}\\.?[\\w'\\-]+", in: s)
        s = replace("\\s*\\((?:kick formation|punt formation|field goal formation|run formation)\\)", in: s)
        s = replace("\\s*\\[[^\\]]*\\]", in: s)                  // [penalty], [sack] tags
        s = replace("\\s*\\((?:[A-Z]\\.[\\w'\\-]+(?:[;,] ?)?)+\\)", in: s)  // (J.Cook) / (J.Cook; T.Smith) tacklers
        s = replace("\\s{2,}", in: s, with: " ")
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Ends at a clause boundary, never mid-word or mid-sentence; at most `max` characters.
    static func shorten(_ s: String, max: Int = 96) -> String {
        if s.count <= max { return s }
        let cut = String(s.prefix(max))
        for sep in [". ", "; ", ", ", " - ", " ("] {
            if let r = cut.range(of: sep, options: .backwards), cut.distance(from: cut.startIndex, to: r.lowerBound) > 24 {
                return String(cut[..<r.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " ,;-("))
            }
        }
        if let r = cut.range(of: " ", options: .backwards) { return String(cut[..<r.lowerBound]) + "…" }
        return cut + "…"
    }

    private static func firstSentence(_ s: String) -> String {
        // "J.Burrow … TOUCHDOWN. E.McPherson extra point …" → the play itself.
        if let r = s.range(of: ". ") , s.distance(from: s.startIndex, to: r.lowerBound) > 12 { return String(s[..<r.lowerBound]) }
        return s.hasSuffix(".") ? String(s.dropLast()) : s
    }

    private static func yd(_ n: String) -> String { "\(n)-yd" }

    // MARK: American football

    static func football(_ raw: String, scoring flagged: Bool) -> Result {
        let s = clean(raw)
        let low = s.lowercased()
        let td = low.contains("touchdown")
        // Conversion after a touchdown.
        var after: String?
        if low.contains("extra point is good") { after = "XP good" }
        else if low.contains("extra point is no good") || low.contains("extra point is blocked") { after = "XP missed" }
        else if low.contains("two-point") || low.contains("two point") { after = low.contains("succeeds") ? "2-pt good" : "2-pt failed" }

        var line: String?
        var actor: String?
        var scoring = flagged || td
        var big = false
        if let g = groups("^([A-Z][\\w'.\\-]*) (\\d+) yard field goal is (good|no good|blocked)", s) {
            actor = g[1]
            let good = g[3].lowercased() == "good"
            line = "\(g[1]) \(yd(g[2])) field goal" + (good ? "" : (g[3].lowercased() == "blocked" ? " blocked" : " missed"))
            scoring = good; big = good
        } else if low.contains("intercepted by"), let g = groups("intercepted by ([A-Z][\\w'.\\-]*)", s) {
            actor = g[1]
            line = td ? "\(g[1]) pick-six" : "Interception by \(g[1])"
            big = true
        } else if low.contains("fumble"), low.contains("recovered by"), let g = groups("recovered by [A-Z]{2,4}-([A-Z][\\w'.\\-]*)", s) ?? groups("recovered by ([A-Z][\\w'.\\-]*)", s) {
            actor = g[1]
            line = td ? "\(g[1]) fumble-return TD" : "Fumble recovered by \(g[1])"
            big = true
        } else if low.contains("safety") {
            line = "Safety"; scoring = true; big = true
        } else if let g = groups("^([A-Z][\\w'.\\-]*) pass [^,]*?to ([A-Z][\\w'.\\-]*) for (\\d+) yards?", s) {
            actor = g[1]
            let n = Int(g[3]) ?? 0
            line = td ? "\(g[1]) \(yd(g[3])) TD pass to \(g[2])" : "\(g[1]) \(yd(g[3])) pass to \(g[2])"
            big = td || n >= 25
        } else if let g = groups("^([A-Z][\\w'.\\-]*) [^,]*? for (\\d+) yards?", s), !low.contains("punts"), !low.contains("kicks") {
            actor = g[1]
            let n = Int(g[2]) ?? 0
            line = td ? "\(g[1]) \(yd(g[2])) TD run" : "\(g[1]) \(yd(g[2])) run"
            big = td || n >= 20
        } else if td, let g = groups("^([A-Z][\\w'.\\-]*) ", s) {
            actor = g[1]
            line = shorten(firstSentence(s).replacingOccurrences(of: ", TOUCHDOWN", with: " · TD"), max: 70)
            big = true
        }
        if td { big = true }
        var text = line ?? shorten(firstSentence(s))
        if let after, td { text += " · " + after }
        return Result(text: text, actor: actor ?? groups("^([A-Z][\\w'.\\-]*)", s)?[1], scoring: scoring, big: big)
    }

    // MARK: other sports (hockey, baseball, rugby, basketball …)

    static func generic(_ raw: String, scoring: Bool, key: Bool) -> Result {
        let s = clean(raw)
        let low = s.lowercased()
        let text = shorten(firstSentence(s))
        let big = key || low.contains("homered") || low.contains("home run") || low.contains("grand slam")
            || low.contains("power play") || low.contains("short-handed") || low.contains("shorthanded")
        let actor = s.split(separator: " ").prefix(2).joined(separator: " ")
        return Result(text: text, actor: actor.isEmpty ? nil : actor, scoring: scoring, big: big)
    }
}
