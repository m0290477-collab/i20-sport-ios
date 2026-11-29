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
        case .search, .home, .myTeams: "0B6E4F"
        case .legends: "6B5310"
        case .league(let k): LeagueCatalog.league(k)?.colorHex ?? "333333"
        }
    }
}

/// Everything that is presented on top of the paging scoreboard.
@MainActor
@Observable
final class Router {
    var page: Page = .home
    var gameSheet: GameSheetContext?
    var teamSheet: TeamRef?
    var showCustomize = false
    var showSettings = false
    var showMenu = false
    var showOnboarding = false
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
        [.search, .home, .myTeams, .legends] + store.prefs.followedLeagues.filter { LeagueCatalog.league($0) != nil }.map { .league($0) }
    }

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .top) {
            // Full-screen tint: page colour at the top fading to near-black. While swiping, the two pages'
            // colours cross-fade with the finger (only this background re-renders).
            PageTintBackground(current: router.page)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                TabView(selection: $router.page) {
                    ForEach(pages) { p in
                        // .tag must be the outermost modifier: with it under onGeometryChange the selection
                        // (.home) matched no page and the TabView showed page 0 (Search) under a "Home" header.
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
                // A paging TabView whose page list changes under it can drift to page 0 (Search) while the
                // header still says Home. Rebuild it when the list changes so it opens on the selected page.
                .id(pages.map(\.id).joined(separator: "|"))
            }

            if router.showMenu {
                Color.black.opacity(0.6).ignoresSafeArea()
                    .onTapGesture { withAnimation(Theme.ease) { router.showMenu = false } }
                MenuPanel(pages: pages, ns: menuNS)
                    .padding(.top, 6).padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .transition(.opacity)
            }
        }
        .onChange(of: router.page) { _, _ in Haptics.select() }
        .fullScreenCover(item: $router.gameSheet) { ctx in
            // Plain cover (no zoom): the zoom morph ghosted Home over the game header on open and re-rendered rows on close.
            GameSheet(context: ctx)
        }
        .environment(\.gameTransitionNS, gameNS)
        .sheet(item: $router.teamSheet) { t in SheetNav { TeamPageView(ref: t) } }
        .sheet(isPresented: $router.showCustomize) { CustomizeView() }
        .sheet(isPresented: $router.showSettings) { SettingsView() }
        .sheet(item: $router.playerSheet) { p in SheetNav { PlayerPageView(ref: p) } }
        .sheet(item: Binding(get: { router.legendSheet.map { LegendSheetID(id: $0) } }, set: { router.legendSheet = $0?.id })) { l in
            LegendProfileView(legendId: l.id)
        }
        .sheet(isPresented: $router.showCredits) { NavigationStack { CreditsView() } }
        .sheet(item: $router.tool) { t in
            switch t {
            case .transfers: TransferCenterView()
            case .predict: PredictView()
            case .builder: LineupBuilderView()
            }
        }
        .fullScreenCover(isPresented: $router.showOnboarding) { OnboardingView() }
        .fullScreenCover(item: Binding(get: { router.bracketLeague.map { TeamRef(leagueKey: $0, teamId: "") } },
                                       set: { router.bracketLeague = $0?.leagueKey })) { r in BracketView(leagueKey: r.leagueKey) }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }

    private var header: some View {
        HStack {
            Wordmark()
            Spacer()
            if !router.showMenu, case .league(let k) = router.page, AlertSubs.supports(k) {
                NotifyBellButton(target: .league(k), size: 40)
                    .id("bell-" + k)
                    .padding(.trailing, 4)
            }
            if !router.showMenu {
                Button {
                    withAnimation(Theme.ease) { router.showMenu = true }
                    Haptics.select()
                } label: {
                    HStack(spacing: 8) {
                        pageIcon(router.page, size: 20)
                        Text(router.page.title).font(.rounded(16, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        Image(systemName: "line.3.horizontal").font(.system(size: 15, weight: .semibold))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16)))
                    .matchedGeometryEffect(id: "menu", in: menuNS)
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
                .accessibilityLabel(L.s("Edit or Add Favorites"))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4).padding(.bottom, 8)
        .frame(height: 56)
    }

    @ViewBuilder
    func pageIcon(_ p: Page, size: CGFloat) -> some View {
        switch p {
        case .search: Image(systemName: "magnifyingglass")
        case .home: Image(systemName: "house.fill")
        case .myTeams: Image(systemName: "star.fill").foregroundStyle(Theme.gold)
        case .legends: Image(systemName: "crown.fill").foregroundStyle(Theme.gold)
        case .league(let k): TeamLogo(url: LeagueCatalog.league(k)?.logoURL, size: size)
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
            Color.black
            ForEach(layers, id: \.0) { pair in
                LinearGradient(stops: [.init(color: Color(hex: pair.0.tintHex), location: 0),
                                       .init(color: Color(hex: pair.0.tintHex).opacity(0.55), location: 0.22),
                                       .init(color: .black, location: 0.55)],
                               startPoint: .top, endPoint: .bottom)
                    .opacity(pair.1)
            }
        }
        .animation(.linear(duration: 0.08), value: vis.count)
    }
}

/// Own wordmark, matching the app icon: white italic "i20" whose dot is the red live dot, an emerald
/// accent line, then "Sport".
struct Wordmark: View {
    var size: CGFloat = 27
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.22) {
            I20Logotype(size: size)
            Text("Sport").font(.system(size: size, weight: .bold, design: .rounded))
        }
        .lineLimit(1)
        .fixedSize()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("i20 Sport")
    }
}

struct I20Logotype: View {
    var size: CGFloat = 27
    var body: some View {
        // Dotless "ı": the dot is drawn as the red live dot, like the icon.
        Text("\u{0131}20")
            .font(.system(size: size, weight: .black)).italic()
            .foregroundStyle(.white)
            .overlay(alignment: .topLeading) {
                Circle().fill(Theme.live)
                    .frame(width: size * 0.25, height: size * 0.25)
                    .shadow(color: Theme.live.opacity(0.75), radius: size * 0.12)
                    .offset(x: size * 0.10, y: size * 0.04)
            }
            .overlay(alignment: .bottomLeading) {
                Capsule().fill(LinearGradient(colors: [Theme.brand, Theme.brand.opacity(0.15)], startPoint: .leading, endPoint: .trailing))
                    .frame(height: max(2, size * 0.07))
                    .offset(y: size * 0.12)
            }
            .accessibilityLabel("i20")
    }
}

/// The capsule morphs into this glass panel: settings · edit on top, then every page.
struct MenuPanel: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let pages: [Page]
    let ns: Namespace.ID

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { close(); router.showSettings = true } label: {
                    Image(systemName: "gearshape.fill").font(.rounded(20, .regular)).frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .accessibilityLabel(L.s("Settings"))
                Spacer()
                Button(L.s("Edit")) { close(); router.showCustomize = true }
                    .font(.rounded(17, .bold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .padding(12)

            HStack(spacing: 6) {
                tool(.predict, "target", L.s("Predict"), Theme.gold)
                tool(.transfers, "arrow.left.arrow.right", L.s("Transfers"), Theme.brand)
                tool(.builder, "square.grid.3x3.square", L.s("Builder"), Color(red: 0.45, green: 0.65, blue: 1))
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(pages) { p in
                        Button {
                            router.page = p
                            close()
                        } label: {
                            HStack(spacing: 12) {
                                RootViewIcon(page: p).frame(width: 26, height: 26)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.title).font(.rounded(17, .bold))
                                    if case .league(let k) = p, store.isOffseason(k) {
                                        Text(L.s("Offseason")).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 14).fill(router.page == p ? Color.white.opacity(0.14) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8).padding(.bottom, 10)
            }
            .frame(maxHeight: 460)
        }
        .frame(width: 290)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color(white: 0.10)))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.15)))
        .matchedGeometryEffect(id: "menu", in: ns)
        .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
    }

    private func close() { withAnimation(Theme.ease) { router.showMenu = false } }

    private func tool(_ t: ToolSheet, _ symbol: String, _ title: String, _ tint: Color) -> some View {
        Button { close(); router.tool = t; Haptics.select() } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(tint)
                Text(title).font(.rounded(12, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).frame(height: 60)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(tint.opacity(0.14)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
        case .league(let k): TeamLogo(url: LeagueCatalog.league(k)?.logoURL, size: 24)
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
