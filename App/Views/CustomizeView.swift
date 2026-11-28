import SwiftUI

/// "Customize Your Sports": followed leagues and teams on top (drag to reorder), everything else below.
/// The whole row is the tap target (not only the star).
struct CustomizeView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var groups: [(String, [LeagueDef])] {
        let q = query.lowercased()
        let list = LeagueCatalog.all.filter {
            q.isEmpty || $0.nameEn.lowercased().contains(q) || $0.nameAr.contains(query) || $0.shortEn.lowercased().contains(q)
        }
        var order: [String] = []
        for l in list where !order.contains(l.group) { order.append(l.group) }
        return order.map { g in (g, list.filter { $0.group == g }) }
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    Text(L.s("Edit this list anytime. Drag to reorder.")).font(.subheadline).foregroundStyle(Theme.secondary)
                        .listRowBackground(Color.clear)
                }
                if !store.prefs.followedLeagues.isEmpty {
                    Section(L.s("My Leagues")) {
                        ForEach(store.prefs.followedLeagues, id: \.self) { k in
                            if let l = LeagueCatalog.league(k) {
                                NavigationLink(value: l) { leagueRow(l) }
                            }
                        }
                        .onMove { store.prefs.followedLeagues.move(fromOffsets: $0, toOffset: $1); Haptics.select() }
                        .onDelete { store.prefs.followedLeagues.remove(atOffsets: $0) }
                    }
                }
                if !store.prefs.followedTeams.isEmpty {
                    Section(L.s("My Teams")) {
                        ForEach(store.prefs.followedTeams) { t in
                            HStack(spacing: 12) {
                                Image(systemName: "star.fill").foregroundStyle(Theme.gold)
                                TeamLogo(url: t.logoURL, size: 26, fallbackText: t.abbreviation)
                                Text(t.name)
                            }
                        }
                        .onMove { store.prefs.followedTeams.move(fromOffsets: $0, toOffset: $1); Haptics.select() }
                        .onDelete { store.prefs.followedTeams.remove(atOffsets: $0) }
                    }
                }
                ForEach(groups, id: \.0) { g in
                    Section(g.0 == "Soccer" ? L.s("More to Follow") + " · " + g.0 : g.0) {
                        ForEach(g.1) { l in NavigationLink(value: l) { leagueRow(l) } }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.base)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L.s("Teams, Leagues, and More"))
            .navigationTitle(L.s("Customize Your Sports"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: LeagueDef.self) { TeamPicker(league: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { store.prefs.onboarded = true; dismiss() } label: { Image(systemName: "checkmark").fontWeight(.bold) }
                }
            }
        }
        .onDisappear { store.prefs.onboarded = true }
        .preferredColorScheme(.dark)
    }

    private func leagueRow(_ l: LeagueDef) -> some View {
        let on = store.prefs.followedLeagues.contains(l.key)
        return HStack(spacing: 12) {
            Button { store.toggleLeague(l.key) } label: {
                Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Theme.gold : Theme.secondary).font(.title3)
            }
            .buttonStyle(.borderless)
            TeamLogo(url: l.logoURL, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.name(L.language))
                if store.isOffseason(l.key) { Text(L.s("Offseason")).font(.caption).foregroundStyle(Theme.tertiary) }
            }
        }
    }
}

/// A league's team list; tap anywhere on a row to follow.
struct TeamPicker: View {
    @Environment(DataStore.self) private var store
    let league: LeagueDef
    @State private var query = ""

    var body: some View {
        let teams = (store.teams[league.key] ?? []).filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        List {
            Button { store.toggleLeague(league.key) } label: {
                let on = store.prefs.followedLeagues.contains(league.key)
                HStack(spacing: 12) {
                    Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Theme.gold : Theme.secondary)
                    TeamLogo(url: league.logoURL, size: 28)
                    Text(league.name(L.language)).fontWeight(.semibold)
                }
            }
            if store.teams[league.key] == nil { ProgressView() }
            ForEach(teams) { t in
                Button { store.toggleTeam(t) } label: {
                    let on = store.prefs.isFollowing(teamId: t.id, leagueKey: t.leagueKey)
                    HStack(spacing: 12) {
                        Image(systemName: on ? "star.fill" : "star").foregroundStyle(on ? Theme.gold : Theme.secondary)
                        TeamLogo(url: t.logoURL, size: 28, fallbackText: t.abbreviation)
                        Text(t.name)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.base)
        .searchable(text: $query)
        .navigationTitle(league.name(L.language))
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadTeams(league.key) }
    }
}
