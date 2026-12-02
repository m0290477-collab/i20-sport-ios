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
        if let o = LeagueCatalog.logoOverride[key] { return URL(string: o) }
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
        .init(key: "soccer/fm.524", nameEn: "Iraqi Stars League", nameAr: "دوري نجوم العراق", shortEn: "ISL", colorHex: "0B7A3E",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/524.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fm.519", nameEn: "Egyptian Premier League", nameAr: "الدوري المصري الممتاز", shortEn: "EPL-EG", colorHex: "B71C1C",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/519.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fm.535", nameEn: "Qatar Stars League", nameAr: "دوري نجوم قطر", shortEn: "QSL", colorHex: "7A1F3D",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/535.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fm.538", nameEn: "UAE Pro League", nameAr: "دوري أدنوك للمحترفين", shortEn: "UAE", colorHex: "00732F",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/538.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fm.530", nameEn: "Botola Pro", nameAr: "البطولة المغربية الاحترافية", shortEn: "Botola", colorHex: "C1272D",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/530.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fm.529", nameEn: "Kuwait Premier League", nameAr: "الدوري الكويتي الممتاز", shortEn: "KPL", colorHex: "007A3D",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/529.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fm.516", nameEn: "Algerian Ligue 1", nameAr: "الرابطة الجزائرية المحترفة الأولى", shortEn: "ALG", colorHex: "006233",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/516.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fm.544", nameEn: "Tunisian Ligue 1", nameAr: "الرابطة التونسية المحترفة الأولى", shortEn: "TUN", colorHex: "C8102E",
              logo: "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/544.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/ksa.kings.cup", nameEn: "Saudi King's Cup", nameAr: "كأس خادم الحرمين الشريفين", shortEn: "KC", colorHex: "006C35",
              logo: "", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/global.gulf_cup", nameEn: "Arabian Gulf Cup", nameAr: "كأس الخليج العربي", shortEn: "GULF", colorHex: "0E4C92",
              logo: "", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/caf.champions", nameEn: "CAF Champions League", nameAr: "دوري أبطال أفريقيا", shortEn: "CAFCL", colorHex: "1F6F3F",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2391.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/afc.cup", nameEn: "AFC Champions League Two", nameAr: "دوري أبطال آسيا 2", shortEn: "ACL2", colorHex: "23407A",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2243.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/afc.asian.cup", nameEn: "AFC Asian Cup", nameAr: "كأس آسيا", shortEn: "ASIA", colorHex: "8A1538",
              logo: "https://a.espncdn.com/combiner/i?img=/i/leaguelogos/soccer/500/2243.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/caf.nations", nameEn: "Africa Cup of Nations", nameAr: "كأس الأمم الأفريقية", shortEn: "AFCON", colorHex: "2E7D32",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/76.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/fifa.worldq.afc", nameEn: "World Cup Qualifying - Asia", nameAr: "تصفيات كأس العالم - آسيا", shortEn: "WCQ-AS", colorHex: "1F4FA8",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/62.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/uefa.europa.conf", nameEn: "Conference League", nameAr: "دوري المؤتمر الأوروبي", shortEn: "UECL", colorHex: "1E8F4E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/20296.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/uefa.nations", nameEn: "UEFA Nations League", nameAr: "دوري الأمم الأوروبية", shortEn: "UNL", colorHex: "0A2240",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2395.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/uefa.super_cup", nameEn: "UEFA Super Cup", nameAr: "كأس السوبر الأوروبي", shortEn: "USC", colorHex: "0A1F5C",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/1272.png", group: "Soccer", hasStandings: false, hasBracket: false),
        .init(key: "soccer/fifa.worldq.uefa", nameEn: "World Cup Qualifying - Europe", nameAr: "تصفيات كأس العالم - أوروبا", shortEn: "WCQ-EU", colorHex: "1F4FA8",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/67.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/uefa.euro", nameEn: "UEFA Euro", nameAr: "كأس أمم أوروبا", shortEn: "EURO", colorHex: "143CDB",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/74.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/fifa.friendly", nameEn: "International Friendlies", nameAr: "مباريات دولية ودية", shortEn: "INTL", colorHex: "3A3A3A",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/53.png", group: "Soccer", hasStandings: false, hasBracket: false),
        .init(key: "soccer/fifa.cwc", nameEn: "FIFA Club World Cup", nameAr: "كأس العالم للأندية", shortEn: "CWC", colorHex: "1F4FA8",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/1932.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/eng.2", nameEn: "Championship", nameAr: "دوري البطولة الإنجليزية", shortEn: "EFL", colorHex: "1C2B5A",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/24.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/eng.3", nameEn: "League One", nameAr: "دوري الدرجة الأولى الإنجليزي", shortEn: "L1-EN", colorHex: "D71920",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/25.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/eng.fa", nameEn: "FA Cup", nameAr: "كأس الاتحاد الإنجليزي", shortEn: "FAC", colorHex: "C8102E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/40.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/eng.league_cup", nameEn: "Carabao Cup", nameAr: "كأس الرابطة الإنجليزية", shortEn: "EFLC", colorHex: "00A650",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/41.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/esp.2", nameEn: "LaLiga 2", nameAr: "الدوري الإسباني الدرجة الثانية", shortEn: "LL2", colorHex: "3E5BA9",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/107.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/esp.copa_del_rey", nameEn: "Copa del Rey", nameAr: "كأس ملك إسبانيا", shortEn: "CDR", colorHex: "A6192E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/80.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/ita.2", nameEn: "Serie B", nameAr: "الدوري الإيطالي الدرجة الثانية", shortEn: "SB", colorHex: "2B3990",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/99.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/ita.coppa_italia", nameEn: "Coppa Italia", nameAr: "كأس إيطاليا", shortEn: "CI", colorHex: "00843D",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2192.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/ger.2", nameEn: "2. Bundesliga", nameAr: "الدوري الألماني الدرجة الثانية", shortEn: "BL2", colorHex: "D20515",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/97.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/ger.dfb_pokal", nameEn: "DFB-Pokal", nameAr: "كأس ألمانيا", shortEn: "DFB", colorHex: "1E5631",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2061.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/fra.2", nameEn: "Ligue 2", nameAr: "الدوري الفرنسي الدرجة الثانية", shortEn: "L2", colorHex: "13294B",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/96.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fra.coupe_de_france", nameEn: "Coupe de France", nameAr: "كأس فرنسا", shortEn: "CDF", colorHex: "002395",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/182.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/ned.1", nameEn: "Eredivisie", nameAr: "الدوري الهولندي", shortEn: "ERE", colorHex: "E3001B",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/11.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/por.1", nameEn: "Liga Portugal", nameAr: "الدوري البرتغالي", shortEn: "LPO", colorHex: "003A70",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/14.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/tur.1", nameEn: "Süper Lig", nameAr: "الدوري التركي", shortEn: "SL", colorHex: "E30A17",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/18.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/bel.1", nameEn: "Belgian Pro League", nameAr: "الدوري البلجيكي", shortEn: "BPL", colorHex: "1C1C5A",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/6.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/sco.1", nameEn: "Scottish Premiership", nameAr: "الدوري الاسكتلندي", shortEn: "SPFL", colorHex: "2B2D7C",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/45.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/gre.1", nameEn: "Greek Super League", nameAr: "الدوري اليوناني", shortEn: "GSL", colorHex: "0D5EAF",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/98.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/aut.1", nameEn: "Austrian Bundesliga", nameAr: "الدوري النمساوي", shortEn: "ABL", colorHex: "C8102E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/5.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/den.1", nameEn: "Danish Superliga", nameAr: "الدوري الدنماركي", shortEn: "DSL", colorHex: "C8102E",
              logo: "", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/nor.1", nameEn: "Eliteserien", nameAr: "الدوري النرويجي", shortEn: "ELI", colorHex: "BA0C2F",
              logo: "", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/swe.1", nameEn: "Allsvenskan", nameAr: "الدوري السويدي", shortEn: "ALLS", colorHex: "005B99",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/16.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/rus.1", nameEn: "Russian Premier League", nameAr: "الدوري الروسي", shortEn: "RPL", colorHex: "C8102E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/106.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/uefa.wchampions", nameEn: "Women's Champions League", nameAr: "دوري أبطال أوروبا للسيدات", shortEn: "UWCL", colorHex: "3A2A7A",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2408.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/eng.w.1", nameEn: "Women's Super League", nameAr: "الدوري الإنجليزي للسيدات", shortEn: "WSL", colorHex: "5B2A86",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2314.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/bra.1", nameEn: "Brasileirão", nameAr: "الدوري البرازيلي", shortEn: "BRA", colorHex: "009C3B",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/85.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/bra.copa_do_brazil", nameEn: "Copa do Brasil", nameAr: "كأس البرازيل", shortEn: "CDB", colorHex: "002776",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/528.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/arg.1", nameEn: "Argentine Primera", nameAr: "الدوري الأرجنتيني", shortEn: "ARG", colorHex: "6CACE4",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/1.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/conmebol.sudamericana", nameEn: "Copa Sudamericana", nameAr: "كأس أمريكا الجنوبية للأندية", shortEn: "SUD", colorHex: "0D3B66",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/1208.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/conmebol.america", nameEn: "Copa América", nameAr: "كوبا أمريكا", shortEn: "CA", colorHex: "0D3B66",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/83.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/concacaf.champions", nameEn: "Concacaf Champions Cup", nameAr: "كأس أبطال كونكاكاف", shortEn: "CCC", colorHex: "1C1C1C",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2298.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/concacaf.gold", nameEn: "Gold Cup", nameAr: "الكأس الذهبية", shortEn: "GOLD", colorHex: "B8860B",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/59.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/usa.nwsl", nameEn: "NWSL", nameAr: "دوري كرة القدم الأمريكي للسيدات", shortEn: "NWSL", colorHex: "0A2342",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2323.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/usa.open", nameEn: "U.S. Open Cup", nameAr: "كأس الولايات المتحدة المفتوحة", shortEn: "USOC", colorHex: "B3122E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/69.png", group: "Soccer", hasStandings: false, hasBracket: true),
        .init(key: "soccer/mex.2", nameEn: "Liga de Expansión MX", nameAr: "دوري التوسع المكسيكي", shortEn: "LEX", colorHex: "1A3C34",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2306.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/col.1", nameEn: "Colombian Primera A", nameAr: "الدوري الكولومبي", shortEn: "COL", colorHex: "FCD116",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/1543.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/chi.1", nameEn: "Chilean Primera", nameAr: "الدوري التشيلي", shortEn: "CHI", colorHex: "D52B1E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/86.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/jpn.1", nameEn: "J1 League", nameAr: "الدوري الياباني", shortEn: "J1", colorHex: "C8102E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2199.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/chn.1", nameEn: "Chinese Super League", nameAr: "الدوري الصيني", shortEn: "CSL", colorHex: "C8102E",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2350.png", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/aus.1", nameEn: "A-League Men", nameAr: "الدوري الأسترالي", shortEn: "ALM", colorHex: "F26522",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/1308.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/ind.1", nameEn: "Indian Super League", nameAr: "الدوري الهندي", shortEn: "ISL-IN", colorHex: "F37021",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/2334.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "soccer/rsa.1", nameEn: "South African Premiership", nameAr: "الدوري الجنوب أفريقي", shortEn: "PSL", colorHex: "007749",
              logo: "", group: "Soccer", hasStandings: true, hasBracket: false),
        .init(key: "soccer/fifa.wwc", nameEn: "FIFA Women's World Cup", nameAr: "كأس العالم للسيدات", shortEn: "WWC", colorHex: "1F4FA8",
              logo: "https://a.espncdn.com/i/leaguelogos/soccer/500/60.png", group: "Soccer", hasStandings: true, hasBracket: true),
        .init(key: "cricket/8044", nameEn: "Big Bash League", nameAr: "دوري بيغ باش للكريكيت", shortEn: "BBL", colorHex: "00A3E0",
              logo: "https://a.espncdn.com/i/leaguelogos/cricket/500/8044.png", group: "Cricket", hasStandings: true, hasBracket: true),
        .init(key: "cricket/21284", nameEn: "Women's Big Bash League", nameAr: "دوري بيغ باش للسيدات", shortEn: "WBBL", colorHex: "6D2077",
              logo: "https://a.espncdn.com/i/leaguelogos/cricket/500/21284.png", group: "Cricket", hasStandings: true, hasBracket: true),
        .init(key: "cricket/20921", nameEn: "International League T20", nameAr: "الدوري الدولي T20 (الإمارات)", shortEn: "ILT20", colorHex: "0B2A5B",
              logo: "https://a.espncdn.com/i/leaguelogos/cricket/500/20921.png", group: "Cricket", hasStandings: true, hasBracket: true),
        .init(key: "basketball/nba", nameEn: "NBA", nameAr: "دوري السلة الأمريكي", shortEn: "NBA", colorHex: "1D428A",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nba.png", group: "Basketball", hasStandings: true, hasBracket: true),
        .init(key: "basketball/wnba", nameEn: "WNBA", nameAr: "دوري السلة للسيدات", shortEn: "WNBA", colorHex: "E4572E",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/wnba.png", group: "Basketball", hasStandings: true, hasBracket: true),
        .init(key: "basketball/mens-college-basketball", nameEn: "NCAA Men's Basketball", nameAr: "سلة الجامعات (رجال)", shortEn: "NCAAM", colorHex: "0A3161",
              logo: "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_MensBasketball.png", group: "Basketball", hasStandings: true, hasBracket: true),
        // Football
        .init(key: "basketball/womens-college-basketball", nameEn: "NCAA Women's Basketball", nameAr: "سلة الجامعات (سيدات)", shortEn: "NCAAW", colorHex: "5B2A86",
              logo: "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_WomensBasketball.png", group: "Basketball", hasStandings: true, hasBracket: true),
        .init(key: "basketball/nbl", nameEn: "NBL (Australia)", nameAr: "الدوري الأسترالي لكرة السلة", shortEn: "NBL", colorHex: "1B1B1B",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nbl.png", group: "Basketball", hasStandings: true, hasBracket: true),
        .init(key: "basketball/fiba", nameEn: "FIBA Basketball World Cup", nameAr: "كأس العالم لكرة السلة", shortEn: "FIBA", colorHex: "003F87",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/fiba.png", group: "Basketball", hasStandings: true, hasBracket: true),
        .init(key: "tennis/atp", nameEn: "ATP Tennis", nameAr: "تنس الرجال", shortEn: "ATP", colorHex: "1F5F3A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-tennis.png", group: "Tennis", hasStandings: false, hasBracket: true),
        .init(key: "tennis/wta", nameEn: "WTA Tennis", nameAr: "تنس السيدات", shortEn: "WTA", colorHex: "5B2A86",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-tennis.png", group: "Tennis", hasStandings: false, hasBracket: true),
        .init(key: "volleyball/mens-college-volleyball", nameEn: "NCAA Men's Volleyball", nameAr: "كرة الطائرة الجامعية (رجال)", shortEn: "NCAAMV", colorHex: "0A3161",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/sports-volleyball-solid.png", group: "Volleyball", hasStandings: false, hasBracket: true),
        .init(key: "volleyball/womens-college-volleyball", nameEn: "NCAA Women's Volleyball", nameAr: "كرة الطائرة الجامعية (سيدات)", shortEn: "NCAAWV", colorHex: "5B2A86",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/sports-volleyball-solid.png", group: "Volleyball", hasStandings: false, hasBracket: true),
        .init(key: "baseball/mlb", nameEn: "MLB", nameAr: "دوري البيسبول", shortEn: "MLB", colorHex: "041E42",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/mlb.png", group: "Baseball", hasStandings: true, hasBracket: true),
        // Individual sports
        .init(key: "baseball/college-baseball", nameEn: "NCAA Baseball", nameAr: "بيسبول الجامعات", shortEn: "NCAAB", colorHex: "0A3161",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-baseball.png", group: "Baseball", hasStandings: true, hasBracket: true),
        .init(key: "rugby/180659", nameEn: "Six Nations", nameAr: "بطولة الأمم الست", shortEn: "6N", colorHex: "0B3D2E",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png", group: "Rugby", hasStandings: true, hasBracket: false),
        .init(key: "rugby/244293", nameEn: "The Rugby Championship", nameAr: "بطولة الرغبي", shortEn: "TRC", colorHex: "1C1C1C",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png", group: "Rugby", hasStandings: false, hasBracket: false),
        .init(key: "rugby/267979", nameEn: "Premiership Rugby", nameAr: "الدوري الإنجليزي للرغبي", shortEn: "PREM", colorHex: "0D2C54",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png", group: "Rugby", hasStandings: true, hasBracket: true),
        .init(key: "rugby/270557", nameEn: "United Rugby Championship", nameAr: "بطولة الرغبي المتحدة", shortEn: "URC", colorHex: "1B2A4A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png", group: "Rugby", hasStandings: true, hasBracket: true),
        .init(key: "rugby/242041", nameEn: "Super Rugby Pacific", nameAr: "سوبر رغبي", shortEn: "SRP", colorHex: "0B1F3A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png", group: "Rugby", hasStandings: true, hasBracket: true),
        .init(key: "rugby/164205", nameEn: "Rugby World Cup", nameAr: "كأس العالم للرغبي", shortEn: "RWC", colorHex: "8A6D3B",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png", group: "Rugby", hasStandings: true, hasBracket: true),
        .init(key: "rugby/289234", nameEn: "Rugby Internationals", nameAr: "مباريات الرغبي الدولية", shortEn: "TEST", colorHex: "2F4F4F",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-rugby.png", group: "Rugby", hasStandings: false, hasBracket: false),
        .init(key: "golf/pga", nameEn: "PGA Tour", nameAr: "جولة الغولف PGA", shortEn: "PGA", colorHex: "0C2340",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/pgatour.png", group: "Golf", hasStandings: false, hasBracket: false),
        // Build 8 (2026-11-28): every further league the free data covers, each verified to return games from
        // the sandbox. Off by default (new installs follow only defaultFollowed; existing users find them in the list).
        // Keys "soccer/fm.<id>" are served by the i20 relay in the same JSON shape (Arab and North African leagues).
        .init(key: "golf/lpga", nameEn: "LPGA Tour", nameAr: "جولة الغولف للسيدات LPGA", shortEn: "LPGA", colorHex: "00205B",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/lpga.png", group: "Golf", hasStandings: false, hasBracket: false),
        .init(key: "golf/eur", nameEn: "DP World Tour", nameAr: "جولة دي بي وورلد", shortEn: "DPWT", colorHex: "0B1F3A",
              logo: "https://a.espncdn.com/combiner/i?img=/i/espn/teamlogos/500/european_tour.png", group: "Golf", hasStandings: false, hasBracket: false),
        .init(key: "golf/liv", nameEn: "LIV Golf", nameAr: "ليف غولف", shortEn: "LIV", colorHex: "111111",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/livgolf.png", group: "Golf", hasStandings: false, hasBracket: false),
        .init(key: "golf/champions-tour", nameEn: "PGA Tour Champions", nameAr: "جولة أبطال PGA", shortEn: "PGAC", colorHex: "0C2340",
              logo: "https://a.espncdn.com/combiner/i?img=/i/espn/teamlogos/500/pga_champions_tour.png", group: "Golf", hasStandings: false, hasBracket: false),
        .init(key: "football/nfl", nameEn: "NFL", nameAr: "دوري كرة القدم الأمريكية", shortEn: "NFL", colorHex: "013369",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nfl.png", group: "Football", hasStandings: true, hasBracket: true),
        .init(key: "football/college-football", nameEn: "College Football", nameAr: "كرة القدم الجامعية", shortEn: "NCAAF", colorHex: "5A2D0C",
              logo: "https://a.espncdn.com/redesign/assets/img/icons/NCAASports_Football.png", group: "Football", hasStandings: true, hasBracket: false),
        // Hockey / Baseball
        .init(key: "football/ufl", nameEn: "UFL", nameAr: "دوري كرة القدم المتحد", shortEn: "UFL", colorHex: "0B2341",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/ufl.png", group: "Football", hasStandings: true, hasBracket: true),
        .init(key: "hockey/nhl", nameEn: "NHL", nameAr: "دوري الهوكي", shortEn: "NHL", colorHex: "5E6A71",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nhl.png", group: "Hockey", hasStandings: true, hasBracket: true),
        .init(key: "hockey/mens-college-hockey", nameEn: "NCAA Men's Hockey", nameAr: "هوكي الجامعات", shortEn: "NCAAH", colorHex: "0A3161",
              logo: "https://a.espncdn.com/redesign/assets/img/icons/ESPN-icon-hockey.png", group: "Hockey", hasStandings: true, hasBracket: true),
        .init(key: "racing/f1", nameEn: "Formula 1", nameAr: "الفورمولا 1", shortEn: "F1", colorHex: "15151E",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/f1.png", group: "Racing", hasStandings: true, hasBracket: false),
        .init(key: "racing/nascar-premier", nameEn: "NASCAR Cup Series", nameAr: "ناسكار", shortEn: "NASCAR", colorHex: "1E1E5A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-NASCAR.png", group: "Racing", hasStandings: true, hasBracket: false),
        .init(key: "racing/irl", nameEn: "IndyCar Series", nameAr: "سلسلة إندي كار", shortEn: "INDY", colorHex: "1D1D1B",
              logo: "https://a.espncdn.com/combiner/i?img=/i/espn/teamlogos/500/indycar_series.png", group: "Racing", hasStandings: true, hasBracket: false),
        .init(key: "racing/nascar-secondary", nameEn: "NASCAR Xfinity Series", nameAr: "ناسكار إكسفينيتي", shortEn: "NXS", colorHex: "1E1E5A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-NASCAR.png", group: "Racing", hasStandings: true, hasBracket: false),
        .init(key: "racing/nascar-truck", nameEn: "NASCAR Truck Series", nameAr: "ناسكار للشاحنات", shortEn: "NCTS", colorHex: "1E1E5A",
              logo: "https://a.espncdn.com/combiner/i?img=/redesign/assets/img/icons/ESPN-icon-NASCAR.png", group: "Racing", hasStandings: true, hasBracket: false),
        .init(key: "mma/ufc", nameEn: "UFC", nameAr: "يو إف سي", shortEn: "UFC", colorHex: "B00000",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/ufc.png", group: "Combat", hasStandings: false, hasBracket: false),
        .init(key: "mma/pfl", nameEn: "PFL", nameAr: "دوري المقاتلين المحترفين PFL", shortEn: "PFL", colorHex: "8B0000",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/pfl.png", group: "Combat", hasStandings: false, hasBracket: false),
        .init(key: "rugby-league/3", nameEn: "NRL", nameAr: "دوري الرغبي الوطني الأسترالي", shortEn: "NRL", colorHex: "00843D",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/nrl.png", group: "Rugby League", hasStandings: true, hasBracket: true),
        .init(key: "australian-football/afl", nameEn: "AFL", nameAr: "دوري كرة القدم الأسترالية", shortEn: "AFL", colorHex: "0A2A6B",
              logo: "https://a.espncdn.com/i/teamlogos/leagues/500/afl.png", group: "Aussie Rules", hasStandings: true, hasBracket: true),
        .init(key: "lacrosse/pll", nameEn: "Premier Lacrosse League", nameAr: "دوري اللاكروس الممتاز", shortEn: "PLL", colorHex: "111111",
              logo: "https://a.espncdn.com/combiner/i?img=/i/teamlogos/leagues/500/pll.png", group: "Lacrosse", hasStandings: true, hasBracket: true),
        .init(key: "lacrosse/nll", nameEn: "National Lacrosse League", nameAr: "دوري اللاكروس الوطني", shortEn: "NLL", colorHex: "0B2A5B",
              logo: "https://a.espncdn.com/guid/5f77fe12-e54f-41a1-904e-77135452f348/logos/default.png", group: "Lacrosse", hasStandings: true, hasBracket: true),
    ]

    public static func league(_ key: String) -> LeagueDef? { all.first { $0.key == key } }
    /// Logos without a dark variant on the image host (404 or not a league-logo path).
    static let noDark: Set<String> = ["mma/ufc", "racing/nascar-premier", "basketball/mens-college-basketball", "football/college-football", "tennis/atp", "tennis/wta",
        "soccer/ksa.kings.cup", "soccer/global.gulf_cup", "soccer/ita.2", "soccer/ita.coppa_italia", "soccer/ger.2", "soccer/gre.1", "soccer/swe.1", "basketball/womens-college-basketball", "hockey/mens-college-hockey", "baseball/college-baseball", "racing/irl", "racing/nascar-secondary", "racing/nascar-truck", "golf/eur", "cricket/21284", "cricket/20921", "rugby/180659", "rugby/244293", "rugby/267979", "rugby/270557", "rugby/242041", "rugby/164205", "rugby/289234", "lacrosse/nll", "volleyball/mens-college-volleyball", "volleyball/womens-college-volleyball"]
    /// Build 9: real logos where the scoreboard only gives a generic sport icon, a placeholder or nothing.
    /// Every URL verified 200 from the sandbox on 2026-11-29. Commons files are public-domain text logos.
    static let logoOverride: [String: String] = [
        "soccer/ksa.kings.cup": "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/9942.png",
        "soccer/global.gulf_cup": "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/329.png",
        "soccer/den.1": "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/46.png",
        "soccer/nor.1": "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/59.png",
        "soccer/rsa.1": "https://images.fotmob.com/image_resources/logo/leaguelogo/dark/537.png",
        "rugby/180659": "https://a.espncdn.com/combiner/i?img=/guid/3c68c9b2-7e7c-3a78-9f96-cb954d22809d/logos/default-dark.png&w=120&h=120",
        "rugby/267979": "https://a.espncdn.com/combiner/i?img=/guid/b207ec86-a61d-31fc-8834-4777d50755aa/logos/default-dark.png&w=120&h=120",
        "rugby/244293": "https://thumb.wikimedia.org/wikipedia/commons/thumb/6/69/The_Rugby_Championship_logo_%28white_background%29.png/250px-The_Rugby_Championship_logo_%28white_background%29.png",
        "rugby/270557": "https://thumb.wikimedia.org/wikipedia/commons/thumb/d/d5/United_Rugby_Championship_logo.png/250px-United_Rugby_Championship_logo.png",
        "rugby/164205": "https://thumb.wikimedia.org/wikipedia/commons/thumb/b/b3/Rugby_World_Cup_Logo.png/250px-Rugby_World_Cup_Logo.png",
        "racing/irl": "https://thumb.wikimedia.org/wikipedia/commons/thumb/f/ff/IndyCar_Series_textlogo.svg/250px-IndyCar_Series_textlogo.svg.png",
        "tennis/atp": "https://thumb.wikimedia.org/wikipedia/commons/thumb/3/3f/ATP_Tour_logo.svg/250px-ATP_Tour_logo.svg.png",
        "tennis/wta": "https://thumb.wikimedia.org/wikipedia/commons/thumb/4/41/WTA_logo.svg/250px-WTA_logo.svg.png",
        "racing/nascar-premier": "https://thumb.wikimedia.org/wikipedia/commons/thumb/c/cb/NASCAR_Cup_Series_logo.svg/250px-NASCAR_Cup_Series_logo.svg.png",
        "racing/nascar-secondary": "https://thumb.wikimedia.org/wikipedia/commons/thumb/b/bf/NASCAR_Xfinity_Series_logo.svg/250px-NASCAR_Xfinity_Series_logo.svg.png",
        "racing/nascar-truck": "https://thumb.wikimedia.org/wikipedia/commons/thumb/2/22/NASCAR_Craftsman_Truck_Series_logo.svg/250px-NASCAR_Craftsman_Truck_Series_logo.svg.png",
        "hockey/mens-college-hockey": "https://thumb.wikimedia.org/wikipedia/commons/thumb/d/dd/NCAA_logo.svg/250px-NCAA_logo.svg.png",
        "baseball/college-baseball": "https://thumb.wikimedia.org/wikipedia/commons/thumb/d/dd/NCAA_logo.svg/250px-NCAA_logo.svg.png",
        "volleyball/mens-college-volleyball": "https://thumb.wikimedia.org/wikipedia/commons/thumb/d/dd/NCAA_logo.svg/250px-NCAA_logo.svg.png",
        "volleyball/womens-college-volleyball": "https://thumb.wikimedia.org/wikipedia/commons/thumb/d/dd/NCAA_logo.svg/250px-NCAA_logo.svg.png",
    ]
    /// Dark-ink logos drawn on a light disc so they read on the night background.
    public static let lightPlate: Set<String> = ["rugby/270557", "rugby/244293", "racing/irl", "tennis/atp", "racing/nascar-secondary"]
    /// No free logo exists: a designed sport badge in the league colour (never initials).
    public static let sportBadge: Set<String> = ["rugby/242041", "rugby/289234", "cricket/21284", "cricket/20921"]

    /// Build 9 live audit (2026-11-29): competitions whose free feed carries only final scores (no in-play minute,
    /// events or periods). They show "Results only" and are left out of onboarding. Everything else refreshes live.
    public static let resultsOnly: Set<String> = ["soccer/fra.coupe_de_france"]
    public static func isResultsOnly(_ key: String) -> Bool { resultsOnly.contains(key) }

    /// Build 41 (owner): NFL joins the pre-starred set (new installs / Skip only; saved picks are never touched).
    public static let defaultFollowed = ["soccer/eng.1", "soccer/esp.1", "soccer/uefa.champions", "basketball/nba", "football/nfl"]

    /// Build 41 (owner): ONE shared popularity order for every league list (onboarding, leagues list / search
    /// defaults, the tail of the user's own order). Most-followed first: the owner's top order, then the rest of
    /// soccer by popularity, then other sports' top competitions, then smaller ones. A key not listed keeps
    /// catalogue order after every listed key.
    public static let popularity: [String] = [
        "soccer/eng.1", "soccer/uefa.champions", "soccer/esp.1", "basketball/nba", "football/nfl",
        "soccer/ita.1", "soccer/ger.1", "soccer/fra.1", "soccer/uefa.europa", "baseball/mlb", "hockey/nhl",
        "soccer/ksa.1", "soccer/usa.1", "soccer/mex.1", "soccer/fifa.world", "soccer/ned.1", "soccer/por.1", "soccer/tur.1",
        "soccer/afc.champions",
        // rest of soccer
        "soccer/conmebol.libertadores", "soccer/bra.1", "soccer/arg.1", "soccer/uefa.europa.conf", "soccer/uefa.nations",
        "soccer/uefa.euro", "soccer/conmebol.america", "soccer/fifa.cwc", "soccer/eng.fa", "soccer/esp.copa_del_rey",
        "soccer/eng.league_cup", "soccer/ita.coppa_italia", "soccer/ger.dfb_pokal", "soccer/fifa.worldq.uefa", "soccer/fifa.worldq.afc",
        "soccer/afc.asian.cup", "soccer/caf.nations", "soccer/caf.champions", "soccer/sco.1", "soccer/bel.1", "soccer/eng.2",
        "soccer/fm.519", "soccer/fm.530", "soccer/fm.538", "soccer/fm.535", "soccer/fm.524", "soccer/fm.516", "soccer/fm.544", "soccer/fm.529",
        "soccer/ksa.kings.cup", "soccer/global.gulf_cup", "soccer/afc.cup", "soccer/concacaf.champions", "soccer/concacaf.gold",
        "soccer/conmebol.sudamericana", "soccer/bra.copa_do_brazil", "soccer/uefa.super_cup", "soccer/fifa.friendly",
        "soccer/jpn.1", "soccer/chn.1", "soccer/aus.1", "soccer/ind.1", "soccer/col.1", "soccer/chi.1", "soccer/gre.1", "soccer/aut.1",
        "soccer/den.1", "soccer/nor.1", "soccer/swe.1", "soccer/rus.1", "soccer/rsa.1", "soccer/esp.2", "soccer/ita.2", "soccer/ger.2",
        "soccer/fra.2", "soccer/eng.3", "soccer/mex.2", "soccer/uefa.wchampions", "soccer/eng.w.1", "soccer/usa.nwsl", "soccer/fifa.wwc",
        "soccer/usa.open", "soccer/fra.coupe_de_france",
        // other sports' top competitions
        "racing/f1", "mma/ufc", "tennis/atp", "tennis/wta", "basketball/mens-college-basketball", "football/college-football",
        "golf/pga", "cricket/8044", "rugby/164205", "rugby/180659", "basketball/wnba", "racing/nascar-premier", "basketball/fiba",
        "cricket/20921", "rugby/244293", "rugby/267979", "rugby/270557", "rugby-league/3", "australian-football/afl", "golf/liv",
        "golf/eur", "golf/lpga", "racing/irl", "mma/pfl", "basketball/nbl", "hockey/mens-college-hockey", "baseball/college-baseball",
        "basketball/womens-college-basketball", "football/ufl", "rugby/242041", "rugby/289234", "cricket/21284", "golf/champions-tour",
        "racing/nascar-secondary", "racing/nascar-truck", "lacrosse/pll", "lacrosse/nll", "volleyball/mens-college-volleyball",
        "volleyball/womens-college-volleyball",
    ]
    private static let popIndex: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, k) in popularity.enumerated() where m[k] == nil { m[k] = i }
        let base = popularity.count
        for (i, d) in all.enumerated() where m[d.key] == nil { m[d.key] = base + i }
        return m
    }()
    /// Lower = more followed.
    public static func popRank(_ key: String) -> Int { popIndex[key] ?? Int.max }
    /// Every catalogue league, most-followed first.
    public static let byPopularity: [LeagueDef] = all.sorted { popRank($0.key) < popRank($1.key) }
    public static func sortedByPopularity(_ keys: [String]) -> [String] {
        keys.enumerated().sorted { (a, b) in
            let ra = popRank(a.element), rb = popRank(b.element)
            return ra != rb ? ra < rb : a.offset < b.offset
        }.map(\.element)
    }
    /// Build 41: cups, continental and international competitions (soccer) — the team picker lists their clubs only
    /// when no domestic league above already showed them.
    public static func isCupOrContinental(_ key: String) -> Bool {
        guard key.hasPrefix("soccer/") else { return key == "basketball/fiba" }
        let k = String(key.dropFirst("soccer/".count))
        if k.hasPrefix("fm.") { return false }
        if k.range(of: #"^(uefa|fifa|afc|caf|conmebol|concacaf|global)\."#, options: .regularExpression) != nil { return true }
        return k.range(of: #"(cup|copa|coppa|coupe|pokal|\.fa$|\.open$)"#, options: .regularExpression) != nil
    }
}

/// pop-order (owner, 2026-12-01): presentation order of clubs by GLOBAL popularity — the audits'
/// follower ranking (CIES Football Observatory, May 2026, cross-checked in the 2026-12-01 audits).
/// Ranked clubs come first: the world top 10 across leagues, then the club's own league list;
/// every other club keeps alphabetical order after them. ORDER ONLY — the same clubs in the same
/// lists; read solely by the sorts in ESPNClient.teams, DataStore's team-list installs, onboarding
/// team search and the global search Teams section.
public enum ClubPopularity {
    /// World top 10 by combined followers (folded names), in order.
    static let world: [String] = ["real madrid", "barcelona", "manchester united", "paris saint germain",
                                  "manchester city", "liverpool", "bayern munich", "juventus", "chelsea", "arsenal"]
    /// Ranked clubs per league (folded names), in popularity order.
    static let leagues: [String: [String]] = [
        "soccer/eng.1": ["manchester united", "manchester city", "liverpool", "chelsea", "arsenal", "tottenham hotspur"],
        "soccer/esp.1": ["real madrid", "barcelona", "atletico madrid"],
        "soccer/ita.1": ["juventus", "ac milan", "inter", "internazionale", "roma"],
        "soccer/ger.1": ["bayern munich", "borussia dortmund"],
        "soccer/fra.1": ["paris saint germain"],
        "soccer/ksa.1": ["al nassr", "al hilal", "al ittihad", "al ahli"],
        "soccer/fm.519": ["al ahly", "zamalek", "pyramids"],
        "soccer/usa.1": ["inter miami"],
        "basketball/nba": ["los angeles lakers", "golden state warriors", "chicago bulls", "cleveland cavaliers",
                           "miami heat", "houston rockets", "boston celtics", "san antonio spurs"],
        "football/nfl": ["dallas cowboys", "new england patriots", "philadelphia eagles", "kansas city chiefs",
                         "pittsburgh steelers", "san francisco 49ers", "green bay packers"],
        "baseball/mlb": ["new york yankees", "los angeles dodgers", "boston red sox", "chicago cubs",
                         "toronto blue jays", "atlanta braves", "new york mets"],
        "hockey/nhl": ["chicago blackhawks", "pittsburgh penguins", "boston bruins", "toronto maple leafs",
                       "new york rangers", "montreal canadiens", "detroit red wings"],
    ]

    /// Same folding as SearchIndex.fold (kept local: the Shared layer cannot see the app layer).
    static func fold(_ s: String) -> String {
        var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en")).lowercased()
        for (a, b) in [("ø", "o"), ("æ", "ae"), ("ß", "ss"), ("ł", "l"), ("đ", "d"), ("ı", "i")] { t = t.replacingOccurrences(of: a, with: b) }
        let mapped = t.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }

    /// Index of the club in a ranked list, matching on whole words ("as roma" matches "roma",
    /// "inter miami cf" matches "inter miami"); nil when the club is not ranked there.
    private static func rank(of folded: String, in list: [String]) -> Int? {
        let padded = " " + folded + " "
        return list.firstIndex { padded.contains(" " + $0 + " ") }
    }

    /// Lower sorts earlier: world top 10 first, then the club's own league rank, unranked last.
    public static func key(leagueKey: String, name: String) -> Int {
        let f = fold(name)
        if let w = rank(of: f, in: world) { return w }
        if let l = leagues[leagueKey], let r = rank(of: f, in: l) { return 100 + r }
        return Int.max
    }

    /// Popularity order for one league's team list; unranked clubs stay alphabetical after the ranked ones.
    public static func sort(_ teams: [TeamInfo], leagueKey: String) -> [TeamInfo] {
        teams.sorted { a, b in
            let ka = key(leagueKey: leagueKey, name: a.name), kb = key(leagueKey: leagueKey, name: b.name)
            return ka != kb ? ka < kb : a.name < b.name
        }
    }
}
