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
    public static func status(_ g: Game) -> String {
        switch g.state {
        case .pre: return time(g.date)
        case .post: return L.s("Final")
        case .postponed: return L.s("Postponed")
        case .live:
            if g.shortDetail.lowercased().contains("half") { return L.s("Half") }
            return g.shortDetail.isEmpty ? (g.clock ?? L.s("Live")) : g.shortDetail
        case .unknown: return g.shortDetail
        }
    }

    /// Line 2 of the centre column: situation, or the odds favourite before the game.
    public static func subStatus(_ g: Game, showOdds: Bool, format: OddsFormat) -> String? {
        if g.state == .live, let s = g.situation {
            if let dd = s.downDistance { return dd }
            if let b = s.balls, let st = s.strikes { return "\(b)-\(st) · \(s.outs ?? 0) out" }
        }
        if g.state == .pre, showOdds, let o = g.odds {
            if format == .american, let d = o.details { return d }
            if let h = o.homeMoneyline, let a = o.awayMoneyline, let home = g.home, let away = g.away {
                return h < a ? "\(home.abbreviation) \(format.format(h))" : "\(away.abbreviation) \(format.format(a))"
            }
            return o.details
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
        guard g.state == .post else { return false }
        if let w = c.isWinner { return !w && g.competitors.contains { $0.isWinner == true } }
        return false
    }
}
