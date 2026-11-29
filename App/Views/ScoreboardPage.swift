import SwiftUI

enum BoardKind: Hashable { case home, myTeams, league(String) }

/// Home, My Teams and every league page share this screen: a day card with games,
/// then (for leagues) standings and a bracket entry.
struct ScoreboardPage: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.gameTransitionNS) private var gameNS
    let kind: BoardKind
    @State private var day: DayTab = .today
    @State private var showWhatIf = false

    private var leagues: [String] {
        switch kind {
        case .home: Array(Set(store.prefs.followedLeagues + store.myTeamLeagues))
        case .myTeams: store.myTeamLeagues
        case .league(let k): [k]
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: 16, pinnedViews: []) {
                if Connectivity.shared.isOffline, leagues.contains(where: { !store.games($0, day).isEmpty }) { OfflineBanner().transition(.opacity) }
                if case .home = kind, store.prefs.followedLeagues.isEmpty && store.prefs.followedTeams.isEmpty {
                    welcome
                } else if case .league(let k) = kind, store.isOffseason(k) {
                    EmptyCard(title: L.f("%@ Returns Next Season", LeagueCatalog.league(k)?.name(L.language) ?? ""))
                        .card(tint: tint)
                    if LeagueCatalog.league(k)?.hasStandings == true { StandingsSection(leagueKey: k, highlight: []) }
                } else {
                    gamesCard
                    if case .league(let k) = kind, let def = LeagueCatalog.league(k) {
                        if def.hasBracket && BracketSeason.isActive(k) {
                            Button { router.bracketLeague = k } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "trophy.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.gold)
                                    Text(L.s("Bracket")).font(.rounded(19, .heavy))
                                    Spacer()
                                    Image(systemName: "chevron.forward").font(.system(size: 15, weight: .heavy)).foregroundStyle(Theme.tertiary)
                                }
                                .card(padding: 18, tint: tint)
                            }
                            .buttonStyle(.plain)
                        }
                        if FeatureFlags.whatIf && def.hasStandings && def.sport.isTeamSport {
                            Button { showWhatIf = true } label: {
                                HStack {
                                    Image(systemName: "wand.and.stars").foregroundStyle(Theme.gold)
                                    VStack(alignment: .leading) {
                                        Text(L.s("What-if")).font(.rounded(18, .heavy))
                                        Text(L.s("Simulate results")).font(.caption).foregroundStyle(Theme.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.forward").foregroundStyle(Theme.tertiary)
                                }
                                .card()
                            }
                            .buttonStyle(.plain)
                        }
                        if def.hasStandings {
                            StandingsSection(leagueKey: k, highlight: Set(store.prefs.followedTeams.filter { $0.leagueKey == k }.map(\.teamId)))
                                .id("standings")
                        }
                        if CentreStore.supports(k) { LeagueLeadersCard(leagueKey: k) }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            .padding(.bottom, 48)
        }
        .scrollIndicators(.hidden)
        #if DEBUG
        .onAppear { if let d = UserDefaults.standard.string(forKey: "day").flatMap(DayTab.init(rawValue:)) { day = d } }
        #endif
        .sheet(isPresented: $showWhatIf) { if case .league(let k) = kind { WhatIfView(leagueKey: k) } }
        .refreshable { await store.loadViews(leagues: leagues, day: day, force: true) }
        .task(id: "\(leagues.sorted())|\(day.rawValue)") {
            await store.loadViews(leagues: leagues, day: day)
            #if DEBUG
            if UserDefaults.standard.string(forKey: "tab") == "table", case .league = kind {
                try? await Task.sleep(for: .seconds(3))
                proxy.scrollTo("standings", anchor: .top)
            }
            #endif
            if day == .today { await store.pollLive(leagues: leagues) }
        }
        }
    }

    // MARK: games card

    private var tint: Color {
        switch kind {
        case .league(let k): Color(hex: LeagueCatalog.league(k)?.colorHex ?? "333333")
        default: Theme.brand
        }
    }

    private var gamesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextSegments(items: DayTab.allCases, selection: $day) { $0.title }
                .padding(.horizontal, -14)
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, -14).padding(.bottom, 4)
            switch kind {
            case .home:
                homeSections
            case .myTeams:
                if store.prefs.followedTeams.isEmpty {
                    EmptyCard(title: L.s("Follow Your Teams"),
                              subtitle: L.s("Keep up with stats, scores, and more for your favorite teams."),
                              buttonTitle: L.s("Choose Teams")) { router.showCustomize = true }
                } else if day == .upcoming, store.myTeamsGames(day).isEmpty, !store.myTeamLeagues.contains(where: { store.isLoading($0, day) }) {
                    NextFixtures()
                } else {
                    list(store.myTeamsGames(day), label: true, leagues: store.myTeamLeagues)
                }
            case .league(let k):
                list(store.games(k, day), label: false, leagues: [k])
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
        .background(CardBackground(tint: tint, radius: 30))
        .animation(Theme.spring, value: day)
    }

    @ViewBuilder
    private var homeSections: some View {
        let mine = store.myTeamsGames(day)
        if !store.prefs.followedTeams.isEmpty {
            SectionHeader(title: L.s("My Teams"), systemImage: "star.fill") { router.page = .myTeams }
            if mine.isEmpty, day == .upcoming, !store.myTeamLeagues.contains(where: { store.isLoading($0, day) }) {
                NextFixtures()
            } else {
                list(mine, label: true, compactEmpty: true, leagues: store.myTeamLeagues)
            }
        }
        ForEach(store.prefs.followedLeagues, id: \.self) { k in
            if let def = LeagueCatalog.league(k) {
                let games = store.games(k, day)
                if !games.isEmpty {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.top, 4)
                    SectionHeader(title: def.name(L.language), logo: store.scoreboard(k, day)?.logo ?? def.logoURL) { router.page = .league(k) }
                    list(games, label: false, leagues: [k])
                }
            }
        }
        if mine.isEmpty && store.prefs.followedLeagues.allSatisfy({ store.games($0, day).isEmpty }) && !(day == .upcoming && !store.prefs.followedTeams.isEmpty) {
            let all = store.prefs.followedLeagues + store.myTeamLeagues
            if all.contains(where: { store.isLoading($0, day) }) {
                skeletonRows
            } else if all.contains(where: { store.hasFailed($0, day) }) {
                OfflineCard { Task { await store.loadViews(leagues: leagues, day: day, force: true) } }
            } else {
                emptyState
            }
        }
    }

    private var skeletonRows: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { i in
                if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                SkeletonGameRow()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.tertiary)
            Text(day.emptyText).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    @ViewBuilder
    private func list(_ games: [Game], label: Bool, compactEmpty: Bool = false, leagues: [String] = []) -> some View {
        if games.isEmpty {
            if !compactEmpty {
                if leagues.contains(where: { store.isLoading($0, day) }) {
                    skeletonRows
                } else if !leagues.isEmpty, leagues.allSatisfy({ store.hasFailed($0, day) }) {
                    OfflineCard { Task { await store.loadViews(leagues: leagues, day: day, force: true) } }
                } else {
                    emptyState
                }
            }
        } else {
            ForEach(Array(games.enumerated()), id: \.element.id) { i, g in
                if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                Button { Haptics.select(); router.open(games, at: g) } label: { GameRow(game: g, showLeagueLabel: label) }
                    .buttonStyle(PressableRowStyle())
                    .gameTransitionSource(g.id, ns: gameNS)
                    .sensoryFeedback(.impact(weight: .heavy), trigger: store.scoreTick[g.id] ?? 0) { _, _ in store.prefs.goalHaptics }
            }
        }
    }

    // MARK: first run

    private var welcome: some View {
        VStack(spacing: 16) {
            Image("BrandMark").resizable().frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            HStack(spacing: -10) {
                ForEach(LeagueCatalog.all.prefix(7)) { l in
                    TeamLogo(url: l.logoURL, size: 46).padding(6).background(Circle().fill(Color.white.opacity(0.1)))
                }
            }
            Text(L.s("Choose the teams and leagues you want to follow.")).font(.rounded(20, .bold)).multilineTextAlignment(.center)
            Button(L.s("Get Started")) { router.showCustomize = true }
                .font(.rounded(17, .bold)).foregroundStyle(.black)
                .padding(.horizontal, 28).padding(.vertical, 12)
                .background(Capsule().fill(.white))
        }
        .frame(maxWidth: .infinity)
        .card(padding: 24, tint: Theme.brand)
    }
}

/// Upcoming tab with nothing in the next seven days for the user's teams: say so, then show each
/// team's next fixture from its season schedule.
struct NextFixtures: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var loaded = false

    private var next: [Game] {
        let now = Date()
        var seen = Set<String>()
        var out: [Game] = []
        for t in store.prefs.followedTeams {
            guard let page = store.teamPage(t.leagueKey, t.teamId) else { continue }
            if let g = page.schedule.first(where: { $0.date > now && $0.state == .pre }), seen.insert(g.id).inserted { out.append(g) }
        }
        return out.sorted { $0.date < $1.date }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Image(systemName: "calendar.badge.clock").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.tertiary)
                Text(L.s("No upcoming games for your teams this week")).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            let games = next
            if !games.isEmpty {
                Text(L.s("Next fixtures")).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
                ForEach(Array(games.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    Button { Haptics.select(); router.open(games, at: g) } label: {
                        VStack(spacing: 0) {
                            Text(GameText.shortDate(g.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                            GameRow(game: g, showLeagueLabel: true)
                        }
                    }
                    .buttonStyle(PressableRowStyle())
                }
            } else if !loaded {
                SkeletonGameRow()
            }
        }
        .task {
            await withTaskGroup(of: Void.self) { group in
                for t in store.prefs.followedTeams.prefix(8) {
                    group.addTask { await store.loadTeamPage(t.leagueKey, teamId: t.teamId) }
                }
            }
            loaded = true
        }
    }
}
