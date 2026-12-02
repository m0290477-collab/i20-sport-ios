import SwiftUI

// Build 41 (owner IMG_9183: "Favourite players" always showed the same nine stars whatever was picked): the
// suggestions are personal now, from real data only, by source id:
//   1. From your teams   — each followed club's key players (soccer: the club's squad sorted by goals + assists, then
//                          rating; US leagues: the team's own stat leaders), ~4 per team.
//   2. From your leagues — the starred leagues' top scorers (soccer) / stat leaders (NBA, NFL, NHL, MLB).
//   3. Popular           — the global list, last.
// No player twice (same id, or same folded name). Read from the disk copies first, so the step draws at once; the
// teams step prefetches while the user is still picking.

@MainActor
enum PlayerSuggest {
    static let perTeam = 4
    static let perLeague = 5

    /// US leagues' league-wide leaders (relay-free public feed), kept for the session + on disk.
    private static var usLeaders: [String: [FollowedPlayer]] = [:]
    private static var usAsked: Set<String> = []
    static let usLeagues: Set<String> = ["basketball/nba", "football/nfl", "hockey/nhl", "baseball/mlb", "basketball/wnba"]

    /// Everything the players step will need, asked ahead (teams step, onboarding league changes, My Players).
    static func prefetch(_ store: DataStore) {
        let teams = store.prefs.uniqueFollowedTeams
        let leagues = store.prefs.followedLeagues
        Task(priority: .utility) {
            await withTaskGroup(of: Void.self) { g in
                for t in teams.prefix(12) {
                    if t.leagueKey.hasPrefix("soccer/"), CentreStore.supports(t.leagueKey) {
                        g.addTask { await CentreStore.shared.loadTeam(t.leagueKey, name: t.name) }
                    } else if TeamHub.supports(t.leagueKey) {
                        g.addTask { await TeamHubStore.shared.load(t.leagueKey, t.teamId) }
                    }
                }
                for k in leagues.prefix(10) {
                    if CentreStore.supports(k) { g.addTask { await CentreStore.shared.loadLeague(k) } }
                    else if usLeagues.contains(k) { g.addTask { await loadUS(k) } }
                }
            }
        }
    }

    static func loadUS(_ league: String) async {
        if usLeaders[league] == nil, let disk = await DiskCache.shared.read([FollowedPlayer].self, key: "usl|" + league) { usLeaders[league] = disk.value }
        guard usAsked.insert(league).inserted else { return }
        guard let url = URL(string: "https://site.web.api.espn.com/apis/site/v3/sports/\(league)/leaders?limit=\(perLeague)") else { return }
        var req = URLRequest(url: url); req.timeoutInterval = 8
        guard let (d, r) = try? await Upstream.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200, let j = try? J(data: d) else { usAsked.remove(league); return }
        let cats = j["leaders"]["categories"].array
        // Each feed's headline categories first (points / passing yards / goals / home runs), then the rest.
        var out: [FollowedPlayer] = []
        for cat in cats.prefix(6) {
            for a in cat["leaders"].array.prefix(3) {
                let ath = a["athlete"]
                guard let id = ath["id"].string, let name = ath["displayName"].string, !out.contains(where: { $0.playerId == id }) else { continue }
                out.append(FollowedPlayer(playerId: id, source: "espn", name: name, team: ath["team"]["displayName"].string, teamId: ath["team"]["id"].string,
                                          leagueKey: league, photoURL: ath["headshot"]["href"].url, flag: nil, position: LeagueCatalog.league(league)?.shortEn))
            }
            if out.count >= perLeague * 2 { break }
        }
        guard !out.isEmpty else { return }
        usLeaders[league] = out
        await DiskCache.shared.write(out, key: "usl|" + league)
    }

    /// Key players of one followed club (empty when its data is not in yet / not covered).
    static func teamPlayers(_ t: FollowedTeam) -> [FollowedPlayer] {
        if t.leagueKey.hasPrefix("soccer/"), let c = CentreStore.shared.team(t.leagueKey, t.name) {
            let ranked = c.players.filter { !$0.id.isEmpty && $0.id.allSatisfy(\.isNumber) }.sorted { a, b in
                let ka = a.goals + a.assists, kb = b.goals + b.assists
                if ka != kb { return ka > kb }
                return (a.rating ?? 0) > (b.rating ?? 0)
            }
            return ranked.prefix(perTeam).map { p in
                FollowedPlayer(playerId: p.id, source: "fm", name: p.name, team: t.name, teamId: c.fmTeamId, leagueKey: nil,
                               photoURL: PlayerSearch.fotmobPhoto(p.id), flag: nil, position: nil)
            }
        }
        if let h = TeamHubStore.shared.hub(t.leagueKey, t.teamId) {
            var out: [FollowedPlayer] = []
            for l in h.leaders where !l.athleteId.isEmpty && !out.contains(where: { $0.playerId == l.athleteId }) {
                out.append(FollowedPlayer(playerId: l.athleteId, source: "espn", name: l.name, team: t.name, teamId: t.teamId, leagueKey: t.leagueKey,
                                          photoURL: l.photo, flag: nil, position: l.pos))
                if out.count == perTeam { break }
            }
            return out
        }
        return []
    }

    /// Top scorers / leaders of one starred league.
    static func leaguePlayers(_ k: String) -> [FollowedPlayer] {
        if CentreStore.supports(k), let c = CentreStore.shared.league(k) {
            return c.scorers.filter { $0.id.allSatisfy(\.isNumber) }.prefix(perLeague).map { p in
                FollowedPlayer(playerId: p.id, source: "fm", name: p.name, team: p.team, teamId: p.teamId, leagueKey: nil,
                               photoURL: PlayerSearch.fotmobPhoto(p.id), flag: nil, position: nil)
            }
        }
        return Array((usLeaders[k] ?? DiskCache.peek([FollowedPlayer].self, key: "usl|" + k) ?? []).prefix(perLeague))
    }

    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }

    struct Sections { var teams: [FollowHit] = []; var leagues: [FollowHit] = [] }

    /// The two personal sections, deduped against each other and against what is already followed.
    static func sections(_ prefs: UserPrefs) -> Sections {
        var seenIds = Set(prefs.followedPlayers.map(\.id)), seenNames = Set(prefs.followedPlayers.map { fold($0.name) })
        func take(_ p: FollowedPlayer) -> Bool {
            let n = fold(p.name)
            guard !seenIds.contains(p.id), !seenNames.contains(n) else { return false }
            seenIds.insert(p.id); seenNames.insert(n); return true
        }
        var s = Sections()
        for t in prefs.uniqueFollowedTeams { for p in teamPlayers(t) where take(p) { s.teams.append(FollowHit(player: p)) } }
        for k in prefs.followedLeagues { for p in leaguePlayers(k) where take(p) { s.leagues.append(FollowHit(player: p)) } }
        return s
    }
}
