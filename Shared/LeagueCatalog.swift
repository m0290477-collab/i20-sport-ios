import Foundation

/// A league the app knows how to load from ESPN's public site API.
/// `key` is "{sport}/{league}" exactly as used in https://site.api.espn.com/apis/site/v2/sports/{key}/scoreboard
public struct LeagueDef: Codable, Hashable, Sendable, Identifiable {
    public var id: String { key }
    public let key: String
    public let nameEn: String
    public let nameAr: String
    public let shortEn: String
    public let colorHex: String          // full-screen tint for the league page
    public let logo: String              // verified ESPN logo URL (2026-11-28)
    public let group: String             // "Soccer", "Basketball", ...
    public let hasStandings: Bool
    public let hasBracket: Bool

    public var sport: Sport { Sport(rawValue: String(key.split(separator: "/").first ?? "")) ?? .soccer }
    /// Small (120 px) dark-background variant from the image resizer: 2–19 KB instead of 12–130 KB, so the
    /// whole catalogue loads at once. Dark variants exist for most leagues (verified 200, 2026-11-28).
    public var logoURL: URL? {
        guard let r = logo.range(of: "espncdn.com") else { return URL(string: logo) }
        var path = String(logo[r.upperBound...]).replacingOccurrences(of: "/combiner/i?img=", with: "")
        if !LeagueCatalog.noDark.contains(key) { path = path.replacingOccurrences(of: "/500/", with: "/500-dark/") }
        return URL(string: "https://a.espncdn.com/combiner/i?img=\(path)&w=120&h=120")
    }
    /// Initials for the placeholder disc ("Premier League" → "PL", "NBA" → "NBA").
    public var initials: String {
        if shortEn.count <= 4, shortEn == shortEn.uppercased() { return shortEn }
        let words = nameEn.split(separator: " ").filter { $0.first?.isUppercase == true || $0.first?.isNumber == true }
        return String(words.prefix(3).compactMap(\.first)).uppercased()
    }
    public func name(_ lang: AppLanguage) -> String { lang == .arabic ? nameAr : nameEn }
}

public enum LeagueCatalog {
    public static let all: [LeagueDef] = [
        // Soccer
        .init(key: "soccer/eng.1", nameEn: "Premier League", nameAr: "الدوري الإنجليزي", shortEn: "EPL", colorHex: "3D195B",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/23.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/esp.1", nameEn: "LaLiga", nameAr: "الدوري الإسباني", shortEn: "LaLiga", colorHex: "C8102E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/15.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/ita.1", nameEn: "Serie A", nameAr: "الدوري الإيطالي", shortEn: "Serie A", colorHex: "0B3D91",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/12.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/ger.1", nameEn: "Bundesliga", nameAr: "الدوري الألماني", shortEn: "BUND", colorHex: "D20515",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/10.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fra.1", nameEn: "Ligue 1", nameAr: "الدوري الفرنسي", shortEn: "L1", colorHex: "091C3E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/9.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/uefa.champions", nameEn: "Champions League", nameAr: "دوري أبطال أوروبا", shortEn: "UCL", colorHex: "0A1F5C",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/uefa.europa", nameEn: "Europa League", nameAr: "الدوري الأوروبي", shortEn: "UEL", colorHex: "F26522",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2310.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/ksa.1", nameEn: "Saudi Pro League", nameAr: "دوري روشن السعودي", shortEn: "SPL", colorHex: "006C35",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2488.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/afc.champions", nameEn: "AFC Champions League Elite", nameAr: "دوري أبطال آسيا للنخبة", shortEn: "ACL", colorHex: "1B3A6B",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2200.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/usa.1", nameEn: "MLS", nameAr: "الدوري الأمريكي", shortEn: "MLS", colorHex: "B3122E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/19.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/mex.1", nameEn: "Liga MX", nameAr: "الدوري المكسيكي", shortEn: "LMX", colorHex: "1A3C34",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/22.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/conmebol.libertadores", nameEn: "Copa Libertadores", nameAr: "كأس ليبرتادوريس", shortEn: "LIB", colorHex: "1C1C1C",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/58.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/fifa.world", nameEn: "FIFA World Cup", nameAr: "كأس العالم", shortEn: "WC", colorHex: "1F4FA8",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/4.png", group: "Soccer", hasStandings: true, hasBracket: true),
        // Basketball
        .init(key: "basketball/nba", nameEn: "NBA", nameAr: "دوري السلة الأمريكي", shortEn: "NBA", colorHex: "1D428A",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nba.png", group: "Basketball", hasStandings: true, hasBracket: true),
        .init(key: "basketball/wnba", nameEn: "WNBA", nameAr: "دوري السلة للسيدات", shortEn: "WNBA", colorHex: "E4572E",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/wnba.png", group: "Basketball", hasStandings: true, hasBracket: true),
        .init(key: "basketball/mens-college-basketball", nameEn: "NCAA Men's Basketball", nameAr: "سلة الجامعات (رجال)", shortEn: "NCAAM", colorHex: "0A3161",
              logo: "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_MensBasketball.png", group: "Basketball", hasStandings: true, hasBracket: true),
        // Football
        .init(key: "football/nfl", nameEn: "NFL", nameAr: "دوري كرة القدم الأمريكية", shortEn: "NFL", colorHex: "013369",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nfl.png", group: "Football", hasStandings: true, hasBracket: true),
        .init(key: "football/college-football", nameEn: "College Football", nameAr: "كرة القدم الجامعية", shortEn: "NCAAF", colorHex: "5A2D0C",
              logo: "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_Football.png", group: "Football", hasStandings: true, hasBracket: false),
        // Hockey / Baseball
        .init(key: "hockey/nhl", nameEn: "NHL", nameAr: "دوري الهوكي", shortEn: "NHL", colorHex: "5E6A71",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nhl.png", group: "Hockey", hasStandings: true, hasBracket: true),
        .init(key: "baseball/mlb", nameEn: "MLB", nameAr: "دوري البيسبول", shortEn: "MLB", colorHex: "041E42",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/mlb.png", group: "Baseball", hasStandings: true, hasBracket: true),
        // Individual sports
        .init(key: "mma/ufc", nameEn: "UFC", nameAr: "يو إف سي", shortEn: "UFC", colorHex: "B00000",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/ufc.png", group: "Combat", hasStandings: false, hasBracket: false),
        .init(key: "racing/f1", nameEn: "Formula 1", nameAr: "الفورمولا 1", shortEn: "F1", colorHex: "15151E",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/f1.png", group: "Racing", hasStandings: false, hasBracket: false),
        .init(key: "racing/nascar-premier", nameEn: "NASCAR Cup Series", nameAr: "ناسكار", shortEn: "NASCAR", colorHex: "1E1E5A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-NASCAR.png", group: "Racing", hasStandings: false, hasBracket: false),
        .init(key: "tennis/atp", nameEn: "ATP Tennis", nameAr: "تنس الرجال", shortEn: "ATP", colorHex: "1F5F3A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-tennis.png", group: "Tennis", hasStandings: false, hasBracket: true),
        .init(key: "tennis/wta", nameEn: "WTA Tennis", nameAr: "تنس السيدات", shortEn: "WTA", colorHex: "5B2A86",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-tennis.png", group: "Tennis", hasStandings: false, hasBracket: true),
        .init(key: "golf/pga", nameEn: "PGA Tour", nameAr: "جولة الغولف PGA", shortEn: "PGA", colorHex: "0C2340",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/pgatour.png", group: "Golf", hasStandings: false, hasBracket: false),
    ]

    public static func league(_ key: String) -> LeagueDef? { all.first { $0.key == key } }
    /// Logos without a dark variant on the image host (404 or not a league-logo path).
    static let noDark: Set<String> = ["mma/ufc", "racing/nascar-premier", "basketball/mens-college-basketball", "football/college-football", "tennis/atp", "tennis/wta"]
    public static let defaultFollowed = ["soccer/eng.1", "soccer/esp.1", "soccer/uefa.champions", "basketball/nba"]
}
