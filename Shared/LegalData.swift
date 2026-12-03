import Foundation

// Build 45 (owner 2026-12-02 «كمل»): the app's data comes only from sources that allow commercial use, served by our
// relay at /x/legal/* (football-data.org, OpenLigaDB, balldontlie, Wikidata / Wikimedia Commons) in the same JSON
// shapes the parsers already read. Feeds whose terms forbid commercial use (ESPN, FotMob, NHL / MLB / NBA league
// APIs) are never asked — not through the relay, not directly — and official crests / headshots from them are not
// shown. A section whose data no longer exists stays in place and says "Not available yet" (never fake data).
// Debug / QA: `-legaloff YES` runs the old sources (same as build 44).
public enum LegalData {
    public static let on: Bool = !UserDefaults.standard.bool(forKey: "legaloff")

    /// ESPN league keys the relay's legal layer answers (scoreboard, summary, standings, teams).
    public static let soccer: Set<String> = ["soccer/eng.1", "soccer/esp.1", "soccer/ita.1", "soccer/ger.1", "soccer/fra.1",
                                             "soccer/uefa.champions", "soccer/eng.2", "soccer/ned.1", "soccer/por.1", "soccer/bra.1",
                                             "soccer/conmebol.libertadores", "soccer/fifa.world", "soccer/uefa.euro"]
    public static let us: Set<String> = ["basketball/nba", "football/nfl", "baseball/mlb"]
    /// Teams (and current rosters) only — no games on the free tier.
    public static let teamsOnly: Set<String> = ["hockey/nhl"]

    /// Games, results, tables for this league.
    public static func covered(_ leagueKey: String) -> Bool { soccer.contains(leagueKey) || us.contains(leagueKey) }
    /// Team list for this league.
    public static func teamsCovered(_ leagueKey: String) -> Bool { covered(leagueKey) || teamsOnly.contains(leagueKey) }
    /// The longest date window one legal scoreboard call takes (relay: soccer 45 days, US 14 days).
    public static func maxDays(_ leagueKey: String) -> Int { soccer.contains(leagueKey) ? 31 : 14 }

    /// "x/legal/site/soccer/eng.1/scoreboard?dates=…" etc. (relative to the relay base).
    public static func path(_ leagueKey: String, _ tail: String, v2: Bool) -> String {
        "x/legal/" + (v2 ? "v2" : "site") + "/" + leagueKey + "/" + tail
    }

    /// Hosts whose terms forbid commercial use: never contacted while `on` (data, crests, headshots, logos).
    public static let blockedHosts: Set<String> = ["a.espncdn.com", "a1.espncdn.com", "a2.espncdn.com", "a3.espncdn.com", "a4.espncdn.com",
                                                   "s.espncdn.com", "secure.espncdn.com", "site.api.espn.com", "site.web.api.espn.com",
                                                   "sports.core.api.espn.com", "cdn.espn.com", "www.espn.com", "espn.com", "now.core.api.espn.com",
                                                   "images.fotmob.com", "apigw.fotmob.com", "www.fotmob.com", "fotmob.com",
                                                   "statsapi.mlb.com", "img.mlbstatic.com", "midfield.mlbstatic.com", "api-web.nhle.com", "api.nhle.com",
                                                   "assets.nhle.com", "cdn.nba.com", "stats.nba.com", "ak-static.cms.nba.com",
                                                   "api.jolpi.ca", "api.openf1.org", "media.formula1.com"]
    public static func blocked(_ url: URL?) -> Bool {
        guard on, let url else { return false }
        if let h = url.host?.lowercased() {
            if blockedHosts.contains(h) || h.hasSuffix(".espncdn.com") || h.hasSuffix(".espn.com") || h.hasSuffix(".fotmob.com") { return true }
            // Our relay's pass-throughs of those hosts (/x/u?url=…, /img?u=…, /x/thumb?u=…).
            if url.path.contains("/x/u") || url.path.hasSuffix("/img") || url.path.contains("/x/thumb"),
               let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
               let inner = q.first(where: { $0.name == "url" || $0.name == "u" })?.value, let iu = URL(string: inner), iu.host != h {
                return blocked(iu)
            }
        }
        return false
    }

    /// Relay paths (relative to the base) whose answers are built from those feeds: not asked while `on`.
    /// Kept: videos (official channels, unchanged in b45), theme, calendar, names, awards (Wikipedia/Wikidata),
    /// device registration and alerts.
    public static let blockedRelayPrefixes: [String] = ["mc/", "pp/", "x/teamhub", "x/signings", "x/clips", "x/f1/", "x/pll/", "x/live",
                                                        "x/table", "x/stakes", "x/facts", "x/hot", "players/search", "players/index",
                                                        "teams/", "sb/", "x/site", "x/v2", "ratings", "x/teams/resolve",
                                                        "x/news", "x/article"]
    public static func relayBlocked(_ path: String) -> Bool {
        guard on else { return false }
        let p = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return blockedRelayPrefixes.contains { p.hasPrefix($0) }
    }

    /// The same club in two feeds: names compared without accents, punctuation and club suffixes.
    public static func norm(_ s: String) -> String {
        var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).lowercased()
        t = t.replacingOccurrences(of: "ß", with: "ss")
        let drop: Set<String> = ["fc", "cf", "afc", "sc", "ac", "club", "de", "the", "sv", "vfl", "vfb", "tsg", "fsv", "bv", "ssc", "as", "us",
                                 "ogc", "rc", "cd", "ud", "rcd", "calcio", "1.", "07", "04", "05", "09", "1846", "1848", "1899", "1900", "1904", "1910"]
        let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "." }).map(String.init).filter { !drop.contains($0) }
        return words.joined().filter { $0.isLetter || $0.isNumber }
    }
    public static func sameName(_ a: String, _ b: String) -> Bool {
        let x = norm(a), y = norm(b)
        guard x.count >= 3, y.count >= 3 else { return !x.isEmpty && x == y }
        return x == y || x.contains(y) || y.contains(x)
    }
    /// Build 46: the alerts the relay can send from the legal sources (scores and game status only). Everything else
    /// (cards, VAR, line-ups, player cards / ratings, NFL turnovers, NHL and the sports with no legal feed) stays in
    /// Settings but says "Not available yet" and cannot be switched on.
    public static let alertKinds: Set<String> = ["soccer.goal", "soccer.kickoff", "soccer.halftime", "soccer.secondhalf", "soccer.fulltime",
                                                 "basketball.start", "basketball.lead", "basketball.close", "basketball.final",
                                                 "football.td", "football.fg", "football.final", "baseball.hr", "baseball.close", "baseball.final"]
    public static func alertAvailable(_ key: String) -> Bool { !on || alertKinds.contains(key) }
    /// Followed-player alerts: goals only (named scorers come from the Bundesliga feed); cards and ratings have no source.
    public static func playerAlertAvailable(_ kind: String) -> Bool { !on || kind == "goal" }
    /// "Line-ups are out": no legal line-up source.
    public static var lineupAlertsAvailable: Bool { !on }

    /// A team / event id from the legal layer ("fd:57", "bdl:14").
    public static func isLegalId(_ id: String) -> Bool { id.hasPrefix("fd:") || id.hasPrefix("bdl:") }

    // MARK: Wikimedia credits (author + licence per file), listed in Settings → Credits.

    public struct PhotoCredit: Codable, Hashable, Sendable {
        public var file: String
        public var author: String
        public var licence: String
        public var subject: String
    }
    private static let creditKey = "b45.photoCredits"
    private static let creditLock = NSLock()
    /// Every Commons file the app has shown, newest first (max 400).
    public static var photoCredits: [PhotoCredit] {
        creditLock.lock(); defer { creditLock.unlock() }
        guard let d = AppGroup.defaults.data(forKey: creditKey), let v = try? JSONDecoder().decode([PhotoCredit].self, from: d) else { return [] }
        return v
    }
    public static func noteCredit(_ c: PhotoCredit) {
        creditLock.lock(); defer { creditLock.unlock() }
        var v = (AppGroup.defaults.data(forKey: creditKey)).flatMap { try? JSONDecoder().decode([PhotoCredit].self, from: $0) } ?? []
        if v.first?.file == c.file { return }
        v.removeAll { $0.file == c.file }
        v.insert(c, at: 0)
        if v.count > 400 { v = Array(v.prefix(400)) }
        if let d = try? JSONEncoder().encode(v) { AppGroup.defaults.set(d, forKey: creditKey) }
    }

    /// Football-data.org's licence asks for this line; shown only on the Credits page.
    public static let footballDataAttribution = "Football data provided by the Football-Data.org API"
}
