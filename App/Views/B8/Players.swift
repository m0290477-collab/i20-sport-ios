import SwiftUI

// MARK: - Favourite players (build 8): search with photos, follow, Home row

/// One search hit, from either data source, ready to follow.
struct FollowHit: Identifiable, Hashable {
    var id: String { player.id }
    let player: FollowedPlayer
}

@MainActor
enum PlayerSearch {
    nonisolated static func fotmobPhoto(_ id: String) -> URL? { URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") }

    /// Soccer players come from the relay's player search (club, shirt number, flag, photo); every other sport from
    /// the public athlete search, kept only when its league is one the app carries.
    static func search(_ q: String) async -> [FollowHit] {
        let term = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else { return [] }
        async let soccer = soccerHits(term)
        async let others = otherHits(term)
        let a = await soccer, b = await others
        var seen = Set<String>()
        // Build 13: one ranking across both sources (exact surname + stars first).
        let followed = Set(DataStore.shared.prefs.followedTeams.map(\.teamId))
        return PlayerRank.sort((a + b).filter { seen.insert($0.id).inserted }, query: term, name: \.player.name,
                               followed: { h in h.player.teamId.map(followed.contains) ?? false },
                               rank: { h in h.player.source == "fm" ? (SearchIndex.shared.player(id: h.player.playerId)?.rank ?? 9999) : 300 })
    }

    private static func soccerHits(_ q: String) async -> [FollowHit] {
        guard let j = await RelayClient.shared.get("players/search", ["q": q], timeout: 4) else {
            return SearchIndex.shared.searchPlayers(q, limit: 12).map { FollowHit(player: PlayerQuery.hit($0).followed) }
        }
        // Build 13: rank the relay's whole answer before cutting to 12 (it lists "Messias" before "Messi").
        let ranked = PlayerRank.sort(j["players"].array, query: q, name: { $0["name"].string ?? "" },
                                     rank: { SearchIndex.shared.player(id: $0["id"].string ?? "")?.rank ?? 9999 })
        return ranked.prefix(12).compactMap { p in
            guard let id = p["id"].string, let name = p["name"].string else { return nil }
            return FollowHit(player: FollowedPlayer(playerId: id, source: "fm", name: name, team: p["team"].string, teamId: p["teamId"].string,
                                                    leagueKey: nil, photoURL: fotmobPhoto(id), flag: p["flag"].string, position: p["pos"].string))
        }
    }

    /// The profile page reads the public athlete directory; find this followed soccer player there (same name,
    /// same club when the club is known). Cached per player for the session.
    private static var refCache: [String: PlayerRef] = [:]
    static func profileRef(for p: FollowedPlayer) async -> PlayerRef? {
        // Build 10: free-data players open the P2 profile straight from their id (no directory lookup).
        if p.source == "fm", !p.playerId.isEmpty {
            return PlayerRef(leagueKey: p.leagueKey ?? "soccer/fm", athleteId: "fm" + p.playerId, name: p.name, fmId: p.playerId)
        }
        if let r = refCache[p.id] { return r }
        var c = URLComponents(string: "https://site.web.api.espn.com/apis/search/v2")!
        c.queryItems = [URLQueryItem(name: "query", value: p.name), URLQueryItem(name: "limit", value: "10"), URLQueryItem(name: "type", value: "player")]
        guard let url = c.url, let (d, r) = try? await Upstream.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200,
              let j = try? J(data: d) else { return nil }
        func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }
        let want = fold(p.name), club = fold(p.team ?? "")
        var best: (score: Int, ref: PlayerRef)?
        for group in j["results"].array {
            for x in group["contents"].array {
                guard x["sport"].string == "soccer", let slug = x["defaultLeagueSlug"].string, let name = x["displayName"].string,
                      let uid = x["uid"].string, let aid = uid.components(separatedBy: "a:").last, !aid.isEmpty else { continue }
                guard fold(name) == want || fold(name).contains(want) || want.contains(fold(name)) else { continue }
                let sub = fold(x["subtitle"].string ?? "")
                let score = (fold(name) == want ? 2 : 1) + (!club.isEmpty && (sub.contains(club) || club.contains(sub)) && !sub.isEmpty ? 2 : 0)
                if best == nil || score > best!.score { best = (score, PlayerRef(leagueKey: "soccer/" + slug, athleteId: aid, name: name)) }
            }
        }
        if let b = best?.ref { refCache[p.id] = b }
        return best?.ref
    }

    private static func otherHits(_ q: String) async -> [FollowHit] {
        var c = URLComponents(string: "https://site.web.api.espn.com/apis/search/v2")!
        c.queryItems = [URLQueryItem(name: "query", value: q), URLQueryItem(name: "limit", value: "10"), URLQueryItem(name: "type", value: "player")]
        guard let url = c.url else { return [] }
        var req = URLRequest(url: url); req.timeoutInterval = 4
        guard let (d, r) = try? await Upstream.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
              let j = try? J(data: d) else { return [] }
        var out: [FollowHit] = []
        for group in j["results"].array {
            for x in group["contents"].array {
                guard let sport = x["sport"].string, sport != "soccer", let slug = x["defaultLeagueSlug"].string,
                      let name = x["displayName"].string, let uid = x["uid"].string,
                      let aid = uid.components(separatedBy: "a:").last, !aid.isEmpty else { continue }
                let key = sport + "/" + slug
                guard LeagueCatalog.league(key) != nil else { continue }
                out.append(FollowHit(player: FollowedPlayer(playerId: aid, source: "espn", name: name, team: x["subtitle"].string, teamId: nil,
                                                            leagueKey: key, photoURL: x["image"]["default"].url, flag: nil,
                                                            position: LeagueCatalog.league(key)?.shortEn)))
            }
        }
        return Array(out.prefix(10))
    }
}

extension DataStore {
    func isFollowing(player p: FollowedPlayer) -> Bool { prefs.followedPlayers.contains { $0.id == p.id } }

    func togglePlayer(_ p: FollowedPlayer) {
        if let i = prefs.followedPlayers.firstIndex(where: { $0.id == p.id }) { prefs.followedPlayers.remove(at: i) }
        else { prefs.followedPlayers.append(p) }
        Haptics.select()
        MatchAlerts.scheduleSync()
    }

    /// Today's game of a followed player's club among the boards already loaded (Home, followed teams). Names differ
    /// slightly between sources ("Man City" / "Manchester City"), so the match is loose but needs a real overlap.
    func todayGame(for p: FollowedPlayer) -> Game? {
        guard let team = p.team, !team.isEmpty else { return nil }
        let leagues = Array(Set(prefs.followedLeagues + myTeamLeagues + [p.leagueKey].compactMap { $0 }))
        let pool = leagues.flatMap { games($0, .today) }
        func norm(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
                .replacingOccurrences(of: " fc", with: "").replacingOccurrences(of: "fc ", with: "")
                .filter { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces)
        }
        let t = norm(team)
        guard t.count >= 3 else { return nil }
        return pool.first { g in
            g.competitors.contains { c in
                let a = norm(c.name), b = norm(c.shortName)
                return a == t || b == t || (a.count >= 4 && (a.contains(t) || t.contains(a)))
            }
        }
    }
}

/// Round player photo with a soft ring; initials while it loads or when there is none.
struct PlayerAvatar: View {
    let player: FollowedPlayer
    var size: CGFloat = 56
    var ring: Color = Color.white.opacity(0.14)
    var body: some View {
        CachedImage(urls: player.photoURL.map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top) {
            Circle().fill(LinearGradient(colors: [Theme.brand.opacity(0.55), DS.s3], startPoint: .top, endPoint: .bottom))
                .overlay(Text(Self.initials(player.name)).font(.rounded(size * 0.32, .heavy)).foregroundStyle(.white.opacity(0.9)))
        }
        .frame(width: size, height: size)
        .background(Circle().fill(DS.s2))
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(ring, lineWidth: 2))
        .accessibilityHidden(true)
    }
    static func initials(_ n: String) -> String {
        String(n.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
    }
}

/// One search result row: photo, name, club · position, flag, star.
struct FollowHitRow: View {
    @Environment(DataStore.self) private var store
    let hit: FollowHit

    private var subtitle: String {
        var parts: [String] = []
        if let t = hit.player.team, !t.isEmpty { parts.append(t) }
        if let pos = hit.player.position, let first = pos.first {
            let cap: String = String(first).uppercased() + String(pos.dropFirst())
            parts.append(L.s(cap))
        }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        let on = store.isFollowing(player: hit.player)
        Button { withAnimation(Theme.spring) { store.togglePlayer(hit.player) } } label: {
            HStack(spacing: 14) {
                PlayerAvatar(player: hit.player, size: 52, ring: on ? Theme.gold : Color.white.opacity(0.12))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(hit.player.name).font(.rounded(18, .bold)).lineLimit(1)
                        if let f = hit.player.flag { Text(f).font(.system(size: 15)) }
                    }
                    Text(subtitle).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                StarDisc(on: on)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.f(on ? "Unfollow %@" : "Follow %@", hit.player.name))
    }
}

extension FollowHitRow {
    /// The same row without the follow button (Search results open the profile instead).
    struct Content: View {
        let player: FollowedPlayer
        var body: some View {
            HStack(spacing: 12) {
                PlayerAvatar(player: player, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(player.name).font(.rounded(16, .bold)).lineLimit(1)
                        if let f = player.flag { Text(f).font(.system(size: 13)) }
                        NewBadge(name: player.name, team: player.team, size: 9.5)   // build 18: joined in the last 30 days
                    }
                    Text([player.team, player.position.map { L.s($0.prefix(1).uppercased() + $0.dropFirst()) }].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
                Spacer(minLength: 4)
                I20Icon("chevron.forward", size: 12, weight: .heavy).foregroundStyle(Theme.tertiary)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
    }
}

/// Home: "Your Players" — a quiet horizontal row. A player whose club plays today shows the live score or kick-off.
struct FollowedPlayersRow: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let players = store.prefs.followedPlayers
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                I20Icon("person.crop.circle.badge.checkmark", size: 14, weight: .bold).foregroundStyle(Theme.gold)
                Text(L.s("Your Players")).font(.rounded(17, .heavy))
                Spacer()
            }
            .padding(.horizontal, 6)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(players) { p in chip(p) }
                }
                .padding(.horizontal, 4)
            }
        }
        .padding(.vertical, 12).padding(.horizontal, 8)
        .background(CardBackground(tint: Theme.gold.opacity(0.6), radius: 24))
    }

    private func chip(_ p: FollowedPlayer) -> some View {
        let g = store.todayGame(for: p)
        return Button { open(p, g) } label: {
            VStack(spacing: 6) {
                PlayerAvatar(player: p, size: 58, ring: g?.isLive == true ? Theme.live : Color.white.opacity(0.14))
                    .overlay(alignment: .bottomTrailing) {
                        if g?.isLive == true { Circle().fill(Theme.live).frame(width: 12, height: 12).overlay(Circle().stroke(Color.black, lineWidth: 2)) }
                    }
                Text(shortName(p.name)).font(.rounded(13, .bold)).lineLimit(1)
                Text(status(p, g)).font(.rounded(11, .semibold)).foregroundStyle(g?.isLive == true ? Theme.live : Theme.tertiary)
                    .lineLimit(1).monospacedDigit()
            }
            .frame(width: 84)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { Haptics.select(); open(p, g) } label: { Label(L.s("Open profile"), systemImage: "person.crop.circle") }
            Button(role: .destructive) { withAnimation(Theme.spring) { store.togglePlayer(p) } } label: { Label(L.s("Unfollow"), systemImage: "star.slash") }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: L.s("Unfollow")) { store.togglePlayer(p) }
    }

    private func shortName(_ n: String) -> String {
        let parts = n.split(separator: " ")
        return parts.count > 1 ? String(parts.last!) : n
    }

    private func status(_ p: FollowedPlayer, _ g: Game?) -> String {
        guard let g else { return p.team ?? "" }
        if store.scoreHidden(g) { return g.isLive ? L.s("Live") : GameText.time(g.date) }
        if g.isLive || g.state == .post {
            return "\(g.leftSide?.score ?? "0")–\(g.rightSide?.score ?? "0") · " + (g.isLive ? GameText.status(g) : L.s("FT"))
        }
        return L.s("Today") + " " + GameText.time(g.date)
    }

    /// Build 9: a tap always opens the player's profile (followed soccer players are looked up by name + club in
    /// the player directory the profile page uses). Today's game stays one tap away on the profile's club.
    private func open(_ p: FollowedPlayer, _ g: Game?) {
        Haptics.tap()
        if p.source == "espn", let k = p.leagueKey {
            router.playerSheet = PlayerRef(leagueKey: k, athleteId: p.playerId, name: p.name)
            return
        }
        Task {
            if let ref = await PlayerSearch.profileRef(for: p) { router.playerSheet = ref }
            else if let g { router.open(store.games(g.leagueKey, .today), at: g) }
            else { ToastCenter.shared.show(L.s("Profile not available yet"), symbol: "person.fill", anchor: .center) }
        }
    }
}
