import SwiftUI
import UIKit

@main
struct I20SportApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = DataStore.shared
    @State private var deepLink = DeepLink.shared
    @State private var router = Router()
    @Environment(\.scenePhase) private var phase

    init() {
        BackgroundRefresh.register()
        Self.styleControls()
        RefreshBall.hideSystemSpinner()
        // Housekeeping off the launch path.
        Task(priority: .background) { try? await Task.sleep(for: .seconds(6)); await DiskCache.shared.prune(); await ImageCache.shared.trimDisk() }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if ScreenRouter.requested == "liveactivity" { LAPreviewScreen() }
                else if ScreenRouter.requested == "widgets" { WidgetGalleryScreen() }
                else { RootView() }
                #else
                RootView()
                #endif
            }
                .environment(store)
                .environment(router)
                .environment(\.locale, store.prefs.language.locale)
                .environment(\.layoutDirection, store.prefs.language.layoutDirection)
                .id(store.prefs.language)      // rebuild every string when the language changes
                .onOpenURL(perform: handle)
                .onChange(of: deepLink.url) { _, u in if let u { deepLink.url = nil; handle(u) } }
                // Build 22: news / video alerts follow what the user follows (teams, leagues, players) — re-sync on change.
                .onChange(of: store.prefs.followedTeams) { _, _ in MatchAlerts.scheduleSync() }
                .onChange(of: store.prefs.followedLeagues) { _, _ in MatchAlerts.scheduleSync() }
                .onChange(of: store.prefs.followedPlayers) { _, _ in MatchAlerts.scheduleSync() }
                .onChange(of: store.prefs.language) { _, _ in NotifActions.register() }   // build 41: action titles
                .task {
                    // Build 44: i24 Sports Pro — entitlements + transaction listener (StoreKit 2).
                    ProStore.shared.router = router
                    ProStore.shared.start()
                    Task.detached(priority: .utility) { await TeamNamesLoader.refresh() }
                    Task { @MainActor in
                        await LegalMigration.migrateFavourites(store)   // build 45: favourites → legal ids
                        await LegalMigration.migratePlayers(store)      // build 45: followed players → legal ids (by name)
                        await LegalMigration.migratePlayersByIndex(store)   // build 46: the rest (NBA / NFL / MLB …) through the legal player index
                    }
                    AppIcons.resetRemoved()
                    #if DEBUG
                    BreakSelfTest.run()
                    if let screen = ScreenRouter.requested, screen != "liveactivity", screen != "widgets" {
                        await ScreenRouter.apply(screen, store: store, router: router)
                        return
                    }
                    #endif
                    if !store.prefs.onboarded { router.onboardingStart = 0; router.showOnboarding = true }   // first launch: welcome, then pick teams
                    else if store.prefs.needsOnboardingUpgrade { router.onboardingStart = 1; router.showOnboarding = true }   // upgrade: once, pre-filled, Skip
                    else if !store.prefs.notifOnboarded { router.onboardingStart = 4; router.showOnboarding = true }   // build 22: the Notifications step once (b30: step 4)
                    if let u = deepLink.url { deepLink.url = nil; handle(u) }
                    // Build 9: non-critical launch work waits until the first frames (and the gate) are done.
                    #if DEBUG
                    if !PerfProbe.legacy { try? await Task.sleep(for: .seconds(2.2)) }
                    #else
                    try? await Task.sleep(for: .seconds(2.2))
                    #endif
                    // Warm the image cache once a day: every league logo, then followed teams' crests.
                    ImageCache.prefetch(LeagueCatalog.all.compactMap(\.logoURL) + store.prefs.followedTeams.compactMap(\.logoURL).flatMap { TeamLogo.candidates($0) })
                    MatchStory.checkModel()
                    MatchAlerts.refreshOnLaunch()
                    MatchDay.onLaunch(store: store)
                    // Build 17 (device: Home → followed player 1.56 s, /pp/player 1.4 s cold): followed players'
                    // profiles are asked for once in the background, so the relay holds them warm before the tap.
                    let fmIds = store.prefs.followedPlayers.filter { $0.source == "fm" }.map(\.playerId).prefix(12)
                    Task.detached(priority: .background) {
                        try? await Task.sleep(for: .seconds(8))
                        for id in fmIds { _ = await RelayClient.shared.get("pp/player", ["id": id], timeout: 10); try? await Task.sleep(for: .milliseconds(400)) }
                    }
                }
        }
        .onChange(of: phase) { _, p in
            store.isForeground = (p == .active)
            if p == .background { BackgroundRefresh.schedule(); RelayClient.shared.disconnect(); LaunchGate.shared.didEnterBackground() }
            if p == .active {
                RelayClient.shared.connect(store: store); LaunchGate.shared.didBecomeActive(store: store); MatchStory.checkModel()
                store.refreshOnResume()
                // Build 18: new signings (NEW badges), after the first frames; at most every 15 min unless the relay pushes.
                Task(priority: .utility) { @MainActor in try? await Task.sleep(for: .seconds(2)); await Signings.shared.load() }
            }
        }
    }

    /// Segmented controls (lineup side, key plays) get the app's look instead of the system grey.
    private static func styleControls() {
        let seg = UISegmentedControl.appearance()
        // v3: Surface 3 thumb on a quiet track, pearl / mist labels (SF Pro).
        seg.selectedSegmentTintColor = UIColor(red: 0.137, green: 0.173, blue: 0.196, alpha: 1)
        seg.backgroundColor = UIColor(white: 1, alpha: 0.06)
        seg.setTitleTextAttributes([.foregroundColor: UIColor(red: 0.953, green: 0.965, blue: 0.961, alpha: 1),
                                    .font: UIFont.systemFont(ofSize: 15, weight: .semibold)], for: .selected)
        seg.setTitleTextAttributes([.foregroundColor: UIColor(red: 0.663, green: 0.702, blue: 0.718, alpha: 1),
                                    .font: UIFont.systemFont(ofSize: 15, weight: .medium)], for: .normal)
    }

    /// Deep links from widgets and Live Activities:
    ///   i20sport://game?league=soccer/eng.1&event=401879227
    ///   i20sport://league?key=basketball/nba
    private func handle(_ url: URL) {
        guard url.scheme == "i20sport", let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let q = Dictionary((c.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        switch url.host {
        case "game":
            guard let league = q["league"], let event = q["event"] else { return }
            let games = DayTab.allCases.flatMap { store.games(league, $0) }
            if let g = games.first(where: { $0.eventId == event || $0.id == event }) {
                router.open(games.filter { $0.leagueKey == league }, at: g)
            } else {
                Task {
                    await store.loadScoreboard(league, .today, force: true)
                    if let g = store.games(league, .today).first(where: { $0.eventId == event }) { router.open(store.games(league, .today), at: g) }
                }
            }
        case "league":
            if let k = q["key"] { router.page = store.prefs.followedLeagues.contains(k) ? .league(k) : .home }
        case "myteams": router.page = .myTeams
        // Build 44: a locked Pro widget opens the paywall.
        case "pro": router.push(ProRoute(feature: .widgets))
        // Build 24: Control Center control / Action button / Siri — "Open my team's live game": the first followed
        // team that is live now, else one that plays today, else My Teams.
        case "myteamlive":
            Task { @MainActor in
                let teams = store.prefs.followedTeams
                var today: (Game, [Game])?
                for t in teams {
                    if store.games(t.leagueKey, .today).isEmpty { await store.loadScoreboard(t.leagueKey, .today) }
                    let list = store.games(t.leagueKey, .today)
                    guard let g = list.first(where: { $0.competitors.contains { $0.id == t.teamId } }) else { continue }
                    if g.state == .live { router.open(list, at: g); return }
                    if today == nil { today = (g, list) }
                }
                if let (g, list) = today { router.open(list, at: g) } else { router.page = .myTeams }
            }
        // Build 22: news / video push alerts.
        // Build 41 (owner): news opens our own article page at once (no Home first, no publisher website).
        case "article":
            if let ref = ArticleNav.pending { ArticleNav.pending = nil; ArticleNav.show(ref, router: router) }
        case "news":
            if let u = q["url"].flatMap(URL.init(string:)), u.scheme == "https" {
                let n = MediaNews(title: q["title"] ?? "", source: q["source"] ?? "", link: u, published: nil, thumb: nil)
                ArticleNav.show(ArticleRef(news: n, leagueKey: q["league"] ?? "", names: [], path: "x/news/latest"), router: router)
            }
        case "video":
            if let id = q["id"], !id.isEmpty {
                let title = q["title"] ?? ""
                let stream = q["stream"].flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    if let stream { PushClip.present(id: id, title: title, stream: stream) }
                    else { DrawerCenter.shared.present(height: 0.5) { PushVideoSheet(videoId: id, title: title) } }
                }
            }
        default: break
        }
    }
}
