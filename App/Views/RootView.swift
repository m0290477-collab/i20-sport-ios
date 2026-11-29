import SwiftUI
import UIKit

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
    var tintHex: String {
        switch self {
        case .search, .home, .myTeams: "00D084"
        case .legends: "E9CF95"
        case .league(let k): LeagueCatalog.league(k)?.colorHex ?? "333333"
        }
    }
}

/// Everything that is presented on top of the paging scoreboard.
@MainActor
@Observable
final class Router {
    /// v3: the floating tab bar's section (Scores · Moments · Legends · Play).
    var section: AppSection = .scores
    var showQuiz = false
    var showSearch = false
    var page: Page = .home
    var gameSheet: GameSheetContext?
    var teamSheet: TeamRef?
    var showCustomize = false
    var showSettings = false
    var showMenu = false
    var showOnboarding = false
    /// Step the onboarding cover opens on (0 = welcome; 1 = leagues, for upgrades).
    var onboardingStart = 0
    var bracketLeague: String?
    var playerSheet: PlayerRef?
    var legendSheet: String?
    var showCredits = false
    var tool: ToolSheet?

    func open(_ games: [Game], at game: Game) {
        let i = games.firstIndex(of: game) ?? 0
        gameSheet = GameSheetContext(games: games.isEmpty ? [game] : games, index: i)
    }
}

struct LegendSheetID: Identifiable { let id: String }
enum ToolSheet: String, Identifiable { case transfers, predict, builder; var id: String { rawValue } }
struct GameSheetContext: Identifiable { let id = UUID(); var games: [Game]; var index: Int }
struct TeamRef: Identifiable, Hashable { var id: String { leagueKey + "#" + teamId }; let leagueKey: String; let teamId: String }

struct RootView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Namespace private var menuNS
    @Namespace private var gameNS

    private var pages: [Page] {
        // Only leagues the app knows (name, logo, colour); an unknown key would show as raw text in the menu.
        var out: [Page] = [.home, .myTeams] + store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }.map { .league($0) }
        // A league opened from the menu without following it gets a page too (at the end).
        if case .league(let k) = router.page, !out.contains(router.page), LeagueCatalog.league(k) != nil { out.append(router.page) }
        return out
    }

    var body: some View {
        @Bindable var router = router
        // Build 9: no bottom tab bar. Every section is reached from the top-right ☰ menu; full-width content.
        VStack(spacing: 0) {
            if router.section != .scores { sectionHeader }
            Group {
                switch router.section {
                case .scores: scores
                case .moments: MomentsFeedView().featureIntro(.moments)
                case .legends: LegendsHomeView().featureIntro(.legends)
                case .play: PlayHubView().featureIntro(.play)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.keyboard)
        .background(DS.night.ignoresSafeArea())
        .overlay {
            // Build 9: launch gate (≤ 2 s, personal) above everything until Home's data is ready.
            if LaunchGate.shared.visible { LaunchGateView().transition(.opacity).zIndex(10) }
        }
        .featureIntroHost()
        .onAppear {
            LaunchGate.shared.coldLaunch(store: store)
            #if DEBUG
            PerfProbe.firstFrame()
            #endif
        }
        .onChange(of: router.page) { _, p in
            // Legends and Search left the page swipe in v3: route old callers to their new homes.
            if p == .legends { router.section = .legends; router.page = .home; return }
            if p == .search { router.showSearch = true; router.page = .home; return }
            if case .league = p, router.section != .scores { router.section = .scores }
            Haptics.select()
        }
        .fullScreenCover(item: $router.gameSheet) { ctx in Group {
            // Plain cover (no zoom): the zoom morph ghosted Home over the game header on open and re-rendered rows on close.
            GameSheet(context: ctx)
        }.appDirection().featureIntroHost() }
        .environment(\.gameTransitionNS, gameNS)
        .sheet(item: $router.teamSheet) { t in Group { SheetNav { TeamPageView(ref: t) } }.appDirection().featureIntroHost() }
        .sheet(isPresented: $router.showCustomize) { Group { CustomizeView().featureIntro(.customize) }.appDirection().featureIntroHost() }
        .sheet(isPresented: $router.showSettings) { Group { SettingsView().featureIntro(.favourites) }.appDirection().featureIntroHost() }
        .sheet(item: $router.playerSheet) { p in Group { SheetNav { PlayerPageView(ref: p) } }.appDirection().featureIntroHost() }
        .sheet(item: Binding(get: { router.legendSheet.map { LegendSheetID(id: $0) } }, set: { router.legendSheet = $0?.id })) { l in Group {
            LegendProfileView(legendId: l.id)
        }.appDirection().featureIntroHost() }
        .sheet(isPresented: $router.showCredits) { Group { NavigationStack { CreditsView() } }.appDirection().featureIntroHost() }
        .sheet(isPresented: $router.showMenu) { Group { LeaguesSheet() }.appDirection().featureIntroHost() }
        .sheet(isPresented: $router.showSearch) { Group {
            SheetNav { SearchView() }
                .presentationDragIndicator(.visible)
                .presentationBackground(DS.night)
        }.appDirection().featureIntroHost() }
        .sheet(item: $router.tool) { t in Group {
            switch t {
            case .transfers: TransferCenterView().featureIntro(.transfers)
            case .predict: PredictView().featureIntro(.predict)
            case .builder: LineupBuilderView().featureIntro(.builder)
            }
        }.appDirection().featureIntroHost() }
        .fullScreenCover(isPresented: $router.showQuiz) { Group { LegendsQuizView().featureIntro(.quiz) }.appDirection().featureIntroHost() }
        .fullScreenCover(isPresented: $router.showOnboarding) { Group { OnboardingView(startStep: router.onboardingStart) }.appDirection().featureIntroHost() }
        .fullScreenCover(item: Binding(get: { router.bracketLeague.map { TeamRef(leagueKey: $0, teamId: "") } },
                                       set: { router.bracketLeague = $0?.leagueKey })) { r in Group { BracketView(leagueKey: r.leagueKey) }.appDirection().featureIntroHost() }
        .preferredColorScheme(.dark)
    }

    /// Scores: the paging scoreboard (Home, My Teams, then each followed league; swipe sideways).
    private var scores: some View {
        @Bindable var router = router
        return ZStack(alignment: .top) {
            PageTintBackground(current: router.page)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                header
                TabView(selection: $router.page) {
                    ForEach(pages) { p in
                        // .tag must be the outermost modifier: with it under onGeometryChange the selection
                        // (.home) matched no page and the TabView showed page 0 under a "Home" header.
                        pageView(p)
                            .onGeometryChange(for: Double.self) { g in
                                let w = max(g.size.width, 1)
                                return (max(0, 1 - abs(Double(g.frame(in: .global).minX) / Double(w))) * 20).rounded() / 20
                            } action: { v in PageTint.shared.set(p, v) }
                            .tag(p)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea(edges: .bottom)
                // A paging TabView whose page list changes under it can drift to page 0 while the header still
                // says Home. Rebuild it when the list changes so it opens on the selected page.
                .id(pages.map(\.id).joined(separator: "|"))
            }
        }
    }

    /// Moments, Legends and Play: the same top bar as Scores (wordmark → Scores, search, ☰).
    private var sectionHeader: some View {
        HStack(spacing: 10) {
            Button { Haptics.select(); withAnimation(DS.Motion.move) { router.section = .scores; router.page = .home } } label: { Wordmark() }
                .buttonStyle(.plain)
                .accessibilityLabel(L.s("Home"))
            Spacer()
            // Build 9: "?" re-opens this section's intro.
            IntroInfoButton(tip: router.section == .legends ? .legends : (router.section == .moments ? .moments : .play), size: 40)
            RoundGlyphButton(glyph: "search") { Haptics.select(); router.showSearch = true }
                .accessibilityLabel(L.s("Search"))
            RoundGlyphButton(glyph: "leagues") { Haptics.select(); router.showMenu = true }
                .accessibilityLabel(L.s("Menu"))
        }
        .padding(.horizontal, DS.S.margin)
        .padding(.top, 4).padding(.bottom, 6)
        .frame(height: 58)
        .background(DS.night.ignoresSafeArea(edges: .top))
    }

    private var header: some View {
        HStack(spacing: 10) {
            // The logo always takes you Home (from a league page too).
            Button {
                Haptics.select()
                withAnimation(DS.Motion.move) { router.page = .home }
            } label: { Wordmark() }
            .buttonStyle(.plain)
            .accessibilityLabel(L.s("Home"))
            Spacer()
            if case .league(let k) = router.page, AlertSubs.supports(k) {
                NotifyBellButton(target: .league(k), size: 44)
                    .id("bell-" + k)
                    .padding(.trailing, 4)
            }
            RoundGlyphButton(glyph: "search") { Haptics.select(); router.showSearch = true }
                .accessibilityLabel(L.s("Search"))
            RoundGlyphButton(glyph: "leagues") { Haptics.select(); router.showMenu = true }
                .accessibilityLabel(L.s("Menu"))
        }
        .padding(.horizontal, DS.S.margin)
        .padding(.top, 4).padding(.bottom, 6)
        .frame(height: 58)
    }

    @ViewBuilder
    func pageIcon(_ p: Page, size: CGFloat) -> some View {
        switch p {
        case .search: Image(systemName: "magnifyingglass")
        case .home: Image(systemName: "house.fill")
        case .myTeams: Image(systemName: "star.fill").foregroundStyle(Theme.gold)
        case .legends: Image(systemName: "crown.fill").foregroundStyle(Theme.gold)
        case .league(let k): LeagueLogo(league: LeagueCatalog.league(k), size: size)
        }
    }

    @ViewBuilder
    private func pageView(_ p: Page) -> some View {
        switch p {
        case .search: SearchView()
        case .home: ScoreboardPage(kind: .home)
        case .myTeams: ScoreboardPage(kind: .myTeams)
        case .legends: LegendsHomeView()
        case .league(let k): ScoreboardPage(kind: .league(k))
        }
    }
}

/// Visible fraction of each page while the scoreboard pages are swiped (0…1, in 5% steps).
@MainActor
@Observable
final class PageTint {
    static let shared = PageTint()
    private(set) var visible: [Page: Double] = [:]
    func set(_ p: Page, _ v: Double) {
        if v <= 0 { if visible[p] != nil { visible[p] = nil } }
        else if visible[p] != v { visible[p] = v }
    }
}

struct PageTintBackground: View {
    let current: Page
    var body: some View {
        let vis = PageTint.shared.visible.filter { $0.value > 0 }
        // Most visible page fully underneath, the incoming one on top at its visible fraction.
        let sorted: [(Page, Double)] = vis.isEmpty ? [(current, 1)] : vis.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
        let layers: [(Page, Double)] = sorted.enumerated().map { i, x in (x.0, i == 0 ? 1 : x.1) }
        ZStack {
            DS.night
            // v3: the page colour is only a soft halo from the top-left corner, never a full wash.
            ForEach(layers, id: \.0) { pair in
                RadialGradient(colors: [Color(hex: pair.0.tintHex).opacity(0.34), Color(hex: pair.0.tintHex).opacity(0.08), .clear],
                               center: .init(x: 0.12, y: -0.04), startRadius: 0, endRadius: 560)
                    .opacity(pair.1)
            }
        }
        .animation(.linear(duration: 0.08), value: vis.count)
    }
}

/// Own wordmark, matching the Halo app icon: rounded pearl "ı20" whose dot is the coral live dot, then "Sport".
struct Wordmark: View {
    var size: CGFloat = 26
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.2) {
            I20Logotype(size: size)
            Text("Sport").font(.system(size: size * 0.92, weight: .medium)).foregroundStyle(DS.mist)
        }
        .lineLimit(1)
        .fixedSize()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("i20 Sport")
    }
}

struct I20Logotype: View {
    var size: CGFloat = 26
    var body: some View {
        // Dotless "ı": the dot is drawn as the coral live dot, like the icon.
        Text("\u{0131}20")
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(DS.pearl)
            .overlay(alignment: .topLeading) {
                Circle().fill(DS.coral)
                    .frame(width: size * 0.2, height: size * 0.2)
                    .shadow(color: DS.coral.opacity(0.6), radius: size * 0.1)
                    .offset(x: size * 0.035, y: size * 0.1)
            }
            .accessibilityLabel("i20")
    }
}

/// The capsule morphs into this panel: a tall single list. Settings · Edit on top, then Search, Home, My Teams,
/// Legends, every league in the user's order (with Offseason / Live under it), and Tools at the bottom.
/// Edit reorders and hides league rows (saved; the same order drives Customize and Home).
struct MenuPanel: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let ns: Namespace.ID
    @State private var editing: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "menuedit")
        #else
        return false
        #endif
    }()
    private var status: LeagueStatus { LeagueStatus.shared }
    /// Eye toggles while editing: the row updates at once; menu, Home and the page swipe take it on Done.
    @State private var draftHidden: Set<String>?
    @State private var lastEyeTap: (key: String, at: Date)?

    private var hiddenNow: Set<String> { draftHidden ?? store.prefs.menuHidden }

    private var leagues: [LeagueDef] {
        store.prefs.orderedLeagues.compactMap(LeagueCatalog.league).filter { editing || !store.prefs.menuHidden.contains($0.key) }
    }

    private func toggleEditing() {
        withAnimation(Theme.ease) {
            if editing { commitHidden() } else { draftHidden = store.prefs.menuHidden }
            editing.toggle()
        }
        Haptics.select()
    }

    private func commitHidden() {
        guard let d = draftHidden else { return }
        if d != store.prefs.menuHidden { store.prefs.menuHidden = d }   // saved by DataStore.prefs didSet
        draftHidden = nil
    }

    /// The eye fires from both its Button and a simultaneous tap (List edit mode can eat one of them);
    /// a second call for the same row within 0.35 s is the same tap.
    private func toggleHidden(_ key: String) {
        if let l = lastEyeTap, l.key == key, Date().timeIntervalSince(l.at) < 0.35 { return }
        lastEyeTap = (key, Date())
        var d = hiddenNow
        if d.contains(key) { d.remove(key) } else { d.insert(key) }
        withAnimation(Theme.ease) { draftHidden = d }
        Haptics.select()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { close(); router.showSettings = true } label: {
                    I20Icon("gearshape.fill", size: 19, weight: .regular).frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .accessibilityLabel(L.s("Settings"))
                Spacer()
                Button(editing ? L.s("Done") : L.s("Edit")) { toggleEditing() }
                    .font(.rounded(16, .bold))
                    .foregroundStyle(editing ? Color.black : .white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(editing ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.white.opacity(0.12))))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4)

            List {
                if !editing {
                    ForEach([Page.search, .home, .myTeams, .legends]) { p in pageRow(p) }
                }
                ForEach(leagues) { l in leagueRow(l) }
                    .onMove { from, to in
                        var keys = leagues.map(\.key)
                        keys.move(fromOffsets: from, toOffset: to)
                        // Hidden rows keep their place relative to the visible ones.
                        let rest = store.prefs.orderedLeagues.filter { !keys.contains($0) }
                        store.prefs.leagueOrder = keys + rest
                        store.prefs.sortFollowed()
                        Haptics.select()
                    }
                    .deleteDisabled(true)
                if !editing {
                    Text(L.s("Tools")).font(.rounded(13, .heavy)).foregroundStyle(Theme.tertiary).textCase(nil)
                        .padding(.top, 10).menuRow()
                    toolRow(.predict, "target", L.s("Predict"), Theme.gold)
                    toolRow(.transfers, "arrow.left.arrow.right", L.s("Transfers"), Theme.brand)
                    toolRow(.builder, "square.grid.3x3.square", L.s("Lineup Builder"), Color(red: 0.45, green: 0.65, blue: 1))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .scrollIndicators(.hidden)
        }
        .frame(width: 300)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(DS.s1))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.14)))
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .matchedGeometryEffect(id: "menu", in: ns)
        .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
        .task { await status.refresh() }
        .onAppear { if editing, draftHidden == nil { draftHidden = store.prefs.menuHidden } }
        .onDisappear { if editing { commitHidden() } }
    }

    private func close() { withAnimation(Theme.ease) { router.showMenu = false } }

    private func pageRow(_ p: Page) -> some View {
        Button { router.page = p; close() } label: {
            HStack(spacing: 12) {
                RootViewIcon(page: p).font(.system(size: 17, weight: .semibold)).frame(width: 26, height: 26)
                Text(p.title).font(.rounded(17, .bold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .rowChrome(selected: router.page == p)
        }
        .buttonStyle(.plain)
        .menuRow()
    }

    @ViewBuilder private func leagueRow(_ l: LeagueDef) -> some View {
        let hidden = hiddenNow.contains(l.key)
        if editing {
            HStack(spacing: 0) {
                leagueContent(l, hidden: hidden)
                // Its own 44 pt target, left of the system drag handle; never inside the handle's area.
                Button { toggleHidden(l.key) } label: {
                    I20Icon(hidden ? "eye.slash" : "eye", size: 15, weight: .bold)
                        .foregroundStyle(hidden ? Theme.tertiary : .white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { toggleHidden(l.key) })
                .accessibilityLabel(hidden ? L.s("Show in menu") : L.s("Hide from menu"))
                .accessibilityAddTraits(.isButton)
            }
            .menuRow()
        } else {
            Button { router.page = .league(l.key); close() } label: {
                leagueContent(l, hidden: false).rowChrome(selected: router.page == .league(l.key))
            }
            .buttonStyle(.plain)
            .menuRow()
        }
    }

    private func leagueContent(_ l: LeagueDef, hidden: Bool) -> some View {
        let live = status.live(l.key, store: store)
        let off = live == 0 && status.offseason(l.key, store: store)
        return HStack(spacing: 12) {
            LeagueLogo(league: l, size: 26).frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                FadingText(text: l.name(L.language), font: .rounded(17, .bold))
                if live > 0 {
                    HStack(spacing: 4) {
                        Circle().fill(Theme.live).frame(width: 6, height: 6)
                        Text(live > 1 ? L.f("Live %d", live) : L.s("Live")).font(.num(12, .heavy)).monospacedDigit()
                    }
                    .foregroundStyle(Theme.live)
                } else if off {
                    Text(L.s("Offseason")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                } else if let tag = LeagueStatus.sportTag(l) {
                    Text(tag).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .opacity(hidden ? 0.4 : 1)
        .padding(.horizontal, editing ? 4 : 0)
        .frame(minHeight: 44)
    }

    private func toolRow(_ t: ToolSheet, _ symbol: String, _ title: String, _ tint: Color) -> some View {
        Button { close(); router.tool = t; Haptics.select() } label: {
            HStack(spacing: 12) {
                I20Icon(symbol, size: 16, weight: .bold).foregroundStyle(tint).frame(width: 26, height: 26)
                Text(title).font(.rounded(17, .bold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .rowChrome(selected: false)
        }
        .buttonStyle(.plain)
        .menuRow()
    }
}

private extension View {
    func menuRow() -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 1, leading: 8, bottom: 1, trailing: 8))
    }
    func rowChrome(selected: Bool) -> some View {
        padding(.horizontal, 10).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? Color.white.opacity(0.14) : .clear))
            .contentShape(Rectangle())
    }
}

/// One line; a name too long for the row fades out at the trailing edge instead of being cut mid-letter.
struct FadingText: View {
    let text: String
    let font: Font
    @Environment(\.layoutDirection) private var dir
    var body: some View {
        // The row's size comes from a one-line placeholder, never from the full name, so a long name can't
        // widen the row (it used to push the edit-mode drag handle off screen).
        Text(verbatim: "Ag").font(font).lineLimit(1).hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { Text(text).font(font).lineLimit(1).fixedSize() }
            .mask(
                GeometryReader { g in
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: max(0, 1 - 28 / max(g.size.width, 1))),
                                           .init(color: .clear, location: 1)],
                                   startPoint: dir == .rightToLeft ? .trailing : .leading, endPoint: dir == .rightToLeft ? .leading : .trailing)
                }
            )
            .clipped()
    }
}

struct RootViewIcon: View {
    let page: Page
    var body: some View {
        switch page {
        case .search: Image(systemName: "magnifyingglass")
        case .home: Image(systemName: "house.fill")
        case .myTeams: Image(systemName: "star.fill").foregroundStyle(Theme.gold)
        case .legends: Image(systemName: "crown.fill").foregroundStyle(Theme.gold)
        case .league(let k): LeagueLogo(league: LeagueCatalog.league(k), size: 24)
        }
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
