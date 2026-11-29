import SwiftUI
import UIKit

@main
struct I20SportApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = DataStore.shared
    @State private var deepLink = DeepLink.shared
    @State private var router = Router()
    @State private var legends = LegendsStore.shared
    @Environment(\.scenePhase) private var phase

    init() {
        BackgroundRefresh.register()
        Self.styleControls()
        Task { await DiskCache.shared.prune() }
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
                .environment(legends)
                .environment(\.locale, store.prefs.language.locale)
                .environment(\.layoutDirection, store.prefs.language.layoutDirection)
                .id(store.prefs.language)      // rebuild every string when the language changes
                .onOpenURL(perform: handle)
                .onChange(of: deepLink.url) { _, u in if let u { deepLink.url = nil; handle(u) } }
                .task {
                    #if DEBUG
                    if let screen = ScreenRouter.requested, screen != "liveactivity", screen != "widgets" {
                        await ScreenRouter.apply(screen, store: store, router: router)
                        return
                    }
                    #endif
                    if !store.prefs.onboarded { router.onboardingStart = 0; router.showOnboarding = true }   // first launch: welcome, then pick teams
                    else if store.prefs.needsOnboardingUpgrade { router.onboardingStart = 1; router.showOnboarding = true }   // upgrade: once, pre-filled, Skip
                    // Warm the image cache once a day: every league logo, then followed teams' crests.
                    ImageCache.prefetch(LeagueCatalog.all.compactMap(\.logoURL) + store.prefs.followedTeams.compactMap(\.logoURL).flatMap { TeamLogo.candidates($0) })
                    MatchAlerts.refreshOnLaunch()
                    MatchDay.onLaunch(store: store)
                    if let u = deepLink.url { deepLink.url = nil; handle(u) }
                }
        }
        .onChange(of: phase) { _, p in
            store.isForeground = (p == .active)
            if p == .background { BackgroundRefresh.schedule(); RelayClient.shared.disconnect() }
            if p == .active { RelayClient.shared.connect(store: store) }
        }
    }

    /// Segmented controls (lineup side, key plays) get the app's look instead of the system grey.
    private static func styleControls() {
        let seg = UISegmentedControl.appearance()
        seg.selectedSegmentTintColor = .white
        seg.backgroundColor = UIColor(white: 1, alpha: 0.10)
        func font(_ w: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: 15, weight: w)
            return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 15) } ?? base
        }
        seg.setTitleTextAttributes([.foregroundColor: UIColor.black, .font: font(.heavy)], for: .selected)
        seg.setTitleTextAttributes([.foregroundColor: UIColor(white: 1, alpha: 0.8), .font: font(.semibold)], for: .normal)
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
