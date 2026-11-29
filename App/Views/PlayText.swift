import SwiftUI

/// Our own short lines for feed plays: the event, the player, the assist and the score after,
/// built from the play's structure instead of showing the raw commentary sentence.
enum PlayText {
    struct Line { var title: String; var player: String?; var detail: String?; var score: String? }

    /// Feed housekeeping that never belongs in key moments or the play list.
    static func isNoise(_ p: Play) -> Bool {
        let t = (p.kind ?? "") + " " + p.text
        let low = t.lowercased()
        return low.contains("delay") || low.contains("lineups are announced") || low.contains("warming up")
            || p.text.trimmingCharacters(in: .whitespaces).isEmpty
    }

    enum Kind { case goal, ownGoal, penaltyGoal, penaltyMissed, red, yellow, sub, varCheck, period, shot, corner, foul, offside, freeKick, other }

    static func kind(_ p: Play) -> Kind {
        let k = (p.kind ?? "").lowercased(), t = p.text.lowercased()
        if p.isScoring || k.contains("goal") && !k.contains("kick") {
            if k.contains("own") || t.contains("own goal") { return .ownGoal }
            if k.contains("penalty") || t.contains("converts the penalty") { return .penaltyGoal }
            return .goal
        }
        if k.contains("penalty") && (t.contains("saved") || t.contains("missed") || t.contains("misses")) { return .penaltyMissed }
        if k.contains("red") || t.hasPrefix("second yellow") { return .red }
        if k.contains("yellow") { return .yellow }
        if k.contains("substitution") { return .sub }
        if k.contains("var") || t.contains("var decision") { return .varCheck }
        if k.contains("half") || k.contains("kickoff") || k.contains("end regular") || k.contains("full time") || k.contains("start") || k.contains("end") { return .period }
        if k.contains("shot") || k.contains("attempt") || k.contains("save") || k.contains("blocked") { return .shot }
        if k.contains("corner") { return .corner }
        if k.contains("foul") || k.contains("hand ball") { return .foul }
        if k.contains("offside") { return .offside }
        if k.contains("free kick") { return .freeKick }
        return .other
    }

    /// Key moments: goals, red cards, penalties, VAR, missed penalties (subs only when asked).
    static func isKeyMoment(_ p: Play, subs: Bool = false) -> Bool {
        if isNoise(p) { return false }
        switch kind(p) {
        case .goal, .ownGoal, .penaltyGoal, .penaltyMissed, .red, .varCheck: return true
        case .sub: return subs
        case .yellow: return true
        default: return false
        }
    }

    /// Minor events collapsed behind "Show all" in the play list.
    static func isMinor(_ p: Play) -> Bool {
        switch kind(p) { case .foul, .freeKick, .offside, .corner, .other: return true; default: return false }
    }

    static func title(_ k: Kind, raw: String?) -> String {
        switch k {
        case .goal: return L.s("Goal")
        case .ownGoal: return L.s("Own goal")
        case .penaltyGoal: return L.s("Penalty goal")
        case .penaltyMissed: return L.s("Penalty missed")
        case .red: return L.s("Red card")
        case .yellow: return L.s("Yellow card")
        case .sub: return L.s("Substitution")
        case .varCheck: return L.s("VAR")
        case .shot: return L.s("Shot")
        case .corner: return L.s("Corner")
        case .foul: return L.s("Foul")
        case .offside: return L.s("Offside")
        case .freeKick: return L.s("Free kick")
        case .period, .other: return raw.map { L.s($0) } ?? ""
        }
    }

    static func line(_ p: Play, game: Game) -> Line {
        let k = kind(p)
        // US sports: the feed line is already a short play description ("P. Siakam makes 2-foot dunk").
        guard game.sport == .soccer else { return Line(title: p.kind.map { L.s($0) } ?? "", player: nil, detail: p.text, score: score(p, game: game)) }
        var player = firstName(in: p.text)
        var detail: String?
        switch k {
        case .goal, .penaltyGoal, .ownGoal:
            if let a = match(p.text, #"Assisted by ([^.]+?)(?: with | following |\.|$)"#) { detail = L.s("Assist") + ": " + a }
        case .sub:
            if let m = matches(p.text, #"\. (.+?) replaces (.+?)(?: because|\.|$)"#), m.count == 2 {
                player = m[0]; detail = "↔ " + m[1]
            }
        case .period:
            player = nil
        default: break
        }
        return Line(title: title(k, raw: p.kind), player: player, detail: detail, score: score(p, game: game))
    }

    /// "Goal! Elche 0, Atletico Madrid 1." → "0 – 1" in the header's side order.
    static func score(_ p: Play, game: Game) -> String? {
        if let a = p.awayScore, let h = p.homeScore, p.isScoring { return game.homeFirst ? "\(h) – \(a)" : "\(a) – \(h)" }
        guard game.sport == .soccer, let m = matches(p.text, #"^(?:Goal!|Own Goal by [^.]+\.)?\s*(.+?) (\d+), (.+?) (\d+)\."#), m.count == 4 else { return nil }
        // Feed order is home, away.
        return "\(m[1]) – \(m[3])"
    }

    /// First "Name (Team)" in a commentary sentence.
    static func firstName(in text: String) -> String? {
        match(text, #"([A-ZÀ-ÖØ-Þ][\p{L}'’\-\. ]{1,40}?) \([^)]+\)"#).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func match(_ s: String, _ pattern: String) -> String? { matches(s, pattern)?.first }

    private static func matches(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1 else { return nil }
        return (1..<m.numberOfRanges).compactMap { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }

    static func icon(_ k: Kind) -> String {
        switch k {
        case .goal, .penaltyGoal, .ownGoal: return "soccerball"
        case .penaltyMissed: return "xmark.circle.fill"
        case .red, .yellow: return "rectangle.portrait.fill"
        case .sub: return "arrow.left.arrow.right"
        case .varCheck: return "display"
        case .period: return "clock.fill"
        case .shot: return "scope"
        case .corner: return "flag.fill"
        case .offside: return "flag.slash.fill"
        default: return "smallcircle.filled.circle"
        }
    }

    static func tint(_ k: Kind) -> Color {
        switch k {
        case .goal, .penaltyGoal: return Theme.brand
        case .ownGoal, .red, .penaltyMissed: return Theme.live
        case .yellow: return Theme.gold
        case .varCheck: return Color(red: 1, green: 0.62, blue: 0.2)
        default: return .white.opacity(0.75)
        }
    }
}
