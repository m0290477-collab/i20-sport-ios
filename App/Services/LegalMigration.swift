import Foundation

/// Build 45: moving an installed app (build ≤ 44) onto the legal data layer.
/// 1. Once, before anything reads a saved copy: the saved boards, game pages, team pages, people pages, crests and
///    pictures from the old feeds are deleted (they carry the old feeds' ids, crests and headshots).
/// 2. Saved favourites (followed teams, and the team keys of spoiler / Live Activity / muted / bell settings) move from
///    the old feed's team ids to the legal layer's ids ("fd:57", "bdl:14") by name, league by league, so they keep
///    working. A team whose league has no legal team list (or whose name has no match) is left as it was.
@MainActor
enum LegalMigration {
    private static let purgedKey = "b45.legal.purged.v1"
    private static let mappedKey = "b45.legal.favMapped.v1"
    private static let playersKey = "b45.legal.playersMapped.v1"

    /// Synchronous, first thing at launch (DataStore.init).
    static func purgeOnce() {
        guard LegalData.on, !UserDefaults.standard.bool(forKey: purgedKey) else { return }
        let fm = FileManager.default
        var dirs: [URL] = [AppGroup.containerURL.appendingPathComponent("i20cache", isDirectory: true),
                           AppGroup.containerURL.appendingPathComponent("crests", isDirectory: true)]
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            dirs += ["days", "img"].map { caches.appendingPathComponent($0, isDirectory: true) }
        }
        for d in dirs {
            guard let items = try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil) else { continue }
            for f in items { try? fm.removeItem(at: f) }
        }
        UserDefaults.standard.set(true, forKey: purgedKey)
    }

    /// After launch, in the background of the first frames. Retries on the next launch until every league that has a
    /// legal team list was read once.
    static func migrateFavourites(_ store: DataStore) async {
        guard LegalData.on, !UserDefaults.standard.bool(forKey: mappedKey) else { return }
        let old = store.prefs.followedTeams.filter { !LegalData.isLegalId($0.teamId) && LegalData.teamsCovered($0.leagueKey) }
        var map: [String: FollowedTeam] = [:]   // "league#oldId" -> new team
        var complete = true
        for league in Set(old.map(\.leagueKey)) {
            guard let list = try? await ESPNClient.shared.teams(league), !list.isEmpty else { complete = false; continue }
            for t in old where t.leagueKey == league {
                let hit = list.first { LegalData.norm($0.name) == LegalData.norm(t.name) }
                    ?? list.first { LegalData.sameName($0.name, t.name) || LegalData.sameName($0.shortName, t.name) }
                    ?? (t.abbreviation.isEmpty ? nil : list.first { $0.abbreviation.caseInsensitiveCompare(t.abbreviation) == .orderedSame && LegalData.sameName($0.shortName, t.name) })
                guard let hit else { continue }
                map[t.leagueKey + "#" + t.teamId] = FollowedTeam(teamId: hit.id, leagueKey: league, name: t.name, abbreviation: hit.abbreviation.isEmpty ? t.abbreviation : hit.abbreviation,
                                                                 logoURL: hit.logoURL, colorHex: t.colorHex)
            }
        }
        if !map.isEmpty {
            var p = store.prefs
            // The same club followed under a second (cup) league keeps its id there: soccer ids are one space per source.
            let idMap = Dictionary(map.map { ($0.key.split(separator: "#").last.map(String.init) ?? "", $0.value.teamId) }, uniquingKeysWith: { a, _ in a })
            p.followedTeams = p.followedTeams.map { t in
                if let n = map[t.leagueKey + "#" + t.teamId] { return n }
                if t.leagueKey.hasPrefix("soccer/"), !LegalData.isLegalId(t.teamId), LegalData.covered(t.leagueKey), let nid = idMap[t.teamId] {
                    var c = t; c.teamId = nid; return c
                }
                return t
            }
            func remap(_ keys: Set<String>) -> Set<String> {
                Set(keys.map { k in
                    if let n = map[k] { return n.leagueKey + "#" + n.teamId }
                    return k
                })
            }
            p.spoilerTeams = remap(p.spoilerTeams)
            p.liveActivityTeams = remap(p.liveActivityTeams)
            p.mutedTeams = remap(p.mutedTeams)
            p.alertSubs = p.alertSubs.map { s in
                guard s.scope == .team, let n = map[s.leagueKey + "#" + s.targetId] else { return s }
                var c = s; c.targetId = n.teamId; c.logoURL = n.logoURL; return c
            }
            store.prefs = p
        }
        if complete { UserDefaults.standard.set(true, forKey: mappedKey) }
    }

    /// Followed players move to the legal layer's ids ("fd:…" football squads, "bdl:…" NHL rosters) by name: the
    /// player's club is found by name in its league's legal team list (football players without a league: the
    /// leagues of the followed teams, then the big leagues), then the player by name in that club's current squad.
    /// A player with no match (NBA / NFL / MLB have no free rosters, or he left the club) keeps his saved entry; alerts
    /// for him still match by name on the relay. Retries on later launches until every league answered once.
    static func migratePlayers(_ store: DataStore) async {
        guard LegalData.on, !UserDefaults.standard.bool(forKey: playersKey) else { return }
        let old = store.prefs.followedPlayers.filter { !LegalData.isLegalId($0.playerId) }
        var map: [String: FollowedPlayer] = [:]   // old FollowedPlayer.id -> new
        var complete = true
        let big = ["soccer/eng.1", "soccer/esp.1", "soccer/ita.1", "soccer/ger.1", "soccer/fra.1", "soccer/ned.1", "soccer/por.1", "soccer/bra.1", "soccer/eng.2"]
        let followedSoccer = store.prefs.followedTeams.map(\.leagueKey).filter { LegalData.soccer.contains($0) }
        var teamLists: [String: [TeamInfo]] = [:]
        for p in old {
            guard let club = p.team, !club.isEmpty else { continue }
            var leagues: [String] = []
            if let lk = p.leagueKey, LegalData.teamsCovered(lk) { leagues = [lk] }
            else if p.leagueKey == nil || p.leagueKey?.hasPrefix("soccer") == true || p.source == "fm" {
                var seen = Set<String>(); leagues = (followedSoccer + big).filter { seen.insert($0).inserted }
            }
            for lg in leagues {
                if teamLists[lg] == nil {
                    guard let list = try? await ESPNClient.shared.teams(lg), !list.isEmpty else { complete = false; continue }
                    teamLists[lg] = list
                }
                let list = teamLists[lg] ?? []
                guard let t = list.first(where: { LegalData.norm($0.name) == LegalData.norm(club) })
                        ?? list.first(where: { LegalData.sameName($0.name, club) || LegalData.sameName($0.shortName, club) }) else { continue }
                let roster = await ESPNClient.shared.legalRoster(lg, teamId: t.id)
                let want = LegalData.norm(p.name)
                let exact = roster.filter { LegalData.norm($0.name) == want }
                let loose = roster.filter { LegalData.sameName($0.name, p.name) }
                guard let r = exact.first ?? (loose.count == 1 ? loose.first : nil) else { continue }
                map[p.id] = FollowedPlayer(playerId: r.id, source: "legal", name: p.name, team: p.team, teamId: t.id, leagueKey: lg,
                                           photoURL: nil, flag: p.flag, position: p.position ?? r.position)
                break
            }
        }
        if !map.isEmpty {
            var pr = store.prefs
            let oldIds = Dictionary(old.compactMap { o in map[o.id].map { (o.playerId, $0.playerId) } }, uniquingKeysWith: { a, _ in a })
            var seen = Set<String>()
            pr.followedPlayers = pr.followedPlayers.map { map[$0.id] ?? $0 }.filter { seen.insert($0.id).inserted }
            pr.mutedPlayers = Set(pr.mutedPlayers.map { oldIds[$0] ?? $0 })
            store.prefs = pr
        }
        if complete { UserDefaults.standard.set(true, forKey: playersKey) }
    }

    /// Build 46: followed players still on an old id (NBA / NFL / MLB had no free rosters in build 45, or a football
    /// player whose club list did not match) move to the legal player index's id by name: an exact name in his league
    /// (any league when unknown); with two or more such names, the one at his club. No match keeps the saved entry.
    /// Retries on later launches while the relay's index is still being built.
    private static let indexKey = "b46.legal.playersIndexed.v1"
    static func migratePlayersByIndex(_ store: DataStore) async {
        guard LegalData.on, !UserDefaults.standard.bool(forKey: indexKey) else { return }
        let old = store.prefs.followedPlayers.filter { !LegalData.isLegalId($0.playerId) }
        if old.isEmpty { UserDefaults.standard.set(true, forKey: indexKey); return }
        var map: [String: FollowedPlayer] = [:]
        var complete = true
        for p in old {
            var q = ["q": p.name, "limit": "40"]
            if let lk = p.leagueKey, LegalData.teamsCovered(lk) { q["league"] = lk }
            guard let j = await RelayClient.shared.get("x/legal/players/search", q, timeout: 12) else { complete = false; continue }
            if j["partial"].bool == true { complete = false }
            let want = LegalData.norm(p.name)
            let exact = j["players"].array.filter { LegalData.norm($0["name"].string ?? "") == want }
            let club = p.team ?? ""
            let atClub = club.isEmpty ? [] : exact.filter { LegalData.sameName($0["team"].string ?? "", club) }
            guard let r = atClub.count == 1 ? atClub.first : (exact.count == 1 ? exact.first : nil),
                  let id = r["id"].string else { continue }
            map[p.id] = FollowedPlayer(playerId: id, source: "legal", name: p.name, team: r["team"].string ?? p.team, teamId: r["teamId"].string,
                                       leagueKey: r["league"].string ?? p.leagueKey, photoURL: nil, flag: p.flag, position: p.position ?? r["pos"].string)
        }
        if !map.isEmpty {
            var pr = store.prefs
            let oldIds = Dictionary(old.compactMap { o in map[o.id].map { (o.playerId, $0.playerId) } }, uniquingKeysWith: { a, _ in a })
            var seen = Set<String>()
            pr.followedPlayers = pr.followedPlayers.map { map[$0.id] ?? $0 }.filter { seen.insert($0.id).inserted }
            pr.mutedPlayers = Set(pr.mutedPlayers.map { oldIds[$0] ?? $0 })
            store.prefs = pr
            MatchAlerts.scheduleSync()
        }
        if complete { UserDefaults.standard.set(true, forKey: indexKey) }
    }
}
