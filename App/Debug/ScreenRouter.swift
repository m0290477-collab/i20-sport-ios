import SwiftUI

#if DEBUG
/// Debug-only screen router used by the Codemagic "ios-screens" workflow.
/// Launch with `-screen home|onboarding|league|nba|game|player|legends|legend|settings|customize`
/// (optionally `-lang ar`) to land directly on a screen for an automated screenshot.
@MainActor
enum ScreenRouter {
    static var requested: String? {
        let s = UserDefaults.standard.string(forKey: "screen")
        return (s?.isEmpty ?? true) ? nil : s
    }

    static func apply(_ screen: String, store: DataStore, router: Router) async {
        var p = store.prefs
        if UserDefaults.standard.string(forKey: "lang") == "ar" { p.language = .arabic } else { p.language = .english }
        if screen == "onboarding" {
            p.onboarded = false
            store.prefs = p
            router.showOnboarding = true
            return
        }
        p.onboarded = true
        if p.followedLeagues.isEmpty { p.followedLeagues = LeagueCatalog.defaultFollowed }
        if p.followedTeams.isEmpty {
            p.followedTeams = [FollowedTeam(teamId: "86", leagueKey: "soccer/esp.1", name: "Real Madrid", abbreviation: "RMA",
                                            logoURL: URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/86.png"), colorHex: "FEBE10")]
        }
        store.prefs = p
        switch screen {
        case "league": router.page = .league("soccer/eng.1")
        case "nba": router.page = .league("basketball/nba")
        case "legends": router.page = .legends
        case "legend": router.page = .legends; router.legendSheet = "messi"
        case "settings": router.showSettings = true
        case "customize": router.showCustomize = true
        case "team": router.teamSheet = TeamRef(leagueKey: "soccer/esp.1", teamId: "86")
        case "player": router.playerSheet = PlayerRef(leagueKey: "basketball/nba", athleteId: "1966", name: "LeBron James")
        case "game":
            // Prefer a live game, then a finished one, then anything.
            var pool: [Game] = []
            for day in [DayTab.today, .yesterday] {
                for k in p.followedLeagues {
                    await store.loadScoreboard(k, day)
                    pool += store.games(k, day).filter { $0.sport.isTeamSport && $0.competitors.count == 2 }
                }
                if pool.contains(where: { $0.state != .pre }) { break }
            }
            let pick = pool.first(where: { $0.isLive }) ?? pool.first(where: { $0.state == .post }) ?? pool.first
            if let g = pick {
                let list = pool.filter { $0.leagueKey == g.leagueKey }
                router.open(list, at: g)
            }
        default: router.page = .home
        }
    }
}
#endif
