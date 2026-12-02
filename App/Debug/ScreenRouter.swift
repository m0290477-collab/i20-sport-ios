import SwiftUI

#if DEBUG
/// Debug-only screen router used by the Codemagic "ios-screens" workflow.
/// Launch with `-screen home|onboarding|league|nba|game|player|awards|awardsplayer|settings|customize`
/// (optionally `-lang ar`) to land directly on a screen for an automated screenshot.
@MainActor
enum ScreenRouter {
    static var requested: String? {
        let s = UserDefaults.standard.string(forKey: "screen")
        return (s?.isEmpty ?? true) ? nil : s
    }

    static func apply(_ screen: String, store: DataStore, router: Router) async {
        var p = store.prefs
        p.language = AppLanguage.from(code: UserDefaults.standard.string(forKey: "lang"))
        if screen == "onboarding" {
            p.onboarded = false
            store.prefs = p
            router.showOnboarding = true
            return
        }
        p.onboarded = true
        p.notifOnboarded = true   // build 22: screens skip the one-time Notifications step
        if screen == "upgrade" {
            // Upgrading user (onboarded on an older build): onboarding v2 opens once at step 1, pre-filled, with Skip.
            if p.followedLeagues.isEmpty { p.followedLeagues = LeagueCatalog.defaultFollowed }
            p.onboardingVersion = 1
            store.prefs = p
            if p.needsOnboardingUpgrade { router.onboardingStart = 1; router.showOnboarding = true }
            return
        }
        if p.followedLeagues.isEmpty { p.followedLeagues = LeagueCatalog.defaultFollowed }
        if p.followedTeams.isEmpty {
            p.followedTeams = [FollowedTeam(teamId: "86", leagueKey: "soccer/esp.1", name: "Real Madrid", abbreviation: "RMA",
                                            logoURL: URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/86.png"), colorHex: "FEBE10")]
        }
        if screen == "gate" { p.followedTeams = [] }   // build 9: Halo gate (nothing followed)
        if screen == "empty", !p.followedLeagues.contains("baseball/mlb") { p.followedLeagues.append("baseball/mlb") }
        if screen == "tennis" || screen == "tennisgame" || UserDefaults.standard.bool(forKey: "withtennis") {
            for k in ["tennis/wta", "tennis/atp"] where !p.followedLeagues.contains(k) { p.followedLeagues.append(k) }
        }
        if let extra = UserDefaults.standard.string(forKey: "follow") {
            for k in extra.split(separator: ",").map(String.init) where !p.followedLeagues.contains(k) { p.followedLeagues.insert(k, at: 0) }
        }
        if UserDefaults.standard.bool(forKey: "demosubs") {
            p.matchAlerts = true
            await store.loadScoreboard("soccer/eng.1", .today)
            var subs: [AlertSub] = []
            let pool = store.games("soccer/eng.1", .today)
            if let g = pool.first(where: { $0.state != .post }) ?? pool.first {
                var s = AlertSubs.draft(.game(g), prefs: p); s.liveActivity = true; subs.append(s)
            }
            subs.append(AlertSubs.draft(.league("basketball/nba"), prefs: p))
            var t = AlertSubs.draft(.league("soccer/uefa.champions"), prefs: p); t.kinds = ["soccer.goal", "soccer.red", "soccer.fulltime"]; subs.append(t)
            subs.append(AlertSub(scope: .team, leagueKey: "soccer/esp.1", targetId: "86", title: "Real Madrid", subtitle: "LaLiga",
                                 logoURL: URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/86.png"),
                                 kinds: ["soccer.goal", "soccer.red", "soccer.kickoff", "soccer.fulltime"]))
            p.alertSubs = subs
        }
        if UserDefaults.standard.bool(forKey: "demoplayers"), p.followedPlayers.isEmpty {
            // Build 8: real search results (photos from the live sources), first hit per name.
            for n in ["Kylian Mbappé", "Vinícius Júnior", "Jude Bellingham", "Lamine Yamal", "LeBron James"] {
                if let h = await PlayerSearch.search(n).first { p.followedPlayers.append(h.player) }
            }
        }
        // Build 22 QA: `-menuleagues N` follows N leagues (long names included), `-menuteams N` follows N teams.
        if let n = Int(UserDefaults.standard.string(forKey: "menuleagues") ?? "") {
            let pool = ["soccer/afc.champions", "soccer/eng.1", "basketball/mens-college-basketball", "soccer/esp.1", "soccer/uefa.champions",
                        "soccer/ita.1", "basketball/nba", "football/nfl", "soccer/fm.519", "soccer/fifa.worldq.uefa", "soccer/ger.1",
                        "soccer/fra.1", "soccer/ksa.1", "soccer/conmebol.libertadores", "soccer/fm.524"]
            p.followedLeagues = Array(pool.prefix(max(1, n)))
            p.menuHidden = []
        }
        if let n = Int(UserDefaults.standard.string(forKey: "menuteams") ?? "") {
            func t(_ id: String, _ l: String, _ name: String, _ ab: String, _ c: String) -> FollowedTeam {
                FollowedTeam(teamId: id, leagueKey: l, name: name, abbreviation: ab,
                             logoURL: URL(string: "https://a.espncdn.com/i/teamlogos/\(l.hasPrefix("soccer") ? "soccer" : String(l.split(separator: "/")[1]))/500/\(id).png"), colorHex: c)
            }
            let teams = [t("929", "soccer/afc.champions", "Al Hilal", "HIL", "1C31CE"), t("359", "soccer/eng.1", "Arsenal", "ARS", "E20520"),
                         t("86", "soccer/esp.1", "Real Madrid", "RMA", "FEBE10"), t("83", "soccer/esp.1", "Barcelona", "BAR", "A50044"),
                         t("110", "soccer/ita.1", "Internazionale", "INT", "0068A8"), t("364", "soccer/eng.1", "Liverpool", "LIV", "C8102E"),
                         t("13", "basketball/nba", "Los Angeles Lakers", "LAL", "552583"), t("2", "basketball/nba", "Boston Celtics", "BOS", "008348"),
                         t("12", "football/nfl", "Kansas City Chiefs", "KC", "E31837"), t("817", "soccer/afc.champions", "Al Nassr", "NSR", "F7F316")]
            p.followedTeams = Array(teams.prefix(max(0, n)))
        }
        if UserDefaults.standard.bool(forKey: "alertson") { p.matchAlerts = true }   // build 22: settings shots with alerts on
        if UserDefaults.standard.bool(forKey: "matchday") { p.matchDay = true }
        // Build 11: `-demoleague football/nfl` puts a league first on Home for the shot.
        if let k = UserDefaults.standard.string(forKey: "demoleague") {
            p.followedLeagues.removeAll { $0 == k }; p.followedLeagues.insert(k, at: 0)
        }
        store.prefs = p
        // Build 14: `-matchdaydemo pre|live|post` features a game of that kind on Home's match-day card.
        if let md = UserDefaults.standard.string(forKey: "matchdaydemo"), !md.isEmpty {
            let ls = Array(p.homeLeagues.prefix(8))
            await withTaskGroup(of: Void.self) { group in
                for k in ls {
                    group.addTask { await store.loadScoreboard(k, .today) }
                    if md == "pre" { group.addTask { await store.loadScoreboard(k, .upcoming) } }
                    if md == "post" { group.addTask { await store.loadScoreboard(k, .yesterday) } }
                }
            }
        }
        if let t = UserDefaults.standard.string(forKey: "toast") {
            Task { try? await Task.sleep(for: .seconds(6)); ToastCenter.shared.show(L.s(t), symbol: "bell.fill") }   // b25c: a real string key, in the app language
        }
        switch screen {
        case "gate", "gateteam": await LaunchGate.prefetch(store: store)
        case "perf":
            router.page = .home
            if !PerfProbe.legacy { LaunchGate.shared.debugStart(store: store) }
            Task { await PerfProbe.run(store: store, router: router) }
        case "intro":
            // `-intro <feature>` opens that feature's intro cards over its screen.
            switch UserDefaults.standard.string(forKey: "intro") ?? "" {
            case "play": router.section = .play
            case "builder": router.tool = .builder
            default: break
            }
            try? await Task.sleep(for: .seconds(1.5))
            if let t = UserDefaults.standard.string(forKey: "intro").flatMap(FeatureTip.init(rawValue:)) {
                if let pg = UserDefaults.standard.string(forKey: "intropage").flatMap(Int.init) { IntroDebug.page = pg }
                TipsCenter.shared.open(t)
            }
        case "empty": router.page = .league("baseball/mlb")
        case "myteams": router.page = .myTeams
        case "league": router.page = .league("soccer/eng.1")
        case "nba": router.page = .league("basketball/nba")
        case "awards":
            // b34: the Awards section (`-awardsyear 2018` opens that year).
            router.go(.awards)
        case "awardsplayer":
            // b34: a football player's page by ESPN id (`-pespn 45843 -pname "Lionel Messi"`), scrolled to its Awards card.
            router.playerSheet = PlayerRef(leagueKey: "soccer/all", athleteId: UserDefaults.standard.string(forKey: "pespn") ?? "45843",
                                           name: UserDefaults.standard.string(forKey: "pname") ?? "Lionel Messi")
        case "play":
            if let n = UserDefaults.standard.string(forKey: "nick") { PredictStore.shared.nickname = n }
            router.section = .play
        case "leaguepage": router.page = .league(UserDefaults.standard.string(forKey: "league") ?? "soccer/esp.1")
        case "settings": router.showSettings = true
        case "menu": router.showMenu = true
        case "calendar":
            // Build 11: the header calendar drawer over Home.
            router.page = .home
            try? await Task.sleep(for: .seconds(2))
            DrawerCenter.shared.present(height: 0.66) { CalendarDrawer() }
        case "homeday":
            // Build 11: Home jumped to a day (`-calday -3` = three days ago).
            let off = Int(UserDefaults.standard.string(forKey: "calday") ?? "-3") ?? -3
            router.jumpHome(to: Calendar.current.date(byAdding: .day, value: off, to: Date()) ?? Date())
        case "search": router.showSearch = true
        case "customize": router.showCustomize = true
        case "predict":
            if let n = UserDefaults.standard.string(forKey: "nick") { PredictStore.shared.nickname = n }
            router.tool = .predict
        case "builder": router.tool = .builder
        case "team":
            // `-teamleague football/nfl -teamid 12 -teamtab stats` any team page (default Real Madrid).
            router.teamSheet = TeamRef(leagueKey: UserDefaults.standard.string(forKey: "teamleague") ?? "soccer/esp.1",
                                       teamId: UserDefaults.standard.string(forKey: "teamid") ?? "86")
        case "player":
            // `-pfm <id> -pname <name> -pleague <key>`: any football player by the free-data id (P2 profile).
            if let fm = UserDefaults.standard.string(forKey: "pfm") {
                router.playerSheet = PlayerRef(leagueKey: UserDefaults.standard.string(forKey: "pleague") ?? "soccer/esp.1", athleteId: "fm" + fm,
                                               name: UserDefaults.standard.string(forKey: "pname") ?? "", fmId: fm)
            } else {
                router.playerSheet = PlayerRef(leagueKey: "basketball/nba", athleteId: "1966", name: "LeBron James")
            }
        case "myxi": router.go(.myXI)
        case "section":
            // `-section predict|awards|myXI|…` any main section by name.
            let n = UserDefaults.standard.string(forKey: "section") ?? ""
            let all: [MainSection] = [.home, .myTeams, .search, .awards, .play, .predict, .myXI, .myPlayers,
                                      .customize, .widgets, .alerts, .settings, .news]
            router.go(all.first { String(describing: $0) == n } ?? .home)
            // b25c speed table: `-openarticle YES` opens the first headline of the News screen in the in-app browser.
            if UserDefaults.standard.bool(forKey: "openarticle") {
                for _ in 0..<80 {
                    if let l = MediaStore.shared.news.values.first(where: { !$0.isEmpty })?.first?.link { InAppBrowser.open(l); break }
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        case "menuslow":
            // Pill → panel morph frames: opens the menu with a slow (6 s) spring after 4 s.
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.linear(duration: 6)) { router.showMenu = true }
        case "tennis": router.page = .league(UserDefaults.standard.string(forKey: "league") ?? "tennis/wta")
        case "anyleague":
            // Build 8: any catalogue league page (`-league rugby/270557`), followed for the shot.
            let k = UserDefaults.standard.string(forKey: "league") ?? "soccer/ned.1"
            if !store.prefs.followedLeagues.contains(k) { store.prefs.followedLeagues.append(k) }
            router.page = .league(k)
        case "tennisgame":
            var pool: [Game] = []
            for k in ["tennis/wta", "tennis/atp"] {
                for day in [DayTab.today, .yesterday] {
                    await store.loadScoreboard(k, day)
                    pool += store.games(k, day).filter { $0.competitors.count == 2 }
                }
            }
            let pick = pool.first(where: { $0.state != .pre && $0.competitors.contains { $0.pairName != nil } })
                ?? pool.first(where: { $0.state != .pre }) ?? pool.first
            if let g = pick { router.open([g], at: g) }
        case "game":
            // Prefer a live game, then a finished one, then anything. `-league` narrows the pool.
            var pool: [Game] = []
            let only = UserDefaults.standard.string(forKey: "league")
            let leagues = only.map { [$0] } ?? p.followedLeagues
            for day in [DayTab.today, .yesterday, .upcoming] {
                await withTaskGroup(of: Void.self) { group in
                    for k in leagues { group.addTask { await store.loadScoreboard(k, day) } }
                }
                for k in leagues { pool += store.games(k, day).filter { $0.sport.isTeamSport && $0.competitors.count == 2 } }
                if let ev = UserDefaults.standard.string(forKey: "event") {
                    if pool.contains(where: { $0.eventId == ev }) { pool = pool.filter { $0.eventId == ev }; break }
                    continue
                }
                if pool.contains(where: { $0.state != .pre }) { break }
            }
            let preferPre = UserDefaults.standard.string(forKey: "prefer") == "pre"
            if preferPre {
                await store.loadScoreboard(only ?? "soccer/eng.1", .upcoming)
                pool = (only.map { [$0] } ?? leagues).flatMap { store.games($0, .upcoming) }.filter { $0.state == .pre && $0.competitors.count == 2 } + pool
            }
            let preferPost = UserDefaults.standard.string(forKey: "prefer") == "post"
            let pick = preferPre ? pool.first(where: { $0.state == .pre })
                : preferPost ? (pool.first(where: { $0.state == .post }) ?? pool.first)
                : (pool.first(where: { $0.isLive }) ?? pool.first(where: { $0.state == .post }) ?? pool.first)
            if let g = pick {
                let list = pool.filter { $0.leagueKey == g.leagueKey }
                router.open(list, at: g)
            }
        default: router.page = .home
        }
    }
}
#endif

#if DEBUG
/// Debug-only: draws the real Lock Screen Live Activity view (shared with the widget extension)
/// on a mock Lock Screen, fed from a live (or the latest) game, so the screenshot workflow can check it.
struct LAPreviewScreen: View {
    @Environment(DataStore.self) private var store
    @State private var attrs: GameActivityAttributes?
    @State private var state: GameActivityAttributes.ContentState?

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.10, green: 0.12, blue: 0.28), Color(red: 0.32, green: 0.10, blue: 0.30), .black],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 4) {
                Text(Date.now, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.system(size: TypeScale.snap(20), weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                Text("9:41").font(.system(size: 96, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.9))
                Spacer().frame(height: 40)
                if let attrs, let state {
                    LockScreenGame(attrs: attrs, state: state)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .padding(.horizontal, 12)
                    Text("Dynamic Island (compact)").font(.rounded(12, .regular)).foregroundStyle(.white.opacity(0.5)).padding(.top, 18)
                    let sides = laSides(attrs, state)
                    // Mirrors the real compact regions (Widgets/GameLiveActivity.swift): crest + "98-113" | clock.
                    HStack {
                        HStack(spacing: 4) {
                            laLogo(sides.left, 16)
                            (laScore(sides.left.score, state.hidden) + Text("-") + laScore(sides.right.score, state.hidden))
                                .font(.system(size: TypeScale.snap(14), weight: .heavy, design: .rounded)).monospacedDigit().lineLimit(1).fixedSize()
                        }
                        Spacer()
                        if state.isLive && !state.hidden {
                            LAClock(state: state, size: 13, league: attrs.leagueKey).foregroundStyle(LAGameBody.mint).frame(maxWidth: 64)
                        } else {
                            Text(state.isFinal ? "FT" : LAClock.compact(state.status, league: attrs.leagueKey))
                                .font(.system(size: TypeScale.snap(13), weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: 64)
                        }
                    }
                    .foregroundStyle(.white).padding(.horizontal, 14).frame(width: 250, height: 37)
                    .background(Capsule().fill(.black))
                    Text("Dynamic Island (expanded)").font(.rounded(12, .regular)).foregroundStyle(.white.opacity(0.5)).padding(.top, 18)
                    LAGameBody(attrs: attrs, state: state, crest: 34, scoreSize: 34)
                        .padding(18)
                        .background(RoundedRectangle(cornerRadius: 44, style: .continuous).fill(.black))
                        .padding(.horizontal, 10)
                } else {
                    Text("No game").foregroundStyle(.white)
                }
            }
            .padding(.top, 30)
        }
        .preferredColorScheme(.dark)
        .task { await build() }
    }

    private func build() async {
        var p = store.prefs
        if p.followedLeagues.isEmpty { p.followedLeagues = LeagueCatalog.defaultFollowed }
        p.onboarded = true
        p.notifOnboarded = true   // build 22: screens skip the one-time Notifications step
        // b25c QA: `-lang` applies to the Lock Screen preview too (it skipped ScreenRouter.apply, so the _ar shots were English)
        if UserDefaults.standard.string(forKey: "lang") != nil { p.language = AppLanguage.from(code: UserDefaults.standard.string(forKey: "lang")) }
        store.prefs = p
        var pool: [Game] = []
        let only = UserDefaults.standard.string(forKey: "league")
        for day in [DayTab.today, .yesterday] {
            for k in only.map({ [$0] }) ?? p.followedLeagues {
                await store.loadScoreboard(k, day)
                pool += store.games(k, day).filter { $0.sport.isTeamSport && $0.competitors.count == 2 }
            }
        }
        guard let g = pool.first(where: { $0.isLive && $0.sport == .soccer }) ?? pool.first(where: \.isLive) ?? pool.first(where: { $0.state == .post }),
              let home = g.home, let away = g.away else { return }
        await store.loadDetail(g)
        async let al = LogoStore.ensure(away.logoURL)
        async let hl = LogoStore.ensure(home.logoURL)
        let a = GameActivityAttributes(gameId: g.id, eventId: g.eventId, leagueKey: g.leagueKey,
                                       leagueName: LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "",
                                       awayAbbr: away.abbreviation, homeAbbr: home.abbreviation,
                                       awayColorHex: TeamColor.usable(away.colorHex, away.altColorHex),
                                       homeColorHex: TeamColor.usable(home.colorHex, home.altColorHex),
                                       awayLogoFile: await al, homeLogoFile: await hl,
                                       awayFollowed: p.isFollowing(teamId: away.id, leagueKey: g.leagueKey),
                                       homeFollowed: p.isFollowing(teamId: home.id, leagueKey: g.leagueKey), awayName: away.name, homeName: home.name)
        let last = store.details[g.id]?.plays.first(where: { !$0.text.isEmpty })
        var st = LiveActivityManager.shared.state(for: g, hidden: false, lastPlay: last)
        if let hot = UserDefaults.standard.string(forKey: "lahot") { st.hotMoment = hot }
        if UserDefaults.standard.bool(forKey: "laclock"), g.sport != .soccer {
            st.isLive = true; st.clockEnd = Date().addingTimeInterval(g.clockSeconds ?? 754)
            if !st.status.contains(" - ") { st.status = "12:34 - 2nd" }
        }
        // b25c QA (`-latimeout YES`, debug layout check): draw the Lock Screen timeout chip for this game's home side.
        if UserDefaults.standard.bool(forKey: "latimeout"), g.sport != .soccer {
            st.isLive = true; st.paused = false; st.clockEnd = nil
            st.timeout = L.f("Timeout · %@", TeamNames.display(home.name))
        }
        state = st
        attrs = a
    }
}
#endif
