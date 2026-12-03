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
}
