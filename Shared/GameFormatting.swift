import Foundation
import SwiftUI

/// Text shown in a game row's centre column, shared by app, widget and Live Activity.
public enum GameText {
    /// DateFormatter is expensive to create; rows render often, so keep one per template + language.
    private final class FormatterCache: @unchecked Sendable {
        private var map: [String: DateFormatter] = [:]
        private let lock = NSLock()
        func formatter(_ template: String, fixed: Bool) -> DateFormatter {
            let loc = L.language.locale
            let key = template + "|" + loc.identifier + (fixed ? "|f" : "")
            lock.lock(); defer { lock.unlock() }
            if let f = map[key] { return f }
            let f = DateFormatter()
            f.locale = loc
            if fixed { f.dateFormat = template } else { f.setLocalizedDateFormatFromTemplate(template) }
            map[key] = f
            return f
        }
    }
    private static let formatters = FormatterCache()

    public static func time(_ date: Date) -> String {
        formatters.formatter("h:mm a", fixed: true).string(from: date)
    }

    public static func dayTime(_ date: Date) -> String {
        formatters.formatter("EEE d MMM h:mm a", fixed: false).string(from: date)
    }

    public static func shortDate(_ date: Date) -> String {
        formatters.formatter("EEE d MMM", fixed: false).string(from: date)
    }

    /// "June 24, 1987" style, used for birthdays.
    public static func longDate(_ date: Date) -> String {
        formatters.formatter("d MMMM yyyy", fixed: false).string(from: date)
    }

    /// Line 1 of the centre column.
    // MARK: Build 24 — period + clock in full and short ("Q2 5:41"), shared by the app, widgets and Live Activity.
    /// "5:41 - 2nd" → "Q2" (basketball / NFL), "P2" (hockey), "H2" (college basketball halves); "OT", "2OT" kept.
    public static func livePeriod(_ status: String, league: String) -> String? {
        let parts = status.components(separatedBy: " - ")
        guard parts.count >= 2, let raw = parts.last?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        return shortPeriod(raw, league: league)
    }

    public static func shortPeriod(_ raw: String, league: String) -> String {
        let low = raw.lowercased()
        if low.contains("ot") || low.contains("overtime") {
            let n = Int(low.prefix { $0.isNumber }) ?? 1
            return n > 1 ? "\(n)OT" : "OT"
        }
        guard let n = Int(low.prefix { $0.isNumber }), n > 0 else { return raw }
        if league.hasPrefix("hockey/") { return "P\(n)" }
        if low.contains("half") || league.hasSuffix("mens-college-basketball") && !league.contains("womens") { return "H\(n)" }
        return "Q\(n)"
    }

    /// The frozen / non-clock status in full and short: "5:41 - 2nd" → "Q2 5:41", "Halftime" → "HT",
    /// "End of 3rd" → "End Q3"; soccer "67'" and baseball "Top 7th" stay as they are.
    public static func compactLive(_ status: String, league: String) -> String {
        let t = status.trimmingCharacters(in: .whitespaces)
        let low = t.lowercased()
        // Build 25: breaks in the app language ("Halftime", "End of Q3"), never an English short form.
        if low == "halftime" || low == "half" || low == "ht" { return L.s("Halftime") }
        let parts = t.components(separatedBy: " - ")
        if parts.count >= 2, let p = livePeriod(t, league: league) { return p + " " + parts[0].trimmingCharacters(in: .whitespaces) }
        if low.hasPrefix("end of ") { return L.f("End of %@", shortPeriod(String(t.dropFirst(7)), league: league)) }
        if low.contains("delay") { return L.s("Delayed") }
        return t
    }

    // MARK: Build 25 (owner IMG_9061/62) — breaks. ESPN's status.type.name first, then its shortDetail, then a countdown
    // clock that reads 0:00 in a live game (the period is over). A break never shows "Q2 0:00" with a live dot.
    public enum Break: Hashable, Sendable { case halftime, endOf(Int), delayed, suspended }

    /// The steady amber of a break (halftime, end of a period, delay) — never the blinking live colour.
    public static let breakAmber = Color(red: 1.0, green: 0.72, blue: 0.26)

    /// A status text (ESPN English shortDetail from a relay push, or an app label) that means a break.
    public static func isBreakStatus(_ s: String) -> Bool {
        let low = s.lowercased().trimmingCharacters(in: .whitespaces)
        if ["halftime", "half", "ht", "end of"].contains(where: { low == $0 || low.hasPrefix("end of") }) { return true }
        if low.contains("delay") || low.contains("intermission") || low.contains("suspended") { return true }
        let ht = L.s("Halftime").lowercased(), end = L.f("End of %@", "").lowercased().trimmingCharacters(in: .whitespaces)
        return low == ht || (!end.isEmpty && low.hasPrefix(end)) || low == L.s("Delayed").lowercased()
    }

    public static func breakState(_ g: Game) -> Break? {
        guard g.isLive else { return nil }
        let name = (g.statusName ?? "").uppercased()
        let d = g.shortDetail.lowercased().trimmingCharacters(in: .whitespaces)
        let full = (g.shortDetail + " " + g.statusDetail).lowercased()
        let p = g.period ?? 0
        if name == "STATUS_HALFTIME" || d == "halftime" || d == "half" || d == "ht" || full.contains("half time") || full.contains("halftime") { return .halftime }
        if name.contains("DELAY") || full.contains("delay") { return .delayed }
        if name.contains("SUSPEND") || full.contains("suspended") { return .suspended }
        if name == "STATUS_END_PERIOD" || d.hasPrefix("end of") || full.contains("intermission") { return endBreak(g, p) }
        // A countdown sport whose clock is at zero mid-game: the period has ended even if the status lags.
        let countdown = g.sport == .basketball || g.sport == .football || g.sport == .hockey
        if countdown, p > 0, name.isEmpty || name == "STATUS_IN_PROGRESS", let c = g.clockSeconds, c <= 0 { return endBreak(g, p) }
        return nil
    }

    private static func endBreak(_ g: Game, _ p: Int) -> Break {
        let halves = g.leagueKey.hasSuffix("/mens-college-basketball") || g.sport == .soccer
        if halves ? p == 1 : (p == 2 && (g.sport == .basketball || g.sport == .football)) { return .halftime }
        return .endOf(p)
    }

    /// "Halftime", "End of Q1", "End of P2", "End of OT", "Delayed", "Suspended" — in the app language.
    public static func breakLabel(_ b: Break, _ g: Game) -> String {
        switch b {
        case .halftime: return L.s("Halftime")
        case .delayed: return L.s("Delayed")
        case .suspended: return L.s("Suspended")
        case .endOf(let p):
            let regular = g.sport == .hockey ? 3 : (g.leagueKey.hasSuffix("/mens-college-basketball") ? 2 : 4)
            if p > regular { return L.f("End of %@", p - regular > 1 ? "\(p - regular)OT" : L.s("OT")) }
            let tag = g.sport == .hockey ? "P\(p)" : (g.leagueKey.hasSuffix("/mens-college-basketball") ? "H\(p)" : "Q\(p)")
            return L.f("End of %@", tag)
        }
    }

    /// "Timeout · Pelicans" / "TV timeout" while the latest play is a timeout (live, not at a break).
    public static func timeoutLabel(_ g: Game) -> String? {
        guard g.isLive, breakState(g) == nil, let by = g.timeoutBy else { return nil }
        if by.isEmpty { return L.s("Official timeout") }
        let team = g.competitors.first { $0.id == by }?.displayShort
        return team.map { L.f("Timeout · %@", $0) } ?? L.s("Timeout")
    }

    public static func status(_ g: Game) -> String {
        switch g.state {
        case .pre: return time(g.date)
        case .post: return L.s("Final")
        case .postponed: return L.s("Postponed")
        case .live:
            if let b = breakState(g) { return breakLabel(b, g) }
            if g.shortDetail.lowercased().contains("half") { return L.s("Half") }
            return g.shortDetail.isEmpty ? (g.clock ?? L.s("Live")) : compactLive(g.shortDetail, league: g.leagueKey)
        case .unknown: return g.shortDetail
        }
    }

    /// Line 2 of the centre column: the live situation (down & distance, count).
    public static func subStatus(_ g: Game) -> String? {
        if g.state == .live, let s = g.situation {
            if let dd = s.downDistance { return dd }
            if let b = s.balls, let st = s.strikes { return "\(b)-\(st) · \(s.outs ?? 0) out" }
        }
        if g.state == .post, g.sport == .soccer, g.shortDetail != "FT", !g.shortDetail.isEmpty { return g.shortDetail } // "AET", "Pens"
        return nil
    }

    /// The game's note, unless it only repeats the league name ("English Premier League", "LALIGA").
    public static func note(_ g: Game) -> String? {
        guard let n = g.note?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { return nil }
        let low = n.lowercased()
        if let def = LeagueCatalog.league(g.leagueKey) {
            for name in [def.nameEn, def.nameAr] where !name.isEmpty {
                if low.contains(name.lowercased()) { return nil }
            }
            if low == def.shortEn.lowercased() { return nil }
        }
        return n
    }

    /// Loser's score is dimmed on final games.
    public static func isLoser(_ c: Competitor, in g: Game) -> Bool {
        tone(c, in: g) == .loss
    }
}
