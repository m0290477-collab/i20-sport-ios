import Foundation

/// Features that are not polished enough to ship yet stay off (quality over feature count).
enum FeatureFlags {
    static let whatIf = false
    static let watchParty = false
    static let streamDelay = false
    static let timeMachine = false
    static let votes = false
    static let moments = false
    static let whileYouSlept = false
    /// Goal notifications only fire while the app is running; off until server push covers them.
    static let goalAlerts = false
    /// Official league highlight embeds: rights holders block playback in third-party apps (the player shows its own
    /// error page with branding and an outside link), so off until playback is verified per channel.
    /// Build 7 re-check (2026-11-28): every official upload cues, then playVideo() returns error 150 (embedding not
    /// allowed in this player) for Serie A, MLS and Premier League. The card would offer Play and vanish on tap, so it
    /// stays off; the tab says video highlights aren't available and shows our own goal replay.
    static let officialVideo = false
}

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
