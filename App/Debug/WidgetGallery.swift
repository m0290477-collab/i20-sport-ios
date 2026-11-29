import SwiftUI

#if DEBUG
/// Debug-only: draws the build-8 widget views (the same views the widget extension uses) at their real sizes,
/// fed by the same loaders, so the screenshot workflow can check them. `-screen widgets [-lang ar]`.
struct WidgetGalleryScreen: View {
    @Environment(DataStore.self) private var store
    @State private var next: Game?
    @State private var today: [Game] = []
    @State private var table: StandingsTable?
    @State private var mine: Set<String> = []
    @State private var tableKey = "soccer/eng.1"
    @State private var ready = false

    private let bg = LinearGradient(colors: [Color(red: 0.02, green: 0.30, blue: 0.20), .black], startPoint: .top, endPoint: .bottom)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(ready ? "Widgets" : "Loading widgets…").font(.rounded(26, .heavy))
                HStack(spacing: 14) {
                    tile(WNextGameView(game: next, hidden: false), w: 170, h: 170)
                    VStack(spacing: 12) {
                        lock(WLockRectView(game: next, hidden: false), w: 172, h: 76, circle: false)
                        HStack(spacing: 12) {
                            lock(WLockCircleView(game: next, hidden: false), w: 76, h: 76, circle: true)
                            lock(WLockCircleView(game: today.first, hidden: false), w: 76, h: 76, circle: true)
                        }
                    }
                }
                tile(WLiveListView(games: Array(today.prefix(4)), prefs: store.prefs), w: 364, h: 170)
                tile(WTableView(leagueKey: tableKey, table: table, mine: mine), w: 364, h: 382)
            }
            .padding(16)
        }
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.18, blue: 0.34), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            var p = store.prefs
            p.language = UserDefaults.standard.string(forKey: "lang") == "ar" ? .arabic : .english
            p.onboarded = true
            if p.followedLeagues.isEmpty { p.followedLeagues = LeagueCatalog.defaultFollowed }
            if p.followedTeams.isEmpty {
                p.followedTeams = [FollowedTeam(teamId: "86", leagueKey: "soccer/esp.1", name: "Real Madrid", abbreviation: "RMA",
                                                logoURL: URL(string: "https://a.espncdn.com/i/teamlogos/soccer/500/86.png"), colorHex: "FEBE10")]
            }
            store.prefs = p
            tableKey = UserDefaults.standard.string(forKey: "league") ?? WidgetData8.defaultTableLeague()
            async let n = WidgetData8.nextFavourite()
            async let t = WidgetData8.followedToday(limit: 4)
            async let tb = WidgetData8.table(tableKey, rows: 10)
            next = await n
            today = await t
            let r = await tb
            table = r.0; mine = r.1
            ready = true
        }
    }

    private func tile<V: View>(_ v: V, w: CGFloat, h: CGFloat) -> some View {
        v.padding(16).frame(width: w, height: h, alignment: .topLeading)
            .background(bg)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func lock<V: View>(_ v: V, w: CGFloat, h: CGFloat, circle: Bool) -> some View {
        v.foregroundStyle(.white).padding(8).frame(width: w, height: h)
            .background(circle ? AnyShapeStyle(Color.white.opacity(0.18)) : AnyShapeStyle(Color.white.opacity(0.12)))
            .clipShape(RoundedRectangle(cornerRadius: circle ? w / 2 : 14, style: .continuous))
    }
}
#endif
