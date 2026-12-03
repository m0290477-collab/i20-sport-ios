import SwiftUI

enum BoardKind: Hashable { case home, myTeams, league(String) }

/// Narrowing step C: a Home section's identity and kind. The page computes membership (which of these exist,
/// in order); HomeSectionView renders one, reading only its own section's boxes.
enum HomeSectionKind: Equatable { case featured, mine, league(String) }
struct HomeSectionRef: Identifiable { let id: String; let kind: HomeSectionKind }

/// Home, My Teams and every league page share this screen (build 10: H3 glass card; league pages tinted).
struct ScoreboardPage: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.gameTransitionNS) private var gameNS
    let kind: BoardKind
    @State private var day: DayTab = .today
    @State private var didTop = false
    /// b35 (owner: league pages stutter near the top): the pull distance, scroll phase and refresh flag live in their
    /// own observed box read only by the small ball overlay, so overscrolling never re-renders this whole page per frame.
    @State private var pull = PullState()
    /// Build 11: games of the day picked in the header calendar (Home only).
    @State private var dated: [(String, [Game])] = []
    @State private var datedLoading = false

    /// b35: a league page pulls with its own sport's ball; Home / My Teams (mixed sports) with a neutral mark.
    private var ballSymbol: String { if case .league(let k) = kind { return RefreshBall.symbol(league: k) }; return RefreshBall.neutral }

    private var pickedDay: Date? { if case .home = kind { return router.homeDate } else { return nil } }

    private var leagues: [String] {
        switch kind {
        case .home: Array(Set(store.prefs.homeLeagues + store.myTeamLeagues))
        case .myTeams: store.myTeamLeagues
        case .league(let k): [k]
        }
    }

    /// Only the screen on show polls.
    private var onScreen: Bool {
        // Build 14 (audit): a list under the open game card is not on screen (no 5 s live refresh under the card).
        guard router.gameSheet == nil || router.split else { return false }   // b42: beside the game page on wide windows
        switch kind {
        case .home: return router.main == .home
        case .myTeams: return router.main == .myTeams
        case .league(let k): return router.main == .league(k)
        }
    }

    private var tint: Color {
        switch kind {
        case .league(let k): Palette.league(k).glowColor
        default: DS.emerald
        }
    }

    var body: some View { PerfHooks.body("scoreboard") { bodyCore } }

    /// Build 20 (owner 11:13): Yesterday · Today · Upcoming is the first thing under the header and never moves;
    /// pull-to-refresh opens below it.
    private var showsDayBar: Bool {
        if case .home = kind, store.prefs.followedLeagues.isEmpty && store.prefs.followedTeams.isEmpty { return false }
        if case .league(let k) = kind, store.isOffseason(k) { return false }
        return true
    }

    @ViewBuilder private var pinnedBar: some View {
        if showsDayBar {
            HStack(spacing: 8) {
                Group {
                    if let d = pickedDay { HomeDayBar(date: d, tint: tint) }
                    else { GlassSegmented(items: DayTab.allCases, selection: $day, tint: tint) { $0.title } }
                }
                // b42 (owner recording 14:49: "Alerts for this league" card above the table on some leagues only): ONE
                // league-page system — the league's alerts bell sits in the header bar on every league, never as a card.
                if let k = leagueBellKey { NotifyBellButton(target: .league(k), size: 34).id("bell-" + k) }
            }
            .padding(.horizontal, 12.5).padding(.top, 2).padding(.bottom, 8)
        } else if let k = leagueBellKey {
            HStack { Spacer(); NotifyBellButton(target: .league(k), size: 34).id("bell-" + k) }
                .padding(.horizontal, 12.5).padding(.top, 2).padding(.bottom, 4)
        }
    }

    /// The league whose alerts bell the header bar carries (league pages whose alerts are supported).
    private var leagueBellKey: String? {
        if case .league(let k) = kind, AlertSubs.supports(k) { return k }
        return nil
    }

    /// Build 24 (owner IMG_9038): on a league page the day bar steps away while reading down, back on any scroll up.
    @State private var barHidden = false
    private var barHides: Bool { if case .league = kind { return true }; return false }

    @ViewBuilder private var bodyCore: some View {
        VStack(spacing: 0) {
        pinnedBar
            .frame(height: barHides && barHidden ? 0 : nil, alignment: .top)
            .clipped()
            .opacity(barHides && barHidden ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: barHidden)
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(spacing: 0) {
                Color.clear.frame(height: 0).id("top")
                WeakNetworkBanner(leagues: leagues, day: day)
                if case .home = kind, store.prefs.followedLeagues.isEmpty && store.prefs.followedTeams.isEmpty {
                    welcome
                } else {
                    if case .home = kind, day == .today, pickedDay == nil {
                        // Build 14 (owner item 1): a followed team's match day opens on its big card.
                        // Build 15 (day switch 59 → 135 ms in b14): these cards come and go with the day WITHOUT the
                        // segment's animation (an animated removal re-laid the whole list out over several frames).
                        // Narrowing step C: the pick lives in its own child view (HomeHeroView) — it reads the
                        // followed teams' and home leagues' boxes, so a republish re-runs the pick, not this page.
                        HomeHeroView().equatable()
                    }
                    if case .league(let k) = kind, LeagueCatalog.isResultsOnly(k) {
                        Label(L.s("Results only · final scores, no live updates"), systemImage: "flag.checkered")
                            .font(.system(size: TypeScale.snap(12.0), weight: .medium)).foregroundStyle(DS.mist)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5.5).padding(.bottom, 7.5)
                    }
                    // b42 (owner recording 14:49: "ONE system for all leagues"): every league page follows one order —
                    // games → table → leaders → videos → news (leaders moved under the table, see leagueExtrasLazy).
                    if case .league(let k) = kind, store.isOffseason(k) {
                        EmptyCard(title: L.f("%@ Returns Next Season", LeagueCatalog.league(k)?.name(L.language) ?? ""))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .h3Segment(.single)
                    } else {
                        // Build 20 (owner): the day control is pinned above the list (see pinnedBar); the cards start
                        // here, each league its own card. Content without a league header opens with a plain top piece.
                        if let _ = pickedDay {
                            datedSlot
                        } else {
                            // Build 11: the day lists swap instantly (cached per day); only the segment's lozenge
                            // slides. Animating the whole card's rows on a day switch made it feel heavy.
                            cardBody
                                .transaction(value: day) { if !B11Legacy.on { $0.animation = nil } }
                        }
                        Color.clear.frame(height: 18).h3Segment(.bottom)
                    }
                    // b34 (owner: no repeats): the table, leaders and alerts row live under the Today tab only
                    // (they repeated identically under Yesterday / Today / Upcoming).
                    if case .league(let k) = kind, day == .today, let def = LeagueCatalog.league(k) {
                        // Build 13 (owner: league pages stutter): each extra is its own lazy child (built when it
                        // scrolls in), not one big block built in a single frame.
                        if B13Legacy.on { leagueExtras(k, def) } else { leagueExtrasLazy(k, def) }
                    }
                }
                Color.clear.frame(height: 1).id("bottom")
            }
            .padding(.horizontal, 12.5)
            .padding(.top, 3.5)
            .padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .modifier(HideOnScrollDown(hidden: $barHidden, active: barHides && showsDayBar))
        .modifier(DebugScrollY())
        .defaultScrollAnchor(.top)
        .onChange(of: onScreen, initial: true) { _, on in
            guard on, PerfHooks.on else { return }
            PerfNav.appeared(perfName)
            // The first screen after launch takes over from "launch" (hang / hitch attribution).
            if PerfRecorder.shared.currentRoute == "launch" { PerfRecorder.shared.setRoute(router.perfRoute) }
        }
        .onChange(of: perfHasContent, initial: true) { _, v in if v { PerfNav.content(perfName) } }
        .onAppear {
            // Build 14: a league page switched to from the menu starts at its top (once; a pop back keeps its place).
            guard !didTop else { return }
            didTop = true
            if case .league = kind { withAnimation(nil) { proxy.scrollTo("top", anchor: .top) } }
        }
        .onChange(of: onScreen) { _, on in
            // Build 15: kept-alive league pages come back at their top when switched to from the menu.
            if on, case .league = kind, router.path.isEmpty { withAnimation(nil) { proxy.scrollTo("top", anchor: .top) } }
            #if DEBUG
            if on, case .league = kind { PerfProbe.endAfterFrame("tab_switch_ms"); PerfProbe.endAfterFrame("section_switch_ms") }
            #endif
        }
        #if DEBUG
        .onAppear {
            if let d = UserDefaults.standard.string(forKey: "day").flatMap(DayTab.init(rawValue:)) { day = d }
        }
        #endif
        .task(id: pickedDay) { await loadDated() }
        .task(id: "vis|\(leagues.sorted())|\(onScreen)") {
            // Build 14 (audit): the relay refetches only leagues on screen.
            guard onScreen else { return }
            let ls = leagues
            store.showLeagues(ls)
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
            store.hideLeagues(ls)
        }
        .task(id: "warm|\(leagues.sorted())|\(onScreen)") {
            // Build 14: once Home has settled, the followed leagues' cached days and tables are read from disk
            // (a menu switch then draws its first frame from memory). Build 18: the who's-hot card is gone.
            // b35 (owner: "the rest of the leagues" still stutter): every league page does what Home does — its saved
            // Yesterday / Today / Upcoming lists (and table) come from disk into memory at once, then the two tabs not on
            // show are read ahead in the background, so a tab switch draws its list in the first frame.
            if case .league(let k) = kind, onScreen {
                await store.warmFromDisk(leagues: [k])
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                for d in DayTab.allCases where d != day {
                    guard !Task.isCancelled else { return }
                    await store.loadScoreboard(k, d)
                }
                return
            }
            guard case .home = kind, onScreen else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await store.warmFromDisk(leagues: Array(Set(store.prefs.followedLeagues + store.prefs.homeLeagues)))
        }
        .onChange(of: router.homeJump) { _, _ in
            // Calendar pick of today: back to Home's own Today.
            if pickedDay == nil, day != .today { day = .today }
            withAnimation(nil) { proxy.scrollTo("top", anchor: .top) }
        }
        .onScrollGeometryChange(for: CGFloat.self) { g in max(0, -(g.contentOffset.y + g.contentInsets.top)).rounded() } action: { _, v in pull.set(v) }
        .onScrollPhaseChange { _, phase in pull.setInteracting(phase == .interacting) }
        .overlay(alignment: .top) { PullBallOverlay(pull: pull, symbol: ballSymbol) }
        .refreshable {
            HeaderWordmark.wakeUp()   // b29: the wordmark plays its shimmer once on pull
            // b35 (owner recording: the list jumped down and snapped back): the reload runs behind, so the pull
            // returns at once (no held refresh inset), the ball spins in the overlay, and the list stays as it is —
            // only rows whose game changed are rewritten (DataStore.setBoard keeps unchanged games as they were).
            guard !pull.refreshing else { return }
            pull.setRefreshing(true)
            let ls = leagues, d = day, box = pull
            Task { @MainActor in
                await store.loadViews(leagues: ls, day: d, force: true)
                box.setRefreshing(false)
            }
        }
        .task(id: "\(leagues.sorted())|\(day.rawValue)|\(onScreen)") {
            await store.loadViews(leagues: leagues, day: day)
            // Build 15: the crest warm-up waits a few frames, so a day / league switch draws first.
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            // Build 14: every crest this list (and a league page's table) will draw, decoded before it scrolls in.
            if onScreen {
                var logos = leagues.flatMap { store.games($0, day) }.flatMap { $0.competitors.map(\.logoURL) }
                if case .league(let k) = kind { logos += (store.standings[k] ?? []).flatMap { $0.rows.map(\.logoURL) } }
                ImageCache.warmCrests(logos)
            }
            #if DEBUG
            if UserDefaults.standard.string(forKey: "tab") == "table", case .league = kind {
                try? await Task.sleep(for: .seconds(3))
                proxy.scrollTo("standings", anchor: .top)
            }
            if UserDefaults.standard.string(forKey: "tab") == "leaders", case .league = kind {
                try? await Task.sleep(for: .seconds(6))
                proxy.scrollTo("leaders", anchor: .top)
            }
            #endif
            if case .home = kind, store.prefs.kickoffReminder {
                if day == .today { await store.loadViews(leagues: store.myTeamLeagues, day: .upcoming) }
                await KickoffReminders.replan(store: store)
            }
            // Build 24: reminders follow reschedules / finished games seen in these lists.
            await MatchReminders.refresh(leagues.flatMap { store.games($0, day) })
            // b25c: before noon, a US league's night game can still be live on yesterday's list (ESPN dates are US
            // Eastern); read those lists once so Home's featured card can show it.
            if case .home = kind, day == .today, onScreen, Calendar.current.component(.hour, from: Date()) < 12 {
                let us = leagues.filter { !$0.hasPrefix("soccer/") && store.games($0, .yesterday).isEmpty }.prefix(6)
                await withTaskGroup(of: Void.self) { g in for k in us { g.addTask { await store.loadScoreboard(k, .yesterday) } } }
            }
            if day == .today, onScreen { await store.pollLive(leagues: leagues) }
        }
        #if DEBUG
        .onAppear { if case .league = kind, onScreen { PerfProbe.endAfterFrame("tab_switch_ms"); PerfProbe.endAfterFrame("section_switch_ms") } }
        .onReceive(NotificationCenter.default.publisher(for: .perfDay)) { n in
            guard case .home = kind, let d = n.object as? DayTab else { return }
            withAnimation(DS.Motion.move) { day = d }
            PerfProbe.endAfterFrame("day_switch_ms")
        }
        .onReceive(NotificationCenter.default.publisher(for: .perfLeagueDay)) { n in
            guard case .league = kind, onScreen, let d = n.object as? DayTab else { return }
            day = d
        }
        .onReceive(NotificationCenter.default.publisher(for: .perfScrollLeague)) { n in
            guard case .league = kind, onScreen else { return }
            withAnimation(.linear(duration: 2)) { proxy.scrollTo((n.object as? String) == "up" ? "top" : "bottom", anchor: (n.object as? String) == "up" ? .top : .bottom) }
        }
        .task {
            // Build 18 tour: `-homescroll mid|bottom` scrolls Home down once it has drawn.
            guard case .home = kind, let w = UserDefaults.standard.string(forKey: "homescroll"), w == "mid" || w == "bottom" else { return }
            try? await Task.sleep(for: .seconds(7))
            let all = leagues.flatMap { store.games($0, day) }
            let pick = w == "bottom" ? all.last : (all.count > 1 ? all[all.count / 2] : all.last)
            if let g = pick { withAnimation(nil) { proxy.scrollTo("row-" + g.id, anchor: w == "bottom" ? .bottom : .center) } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .perfScroll)) { _ in
            guard case .home = kind else { return }
            let all = leagues.flatMap { store.games($0, day) }
            if let last = all.last { withAnimation(.linear(duration: 2)) { proxy.scrollTo("row-" + last.id, anchor: .bottom) } }
        }
        #endif
        }
        }
    }

    // MARK: picked calendar day (build 11)

    private func loadDated() async {
        guard let d = pickedDay else { dated = []; datedLoading = false; return }
        let ls = leagues, cache = DayCache.shared
        // b34 (owner: date picks froze on skeletons): a day read before shows at once; a settled past day is final.
        if let hit = cache.cached(d, leagues: ls) {
            dated = shapeDated(hit); datedLoading = false
            if cache.settled(d, leagues: ls) { cache.prefetch(around: d, leagues: ls, store: store); return }
        } else {
            datedLoading = true   // the list on show stays (dimmed, small spinner) until this day lands
        }
        let r = await cache.load(d, leagues: ls, store: store)
        guard pickedDay == d else { return }
        dated = shapeDated(r)
        datedLoading = false
        cache.prefetch(around: d, leagues: ls, store: store)
    }

    /// Home's order, only leagues the app knows (a header never shows a raw key).
    private func shapeDated(_ r: [(String, [Game])]) -> [(String, [Game])] {
        let order = store.prefs.homeLeagues
        return r.filter { LeagueCatalog.league($0.0) != nil }
            .sorted { (order.firstIndex(of: $0.0) ?? 999) < (order.firstIndex(of: $1.0) ?? 999) }
            .map { ($0.0, Self.sortedGames($0.1)) }
    }

    /// b34: while a picked day loads, the list on show stays (dimmed) with a small spinner above it; the
    /// skeleton is only for a first pick with nothing at all to show.
    @ViewBuilder
    private var datedSlot: some View {
        if datedLoading {
            VStack(spacing: 0) {
                DayLoadingLine()
                Group { if dated.isEmpty { cardBody } else { datedList } }
                    .opacity(0.5).allowsHitTesting(false)
            }
        } else {
            datedBody
        }
    }

    @ViewBuilder
    private var datedList: some View {
        ForEach(Array(dated.enumerated()), id: \.element.0) { i, sec in
            if i > 0 { H3CardBreak() }
            H3LeagueHeader(leagueKey: sec.0, live: sec.1.filter(\.isLive).count, subtitle: Self.commonNote(sec.1)).h3LeagueHead(sec.0)
            BoardRows(games: sec.1, showLeague: false, day: day)
        }
    }

    @ViewBuilder
    private var datedBody: some View {
        if datedLoading && dated.isEmpty || dated.isEmpty { H3CardTop() }
        if datedLoading && dated.isEmpty {
            VStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { i in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    SkeletonGameRow()
                }
            }
            .padding(.horizontal, 14.5).h3Segment(.middle)
        } else if dated.isEmpty {
            VStack(spacing: 7.5) {
                I20Icon("calendar", size: 19.5, weight: .semibold).foregroundStyle(Theme.tertiary)
                Text(L.s("No games for your leagues on this day")).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 28.5).padding(.horizontal, 14.5)
            .h3Segment(.middle)
        } else {
            // Build 19 (owner, IMG_8962): each league is its own card with a clear gap, header on a lighter band.
            datedList
        }
    }

    // MARK: card body

    /// League sections in the user's order; games appear once (a followed team's game sits under its league;
    /// only followed teams in leagues not on Home get a "My Teams" section). Narrowing step C: the page now
    /// computes only section MEMBERSHIP (HomeSectionRef: which sections exist, in order); each section's games,
    /// header and rows live in HomeSectionView, which reads only its own section's boxes.

    private var perfName: String {
        switch kind {
        case .home: return "home"
        case .myTeams: return "myTeams"
        case .league(let k): return "league:" + k
        }
    }
    /// Build 16 perf: the screen shows its first content (games, or a settled empty / error state).
    private var perfHasContent: Bool {
        guard PerfHooks.on, onScreen else { return false }
        return leagues.contains { !store.games($0, day).isEmpty } || !leagues.contains { store.isLoading($0, day) }
    }

    private var homeSectionRefs: [HomeSectionRef] { PerfHooks.span("list.sections") { homeSectionRefsCore } }
    private var homeSectionRefsCore: [HomeSectionRef] {
        // Membership only — the same decisions the old homeSections made about which sections exist and in
        // which order, but reading only emptiness and rivalry flags (never sorting, never building a row).
        // Build 29 (item 10, owner rule): the day's golden games (great rivalries — El Clásico, derbies …) are
        // pinned first on Home as their own section, so outside Upcoming a section survives only if it keeps a
        // non-golden game, and the Featured section exists if any golden game exists. Upcoming spans several
        // days, so there golden games lead their own day inside each list instead (no extraction).
        let shown = Set(store.prefs.homeLeagues)
        let extra = store.myTeamsGames(day).filter { !shown.contains($0.leagueKey) }
        // b37 (owner IMG_9168): no separate Featured section any more — a golden game is pinned at the top of its
        // own league section on every day tab (sortedGames), so every non-empty section survives.
        let goldActive = false
        func survives(_ gs: [Game]) -> Bool { goldActive ? gs.contains { Rivalry.of($0) == nil } : !gs.isEmpty }
        var anyGold = goldActive && extra.contains { Rivalry.of($0) != nil }
        var leagues: [HomeSectionRef] = []
        for k in store.prefs.homeLeagues where LeagueCatalog.league(k) != nil {
            let g = store.games(k, day)
            if goldActive && !anyGold && g.contains(where: { Rivalry.of($0) != nil }) { anyGold = true }
            if survives(g) { leagues.append(HomeSectionRef(id: k, kind: .league(k))) }
        }
        var refs: [HomeSectionRef] = []
        if survives(extra) { refs.append(HomeSectionRef(id: "myteams", kind: .mine)) }
        refs += leagues
        if anyGold { refs.insert(HomeSectionRef(id: "featured", kind: .featured), at: 0) }
        return refs
    }

    /// Live first, then by time (finished games keep their order at the end of a live day).
    /// Static since narrowing step C: the section child views sort their own leagues' games.
    static func sortedGames(_ g: [Game]) -> [Game] { PerfHooks.span("list.sort") { sortedGamesCore(g) } }
    private static func sortedGamesCore(_ g: [Game]) -> [Game] {
        // b37 (owner IMG_9168): golden games (great rivalries — derbies, El Clásico …) are pinned at the very top of
        // their section on every day tab, Home and league pages (kick-off order among them); the rest stay live
        // first, then by full kick-off date + time (b29 led each day with its golden game, so a Sunday 8:30 derby
        // sat above the Sunday 6:00 games). Ties keep a stable order by id.
        let gold = Set(g.lazy.filter { Rivalry.of($0) != nil }.map(\.id))
        func before(_ a: Game, _ b: Game) -> Bool {
            if !gold.isEmpty {
                let ga = gold.contains(a.id), gb = gold.contains(b.id)
                if ga != gb { return ga }
            }
            if a.isLive != b.isLive { return a.isLive }
            if a.date != b.date { return a.date < b.date }
            return a.id < b.id
        }
        // Build 15: day lists come from the relay in kick-off order, so outside live play they are already in order.
        if zip(g, g.dropFirst()).allSatisfy({ !before($1, $0) }) { return g }
        return g.sorted(by: before)
    }

    @ViewBuilder
    private var cardBody: some View {
        switch kind {
        case .home:
            let refs = homeSectionRefs
            if refs.isEmpty {
                H3CardTop()
                BoardStateView(leagues: store.prefs.homeLeagues + store.myTeamLeagues, day: day)
            } else {
                // Build 19 (owner, IMG_8962): the day bar closes its own card; each league is its own card with a
                // clear gap, its header on a lighter band. The last card is closed by the shared bottom piece.
                // Narrowing step C: each section's header + rows are HomeSectionView, gated like the rows are.
                ForEach(Array(refs.enumerated()), id: \.element.id) { i, ref in
                    if i > 0 { H3CardBreak() }
                    HomeSectionView(kind: ref.kind, day: day).equatable()
                }
            }
        case .myTeams:
            MyTeamsBoardView(day: day).equatable()
        case .league(let k):
            LeagueBoardView(leagueKey: k, day: day).equatable()
        }
    }

    /// Build 13: the same extras as separate lazy children; standings tables one child each, rows lazy inside.
    @ViewBuilder
    /// b42 (owner recording 14:49): ONE league-home template for every league and sport, fixed order under the games:
    /// bracket (knockout months) → table → leaders → videos → news. The alerts bell lives in the header bar.
    private func leagueExtrasLazy(_ k: String, _ def: LeagueDef) -> some View {
        if def.hasBracket && BracketSeason.isActive(k) { BracketLink(leagueKey: k, tint: tint).padding(.top, 12.5) }
        if def.hasStandings {
            StandingsSection(leagueKey: k, highlight: Set(store.prefs.followedTeams.filter { $0.leagueKey == k }.map(\.teamId)), lazy: false)  // no lazy stack nested in the page's lazy stack (it re-measured while scrolling)
                .id("standings")
                .padding(.top, 12.5)
        }
        if CentreStore.supports(k) { LeagueLeadersCard(leagueKey: k).id("leaders").padding(.top, 12.5) }
        // Videos before News (owner rule), Today tab only.
        HomeHighlightsCard(leagues: [k], listed: store.games(k, .today)).padding(.top, 12.5)
        NewsCard(leagueKey: k, names: [], path: "x/news/latest", collapse: true).padding(.top, 12.5)
    }

    @ViewBuilder
    private func leagueExtras(_ k: String, _ def: LeagueDef) -> some View {
        VStack(spacing: 12.5) {
            if def.hasBracket && BracketSeason.isActive(k) { BracketLink(leagueKey: k, tint: tint) }
            if def.hasStandings {
                StandingsSection(leagueKey: k, highlight: Set(store.prefs.followedTeams.filter { $0.leagueKey == k }.map(\.teamId)))
                    .id("standings")
            }
            if CentreStore.supports(k) { LeagueLeadersCard(leagueKey: k).id("leaders") }
            HomeHighlightsCard(leagues: [k], listed: store.games(k, .today))
            NewsCard(leagueKey: k, names: [], path: "x/news/latest", collapse: true)
        }
        .padding(.top, 12.5)
    }

    /// The round/stage line when every game in the section shares it ("CONMEBOL Libertadores, Final").
    static func commonNote(_ games: [Game]) -> String? {
        guard games.first?.sport.isTeamSport == true else { return nil }
        let notes = games.map { GameText.note($0) }
        guard let first = notes.first ?? nil, notes.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    // MARK: first run

    private var welcome: some View {
        VStack(spacing: 14.5) {
            Image("BrandMark").resizable().frame(width: 75.5, height: 75.5).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(spacing: -10) {
                ForEach(LeagueCatalog.all.prefix(7)) { l in
                    LeagueLogo(league: l, size: 41.5).padding(5.5).background(Circle().fill(Color.white.opacity(0.1)))
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            Text(L.s("Choose the teams and leagues you want to follow.")).font(.rounded(20, .bold)).multilineTextAlignment(.center)
            Button(L.s("Get Started")) { router.go(.customize) }
                .font(.rounded(17, .bold)).foregroundStyle(.black)
                .padding(.horizontal, 25.5).padding(.vertical, 10.5)
                .background(Capsule().fill(.white))
        }
        .frame(maxWidth: .infinity)
        .padding(21.5)
        .h3Segment(.single)
    }
}

/// Narrowing step C: the row list of a board section, formerly ScoreboardPage.rows/row/rowCore — moved
/// verbatim into its own view so a section view renders its rows without the page body. Tennis grouping,
/// dividers, the context menu, the zoom source and the goal haptic are unchanged.
private struct BoardRows: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.gameTransitionNS) private var gameNS
    let games: [Game]
    let showLeague: Bool
    let day: DayTab

    var body: some View {
        if games.count > 8, games.allSatisfy({ $0.sport == .tennis }) {
            TennisGroupedList(games: games) { g, group in
                Button { Haptics.select(); router.open(group, at: g) } label: { GameRow(game: g, showLeagueLabel: showLeague).equatable() }
                    .buttonStyle(PressableRowStyle())
                    .id("row-" + g.id)
            }
            .padding(.horizontal, 14.5)
            .h3Segment(.middle)
        } else {
            // Build 27 (owner, after trying day sections): one continuous list again, no day headers or tints; every
            // upcoming row carries its own date under the kick-off time, bigger and in red (H3GameRow.preSub).
            ForEach(Array(games.enumerated()), id: \.element.id) { i, g in
                VStack(spacing: 0) {
                    if i > 0 { H3Divider() }
                    Button { Haptics.select(); router.open(games, at: g) } label: { row(g, showLeague: showLeague) }
                        .buttonStyle(PressableRowStyle())
                        .modifier(RowStaggerIn(index: i, key: "\(day)|" + g.id))
                        .gameTransitionSource(g.id, ns: gameNS)
                        .rowMenu(enabled: !RowExp.noRowMenu) {
                            if g.sport.isTeamSport {
                                ForEach(g.competitors) { c in
                                    Button { router.push(TeamRef(leagueKey: g.leagueKey, teamId: c.id)) } label: {
                                        Label(c.name, systemImage: "shield.lefthalf.filled")
                                    }
                                }
                            }
                            Button { router.go(.league(g.leagueKey)) } label: {
                                Label(LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "", systemImage: "trophy")
                            }
                            // Build 13 (owner addition 6): share the result as our own card image.
                            if g.state == .post, !store.scoreHidden(g) {
                                ShareLink(item: ScoreCardImage(game: g), preview: SharePreview(ShareCard.text(g, hidden: false), image: Image("BrandMark"))) {
                                    Label(L.s("Share result"), systemImage: "square.and.arrow.up")
                                }
                            }
                        }
                        .goalHaptic(g, tick: g.state == .pre ? 0 : (store.scoreTick[g.id] ?? 0), on: store.prefs.goalHaptics)
                }
                // Build 14 (owner: rows ghosted / day switch fades): rows draw at full opacity at once, no rise-and-fade.
                // Build 20 (owner: more life): only the very first list after launch rises in, staggered, once.
                .launchStagger(i)
                .h3Segment(.middle)
                .id("row-" + g.id)
            }
        }
    }

    @ViewBuilder
    private func row(_ g: Game, showLeague: Bool, dated: Bool = true) -> some View {
        // Build 20 (owner 11:23): a great rivalry's row gets the champagne keyline, a slow glint and its name.
        if let r = Rivalry.of(g) {
            // b37 (owner IMG_9168: the badge was cut at the card's top edge): the name chip is laid out above the
            // keyline (centred on it, inside the row's own bounds) instead of an offset overlay poking out.
            VStack(spacing: 0) {
                RivalryChip(rivalry: r).padding(.bottom, -7).zIndex(1)
                rowCore(g, showLeague: showLeague, dated: dated)
                    .padding(.top, 10).padding(.bottom, 2)
                    .rivalryGold(r, radius: 16)
            }
            .padding(.horizontal, 5.5).padding(.top, 9).padding(.bottom, 7)
        } else {
            rowCore(g, showLeague: showLeague, dated: dated)
        }
    }

    @ViewBuilder
    private func rowCore(_ g: Game, showLeague: Bool, dated: Bool = true) -> some View {
        if g.sport.isTeamSport, g.competitors.count == 2 {
            if B13Legacy.on { H3GameRow(game: g, showDay: day == .upcoming && dated, showLeague: showLeague) }
            else { H3GameRow(game: g, showDay: day == .upcoming && dated, showLeague: showLeague).equatable() }
        } else if g.sport == .racing, g.competitors.count > 2 {
            H3GridBlock(game: g)
        } else {
            GameRow(game: g, showLeagueLabel: showLeague).equatable().padding(.horizontal, 16.5)
        }
    }
}

/// Never a blank card: skeletons while loading (capped), offline with a retry, or a plain empty line.
/// Formerly ScoreboardPage.stateBlock/skeletonRows/emptyState, moved verbatim in narrowing step C so the
/// board child views share it.
private struct BoardStateView: View {
    @Environment(DataStore.self) private var store
    let leagues: [String]
    let day: DayTab

    var body: some View {
        Group {
            if LegalData.on, !leagues.isEmpty, leagues.allSatisfy({ !LegalData.covered($0) }) {
                // Build 45: no free source with a commercial licence carries this league's games (NHL and others).
                EmptyCard(title: L.legal("Not available yet"), subtitle: L.legal("This section will return when its data is available."))
            } else if leagues.contains(where: { store.isLoading($0, day) }) {
                skeletonRows
            } else if !leagues.isEmpty, leagues.allSatisfy({ store.hasFailed($0, day) }) {
                OfflineCard { Task { await store.loadViews(leagues: leagues, day: day, force: true) } }
            } else {
                emptyState
            }
        }
        .padding(.horizontal, 14.5)
        .h3Segment(.middle)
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
        VStack(spacing: 7.5) {
            I20Icon("calendar", size: 19.5, weight: .semibold).foregroundStyle(Theme.tertiary)
            Text(day.emptyText).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28.5)
    }
}

/// Narrowing step C: Home's hero card (build 14 match-day card / build 25 featured card). The pick reads the
/// followed teams' and home leagues' boxes; as its own gated child it re-runs when those boxes change, not
/// when anything else on the page does. It has no value inputs — the page only mounts it for Home / Today /
/// no calendar pick — so the gate never serves a stale pick: the pick's own reads invalidate this node.
private struct HomeHeroView: View, Equatable {
    @Environment(DataStore.self) private var store

    nonisolated static func == (a: HomeHeroView, b: HomeHeroView) -> Bool { true }

    var body: some View {
        Group {
            if let md = MatchDayPick.pick(store: store) { MatchDayCard(game: md.0, teamId: md.1).id("matchday-" + md.0.id).padding(.bottom, 10.5) }
            // Build 25 (owner IMG_9060): otherwise the biggest live / next game of the user's leagues.
            else if let f = FeaturedPick.pick(store: store) { MatchDayCard(game: f, teamId: "", featured: true).id("featured-" + f.id).padding(.bottom, 10.5) }
            // Build 18 (owner): no Your Players / My Teams cards on Home (both are in the ☰ menu).
        }
        .transaction { $0.animation = nil }
    }
}

/// Narrowing step C: one Home section (header + rows), gated exactly like the rows (step B): == covers the
/// value inputs (kind, day); every store read happens inside the body, so it invalidates this node directly
/// and a parent-driven skip can never serve it stale. A league section reads ONLY its own league's box; the
/// Featured and My Teams sections are cross-league by construction and read the boxes their content merges.
private struct HomeSectionView: View, Equatable {
    @Environment(DataStore.self) private var store
    let kind: HomeSectionKind
    let day: DayTab

    nonisolated static func == (a: HomeSectionView, b: HomeSectionView) -> Bool {
        MainActor.assumeIsolated { a.kind == b.kind && a.day == b.day }
    }

    var body: some View {
        switch kind {
        case .league(let k):
            let all = ScoreboardPage.sortedGames(store.games(k, day))
            // Build 29: outside Upcoming the golden games move to the Featured section (see goldGames).
            let games = all   // b37: golden games stay in their own section, pinned first (sortedGames)
            Group {
                H3LeagueHeader(leagueKey: k, live: games.filter(\.isLive).count,
                               subtitle: ScoreboardPage.commonNote(games)).h3LeagueHead(k)
                BoardRows(games: games, showLeague: false, day: day)
            }
        case .mine:
            let all = ScoreboardPage.sortedGames(Self.extraGames(store: store, day: day))
            // Build 29: outside Upcoming the golden games move to the Featured section (see goldGames).
            let games = all   // b37: golden games stay in their own section, pinned first (sortedGames)
            Group {
                H3LeagueHeader(leagueKey: games.first?.leagueKey ?? "", title: L.s("My Teams"), glyph: "star_on",
                               live: games.filter(\.isLive).count).h3LeagueHead("")
                BoardRows(games: games, showLeague: true, day: day)
            }
        case .featured:
            let games = Self.goldGames(store: store, day: day)
            Group {
                H3LeagueHeader(leagueKey: games.first?.leagueKey ?? "", title: L.s("Featured"), live: games.filter(\.isLive).count,
                               featured: true).h3LeagueHead("")
                BoardRows(games: games, showLeague: true, day: day)
            }
        }
    }

    /// Followed teams' games in leagues not on Home (the "My Teams" section's content, as the page built it).
    private static func extraGames(store: DataStore, day: DayTab) -> [Game] {
        let shown = Set(store.prefs.homeLeagues)
        return store.myTeamsGames(day).filter { !shown.contains($0.leagueKey) }
    }

    /// Build 29 (item 10, owner rule): the day's golden games (great rivalries — El Clásico, derbies …),
    /// collected exactly as the page built them: sections in display order (My Teams extra first, then the
    /// leagues in the user's order), each section's games sorted, each golden game once, in kick-off order.
    private static func goldGames(store: DataStore, day: DayTab) -> [Game] {
        var pool = ScoreboardPage.sortedGames(extraGames(store: store, day: day))
        for k in store.prefs.homeLeagues where LeagueCatalog.league(k) != nil {
            pool += ScoreboardPage.sortedGames(store.games(k, day))
        }
        var seen = Set<String>()
        return pool.filter { Rivalry.of($0) != nil && seen.insert($0.id).inserted }.sorted { $0.date < $1.date }
    }
}

/// Narrowing step C: the My Teams board (one merged list across the followed teams' leagues — a single
/// cross-league surface by construction), as its own gated child of the page. Content unchanged.
private struct MyTeamsBoardView: View, Equatable {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let day: DayTab

    nonisolated static func == (a: MyTeamsBoardView, b: MyTeamsBoardView) -> Bool {
        MainActor.assumeIsolated { a.day == b.day }
    }

    var body: some View {
        let mine = ScoreboardPage.sortedGames(store.myTeamsGames(day))
        Group {
            H3CardTop()
            if store.prefs.followedTeams.isEmpty {
                EmptyCard(title: L.s("Follow Your Teams"),
                          subtitle: L.s("Keep up with stats, scores, and more for your favorite teams."),
                          buttonTitle: L.s("Choose Teams")) { router.go(.customize) }
                    .padding(14.5).h3Segment(.middle)
            } else if mine.isEmpty, day == .upcoming, !store.myTeamLeagues.contains(where: { store.isLoading($0, day) }) {
                NextFixtures().padding(.horizontal, 14.5).h3Segment(.middle)
            } else if mine.isEmpty, !store.myTeamLeagues.contains(where: { store.isLoading($0, day) }) {
                // Build 10: never a bare "No Events Today" — each team's next game (with countdown) and last result.
                VStack(spacing: 5.5) {
                    Text(day.emptyText).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 12.5)
                    MyTeamsSummaryCard()
                }
                .h3Segment(.middle)
            } else if mine.isEmpty {
                BoardStateView(leagues: store.myTeamLeagues, day: day)
            } else {
                BoardRows(games: mine, showLeague: true, day: day)
            }
        }
    }
}

/// Narrowing step C: a league page's games card, as its own gated child — it reads only its league's box
/// (the page's extras were already separate lazy children, build 13). Content unchanged.
private struct LeagueBoardView: View, Equatable {
    @Environment(DataStore.self) private var store
    let leagueKey: String
    let day: DayTab

    nonisolated static func == (a: LeagueBoardView, b: LeagueBoardView) -> Bool {
        MainActor.assumeIsolated { a.leagueKey == b.leagueKey && a.day == b.day }
    }

    var body: some View {
        let g = ScoreboardPage.sortedGames(store.games(leagueKey, day))
        Group {
            H3CardTop()
            if g.isEmpty { BoardStateView(leagues: [leagueKey], day: day) } else { BoardRows(games: g, showLeague: false, day: day) }
        }
    }
}

/// Weak network: the saved scores stay on screen with how old they are ("Offline · Updated 12 min ago").
struct WeakNetworkBanner: View {
    @Environment(DataStore.self) private var store
    let leagues: [String]
    let day: DayTab
    var body: some View {
        let offline = Connectivity.shared.isOffline || store.isOffline
        let failed = !leagues.isEmpty && leagues.contains(where: { store.hasFailed($0, day) })
        let has = leagues.contains { !store.games($0, day).isEmpty }
        if (offline || failed) && has {
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                HStack(spacing: 7.5) {
                    I20Icon("wifi.slash", size: 12.0, weight: .bold)
                    Text(text(ctx.date, offline: offline)).font(.system(size: TypeScale.snap(12.0), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                .foregroundStyle(DS.pearl)
                .padding(.horizontal, 12.5).frame(height: 28.5)
                .i20Glass(Capsule(), tint: Color.orange.opacity(0.35))
            }
            .padding(.bottom, 9)
            .transition(.opacity)
        }
    }

    private func text(_ now: Date, offline: Bool) -> String {
        let dates = leagues.compactMap { store.updatedAt($0, day) }
        let head = offline ? L.s("Offline") : L.s("Weak connection")
        guard let oldest = dates.min() else { return head + " · " + L.s("showing saved scores") }
        let mins = max(0, Int(now.timeIntervalSince(oldest) / 60))
        if mins < 1 { return head + " · " + L.s("Updated just now") }
        if mins < 60 { return head + " · " + L.f("Updated %d min ago", mins) }
        return head + " · " + L.f("Updated %d h ago", mins / 60)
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
            VStack(spacing: 5.5) {
                I20Icon("calendar.badge.clock", size: 19.5, weight: .semibold).foregroundStyle(Theme.tertiary)
                Text(L.s("No upcoming games for your teams this week")).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16.5)
            let games = next
            if !games.isEmpty {
                Text(L.s("Next fixtures")).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
                ForEach(Array(games.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    Button { Haptics.select(); router.open(games, at: g) } label: {
                        VStack(spacing: 0) {
                            Text(GameText.shortDate(g.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                            GameRow(game: g, showLeagueLabel: true).equatable()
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



extension View {
    /// Build 14: the goal haptic only on rows that can score (live / finished). Pre-game rows — a week of fixtures on
    /// Upcoming — no longer each carry a feedback generator.
    @ViewBuilder
    func goalHaptic(_ g: Game, tick: Int, on: Bool) -> some View {
        self   // Build 34 (owner): no vibration when a team scores
    }
}

extension View {
    /// Debug row experiments (`-rowexp 2`): the same row without its context menu.
    @ViewBuilder
    func rowMenu<M: View>(enabled: Bool, @ViewBuilder _ items: () -> M) -> some View {
        if enabled { self.contextMenu { items() } } else { self }
    }
}


/// Build 20: the first rows after launch fade up one after another (within the first 3 s of the app's life, first
/// 10 rows, once). Day / league switches and later loads draw at once. None with Reduce Motion.
private struct LaunchStagger: ViewModifier {
    let index: Int
    @MainActor static let start = Date()
    @State private var shown: Bool
    init(index: Int) {
        self.index = index
        let fresh = index < 10 && Date().timeIntervalSince(Self.start) < 8 && !UIAccessibility.isReduceMotionEnabled
        _shown = State(initialValue: !fresh)
    }
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 8)
            .task {
                guard !shown else { return }
                // Under the launch gate the rise would be unseen: it waits for the gate to lift.
                var n = 0
                while LaunchGate.shared.visible && n < 80 { try? await Task.sleep(for: .milliseconds(50)); n += 1 }
                withAnimation(.easeOut(duration: 0.32).delay(Double(index) * 0.035)) { shown = true }
            }
    }
}

extension View {
    /// b39 (owner: cold start feels slow): the first rows draw at once (no launch fade-up).
    func launchStagger(_ i: Int) -> some View { self }
}


/// Build 25 (owner IMG_9060): rows fade + rise in once, staggered, on first load and on a day switch (each row once
/// per day list, so scrolling back never replays it). Nothing with Reduce Motion.
struct RowStaggerIn: ViewModifier {
    static let appearFX = false   // b39: off (owner: no appear effects)
    let index: Int
    let key: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @MainActor static var done = Set<String>()
    func body(content: Content) -> some View {
        // b39 (owner: "remove appear effects everywhere"): rows are drawn in place, never faded / risen in.
        let animate = Self.appearFX && !reduceMotion && index < 12 && !Self.done.contains(key)
        content
            .opacity(animate && !shown ? 0 : 1)
            .offset(y: animate && !shown ? 9 : 0)
            .onAppear {
                guard animate else { return }
                Self.done.insert(key)
                withAnimation(.easeOut(duration: 0.28).delay(Double(index) * 0.035)) { shown = true }
            }
    }
}

/// b35: pull-to-refresh state, observed only by `PullBallOverlay`. Writes are skipped when the value is unchanged.
@MainActor @Observable
final class PullState {
    private(set) var y: CGFloat = 0
    private(set) var interacting = false
    private(set) var refreshing = false
    func set(_ v: CGFloat) { if y != v { y = v } }
    func setInteracting(_ v: Bool) { if interacting != v { interacting = v } }
    func setRefreshing(_ v: Bool) { if refreshing != v { refreshing = v } }
}

/// The football ball under the top edge: while the finger pulls down at the top, and while a refresh runs. A fling
/// that bounces off the top (no finger) shows nothing.
private struct PullBallOverlay: View {
    let pull: PullState
    let symbol: String
    var body: some View {
        let y = pull.interacting ? pull.y : 0
        if y > 4 || pull.refreshing {
            RefreshBall(pull: y, refreshing: pull.refreshing, symbol: symbol).padding(.top, 2).allowsHitTesting(false)
        }
    }
}

/// b34: the small inline "loading this day" line shown above the dimmed list (no skeleton swap).
private struct DayLoadingLine: View {
    var body: some View {
        HStack(spacing: 7) {
            ProgressView().controlSize(.small).tint(Theme.secondary)
            Text(L.s("Loading")).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6)
    }
}

// MARK: - b40 (audit): the league page's alerts row and bracket link, one copy for both page builds

/// "Alerts for this league" + its bell, on a league page.
struct LeagueAlertsRow: View {
    let leagueKey: String
    let tint: Color
    var body: some View {
        HStack(spacing: 9) {
            Text(L.s("Alerts for this league")).font(.system(size: TypeScale.snap(13.5), weight: .semibold)).foregroundStyle(DS.pearl)
            Spacer()
            NotifyBellButton(target: .league(leagueKey), size: 36).id("bell-" + leagueKey)
        }
        .padding(.horizontal, 14.5).padding(.vertical, 7.5)
        .background(CardBackground(tint: tint, radius: 19.5))
    }
}

/// The league's bracket card (knockout months only; callers check `BracketSeason.isActive`).
struct BracketLink: View {
    let leagueKey: String
    let tint: Color
    @Environment(Router.self) private var router
    var body: some View {
        Button { router.push(DetailRoute.bracket(leagueKey)) } label: {
            HStack(spacing: 10.5) {
                I20Icon("trophy.fill", size: 16.5, weight: .bold).foregroundStyle(Theme.gold)
                Text(L.s("Bracket")).font(.rounded(19, .heavy))
                Spacer()
                I20Icon("chevron.forward", size: 13.5, weight: .heavy).foregroundStyle(Theme.tertiary)
            }
            .card(padding: 18, tint: tint)
        }
        .buttonStyle(.plain)
    }
}
