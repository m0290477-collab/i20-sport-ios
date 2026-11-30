import Foundation

/// The bracket entry only shows while a knockout stage can actually exist, so it is never an empty screen.
enum BracketSeason {
    static func isActive(_ leagueKey: String, now: Date = Date()) -> Bool {
        let m = Calendar.current.component(.month, from: now)
        switch leagueKey {
        case "basketball/nba", "hockey/nhl", "basketball/wnba": return (4...6).contains(m) || (leagueKey == "basketball/wnba" && (8...10).contains(m))
        case "football/nfl": return m == 1 || m == 2
        case "football/college-football": return m == 12 || m == 1
        case "basketball/mens-college-basketball": return m == 3 || m == 4
        case "baseball/mlb": return m == 10 || m == 11
        default: return (2...7).contains(m)   // soccer knockout rounds
        }
    }
}
