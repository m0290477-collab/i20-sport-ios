import SwiftUI

@main
struct I20SportApp: App {
    @State private var store = DataStore.shared
    @State private var router = Router()
    @State private var legends = LegendsStore.shared
    @Environment(\.scenePhase) private var phase

    init() {
        BackgroundRefresh.register()
        Task { await DiskCache.shared.prune() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .environment(legends)
                .environment(\.locale, store.prefs.language.locale)
                .environment(\.layoutDirection, store.prefs.language.layoutDirection)
                .id(store.prefs.language)      // rebuild every string when the language changes
                .onOpenURL(perform: handle)
                .task {
                    #if DEBUG
                    if let screen = ScreenRouter.requested {
                        await ScreenRouter.apply(screen, store: store, router: router)
                        return
                    }
                    #endif
                    if !store.prefs.onboarded { router.showOnboarding = true }   // first launch: welcome, then pick teams
                }
        }
        .onChange(of: phase) { _, p in
            store.isForeground = (p == .active)
            if p == .background { BackgroundRefresh.schedule(); RelayClient.shared.disconnect() }
            if p == .active { RelayClient.shared.connect(store: store) }
        }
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
        default: break
        }
    }
}
