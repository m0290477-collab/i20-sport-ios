import Foundation

// MARK: - Build 43 (owner 18:13): seasons are never hardcoded
//
// Every season label and season query comes from the source; when a source gives none, it is worked out here from
// the league's own calendar, so it rolls over by itself every year:
//   • European-style football (Aug–May): "2026/27"; the feed's season id is the start year.
//   • Calendar-year football (MLS, Brazil, Argentina, Japan, China, Korea, the Nordics, Ireland …) and MLB: "2027".
//   • NBA / WNBA-off / NHL / college basketball (Oct–Jun): "2026/27"; the feed's season id is the END year.
//   • NFL / college football (Sep–Feb): "2026"; the feed's season id is the start year.
public enum LeagueSeason {
    public enum Shape { case split, single }

    private static let calendarYearSoccer: Set<String> = ["usa.1", "usa.nwsl", "bra.1", "bra.2", "arg.1", "jpn.1", "chn.1", "kor.1", "nor.1", "swe.1", "fin.1",
                                                          "irl.1", "col.1", "chi.1", "uru.1", "per.1", "ecu.1", "par.1", "bol.1", "ven.1", "isl.1", "can.1"]

    /// Month (1–12) the league's new season starts in, and how its label is written.
    static func calendar(_ leagueKey: String) -> (startMonth: Int, shape: Shape, espnIdIsEndYear: Bool) {
        let parts = leagueKey.split(separator: "/").map(String.init)
        let sport = parts.first ?? "", league = parts.count > 1 ? parts[1] : ""
        switch sport {
        case "basketball":
            if league == "wnba" { return (1, .single, false) }
            return (10, .split, true)           // NBA, college, most leagues: Oct–Jun
        case "hockey": return (10, .split, true)
        case "football": return (9, .single, false)   // NFL, college football: Sep–Feb, named by the start year
        case "baseball": return (1, .single, false)
        case "soccer":
            if calendarYearSoccer.contains(league) { return (1, .single, false) }
            return (7, .split, false)          // European-style: Aug–May (pre-season from July)
        default: return (1, .single, false)
        }
    }

    /// The year the league's current season started in (calendar year for single-year leagues).
    public static func startYear(_ leagueKey: String, at date: Date = Date()) -> Int {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        let y = c.year ?? 2000, m = c.month ?? 1
        let cal = calendar(leagueKey)
        if cal.startMonth == 1 { return y }
        // NFL's season runs into February; anything before the start month belongs to last year's season.
        return m >= cal.startMonth ? y : y - 1
    }

    /// The season id the scores feed uses for the season `date` falls in.
    public static func feedYear(_ leagueKey: String, at date: Date = Date()) -> Int {
        let s = startYear(leagueKey, at: date)
        let cal = calendar(leagueKey)
        return cal.shape == .split && cal.espnIdIsEndYear ? s + 1 : s
    }

    /// "2026/27" or "2027" for the current season.
    public static func label(_ leagueKey: String, at date: Date = Date()) -> String {
        let s = startYear(leagueKey, at: date)
        return calendar(leagueKey).shape == .split ? String(format: "%d/%02d", s, (s + 1) % 100) : String(s)
    }

    /// A source's season text in one style: "2026/2027", "2026-2027", "2026-27" → "2026/27"; "2027" stays; anything
    /// else comes back as it is. Nil/empty → nil (the caller may then use `label`).
    public static func display(_ raw: String?) -> String? {
        guard let s = raw?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        guard let r = try? NSRegularExpression(pattern: "^((?:18|19|20)\\d{2})\\s*[/\\-–]\\s*((?:18|19|20)?\\d{2})$") else { return s }
        if let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let a = Range(m.range(at: 1), in: s), let b = Range(m.range(at: 2), in: s), let y1 = Int(s[a]), let y2 = Int(s[b]) {
            return String(format: "%d/%02d", y1, y2 % 100)
        }
        return s
    }
}
