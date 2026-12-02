import SwiftUI

/// Search: Games · Teams · Leagues results, and a Browse Sports grid when the field is empty.
struct SearchView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query = ""
    /// Build 13 (owner addition 7): recent searches (on this phone only, newest first, 8 at most).
    @AppStorage("i20.recentSearches") private var recentRaw = ""
    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init).filter { !$0.isEmpty } }
    private func remember(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 2 else { return }
        let list = [t] + recent.filter { $0.lowercased() != t.lowercased() }
        recentRaw = list.prefix(8).joined(separator: "\n")
    }
    /// Build 12: the natural-language block answered this query (no "No results" under it).
    @State private var nlAnswered = false
    @State private var players = PlayerQuery()
    @FocusState private var focused: Bool

    private var q: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    /// Build 29 (owner: app hangs; hang hunt #2 item 8): results are worked out once per query (debounced 250 ms,
    /// off the main actor) into state, instead of computed properties that scanned every board and team list several
    /// times per render and again on every live poll. While a query stays, they refresh every 15 s (live scores).
    @State private var results = Results()
    struct Results { var key = ""; var teams: [TeamInfo] = []; var leagues: [LeagueDef] = []; var games: [Game] = [] }
    private var teamResults: [TeamInfo] { results.key == q ? results.teams : [] }
    private var leagueResults: [LeagueDef] { results.key == q ? results.leagues : [] }
    private var gameResults: [Game] { results.key == q ? results.games : [] }

    private func runSearch(_ q: String, raw: String) async {
        guard !q.isEmpty else { results = Results(); return }
        try? await Task.sleep(for: .milliseconds(results.key.isEmpty ? 120 : 250))
        while !Task.isCancelled {
            let teams = q.count >= 2 ? store.teams : [:]
            let boards = q.count >= 2 ? store.scoreboards.values : []
            let leagues = LeagueCatalog.all
            let r = await Task.detached(priority: .userInitiated) { () -> Results in
                var out = Results(key: q)
                if q.count >= 2 {
                    // pop-order (2026-12-01): global club popularity decides which 30 survive the cap.
                    out.teams = Array(teams.values.flatMap { $0 }.filter {
                        $0.name.lowercased().contains(q) || $0.abbreviation.lowercased() == q || $0.shortName.lowercased().contains(q)
                    }.sorted { a, b in
                        // Build 41: a club's domestic-league entry before its cup entries (the dedupe below keeps the first).
                        let ca = LeagueCatalog.isCupOrContinental(a.leagueKey), cb = LeagueCatalog.isCupOrContinental(b.leagueKey)
                        if ca != cb { return !ca }
                        let ka = ClubPopularity.key(leagueKey: a.leagueKey, name: a.name), kb = ClubPopularity.key(leagueKey: b.leagueKey, name: b.name)
                        return ka != kb ? ka < kb : a.name < b.name
                    }.reduce(into: [TeamInfo]()) { acc, t in
                        if !acc.contains(where: { UserPrefs.sameTeam($0.id, $0.leagueKey, $0.name, t.id, t.leagueKey, t.name) }) { acc.append(t) }
                    }.sorted { a, b in
                        let ka = ClubPopularity.key(leagueKey: a.leagueKey, name: a.name), kb = ClubPopularity.key(leagueKey: b.leagueKey, name: b.name)
                        return ka != kb ? ka < kb : a.name < b.name
                    }.prefix(30))
                    var seen = Set<String>()
                    out.games = boards.flatMap(\.games).filter { g in g.competitors.contains { $0.name.lowercased().contains(q) } && seen.insert(g.id).inserted }
                        .sorted { $0.date < $1.date }.prefix(20).map { $0 }
                }
                out.leagues = leagues.filter { $0.nameEn.lowercased().contains(q) || $0.nameAr.contains(raw) || $0.shortEn.lowercased().contains(q) }
                return out
            }.value
            guard !Task.isCancelled else { return }
            results = r
            try? await Task.sleep(for: .seconds(15))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14.5) {
                // Build 10 (i20-menu 37): glass field, then round glass league buttons; results appear per keystroke
                // from the on-device index first (teams, players), then the relay.
                HStack(spacing: 9) {
                    Glyph(name: "search", size: 17).foregroundStyle(DS.mist)
                    TextField(L.s("Teams, players, leagues"), text: $query).focused($focused).autocorrectionDisabled()
                        .submitLabel(.search).onSubmit { remember(query) }
                        .textInputAutocapitalization(.never)
                        .font(.system(size: TypeScale.snap(14.5)))
                    if !query.isEmpty {
                        Button { query = "" } label: { Glyph(name: "close", size: 14.5).foregroundStyle(DS.mist) }.buttonStyle(.plain)
                            .accessibilityLabel(L.s("Clear"))
                    }
                }
                .padding(.horizontal, 14.5).frame(height: 45)
                .i20Glass(Capsule(), tint: DS.sky.opacity(0.18))

                if q.isEmpty {
                    if !recent.isEmpty {
                        HStack {
                            Text(L.s("Recent searches")).overlineStyle()
                            Spacer()
                            Button { Haptics.select(); recentRaw = "" } label: {
                                Text(L.s("Clear")).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist)
                            }
                            .buttonStyle(.plain)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7.5) {
                                ForEach(recent, id: \.self) { r in
                                    Button { Haptics.select(); query = r } label: {
                                        HStack(spacing: 5.5) {
                                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(DS.mist)
                                            Text(r).font(.system(size: 13.0, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1)
                                        }
                                        .padding(.horizontal, 12.0).frame(height: 32.5)
                                        .background(Capsule().fill(Color.white.opacity(0.06)).overlay(Capsule().strokeBorder(DS.hairline)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    let followed = store.prefs.homeLeagues.compactMap(LeagueCatalog.league)
                    if !followed.isEmpty {
                        Text(L.s("Your leagues")).overlineStyle()
                        leagueGrid(followed)
                    }
                    let groups = Self.groups(LeagueCatalog.byPopularity.filter { !store.prefs.homeLeagues.contains($0.key) })   // build 41: most-followed first
                    ForEach(groups, id: \.0) { g in
                        Text(g.0).overlineStyle().padding(.top, 3.5)
                        leagueGrid(g.1)
                    }
                } else {
                    // Build 12: natural-language answer first ("Real Madrid games this week", "مباريات ريال", "Salah goals").
                    NLSearchResults(query: query, answered: $nlAnswered)
                    if !gameResults.isEmpty {
                        Text(L.s("Games")).font(.rounded(18, .heavy))
                        VStack(spacing: 0) {
                            ForEach(gameResults) { g in
                                Button { router.open(gameResults, at: g) } label: { GameRow(game: g, showLeagueLabel: true).equatable() }.buttonStyle(.plain)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .card()
                    }
                    if teamResults.isEmpty, !indexTeams.isEmpty {
                        Text(L.s("Teams")).font(.rounded(18, .heavy))
                        VStack(spacing: 0) {
                            ForEach(indexTeams) { t in
                                Button { openIndexTeam(t) } label: {
                                    HStack(spacing: 10.5) {
                                        Glyph(name: "soccer", size: 18).foregroundStyle(DS.mist).frame(width: 25.5, height: 25.5)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(t.name).font(.system(size: TypeScale.snap(14.5), weight: .semibold))
                                            if let l = t.league { Text(l).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate) }
                                        }
                                        Spacer()
                                    }
                                    .padding(.vertical, 7.5).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .card()
                    }
                    if !teamResults.isEmpty {
                        Text(L.s("Teams")).font(.rounded(18, .heavy))
                        VStack(spacing: 0) {
                            ForEach(teamResults) { t in
                                HStack(spacing: 10.5) {
                                    Button { router.teamSheet = TeamRef(leagueKey: t.leagueKey, teamId: t.id) } label: {
                                        HStack(spacing: 10.5) {
                                            TeamLogo(url: t.logoURL, size: 25.5, fallbackText: t.abbreviation)
                                            VStack(alignment: .leading) {
                                                Text(t.name)
                                                Text(LeagueCatalog.league(t.leagueKey)?.name(L.language) ?? "").font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
                                            }
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Button { store.toggleClub(t) } label: {
                                        let on = store.isFollowingClub(t)
                                        Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Theme.gold : Theme.secondary)
                                            .frame(width: 44, height: 36).contentShape(Rectangle())   // b40: bigger target, row height unchanged
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(store.isFollowingClub(t) ? L.s("Unfollow") : L.s("Follow"))
                                }
                                .padding(.vertical, 7.5)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .card()
                    }
                    if !players.hits.isEmpty || players.pending {
                        HStack(spacing: 7.5) {
                            Text(L.s("Players")).font(.rounded(18, .heavy))
                            if players.pending { ProgressView().controlSize(.mini).tint(Theme.tertiary) }
                        }
                        VStack(spacing: 0) {
                            ForEach(players.hits.prefix(8)) { h in
                                Button { openPlayer(h) } label: { FollowHitRow.Content(player: h.followed) }
                                    .buttonStyle(.plain)
                                Divider().overlay(Theme.hairline)
                            }
                            if players.hits.isEmpty { ForEach(0..<2, id: \.self) { _ in SkeletonRow() } }
                        }
                        .card()
                    }
                    if !leagueResults.isEmpty {
                        Text(L.s("Leagues")).font(.rounded(18, .heavy))
                        VStack(spacing: 0) {
                            ForEach(leagueResults) { l in
                                HStack(spacing: 10.5) {
                                    Button { open(l) } label: {
                                        HStack(spacing: 10.5) { LeagueLogo(league: l, size: 25.5); Text(l.name(L.language)); Spacer() }.contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Button { store.toggleLeague(l.key) } label: {
                                        let on = store.prefs.followedLeagues.contains(l.key)
                                        Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Theme.gold : Theme.secondary)
                                            .frame(width: 44, height: 36).contentShape(Rectangle())   // b40: bigger target, row height unchanged
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(store.prefs.followedLeagues.contains(l.key) ? L.s("Unfollow") : L.s("Follow"))
                                }
                                .padding(.vertical, 7.5)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .card()
                    }
                    if !nlAnswered && gameResults.isEmpty && teamResults.isEmpty && indexTeams.isEmpty && leagueResults.isEmpty && players.hits.isEmpty && !players.pending {
                        // Never an empty screen: say so, then the leagues to browse.
                        Text(L.s("No results")).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.vertical, 16.5)
                        leagueGrid(Array(store.prefs.homeLeagues.compactMap(LeagueCatalog.league).prefix(8)))
                    }
                }
            }
            .padding(.horizontal, 12.5)
            .padding(.bottom, 36)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: q) { await players.run(q, timeout: 3) }
        .task(id: q) { await runSearch(q, raw: query) }
        .onDisappear { if q.count >= 3 { remember(query) } }
        #if DEBUG
        .onAppear {
            if let s = UserDefaults.standard.string(forKey: "searchq") { query = s }
            if UserDefaults.standard.bool(forKey: "recentdemo") { recentRaw = "Lionel Messi\nArsenal\nLakers\nSalah goals" }
        }
        #endif
        .task {
            // Team index for search: every league's team list, cached for a week on disk.
            // Four at a time, after the logos had a head start, so the grid never waits behind 20 team lists.
            SearchIndex.shared.warm()
            // Build 17: after the screen and the keyboard have settled, in one write (see DataStore.loadTeamsBatch).
            try? await Task.sleep(for: .milliseconds(900))
            await store.loadTeamsBatch(LeagueCatalog.all.filter(\.sport.isTeamSport).map(\.key))
        }
    }

    /// Teams from the on-device index (instant, before any team list has loaded).
    private var indexTeams: [IndexTeam] {
        guard q.count >= 2 else { return [] }
        return SearchIndex.shared.searchTeams(q, limit: 8)
    }

    /// An index team: open its page when its league is known to the app, otherwise search its games.
    private func openIndexTeam(_ t: IndexTeam) {
        Haptics.select()
        remember(query)
        if let hit = store.teams.values.flatMap({ $0 }).first(where: { SearchIndex.fold($0.name) == SearchIndex.fold(t.name) }) {
            router.push(TeamRef(leagueKey: hit.leagueKey, teamId: hit.id))
        } else {
            query = t.name
        }
    }

    /// Leagues by sport group, in catalogue order.
    static func groups(_ ls: [LeagueDef]) -> [(String, [LeagueDef])] {
        var order: [String] = []
        var map: [String: [LeagueDef]] = [:]
        for l in ls {
            if map[l.group] == nil { order.append(l.group) }
            map[l.group, default: []].append(l)
        }
        return order.map { (L.s($0), map[$0] ?? []) }
    }

    /// Round glass league buttons, 4 per row: logo, name, a live dot.
    private func leagueGrid(_ ls: [LeagueDef]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 14.5) {
            ForEach(ls) { l in
                let live = LeagueStatus.shared.live(l.key, store: store)
                Button { open(l) } label: {
                    VStack(spacing: 6.0) {
                        LeagueLogo(league: l, size: 30.5)
                            .frame(width: 57.5, height: 57.5)
                            .i20Glass(Circle(), tint: Palette.league(l.key).glowColor.opacity(0.30))
                            .overlay(alignment: .topTrailing) {
                                if live > 0 {
                                    Circle().fill(DS.coral).frame(width: 10.5, height: 10.5)
                                        .overlay(Circle().stroke(DS.night, lineWidth: 2)).offset(x: -2, y: 2)
                                }
                            }
                        Self.label(l, starred: store.prefs.followedLeagues.contains(l.key))
                            .lineLimit(2).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
                .accessibilityLabel(l.name(L.language))
            }
        }
    }

    static func label(_ l: LeagueDef, starred: Bool) -> Text {
        let name = Text(l.name(L.language)).font(.rounded(12, .semibold))
        guard starred else { return name }
        return Text(Image(systemName: "star.fill")).font(.system(size: 8)).foregroundColor(Theme.gold) + Text(" ") + name
    }

    private func openPlayer(_ h: PlayerQuery.Hit) {
        Haptics.select()
        remember(query)
        Task {
            if let ref = await PlayerSearch.profileRef(for: h.followed) { router.playerSheet = ref }
            else { ToastCenter.shared.show(L.s("Profile not available yet"), symbol: "person.fill", anchor: .center) }
        }
    }

    /// Opening a league: its page in place (following stays the user's choice: the star in Customize / the list).
    private func open(_ l: LeagueDef) {
        Haptics.select()
        router.go(.league(l.key))
    }
}
