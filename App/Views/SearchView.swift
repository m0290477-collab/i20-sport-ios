import SwiftUI

/// Search: Games · Teams · Leagues results, and a Browse Sports grid when the field is empty.
struct SearchView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var players = PlayerQuery()
    @FocusState private var focused: Bool

    private var q: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    private var teamResults: [TeamInfo] {
        guard q.count >= 2 else { return [] }
        return store.teams.values.flatMap { $0 }.filter {
            $0.name.lowercased().contains(q) || $0.abbreviation.lowercased() == q || $0.shortName.lowercased().contains(q)
        }.prefix(30).map { $0 }
    }
    private var leagueResults: [LeagueDef] {
        guard !q.isEmpty else { return [] }
        return LeagueCatalog.all.filter { $0.nameEn.lowercased().contains(q) || $0.nameAr.contains(query) || $0.shortEn.lowercased().contains(q) }
    }
    private var gameResults: [Game] {
        guard q.count >= 2 else { return [] }
        let all = store.scoreboards.values.flatMap(\.games)
        var seen = Set<String>()
        return all.filter { g in g.competitors.contains { $0.name.lowercased().contains(q) } && seen.insert(g.id).inserted }
            .sorted { $0.date < $1.date }.prefix(20).map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
                    TextField(L.s("Teams, Leagues, and More"), text: $query).focused($focused).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiary) } }
                }
                .padding(12)
                .background(Capsule().fill(Color.white.opacity(0.1)))

                if q.isEmpty {
                    Text(L.s("Browse Sports")).font(.rounded(18, .heavy))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 18) {
                        ForEach(LeagueCatalog.all) { l in
                            Button { open(l) } label: {
                                VStack(spacing: 6) {
                                    LeagueLogo(league: l, size: 54).padding(14).background(Circle().fill(Color.white.opacity(0.08)))
                                    // Star inline with the name, so a long name wraps onto two centred lines.
                                    Self.label(l, starred: store.prefs.followedLeagues.contains(l.key))
                                        .lineLimit(2).multilineTextAlignment(.center)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    if !gameResults.isEmpty {
                        Text(L.s("Games")).font(.rounded(18, .heavy))
                        VStack(spacing: 0) {
                            ForEach(gameResults) { g in
                                Button { router.open(gameResults, at: g) } label: { GameRow(game: g, showLeagueLabel: true) }.buttonStyle(.plain)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .card()
                    }
                    if !teamResults.isEmpty {
                        Text(L.s("Teams")).font(.rounded(18, .heavy))
                        VStack(spacing: 0) {
                            ForEach(teamResults) { t in
                                HStack(spacing: 12) {
                                    Button { router.teamSheet = TeamRef(leagueKey: t.leagueKey, teamId: t.id) } label: {
                                        HStack(spacing: 12) {
                                            TeamLogo(url: t.logoURL, size: 28, fallbackText: t.abbreviation)
                                            VStack(alignment: .leading) {
                                                Text(t.name)
                                                Text(LeagueCatalog.league(t.leagueKey)?.name(L.language) ?? "").font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
                                            }
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Button { store.toggleTeam(t) } label: {
                                        let on = store.prefs.isFollowing(teamId: t.id, leagueKey: t.leagueKey)
                                        Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Theme.gold : Theme.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 8)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .card()
                    }
                    if !players.hits.isEmpty || players.pending {
                        HStack(spacing: 8) {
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
                                HStack(spacing: 12) {
                                    Button { open(l) } label: {
                                        HStack(spacing: 12) { LeagueLogo(league: l, size: 28); Text(l.name(L.language)); Spacer() }.contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    Button { store.toggleLeague(l.key) } label: {
                                        let on = store.prefs.followedLeagues.contains(l.key)
                                        Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Theme.gold : Theme.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 8)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                        .card()
                    }
                    if gameResults.isEmpty && teamResults.isEmpty && leagueResults.isEmpty && players.hits.isEmpty && !players.pending {
                        Text(L.s("No results")).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(30)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: q) { await players.run(q, timeout: 3) }
        #if DEBUG
        .onAppear { if let s = UserDefaults.standard.string(forKey: "searchq") { query = s } }
        #endif
        .task {
            // Team index for search: every league's team list, cached for a week on disk.
            // Four at a time, after the logos had a head start, so the grid never waits behind 20 team lists.
            SearchIndex.shared.warm()
            try? await Task.sleep(for: .milliseconds(300))
            let keys = LeagueCatalog.all.filter(\.sport.isTeamSport).map(\.key)
            for chunk in stride(from: 0, to: keys.count, by: 4) {
                await withTaskGroup(of: Void.self) { g in
                    for k in keys[chunk..<min(chunk + 4, keys.count)] { g.addTask { await store.loadTeams(k) } }
                }
            }
        }
    }

    static func label(_ l: LeagueDef, starred: Bool) -> Text {
        let name = Text(l.name(L.language)).font(.rounded(12, .semibold))
        guard starred else { return name }
        return Text(Image(systemName: "star.fill")).font(.system(size: 9)).foregroundColor(Theme.gold) + Text(" ") + name
    }

    private func openPlayer(_ h: PlayerQuery.Hit) {
        Haptics.select()
        Task {
            if let ref = await PlayerSearch.profileRef(for: h.followed) { router.playerSheet = ref }
            else { ToastCenter.shared.show(L.s("Profile not available yet"), symbol: "person.fill", anchor: .center) }
        }
    }

    /// Opening a league from Browse: switch to its page if followed, otherwise follow-preview it.
    private func open(_ l: LeagueDef) {
        if !store.prefs.followedLeagues.contains(l.key) { store.toggleLeague(l.key) }
        router.page = .league(l.key)
    }
}
