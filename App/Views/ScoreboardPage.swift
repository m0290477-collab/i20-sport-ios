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
    @State private var pullY: CGFloat = 0
    @State private var refreshing = false
    @State private var showWhatIf = false
    @State private var liveOnly = false
    private var debugLiveOnly: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "liveonlyforce")
        #else
        false
        #endif
    }

    private var leagues: [String] {
        switch kind {
        case .home: Array(Set(store.prefs.homeLeagues + store.myTeamLeagues))
        case .myTeams: store.myTeamLeagues
        case .league(let k): [k]
        }
    }

    /// Only the page on screen polls (paging keeps neighbours alive).
    private var onScreen: Bool {
        guard router.section == .scores else { return false }
        switch kind {
        case .home: return router.page == .home
        case .myTeams: return router.page == .myTeams
        case .league(let k): return router.page == .league(k)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: 16, pinnedViews: [.sectionHeaders]) {
                if Connectivity.shared.isOffline, leagues.contains(where: { !store.games($0, day).isEmpty }) { OfflineBanner().transition(.opacity) }
                if case .league(let k) = kind, LeagueCatalog.isResultsOnly(k) {
                    Label(L.s("Results only · final scores, no live updates"), systemImage: "flag.checkered")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(DS.mist)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                }
                if case .home = kind, store.prefs.followedLeagues.isEmpty && store.prefs.followedTeams.isEmpty {
                    welcome
                } else if case .league(let k) = kind, store.isOffseason(k) {
                    boardTitle
                    EmptyCard(title: L.f("%@ Returns Next Season", LeagueCatalog.league(k)?.name(L.language) ?? ""))
                        .card(tint: tint)
                    if LeagueCatalog.league(k)?.hasStandings == true { StandingsSection(leagueKey: k, highlight: []) }
                } else if case .home = kind {
                    homeStack
                } else {
                    boardTitle
                    DayStrip(day: $day)
                    gamesCard
                    if case .league(let k) = kind, let def = LeagueCatalog.league(k) {
                        if def.hasBracket && BracketSeason.isActive(k) {
                            Button { router.bracketLeague = k } label: {
                                HStack(spacing: 12) {
                                    I20Icon("trophy.fill", size: 18, weight: .bold).foregroundStyle(Theme.gold)
                                    Text(L.s("Bracket")).font(.rounded(19, .heavy))
                                    Spacer()
                                    I20Icon("chevron.forward", size: 15, weight: .heavy).foregroundStyle(Theme.tertiary)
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
                                        Text(L.s("Simulate results")).font(.rounded(12, .regular)).foregroundStyle(Theme.secondary)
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
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        #if DEBUG
        .onAppear {
            if let d = UserDefaults.standard.string(forKey: "day").flatMap(DayTab.init(rawValue:)) { day = d }
            if UserDefaults.standard.bool(forKey: "liveonly") { liveOnly = true }
        }
        #endif
        .sheet(isPresented: $showWhatIf) { Group { if case .league(let k) = kind { WhatIfView(leagueKey: k) } }.appDirection() }
        .onScrollGeometryChange(for: CGFloat.self) { g in max(0, -(g.contentOffset.y + g.contentInsets.top)).rounded() } action: { _, v in pullY = v }
        .overlay(alignment: .top) {
            // Build 9: our own pull-to-refresh ball (the system spinner is hidden app-wide).
            if pullY > 4 || refreshing { RefreshBall(pull: pullY, refreshing: refreshing).padding(.top, 2).allowsHitTesting(false) }
        }
        .refreshable {
            refreshing = true
            await store.loadViews(leagues: leagues, day: day, force: true)
            refreshing = false
        }
        .task(id: "\(leagues.sorted())|\(day.rawValue)|\(onScreen)") {
            await store.loadViews(leagues: leagues, day: day)
            #if DEBUG
            if UserDefaults.standard.string(forKey: "tab") == "table", case .league = kind {
                try? await Task.sleep(for: .seconds(3))
                proxy.scrollTo("standings", anchor: .top)
            }
            #endif
            #if DEBUG
            if case .home = kind, let n = UserDefaults.standard.string(forKey: "homescroll").flatMap(Int.init) {
                try? await Task.sleep(for: .seconds(4))
                let ks = store.prefs.homeLeagues.filter { !store.games($0, day).isEmpty }
                if let k = ks[safe: n], let g = store.games(k, day)[safe: min(2, store.games(k, day).count - 1)] {
                    withAnimation(nil) { proxy.scrollTo("row-" + g.id, anchor: .top) }
                }
            }
            #endif
            if day == .today, onScreen { await store.pollLive(leagues: leagues) }
        }
        #if DEBUG
        .onAppear { if case .league = kind, onScreen { PerfProbe.endAfterFrame("tab_switch_ms") } }
        .onChange(of: onScreen) { _, v in if v, case .league = kind { PerfProbe.endAfterFrame("tab_switch_ms") } }
        .onReceive(NotificationCenter.default.publisher(for: .perfScroll)) { _ in
            guard case .home = kind else { return }
            let all = leagues.flatMap { store.games($0, day) }
            if let last = all.last { withAnimation(.linear(duration: 2)) { proxy.scrollTo("row-" + last.id, anchor: .bottom) } }
        }
        #endif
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
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(CardBackground(tint: tint, radius: DS.R.card))
        .animation(Theme.spring, value: day)
    }

    @ViewBuilder
    private var boardTitle: some View {
        switch kind {
        case .league(let k):
            let def = LeagueCatalog.league(k)
            BoardTitle(title: def?.name(L.language) ?? "", logo: store.scoreboard(k, .today)?.logo ?? def?.logoURL,
                       live: store.games(k, .today).filter(\.isLive).count)
        case .myTeams:
            BoardTitle(title: L.s("My Teams"), glyph: "star_on", live: store.myTeamsGames(.today).filter(\.isLive).count)
        case .home:
            EmptyView()
        }
    }

    // MARK: home: one card per league with a pinned, league-tinted header band

    @ViewBuilder
    private var homeStack: some View {
        let todayAll = uniqueGames(store.prefs.homeLeagues.flatMap { store.games($0, .today) } + store.myTeamsGames(.today))
        let liveGames = todayAll.filter(\.isLive)
        let liveCount = liveGames.count
        let later = todayAll.filter { $0.state == .pre }.count
        HomeGreeting(live: liveCount, later: later)
        DayStrip(day: Binding(get: { day }, set: { day = $0; if $0 != .today { liveOnly = false } }))
            .onChange(of: liveCount) { _, n in if n == 0, liveOnly { withAnimation(Theme.ease) { liveOnly = false; day = .today } } }
            .onAppear { if liveCount == 0, liveOnly, !debugLiveOnly { liveOnly = false } }
        if day == .today, !liveGames.isEmpty {
            LiveNowSection(games: liveGames, liveOnly: $liveOnly) { g in router.open(liveGames, at: g) }
        }
        if !store.prefs.followedPlayers.isEmpty, !liveOnly, day == .today { FollowedPlayersRow() }
        let mine = store.myTeamsGames(day).filter { !liveOnly || $0.isLive }
        if !store.prefs.followedTeams.isEmpty, !(liveOnly && mine.isEmpty) {
            V3LeagueCard(title: L.s("My Teams"), glyph: "star_on", live: mine.filter(\.isLive).count, action: { router.page = .myTeams }) {
                if mine.isEmpty, day == .upcoming, !store.myTeamLeagues.contains(where: { store.isLoading($0, day) }) {
                    NextFixtures()
                } else if mine.isEmpty {
                    Text(day.emptyText).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 18)
                } else {
                    list(mine, label: true, compactEmpty: true, leagues: store.myTeamLeagues)
                }
            }
        }
        ForEach(store.prefs.homeLeagues, id: \.self) { k in
            if let def = LeagueCatalog.league(k) {
                let games = store.games(k, day).filter { !liveOnly || $0.isLive }
                if !games.isEmpty {
                    let common = Self.commonNote(games)
                    V3LeagueCard(title: def.name(L.language), logo: store.scoreboard(k, day)?.logo ?? def.logoURL,
                                 subtitle: common, live: games.filter(\.isLive).count, action: { router.page = .league(k) }) {
                        list(games, label: false, leagues: [k], hideNote: common != nil)
                    }
                    .id("sec-" + k)
                }
            }
        }
        if liveOnly, liveCount == 0 {
            VStack(spacing: 8) {
                Glyph(name: "scores", size: 30).foregroundStyle(Theme.live)
                Text(L.s("No live games right now")).font(.rounded(17, .heavy))
                Text(L.s("Live games show here the moment they kick off.")).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 30)
            .background(CardBackground(tint: Theme.live, radius: DS.R.card))
        }
        if !liveOnly, mine.isEmpty && store.prefs.homeLeagues.allSatisfy({ store.games($0, day).isEmpty }) && !(day == .upcoming && !store.prefs.followedTeams.isEmpty) {
            let all = store.prefs.homeLeagues + store.myTeamLeagues
            VStack(spacing: 0) {
                if all.contains(where: { store.isLoading($0, day) }) {
                    skeletonRows
                } else if all.contains(where: { store.hasFailed($0, day) }) {
                    OfflineCard { Task { await store.loadViews(leagues: leagues, day: day, force: true) } }
                } else {
                    emptyState
                }
            }
            .padding(.horizontal, 14)
            .background(CardBackground(radius: DS.R.card))
        }
    }

    private func uniqueGames(_ games: [Game]) -> [Game] {
        var seen = Set<String>()
        return games.filter { seen.insert($0.id).inserted }
    }

    /// The round/stage line when every game in the section shares it ("CONMEBOL Libertadores, Final").
    static func commonNote(_ games: [Game]) -> String? {
        guard games.first?.sport.isTeamSport == true else { return nil }
        let notes = games.map { GameText.note($0) }
        guard let first = notes.first ?? nil, notes.allSatisfy({ $0 == first }) else { return nil }
        return first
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
        ForEach(store.prefs.homeLeagues, id: \.self) { k in
            if let def = LeagueCatalog.league(k) {
                let games = store.games(k, day)
                if !games.isEmpty {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.top, 4)
                    SectionHeader(title: def.name(L.language), logo: store.scoreboard(k, day)?.logo ?? def.logoURL) { router.page = .league(k) }
                    list(games, label: false, leagues: [k])
                }
            }
        }
        if mine.isEmpty && store.prefs.homeLeagues.allSatisfy({ store.games($0, day).isEmpty }) && !(day == .upcoming && !store.prefs.followedTeams.isEmpty) {
            let all = store.prefs.homeLeagues + store.myTeamLeagues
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
            I20Icon("calendar", size: 22, weight: .semibold).foregroundStyle(Theme.tertiary)
            Text(day.emptyText).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }

    @ViewBuilder
    private func list(_ games: [Game], label: Bool, compactEmpty: Bool = false, leagues: [String] = [], hideNote: Bool = false) -> some View {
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
        } else if games.count > 8, games.allSatisfy({ $0.sport == .tennis }) {
            TennisGroupedList(games: games) { g, group in
                Button { Haptics.select(); router.open(group, at: g) } label: { GameRow(game: g, showLeagueLabel: label) }
                    .buttonStyle(PressableRowStyle())
                    .gameTransitionSource(g.id, ns: gameNS)
                    .id("row-" + g.id)
            }
        } else {
            ForEach(Array(games.enumerated()), id: \.element.id) { i, g in
                if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                Button { Haptics.select(); router.open(games, at: g) } label: { GameRow(game: g, showLeagueLabel: label, hideNote: hideNote) }
                    .buttonStyle(PressableRowStyle())
                    .staggerIn("rows-\(day.rawValue)-\(leagues.first ?? "")", index: i)
                    .contextMenu {
                        if g.sport.isTeamSport {
                            ForEach(g.competitors) { c in
                                Button { router.teamSheet = TeamRef(leagueKey: g.leagueKey, teamId: c.id) } label: {
                                    Label(c.name, systemImage: "shield.lefthalf.filled")
                                }
                            }
                        }
                        if store.prefs.homeLeagues.contains(g.leagueKey) {
                            Button { router.page = .league(g.leagueKey) } label: {
                                Label(LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "", systemImage: "trophy")
                            }
                        }
                    }
                    .sensoryFeedback(.impact(weight: .heavy), trigger: store.scoreTick[g.id] ?? 0) { _, _ in store.prefs.goalHaptics }
                    .id("row-" + g.id)
            }
        }
    }

    // MARK: first run

    private var welcome: some View {
        VStack(spacing: 16) {
            Image("BrandMark").resizable().frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            HStack(spacing: -10) {
                ForEach(LeagueCatalog.all.prefix(7)) { l in
                    LeagueLogo(league: l, size: 46).padding(6).background(Circle().fill(Color.white.opacity(0.1)))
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
                I20Icon("calendar.badge.clock", size: 22, weight: .semibold).foregroundStyle(Theme.tertiary)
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


/// Home section header: league logo (28 pt), bold name, the shared round/stage line, a league-colour
/// strip. Opaque so it can stay pinned over the rows while scrolling inside that league.
struct LeagueBand: View {
    let title: String
    var logo: URL? = nil
    var systemImage: String? = nil
    var subtitle: String? = nil
    var tint: Color = Theme.brand
    var live: Int = 0
    var action: () -> Void
    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 24, style: .continuous)
        Button(action: { Haptics.select(); action() }) {
            HStack(spacing: 12) {
                if let systemImage {
                    I20Icon(systemImage, size: 18, weight: .bold).foregroundStyle(tint)
                        .frame(width: 34, height: 34).background(Circle().fill(tint.opacity(0.18)))
                } else {
                    TeamLogo(url: logo, size: 28)
                        .frame(width: 34, height: 34).background(Circle().fill(Color.white.opacity(0.08)))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(19, .heavy)).lineLimit(1).minimumScaleFactor(0.75)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.rounded(12, .semibold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 6)
                if live > 0 {
                    HStack(spacing: 4) {
                        Circle().fill(Theme.live).frame(width: 6, height: 6)
                        Text(L.f("%d live", live)).font(.rounded(12, .bold)).foregroundStyle(Theme.live)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Theme.live.opacity(0.14)))
                }
                I20Icon("chevron.forward", size: 13, weight: .heavy).foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background {
                ZStack {
                    shape.fill(DS.s1)
                    shape.fill(LinearGradient(colors: [tint.opacity(0.42), tint.opacity(0.16)], startPoint: .leading, endPoint: .trailing))
                }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1) }
            .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
    }
}

/// Rows of one home section: the lower half of the league card.
struct LeagueSectionBody<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 24, bottomTrailingRadius: 24, topTrailingRadius: 0, style: .continuous)
        VStack(spacing: 0) { content }
            .padding(.horizontal, 14).padding(.bottom, 4)
            .background(shape.fill(DS.s1))
            .overlay(shape.strokeBorder(Theme.cardStroke, lineWidth: 1))
            .padding(.top, -16)     // sits flush under its header (cancels the stack spacing)
    }
}
