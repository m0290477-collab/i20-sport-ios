import Foundation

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
        if low == "halftime" || low == "half" || low == "ht" { return "HT" }
        let parts = t.components(separatedBy: " - ")
        if parts.count >= 2, let p = livePeriod(t, league: league) { return p + " " + parts[0].trimmingCharacters(in: .whitespaces) }
        if low.hasPrefix("end of ") { return "End " + shortPeriod(String(t.dropFirst(7)), league: league) }
        return t
    }

    public static func status(_ g: Game) -> String {
        switch g.state {
        case .pre: return time(g.date)
        case .post: return L.s("Final")
        case .postponed: return L.s("Postponed")
        case .live:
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
