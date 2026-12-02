import SwiftUI
import UIKit

// MARK: - Build 10 navigation
//
// Owner rules (2026-11-29): nothing opens as a sheet or a page with an X. Every section is a MAIN screen switched
// in place from the glass pill menu in the header ("⌂ Home" → C5 popover → tap a section: the popover collapses
// back into the pill with the new name, the screen behind switches). Detail screens (team, player, legend, coach,
// referee, stadium, bracket, credits …) push inside one NavigationStack, and a swipe right anywhere goes back.
// The only cards on top are the game card (pull down to close, swipe sideways between the day's games) and the
// first-run onboarding.

enum Page: Hashable, Identifiable {
    case search, home, myTeams, legends, league(String)
    var id: String {
        switch self {
        case .search: "search"
        case .home: "home"
        case .myTeams: "myTeams"
        case .legends: "legends"
        case .league(let k): k
        }
    }
    var title: String {
        switch self {
        case .search: L.s("Search")
        case .home: L.s("Home")
        case .myTeams: L.s("My Teams")
        case .legends: L.s("Legends")
        case .league(let k): LeagueCatalog.league(k)?.name(L.language) ?? k
        }
    }
}

/// Every main screen the pill menu can switch to.
enum MainSection: Hashable {
    case home, myTeams, league(String), search, news
    case legends, play, predict, quiz, myXI
    case myPlayers, customize, widgets, alerts, settings

    /// The round quick buttons of the menu (C5 glass mockup 34, 4 per page + a peek). Build 11: Home is a glass row
    /// above My Teams; On this day removed; Rivalries and Compare live inside Legends; Calendar is the header's
    /// calendar button; My Players is Home's card; Customize (menu Edit + Settings), Widget and Alerts (Settings
    /// rows) left the buttons.
    /// Build 12 (owner): one row, no paging: Predict, Quiz and My XI live inside Play (inline switch).
    /// Build 18 (owner): no Transfers section (each club page carries its own signings).
    /// Build 19 (owner): no Moments section (match highlight videos replace it).
    static let quick: [MainSection] = [.legends, .play]
    /// The games inside Play, in switch order.
    static let playGames: [MainSection] = [.predict, .quiz, .myXI]

    var title: String {
        switch self {
        case .home: L.s("Home")
        case .myTeams: L.s("My Teams")
        case .league(let k): LeagueCatalog.league(k)?.name(L.language) ?? k
        case .search: L.s("Search")
        case .news: L.s("News")
        case .legends: L.s("Legends")
        case .play: L.s("Play")
        case .predict: L.s("Predict")
        case .quiz: L.s("Quiz")
        case .myXI: L.s("My XI")
        case .myPlayers: L.s("Add players")   // build 13 (owner, IMG_8926)
        case .customize: L.s("Customize")
        case .widgets: L.s("Widget")
        case .alerts: L.s("Alerts")
        case .settings: L.s("Settings")
        }
    }

    /// Our line icon for the pill and the quick buttons.
    var glyph: String {
        switch self {
        case .home: "home"
        case .myTeams: "star_on"
        case .league: "leagues"
        case .search: "search"
        case .news: "sf:newspaper.fill"
        case .legends: "legends"
        case .play: "play"
        case .predict: "predict"
        case .quiz: "quiz"
        case .myXI: "builder"
        case .myPlayers: "shirt"
        case .customize: "filter"
        case .widgets: "pin"
        case .alerts: "bell"
        case .settings: "settings"
        }
    }

    /// Quick-button tint (v3 palette).
    var tintHex: String {
        switch self {
        case .home, .myXI, .customize, .search, .news: "4BE3A8"
        case .myPlayers, .alerts: "FF7A70"
        case .legends, .myTeams: "E9CF95"
        case .play: "7CC4FF"
        case .predict, .widgets: "B8A9FF"
        case .quiz: "FFCF4A"
        case .league(let k): LeagueCatalog.league(k)?.colorHex ?? "4BE3A8"
        case .settings: "A9B3B7"
        }
    }

    var palette: Palette {
        switch self {
        case .home, .myTeams, .customize, .myXI: .home
        case .league(let k): .league(k)
        case .search, .news: .search
        case .myPlayers, .alerts: .moments
        case .legends: .legends
        case .play, .widgets: .play
        case .predict: .predict
        case .quiz: .quiz
        case .settings: .neutral
        }
    }

    /// The scores screens (Home, My Teams, a league) share the paging-free scoreboard.
    var isScores: Bool {
        switch self { case .home, .myTeams, .league: true; default: false }
    }

    var tip: FeatureTip? {
        switch self {
        case .legends: .legends
        case .play: .play
        case .predict: .predict
        case .quiz: .quiz
        case .myXI: .builder
        case .customize: .customize
        case .widgets: .widgets
        case .alerts: .notifications
        default: nil
        }
    }
}

/// Detail screens that are not a team, player, game or match-centre person (those push their own refs).
enum DetailRoute: Hashable {
    case legend(String)
    case bracket(String)
    case credits
    case privacy
}

/// Navigation state. The older presentation flags (`showSettings`, `teamSheet`, `tool` …) are kept as thin
/// adapters so every caller now switches the main screen or pushes a detail screen instead of presenting.
@MainActor
@Observable
final class Router {
    var main: MainSection = .home { didSet { if main != oldValue { perfNav() } } }
    var path = NavigationPath() { didSet { perfPush = Self.perfFit(perfPush, path.count); perfRouteChanged() } }
    /// The C5 popover under the header pill.
    var showMenu = false
    var gameSheet: GameSheetContext? {
        didSet {
            if gameSheet == nil { sheetPath = NavigationPath(); GamePageMemory.clearAll() }
            // Stutter fix (item 3): a highlight playing inside the game page (or on the page behind it) is torn down
            // the moment the card opens or starts closing, never carried through the slide.
            if (gameSheet == nil) != (oldValue == nil) {
                YTPlayerModel.releaseActive()
                // Item 4: the list behind keeps its rows still while the card slides (the card ends the hold early
                // once its open slide is done; a close always waits out the slide).
                DataStore.shared.holdBoardUpdates(for: gameSheet != nil ? 0.9 : 0.6)
            }
            if (gameSheet == nil) != (oldValue == nil) { if gameSheet != nil { perfNav() } else { perfRouteChanged() } }
        }
    }
    /// Build 10: the game card's own stack. `push` targets it while the card is open, so a link inside the card
    /// (a player, a coach, a team) opens on top of the card instead of behind it.
    var sheetPath = NavigationPath() { didSet { perfSheetPush = Self.perfFit(perfSheetPush, sheetPath.count); perfRouteChanged() } }
    var showOnboarding = false

    // MARK: Build 16 perf telemetry: the route name of what is on screen ("home", "league:soccer/eng.1", "game",
    // "home/team", "game/player" …) for hang / hitch attribution and tap → first-content timing.
    @ObservationIgnored private var perfPush: [String] = []
    @ObservationIgnored private var perfSheetPush: [String] = []
    @ObservationIgnored private var perfLast = "launch"
    var perfRoute: String {
        if gameSheet != nil { return (["game"] + perfSheetPush).joined(separator: "/") }
        return ([Self.perfName(main)] + perfPush).joined(separator: "/")
    }
    static func perfName(_ s: MainSection) -> String {
        if case .league(let k) = s { return "league:" + k }
        return String(describing: s)
    }
    static func perfName(push v: Any) -> String {
        if v is TeamRef { return "team" }
        if v is PlayerRef { return "player" }
        if let d = v as? DetailRoute {
            switch d {
            case .legend: return "legend"
            case .bracket: return "bracket"
            case .credits: return "credits"
            case .privacy: return "privacy"
            }
        }
        return String(describing: type(of: v)).lowercased()
    }
    private static func perfFit(_ a: [String], _ n: Int) -> [String] {
        a.count == n ? a : a.count > n ? Array(a.prefix(n)) : a + Array(repeating: "detail", count: n - a.count)
    }
    private func perfRouteChanged() {
        guard PerfHooks.on else { return }
        let r = perfRoute
        if r != perfLast { perfLast = r; PerfRecorder.shared.setRoute(r) }
    }
    /// A navigation the user started: route timing + attribution.
    private func perfNav(from start: String? = nil) {
        guard PerfHooks.on else { return }
        let from = start ?? perfLast, r = perfRoute
        perfLast = r
        PerfRecorder.shared.setRoute(r)
        PerfNav.start(r, from: from)
    }
    /// Step the onboarding cover opens on (0 = welcome; 1 = leagues, for upgrades).
    var onboardingStart = 0

    /// Build 11: a day picked in the header's calendar drawer. Home shows that day's games while set
    /// (nil = Home's own Yesterday / Today / Upcoming control). `homeJump` ticks on every pick.
    var homeDate: Date?
    var homeJump = 0

    /// Calendar drawer pick: Home jumps to that day (today → Home's Today).
    func jumpHome(to day: Date) {
        let d = Calendar.current.startOfDay(for: day)
        homeDate = Calendar.current.isDateInToday(d) ? nil : d
        homeJump += 1
        go(.home)
    }

    /// Switch the main screen in place (closes the menu, pops any detail screens).
    func go(_ s: MainSection) {
        if showMenu { withAnimation(MenuMotion.close) { showMenu = false } }   // build 20: the panel springs back into the pill
        if !path.isEmpty { path = NavigationPath() }
        // Build 12: Predict, Quiz and My XI are panes of Play (no screens of their own).
        if MainSection.playGames.contains(s) {
            if playGame != s { playGame = s }
            if main != .play { main = .play }
            return
        }
        if main != s { main = s }
    }

    /// Build 12: the game shown inside Play (Predict · Quiz · My XI).
    var playGame: MainSection = .predict

    /// Push a detail screen (team, player, legend, game, match-centre person …).
    func push<V: Hashable>(_ v: V) {
        if showMenu { showMenu = false }
        // Build 11 (owner): every game opens as the game card, never as the old pushed full page.
        if let g = v as? Game {
            if gameSheet != nil {
                // From inside a card (a player's or team's page): replace the card on show.
                gameSheet = nil
                Task { @MainActor in try? await Task.sleep(for: .milliseconds(450)); self.open([g], at: g) }
            } else {
                open([g], at: g)
            }
            return
        }
        let from = perfLast
        YTPlayerModel.releaseActive()   // item 3: navigating away never carries a live player along
        if gameSheet != nil {
            perfSheetPush.append(Self.perfName(push: v)); sheetPath.append(v)
        } else {
            perfPush.append(Self.perfName(push: v)); path.append(v)
        }
        perfNav(from: from)
    }

    func open(_ games: [Game], at game: Game) {
        // Build 29 (audit 23): the opened game's summary is read from the tap (disk / network, kept off the observed
        // store), so the full page that builds after the slide already has its data.
        Task(priority: .userInitiated) { await DataStore.shared.prefetchDetail(game) }
        let i = games.firstIndex(of: game) ?? 0
        gameSheet = GameSheetContext(games: games.isEmpty ? [game] : games, index: i)
    }

    // MARK: adapters for older callers

    /// Old section of the v3 tab bar.
    var section: AppSection {
        get {
            switch main {
            case .legends: .legends
            case .home, .myTeams, .league, .search: .scores
            default: .play
            }
        }
        set {
            switch newValue {
            case .scores: if !main.isScores { go(.home) }
            case .legends: go(.legends)
            case .play: go(.play)
            }
        }
    }

    var page: Page {
        get {
            switch main {
            case .home: .home
            case .myTeams: .myTeams
            case .league(let k): .league(k)
            case .search: .search
            case .legends: .legends
            default: .home
            }
        }
        set {
            switch newValue {
            case .home: go(.home)
            case .myTeams: go(.myTeams)
            case .league(let k): go(.league(k))
            case .search: go(.search)
            case .legends: go(.legends)
            }
        }
    }

    var tool: ToolSheet? {
        get { nil }
        set {
            guard let t = newValue else { return }
            switch t { case .predict: go(.predict); case .builder: go(.myXI) }
        }
    }
    var showQuiz: Bool { get { main == .play && playGame == .quiz } set { if newValue { go(.quiz) } } }
    var showSearch: Bool { get { main == .search } set { if newValue { go(.search) } } }
    var showSettings: Bool { get { main == .settings } set { if newValue { go(.settings) } } }
    var showCustomize: Bool { get { main == .customize } set { if newValue { go(.customize) } } }
    var showCredits: Bool { get { false } set { if newValue { push(DetailRoute.credits) } } }
    var teamSheet: TeamRef? { get { nil } set { if let v = newValue { push(v) } } }
    var playerSheet: PlayerRef? { get { nil } set { if let v = newValue { push(v) } } }
    var legendSheet: String? { get { nil } set { if let v = newValue { push(DetailRoute.legend(v)) } } }
    var bracketLeague: String? { get { nil } set { if let v = newValue { push(DetailRoute.bracket(v)) } } }
}

enum ToolSheet: String, Identifiable { case predict, builder; var id: String { rawValue } }
struct GameSheetContext: Identifiable { let id = UUID(); var games: [Game]; var index: Int }
struct TeamRef: Identifiable, Hashable { var id: String { leagueKey + "#" + teamId }; let leagueKey: String; let teamId: String }

// MARK: - Environment flags

private struct MainScreenKey: EnvironmentKey { static let defaultValue = false }
private struct InStackKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// True inside a main screen of the shell: views drop their own sheet chrome (X, background) and show the
    /// section title instead.
    var i20Main: Bool {
        get { self[MainScreenKey.self] }
        set { self[MainScreenKey.self] = newValue }
    }
    /// True when the view already sits inside a NavigationStack (the shell's or the game card's), so it must not
    /// open a second one.
    var i20InStack: Bool {
        get { self[InStackKey.self] }
        set { self[InStackKey.self] = newValue }
    }
}

/// A NavigationStack only when the view is not already inside one (no nested stacks).
struct MaybeNavigationStack<Content: View>: View {
    @Environment(\.i20InStack) private var inStack
    @ViewBuilder var content: () -> Content
    var body: some View {
        if inStack {
            content()
        } else {
            NavigationStack { content().environment(\.i20InStack, true) }
        }
    }
}

extension View {
    /// Every pushed detail screen: inside the stack, not a main screen.
    func detailScreen() -> some View {
        environment(\.i20Main, false).environment(\.i20InStack, true).appDirection()
    }

    /// Registers every detail destination on the enclosing NavigationStack.
    func i20Destinations() -> some View {
        self
            .navigationDestination(for: TeamRef.self) { TeamPageView(ref: $0).detailScreen() }
            .navigationDestination(for: PlayerRef.self) { PlayerPageView(ref: $0).detailScreen() }
            .navigationDestination(for: Game.self) { g in GameDetailView(game: g, isCurrent: true).background(Theme.base).detailScreen() }
            .navigationDestination(for: InfoRef.self) { InfoPage(ref: $0).detailScreen() }
            .navigationDestination(for: FMTeamRef.self) { FMTeamPage(ref: $0).detailScreen() }
            .navigationDestination(for: Matchup.self) { MatchupDetailView(matchup: $0).toolbar(.hidden, for: .navigationBar).detailScreen() }
            .navigationDestination(for: DetailRoute.self) { r in
                Group {
                    switch r {
                    case .legend(let id): LegendProfileView(legendId: id)
                    case .bracket(let k): BracketView(leagueKey: k)
                    case .credits: CreditsView()
                    case .privacy: PolicyView(kind: .privacy)
                    }
                }
                .toolbar(.hidden, for: .navigationBar)
                .detailScreen()
            }
    }
}

// MARK: - Root

struct RootView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Namespace private var gameNS

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .top) {
            NavigationStack(path: $router.path) {
                MainShellScreen()
                    // The section colour sits inside the stack's root (a container behind the stack would be
                    // covered by the stack's own opaque background).
                    .background(SectionBackdrop(palette: router.main.palette))
                    .toolbar(.hidden, for: .navigationBar)
                    .background(SwipeBackEnabler().frame(width: 0, height: 0))
                    .i20Destinations()
                    .environment(\.i20InStack, true)
            }
            .tint(DS.mint)
        }
        .ignoresSafeArea(.keyboard)
        .drawerHost(level: 0)
        .overlay {
            // Launch gate G3 "Ball drop" (3 s; skipped on a warm resume within 10 min).
            if LaunchGate.shared.visible { LaunchGateView().ignoresSafeArea().transition(.opacity).zIndex(10) }
        }
        .featureIntroHost()
        .onAppear {
            LaunchGate.shared.coldLaunch(store: store)
            #if DEBUG
            PerfProbe.firstFrame()
            SpeedProbe.firstFrame()
            #endif
        }
        // Build 14 (audit): no extra haptic on every section switch (the tap that caused it already ticked).
        .fullScreenCover(item: $router.gameSheet) { ctx in Group {
            GameSheet(context: ctx).drawerHost(level: 1)
        }.appDirection().featureIntroHost() }
        .environment(\.gameTransitionNS, gameNS)
        .fullScreenCover(isPresented: $router.showOnboarding) { Group { OnboardingView(startStep: router.onboardingStart) }.appDirection().featureIntroHost() }
        .preferredColorScheme(.dark)
    }
}

/// The main screen under the header: header (wordmark, search, section pill), the section's content, and the
/// C5 popover when the pill is open.
struct MainShellScreen: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Namespace private var pillNS

    var body: some View {
        VStack(spacing: 0) {
            MainHeader(ns: pillNS)
            if router.main == .home { SeasonalBanner() }   // Build 26: seasonal greeting (dismissible)
            if B15Keep.on {
                // Build 15 (audit #7): Home and the last league page stay alive under a section switch (shown / hidden,
                // never torn down and rebuilt), so a switch back is one frame. Other sections are built as before.
                ZStack {
                    ScoreboardPage(kind: .home)
                        .environment(\.i20Main, true)
                        .opacity(router.main == .home ? 1 : 0)
                        .allowsHitTesting(router.main == .home)
                        .accessibilityHidden(router.main != .home)
                    // Build 24 (owner: switching is heavy): the last 4 league pages stay alive (LRU), so going back
                    // and forth between leagues never rebuilds a page. `-legacy24` keeps only the last one, as before.
                    ForEach(keptLeagues, id: \.self) { k in
                        let on = router.main == .league(k)
                        ScoreboardPage(kind: .league(k))
                            .environment(\.i20Main, true)
                            .opacity(on ? 1 : 0)
                            .allowsHitTesting(on)
                            .accessibilityHidden(!on)
                    }
                    if !isKept {
                        content
                            .environment(\.i20Main, true)
                            .id(contentID)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transaction { $0.animation = nil }
            } else {
            content
                .environment(\.i20Main, true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(contentID)
                // Build 11 (owner): never a cross-fade of two screens on top of each other. The old screen leaves at
                // once and the new one fades in over 120 ms; only the background palette animates (SectionBackdrop).
                // Build 14 (owner: lists fade on a league switch): the new screen is simply there, no fade.
                .transition(B11Legacy.on ? .opacity : .identity)
            }
        }
        .onChange(of: router.main, initial: true) { _, m in
            guard case .league(let k) = m else { return }
            if keptLeague != k { keptLeague = k }
            var l = keptLeagues.filter { $0 != k }; l.append(k)
            let cap = B24Legacy.on ? 1 : 2   // b29 (hang hunt #2 item 9): Home + the last 2 leagues kept alive (was 4)
            if l.count > cap { l.removeFirst(l.count - cap) }
            if l != keptLeagues { keptLeagues = l }
        }
        .animation(B11Legacy.on ? .easeInOut(duration: 0.22) : nil, value: contentID)
        .overlay { SeasonalParticles(onHome: router.main == .home) }   // Build 26: once per open, a few seconds
        // Build 21: the pill and the menu are one piece of glass drawn over the shell (morph out of / back into the pill).
        .overlayPreferenceValue(PillAnchorKey.self) { a in
            GeometryReader { proxy in
                if let a { MenuMorphLayer(rect: proxy[a], size: proxy.size) }
            }
        }
        .zIndex(5)
        .task {
            // Build 21: the menu opens instantly — league status is refreshed here (launch), never on open.
            await LeagueStatus.shared.refresh()
            // Build 29 (owner: launch slow): these extras wait until the launch gate is gone and Home has painted.
            var waited = 0
            while LaunchGate.shared.visible, waited < 40 { try? await Task.sleep(for: .milliseconds(100)); waited += 1 }
            try? await Task.sleep(for: .seconds(1.5))
            for k in store.prefs.followedLeagues.prefix(12) where store.games(k, .today).allSatisfy({ $0.state != .pre }) && store.games(k, .upcoming).isEmpty {
                await store.loadScoreboard(k, .upcoming)
            }
        }
    }

    @State private var keptLeague: String?
    @State private var keptLeagues: [String] = []
    private var shownLeague: String? { if case .league(let k) = router.main { return k }; return keptLeague }
    private var isKept: Bool {
        switch router.main {
        case .home, .league: return true
        default: return false
        }
    }

    private var contentID: String {
        switch router.main {
        case .league(let k): "league-" + k
        default: String(describing: router.main)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch router.main {
        case .home: ScoreboardPage(kind: .home)
        case .myTeams: ScoreboardPage(kind: .myTeams)
        case .league(let k): ScoreboardPage(kind: .league(k))
        case .search: SearchView()
        case .news: NewsScreen()
        case .legends: LegendsHomeView().featureIntro(.legends)
        case .play: PlayHubView().featureIntro(.play)
        case .predict: PredictView().featureIntro(.predict)
        case .quiz: LegendsQuizView().featureIntro(.quiz)
        case .myXI: LineupBuilderView().featureIntro(.builder)
        case .myPlayers: MyPlayersScreen()
        case .customize: CustomizeView().featureIntro(.customize)
        case .widgets: WidgetHowToScreen().featureIntro(.widgets)
        case .alerts: NotificationsView()
        case .settings: SettingsView().featureIntro(.favourites)
        }
    }
}

enum MenuMotion {
    // Build 21: Apple Sports timing — the whole open ≈ 0.2–0.25 s, snappy, no overshoot; close is the same, reversed.
    static var open: Animation { UIAccessibility.isReduceMotionEnabled ? .easeOut(duration: 0.12) : .spring(response: 0.24, dampingFraction: 0.9) }
    static var close: Animation { UIAccessibility.isReduceMotionEnabled ? .easeOut(duration: 0.12) : .spring(response: 0.22, dampingFraction: 0.95) }
}

// MARK: - Header

/// i20 Sport wordmark · calendar · glass pill with the current section (icon + name). Tapping the pill
/// opens the C5 menu out of it; picking a section collapses it back with the new name.
struct MainHeader: View {
    @Environment(Router.self) private var router
    let ns: Namespace.ID
    static let sidePad: CGFloat = 14.5

    var body: some View {
        HStack(spacing: 7.5) {
            // Build 25 (owner IMG_9068): bigger, animated wordmark (Build 26 seasonal dress kept); compact when a long pill needs the room.
            Button { router.go(.home) } label: {
                ViewThatFits(in: .horizontal) {
                    HeaderWordmark(size: 27.5).seasonalWordmark(size: 27.5)
                    HeaderWordmark(size: 23.5).seasonalWordmark()
                }
            }
                .buttonStyle(.plain)
                .accessibilityLabel(L.s("Home"))
            Spacer(minLength: 8)
            // Build 18 (owner): no search button in the header (Search stays in the ☰ menu).
            // Build 11: Calendar left the menu: a glass button opens the date drawer (jumps Home).
            GlassCircleButton(glyph: "calendar", size: 39.5, tint: router.main.palette.glowColor.opacity(0.35)) {
                DrawerCenter.shared.present(height: 0.66) { CalendarDrawer() }
            }
            .accessibilityLabel(L.s("Jump to a date"))
            // Build 21: an invisible copy keeps the pill's place; the live pill is drawn by MenuMorphLayer.
            // Build 22 (owner IMG_9012): hugs its label (no fixed wide capsule), capped at ~55 % of the screen.
            HugCapLayout(cap: MenuPanel.pillCap(headerW > 0 ? headerW : 440)) { SectionPillLabel() }
                .hidden()
                .anchorPreference(key: PillAnchorKey.self, value: .bounds) { $0 }
                .accessibilityHidden(true)
        }
        .padding(.horizontal, MainHeader.sidePad)
        .padding(.top, 3.5).padding(.bottom, 7.5)
        .frame(height: 54)
        .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { headerW = $0 }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: router.main)
    }
    @State private var headerW: CGFloat = 0
}

/// Big section title under the header with its icon and the "?" that re-opens the section's intro
/// (Moments, Legends, Play and its tools, Settings …). Home, leagues and Search have no title (the pill says it).
struct MainTitle: View {
    let title: String
    var glyph: String? = nil
    var tint: Color = DS.mint
    var subtitle: String? = nil
    var tip: FeatureTip? = nil
    var trailing: AnyView? = nil
    @Environment(\.i20PlayPane) private var playPane
    var body: some View {
        if playPane {
            // Inside Play: Play's title and switch are above; keep only the screen's own action (e.g. Share).
            if let trailing { HStack { Spacer(minLength: 0); trailing }.padding(.bottom, 2) }
        } else {
            full
        }
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 3.5) {
            HStack(spacing: 9) {
                if let glyph {
                    Glyph(name: glyph, size: 18, on: true).foregroundStyle(tint)
                        .frame(width: 32.5, height: 32.5)
                        .i20Glass(RoundedRectangle(cornerRadius: 10, style: .continuous), tint: tint.opacity(0.35))
                }
                Text(title).font(.system(size: TypeScale.snap(27), weight: .bold)).foregroundStyle(DS.pearl)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let tip { IntroInfoButton(tip: tip, size: 23.5) }
                Spacer(minLength: 4)
                if let trailing { trailing }
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.system(size: TypeScale.snap(13.0), weight: .medium)).foregroundStyle(DS.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 3.5).padding(.bottom, 5.5)
    }
}

// MARK: - Swipe right anywhere to go back

/// Re-enables the interactive back swipe while the navigation bar is hidden (custom headers) and makes it work
/// from anywhere on the screen, not only the edge: iOS 26 uses the system content swipe, older systems a
/// full-width pan driving the same interactive transition. Only pushed detail screens go back; the stack root
/// never reacts (the game card's sideways swipe lives in its own presentation).
struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ c: Controller, context: Context) { c.install() }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        private var installedOn: UINavigationController?
        private var fullPan: UIPanGestureRecognizer?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        func install() {
            guard let nav = findNav(), installedOn !== nav else { return }
            installedOn = nav
            nav.interactivePopGestureRecognizer?.delegate = self
            nav.interactivePopGestureRecognizer?.isEnabled = true
            // iOS 26: the system's full-width content swipe (looked up dynamically, so older SDKs/OSes are fine).
            let contentKey = "interactiveContentPopGestureRecognizer"
            if nav.responds(to: NSSelectorFromString(contentKey)),
               let content = nav.value(forKey: contentKey) as? UIGestureRecognizer {
                content.delegate = self
                content.isEnabled = true
            } else if let targets = nav.interactivePopGestureRecognizer?.value(forKey: "targets") {
                let pan = UIPanGestureRecognizer()
                pan.setValue(targets, forKey: "targets")
                pan.delegate = self
                pan.maximumNumberOfTouches = 1
                nav.view.addGestureRecognizer(pan)
                fullPan = pan
            }
        }

        private func findNav() -> UINavigationController? {
            var p: UIViewController? = parent
            while let c = p {
                if let n = c as? UINavigationController { return n }
                if let n = c.navigationController { return n }
                p = c.parent
            }
            return nil
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let nav = installedOn, nav.viewControllers.count > 1, nav.transitionCoordinator == nil else { return false }
            if SwipeBackGate.block > 0 { return false }   // build 20: the team page is left only by its back button
            if let pan = g as? UIPanGestureRecognizer, g !== nav.interactivePopGestureRecognizer {
                let v = pan.velocity(in: pan.view)
                let rtl = nav.view.effectiveUserInterfaceLayoutDirection == .rightToLeft
                let forward = rtl ? -v.x : v.x
                return forward > 0 && abs(v.x) > abs(v.y) * 1.4
            }
            return true
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }

        /// A horizontal scroller that can still scroll backwards keeps its own pan.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            if let sv = other.view as? UIScrollView, other === sv.panGestureRecognizer,
               sv.contentSize.width > sv.bounds.width + 1, sv.contentOffset.x > 1 {
                return true
            }
            return false
        }
    }
}

// MARK: - Wordmark

/// Own wordmark, matching the Halo app icon: rounded pearl "ı20" whose dot is the coral live dot, then "Sport".
struct Wordmark: View {
    var size: CGFloat = 23.5
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.2) {
            I20Logotype(size: size)
            Text("Sports").font(.system(size: size * 0.92, weight: .medium)).foregroundStyle(DS.mist)
        }
        .lineLimit(1)
        .fixedSize()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("i24 Sports")
    }
}

struct I20Logotype: View {
    var size: CGFloat = 23.5
    var body: some View {
        // Dotless "ı": the dot is drawn as the coral live dot, like the icon.
        Text("\u{0131}24")
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(DS.pearl)
            .overlay(alignment: .topLeading) {
                Circle().fill(DS.coral)
                    .frame(width: size * 0.2, height: size * 0.2)
                    .shadow(color: DS.coral.opacity(0.6), radius: size * 0.1)
                    .offset(x: size * 0.035, y: size * 0.1)
            }
            .accessibilityLabel("i24")
    }
}

private struct GameTransitionNSKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    /// Namespace for the row → game page zoom transition.
    var gameTransitionNS: Namespace.ID? {
        get { self[GameTransitionNSKey.self] }
        set { self[GameTransitionNSKey.self] = newValue }
    }
}

extension View {
    /// Marks a game row as the source of the zoom into its game page (no-op without the namespace or with Reduce Motion).
    @ViewBuilder func gameTransitionSource(_ id: String, ns: Namespace.ID?) -> some View {
        if let ns, !UIAccessibility.isReduceMotionEnabled { self.matchedTransitionSource(id: id, in: ns) } else { self }
    }
}
