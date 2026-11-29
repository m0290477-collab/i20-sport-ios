import Foundation

/// Our own short lines for feed plays: the event, the player, the assist and the score after,
/// built from the play's structure instead of showing the raw commentary sentence.
///
/// Build 10: every soccer play gets a kind and a non-empty title. The soccer commentary feed sends
/// some lines with no `play` object at all (no type, no period): "Match ends, …", "Second Half ends, …",
/// "Second Half begins …", "Fourth official has announced 4 minutes of added time.", "X wins a free kick …".
/// Those used to fall through to `.other` with an empty title and landed in a "Match" section showing only
/// a score or a minute. Kinds are now read from the type text first, then from the sentence, and the
/// title falls back to the play's own text, never empty. Periods missing on those lines are inferred.
/// (Pure Foundation so the logic can be checked on Linux; colours/views live in PlayTextUI.swift.)
enum PlayText {
    struct Line { var title: String; var player: String?; var detail: String?; var score: String? }

    /// Feed housekeeping that never belongs in key moments or the play list.
    static func isNoise(_ p: Play) -> Bool {
        let text = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return true }
        let k = (p.kind ?? "").lowercased(), low = text.lowercased()
        return low.contains("lineups are announced") || low.contains("warming up")
            || low.hasPrefix("delay over") || k == "end delay"
    }

    enum Kind {
        case goal, ownGoal, penaltyGoal, penaltyMissed, red, yellow, sub, varCheck
        case kickoff, halfTime, periodEnd, fullTime, addedTime, stoppage
        case shot, shotSaved, shotOff, shotBlocked, woodwork, corner, foul, handball, offside, freeKick, dribble
        case period, other
    }

    static func kind(_ p: Play) -> Kind {
        let k = (p.kind ?? "").lowercased(), t = p.text.lowercased()
        // Scoring and discipline first (type text, then the sentence).
        if p.isScoring || (k.contains("goal") && !k.contains("kick")) || t.hasPrefix("goal!") || t.hasPrefix("own goal") {
            if k.contains("own") || t.contains("own goal") { return .ownGoal }
            if k.contains("penalty") || t.contains("converts the penalty") || t.contains("(penalty)") { return .penaltyGoal }
            return .goal
        }
        if (k.contains("penalty") || t.contains("penalty")) && (t.contains("saved") || t.contains("missed") || t.contains("misses")) && !t.contains("wins a penalty") { return .penaltyMissed }
        if k.contains("red") || t.hasPrefix("second yellow") || t.contains("shown the red card") || t.contains("second yellow card") { return .red }
        if k.contains("yellow") || t.contains("shown the yellow card") { return .yellow }
        if k.contains("substitution") || t.hasPrefix("substitution") { return .sub }
        if k.contains("var") || t.contains("var decision") || t.hasPrefix("var ") { return .varCheck }
        // Match flow.
        if k.contains("full time") || k == "end game" || t.hasPrefix("match ends") { return .fullTime }
        if k.contains("halftime") || k.contains("half time") || t.hasPrefix("first half ends") { return .halfTime }
        if k.contains("end regular") || k.contains("end period") || k.contains("end extra") || t.hasPrefix("second half ends")
            || (t.contains("extra time") && t.contains("ends")) || t.hasPrefix("penalty shootout ends") { return .periodEnd }
        if k.contains("kickoff") || k.hasPrefix("start 2nd") || k.hasPrefix("start extra") || k == "start period"
            || t.hasPrefix("first half begins") || t.hasPrefix("second half begins") || (t.contains("extra time") && t.contains("begins"))
            || t.hasPrefix("penalty shootout begins") { return .kickoff }
        if t.contains("announced") && t.contains("added time") { return .addedTime }
        if k.contains("start delay") || t.hasPrefix("delay in match") { return .stoppage }
        // Shots.
        if k.contains("woodwork") || t.contains("hits the bar") || t.contains("hits the post") || t.contains("hits the left post")
            || t.contains("hits the right post") || t.contains("hits the crossbar") { return .woodwork }
        if k.contains("shot on target") || t.hasPrefix("attempt saved") || k.contains("save") { return .shotSaved }
        if k.contains("shot off target") || t.hasPrefix("attempt missed") { return .shotOff }
        if k.contains("shot blocked") || k.contains("blocked") || t.hasPrefix("attempt blocked") { return .shotBlocked }
        if k.contains("shot") || k.contains("attempt") { return .shot }
        // Set pieces and fouls.
        if k.contains("corner") || t.hasPrefix("corner,") { return .corner }
        if k.contains("hand ball") || k.contains("handball") || t.hasPrefix("hand ball") || t.hasPrefix("handball") { return .handball }
        if k.contains("offside") || t.hasPrefix("offside") { return .offside }
        if k.contains("free kick") || t.contains("wins a free kick") { return .freeKick }
        if k.contains("foul") || t.hasPrefix("foul by") || t.contains("dangerous play") { return .foul }
        if k.contains("take on") || k.contains("dribble") { return .dribble }
        if k.contains("half") || k.contains("start") || k.contains("end") { return .period }
        return .other
    }

    /// Key moments: goals, cards, penalties, VAR, missed penalties (subs only when asked).
    static func isKeyMoment(_ p: Play, subs: Bool = false) -> Bool {
        if isNoise(p) { return false }
        switch kind(p) {
        case .goal, .ownGoal, .penaltyGoal, .penaltyMissed, .red, .varCheck, .yellow: return true
        case .sub: return subs
        default: return false
        }
    }

    /// Match-flow markers (kick-off, half time, full time …): shown with the score, no player.
    static func isFlow(_ k: Kind) -> Bool {
        switch k { case .kickoff, .halfTime, .periodEnd, .fullTime, .addedTime, .period: return true; default: return false }
    }

    /// Minor events collapsed behind "Show all" in the play list.
    static func isMinor(_ p: Play) -> Bool {
        switch kind(p) {
        case .foul, .handball, .freeKick, .offside, .corner, .dribble, .addedTime, .stoppage, .other: return true
        default: return false
        }
    }

    /// The type label for a play. Never empty: falls back to the feed's type text, then the play's own sentence.
    static func title(_ p: Play) -> String {
        let k = kind(p), t = p.text.lowercased()
        switch k {
        case .goal: return L.s("Goal")
        case .ownGoal: return L.s("Own goal")
        case .penaltyGoal: return L.s("Penalty goal")
        case .penaltyMissed: return L.s("Penalty missed")
        case .red: return t.contains("second yellow") ? L.s("Second yellow") : L.s("Red card")
        case .yellow: return L.s("Yellow card")
        case .sub: return L.s("Substitution")
        case .varCheck: return L.s("VAR")
        case .kickoff:
            if t.contains("shootout") { return L.s("Penalty shootout") }
            if t.contains("extra time") || (p.kind ?? "").lowercased().contains("extra") {
                return t.contains("second half") ? L.s("Extra time 2nd half") : L.s("Extra time begins")
            }
            if t.hasPrefix("second half") || (p.kind ?? "").lowercased().contains("2nd") { return L.s("2nd half kick-off") }
            return L.s("Kick-off")
        case .halfTime: return L.s("Half time")
        case .periodEnd:
            if t.contains("extra time") || (p.kind ?? "").lowercased().contains("extra") { return L.s("End of extra time") }
            if t.contains("shootout") { return L.s("End of shootout") }
            return L.s("End of 2nd half")
        case .fullTime: return L.s("Full time")
        case .addedTime:
            if let n = match(p.text, #"announced (\d+) minutes?"#), let v = Int(n) { return L.s("Added time") + " +\(v)'" }
            return L.s("Added time")
        case .stoppage: return t.contains("injury") ? L.s("Injury stoppage") : L.s("Stoppage")
        case .shot: return L.s("Shot")
        case .shotSaved: return L.s("Shot saved")
        case .shotOff: return L.s("Shot off target")
        case .shotBlocked: return L.s("Shot blocked")
        case .woodwork: return L.s("Hit the woodwork")
        case .corner: return L.s("Corner")
        case .foul: return L.s("Foul")
        case .handball: return L.s("Handball")
        case .offside: return L.s("Offside")
        case .freeKick: return L.s("Free kick")
        case .dribble: return L.s("Dribble")
        case .period, .other:
            if let raw = p.kind?.trimmingCharacters(in: .whitespaces), !raw.isEmpty { return L.s(raw) }
            return fallbackTitle(p.text)
        }
    }

    /// First clause of the play's own sentence ("Fourth official has announced …"), trimmed for a title.
    static func fallbackTitle(_ text: String) -> String {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = s.split(whereSeparator: { $0 == "." || $0 == "," }).first.map(String.init) ?? s
        let out = first.trimmingCharacters(in: .whitespaces)
        if out.isEmpty { return L.s("Match event") }
        return out.count > 48 ? String(out.prefix(46)) + "…" : out
    }

    static func line(_ p: Play, game: Game) -> Line {
        let k = kind(p)
        // US sports: the feed line is already a short play description ("P. Siakam makes 2-foot dunk").
        guard game.sport == .soccer else {
            let raw = p.kind.map { L.s($0) } ?? ""
            return Line(title: raw.isEmpty ? fallbackTitle(p.text) : raw, player: nil, detail: p.text, score: score(p, game: game))
        }
        var title = title(p)
        var player = playerName(in: p.text, kind: k)
        var detail: String?
        var sc = score(p, game: game)
        switch k {
        case .goal, .penaltyGoal, .ownGoal:
            if let a = match(p.text, #"Assisted by ([^.]+?)(?: with | following |\.|$)"#) { detail = L.s("Assist") + ": " + a }
        case .sub:
            if let m = matches(p.text, #"\. (.+?) replaces (.+?)(?: because|\.|$)"#), m.count == 2 {
                player = m[0]; detail = "↔ " + m[1]
                if p.text.lowercased().contains("because of an injury") { detail = "↔ " + m[1] + " · " + L.s("Injury") }
            }
        case .kickoff, .halfTime, .periodEnd, .fullTime, .addedTime, .period:
            // "Full time · 0 – 4": the score belongs in the label, not on its own line.
            player = nil
            if let s = sc { title += " · \u{2066}" + s + "\u{2069}"; sc = nil }   // LTR isolate: Arabic must not flip "0 – 4"
        case .yellow, .red:
            if let r = match(p.text, #"(?:yellow|red) card for (.+?)\.?$"#) { detail = L.s(reasonKey(r)) }
        case .shot, .shotSaved, .shotOff, .shotBlocked, .woodwork:
            // "Attempt saved. X (Team) left footed shot from … Assisted by Y." → X, "Left footed shot from … · Assist: Y"
            var parts: [String] = []
            if !L.isArabic, let how = match(p.text, #"\([^)]+\) (.+?)(?:\. Assisted by|\.$)"#) {
                parts.append(how.prefix(1).uppercased() + how.dropFirst())
            }
            if let a = match(p.text, #"Assisted by ([^.]+?)(?: with | following |\.|$)"#) { parts.append(L.s("Assist") + ": " + a) }
            if !parts.isEmpty { detail = parts.joined(separator: " · ") }
        case .corner:
            if let c = match(p.text, #"Conceded by ([^.]+)\."#) { detail = L.s("Conceded by") + " " + c }
        case .offside:
            if let o = match(p.text, #"([A-ZÀ-ÖØ-Þ][\p{L}'’\-\. ]{1,40}?) is caught offside"#) {
                player = o.range(of: ". ", options: .backwards).map { String(o[$0.upperBound...]) } ?? o
            }
        default: break
        }
        // Never a bare row: a play with no player and nothing structured shows its own sentence
        // (English feed text, so in Arabic only where the label alone would say nothing).
        if player == nil, detail == nil, !isFlow(k), ![.goal, .penaltyGoal, .ownGoal].contains(k), !L.isArabic || k == .other {
            let s = p.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty, s.lowercased() != title.lowercased() { detail = s }
        }
        return Line(title: title, player: player, detail: detail, score: sc)
    }

    private static func reasonKey(_ r: String) -> String {
        let l = r.lowercased()
        if l.contains("bad foul") { return "Bad foul" }
        if l.contains("hand ball") || l.contains("handball") { return "Handball" }
        if l.contains("dangerous play") { return "Dangerous play" }
        if l.contains("time wasting") { return "Time wasting" }
        if l.contains("dissent") || l.contains("argument") { return "Dissent" }
        if l.contains("simulation") { return "Simulation" }
        return r.prefix(1).uppercased() + r.dropFirst()
    }

    /// "Goal! Elche 0, Atletico Madrid 1." → "0 – 1" in the header's side order.
    static func score(_ p: Play, game: Game) -> String? {
        if let a = p.awayScore, let h = p.homeScore, p.isScoring { return game.homeFirst ? "\(h) – \(a)" : "\(a) – \(h)" }
        guard game.sport == .soccer, let m = matches(p.text, #"^(?:Goal!|Own Goal by [^.]+\.)?\s*(.+?) (\d+), (.+?) (\d+)\."#), m.count == 4 else { return nil }
        // Feed order is home, away.
        return game.homeFirst ? "\(m[1]) – \(m[3])" : "\(m[3]) – \(m[1])"
    }

    /// The player a sentence is about: "Foul by X (Team)", "X (Team) wins a free kick", "injury X (Team)".
    static func playerName(in text: String, kind: Kind) -> String? {
        if isFlow(kind) { return nil }
        if let n = match(text, #"(?:Foul by|Hand ball by|Handball by|Dangerous play by|injury) ([A-ZÀ-ÖØ-Þ][\p{L}'’\-\. ]{1,40}?) \([^)]+\)"#) {
            return n.trimmingCharacters(in: .whitespaces)
        }
        if var n = firstName(in: text) {
            // "Attempt blocked. Matheus Cunha" → the name after the last sentence break.
            if let r = n.range(of: ". ", options: .backwards) { n = String(n[r.upperBound...]) }
            let low = n.lowercased()
            if low.hasPrefix("foul by ") || low.hasPrefix("attempt") || low.hasPrefix("corner") || low.hasPrefix("delay") || low.hasPrefix("offside") { return nil }
            return n.isEmpty ? nil : n
        }
        return nil
    }

    /// First "Name (Team)" in a commentary sentence.
    static func firstName(in text: String) -> String? {
        match(text, #"([A-ZÀ-ÖØ-Þ][\p{L}'’\-\. ]{1,40}?) \([^)]+\)"#).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func match(_ s: String, _ pattern: String) -> String? { matches(s, pattern)?.first }

    private static func matches(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1 else { return nil }
        return (1..<m.numberOfRanges).compactMap { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }

    /// Soccer commentary lines without a `play` object have no period ("Match ends", "Second Half begins",
    /// added-time notes, some free kicks). Give them the half they belong to so they sit in it instead of a
    /// separate "Match" section. Input and output are newest first, like the feed list.
    static func fillPeriods(_ plays: [Play]) -> [Play] {
        guard plays.contains(where: { $0.period == nil }) else { return plays }
        var out = Array(plays.reversed())   // oldest first
        var cur = 0
        for i in out.indices {
            let t = out[i].text.lowercased()
            if t.hasPrefix("first half begins") { cur = 1 }
            else if t.hasPrefix("second half begins") { cur = 2 }
            else if t.contains("extra time") && t.contains("begins") { cur = t.contains("second half") ? 4 : 3 }
            else if t.hasPrefix("penalty shootout begins") { cur = 5 }
            if let p = out[i].period, p > 0 { cur = max(cur, p) }
            else if cur > 0 { out[i].period = cur }
        }
        // Lines before the first known period (none usually) take the first period seen.
        if let first = out.first(where: { ($0.period ?? 0) > 0 })?.period {
            for i in out.indices where out[i].period == nil { out[i].period = first }
        }
        return out.reversed()
    }

    /// Same event sent twice (the feed repeats key events, commentary + key event): one row per
    /// type + minute + player/sentence.
    static func dedupe(_ plays: [Play], game: Game) -> [Play] {
        var seen = Set<String>()
        // "Second Half ends, 0–4" right before "Match ends, 0–4" is the same moment twice in a 90-minute game.
        let hasFullTime = plays.contains { kind($0) == .fullTime }
        let extraTime = plays.contains { ($0.period ?? 0) >= 3 }
        return plays.filter { p in
            if hasFullTime, !extraTime, kind(p) == .periodEnd, !p.text.lowercased().contains("extra") { return false }
            let k = kind(p)
            let who = playerName(in: p.text, kind: k) ?? ""
            let tag: String
            if isFlow(k) || k == .stoppage { tag = title(p) }                 // one "Full time" per minute, whatever the wording
            else if who.isEmpty { tag = title(p) + "|" + p.text.lowercased() }
            else { tag = "\(k)|\(who)" }
            return seen.insert(tag + "|" + p.clock).inserted
        }
    }

    static func icon(_ k: Kind) -> String {
        switch k {
        case .goal, .penaltyGoal, .ownGoal: return "soccerball"
        case .penaltyMissed: return "xmark.circle.fill"
        case .red, .yellow: return "rectangle.portrait.fill"
        case .sub: return "arrow.left.arrow.right"
        case .varCheck: return "display"
        case .kickoff, .halfTime, .periodEnd, .fullTime, .addedTime, .period: return "clock.fill"
        case .stoppage: return "cross.case.fill"
        case .shotSaved: return "hand.raised.fill"
        case .shot, .shotOff, .shotBlocked, .woodwork: return "scope"
        case .corner: return "flag.fill"
        case .offside: return "flag.slash.fill"
        default: return "smallcircle.filled.circle"
        }
    }

    /// Our own event icon for a kind: (true, name) = colour event glyph "ev.<name>", (false, name) = line glyph "ic.<name>".
    static func glyph(_ k: Kind, text: String = "") -> (event: Bool, name: String) {
        switch k {
        case .goal: return (true, "goal")
        case .ownGoal: return (true, "own_goal")
        case .penaltyGoal: return (true, "pen_goal")
        case .penaltyMissed: return (true, "pen_miss")
        case .red: return (true, text.lowercased().contains("second yellow") ? "second_yellow" : "red")
        case .yellow: return (true, "yellow")
        case .sub: return (true, "sub")
        case .varCheck: return (true, "var")
        case .kickoff: return (true, "kickoff")
        case .halfTime: return (true, "half_time")
        case .periodEnd, .fullTime: return (true, "full_time")
        case .addedTime, .period: return (false, "clock")
        case .stoppage: return (true, "injury")
        case .shotSaved: return (true, "save")
        case .woodwork: return (true, "woodwork")
        case .corner: return (true, "corner")
        case .offside: return (true, "offside")
        case .shot, .shotOff, .shotBlocked: return (false, "predict")
        case .foul, .handball, .freeKick: return (false, "whistle")
        case .dribble: return (false, "bolt")
        case .other: return (false, "soccer")
        }
    }
}
