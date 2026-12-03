import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Build 8 widgets: My Team (small + Lock Screen), Today (medium), League table (large).
// Refreshes stay modest: live games ask again in 15 min, otherwise at the next kick-off or after 1–3 h.

private let widgetBackground = LinearGradient(colors: [Color(red: 0.03, green: 0.20, blue: 0.14), Color(red: 0.047, green: 0.063, blue: 0.075)], startPoint: .top, endPoint: .bottom)

// MARK: My Team

struct MyTeamEntry: TimelineEntry {
    let date: Date
    let game: Game?
    let hidden: Bool
}

struct MyTeamProvider: TimelineProvider {
    func placeholder(in context: Context) -> MyTeamEntry { MyTeamEntry(date: Date(), game: nil, hidden: false) }
    func getSnapshot(in context: Context, completion: @escaping (MyTeamEntry) -> Void) {
        Task { completion(await load()) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MyTeamEntry>) -> Void) {
        Task {
            let e = await load()
            let next: Date
            if e.game?.isLive == true { next = Date().addingTimeInterval(15 * 60) }
            else if let g = e.game, g.state == .pre { next = min(g.date, Date().addingTimeInterval(2 * 3600)) }
            else { next = Date().addingTimeInterval(2 * 3600) }
            completion(Timeline(entries: [e], policy: .after(next)))
        }
    }
    private func load() async -> MyTeamEntry {
        let prefs = UserPrefs.load()
        L.language = prefs.language.resolved
        let g = await WidgetData8.nextFavourite()
        return MyTeamEntry(date: Date(), game: g, hidden: g.map(prefs.hidesScore) ?? false)
    }
}

struct MyTeamWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MyTeamEntry
    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: WLockCircleView(game: entry.game, hidden: entry.hidden)
            case .accessoryRectangular: WLockRectView(game: entry.game, hidden: entry.hidden)
            case .accessoryInline:
                if let g = entry.game { Text(inline(g)) } else { Text("i24 Sports") }
            default: WNextGameView(game: entry.game, hidden: entry.hidden)
            }
        }
        .widgetURL(entry.game.map(WLiveListView.link) ?? URL(string: "i20sport://myteams"))
        .containerBackground(for: .widget) { widgetBackground }
        .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
    }

    private func inline(_ g: Game) -> String {
        let l: String = g.leftSide.map { TeamNames.compact($0.name) } ?? ""
        let r: String = g.rightSide.map { TeamNames.compact($0.name) } ?? ""
        if g.state == .pre { let t: String = GameText.time(g.date); return "\(l) v \(r) · \(t)" }
        let ls: String = entry.hidden ? "–" : (g.leftSide?.score ?? "0")
        let rs: String = entry.hidden ? "–" : (g.rightSide?.score ?? "0")
        return "\(l) \(ls)-\(rs) \(r)"
    }
}

struct MyTeamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "i20.myteam", provider: MyTeamProvider()) { e in ProWidgetGate(families: [.systemSmall]) { MyTeamWidgetView(entry: e) } }   // b44: home-screen team widget is Pro
            .configurationDisplayName("My Team")
            .description("Your favourite team's next game with a countdown, or the live score.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: Today (followed)

struct TodayEntry: TimelineEntry {
    let date: Date
    let games: [Game]
    let prefs: UserPrefs
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: Date(), games: [], prefs: UserPrefs()) }
    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        Task { completion(await load()) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        Task {
            let e = await load()
            let next: Date
            if e.games.contains(where: \.isLive) { next = Date().addingTimeInterval(15 * 60) }
            else if let k = e.games.filter({ $0.state == .pre && $0.date > Date() }).map(\.date).min() { next = min(k, Date().addingTimeInterval(3600)) }
            else { next = Date().addingTimeInterval(3600) }
            completion(Timeline(entries: [e], policy: .after(next)))
        }
    }
    private func load() async -> TodayEntry {
        let prefs = UserPrefs.load()
        L.language = prefs.language.resolved
        return TodayEntry(date: Date(), games: await WidgetData8.followedToday(limit: 4), prefs: prefs)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "i20.today", provider: TodayProvider()) { e in
            WLiveListView(games: e.games, prefs: e.prefs)
                .containerBackground(for: .widget) { widgetBackground }
                .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
        }
        .configurationDisplayName("Today")
        .description("Live and today's scores of the teams and leagues you follow.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: League table

struct LeagueEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "League"
    static var defaultQuery = LeagueEntityQuery()
    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct LeagueEntityQuery: EntityQuery {
    private func all() -> [LeagueEntity] {
        let p = UserPrefs.load()
        L.language = p.language.resolved
        let followed = p.followedLeagues.compactMap(LeagueCatalog.league).filter(\.hasStandings)
        let rest = LeagueCatalog.all.filter { $0.hasStandings && !p.followedLeagues.contains($0.key) }
        return (followed + rest).map { LeagueEntity(id: $0.key, name: $0.name(L.language)) }
    }
    func entities(for identifiers: [String]) async throws -> [LeagueEntity] { all().filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [LeagueEntity] { all() }
    func defaultResult() async -> LeagueEntity? {
        let k = WidgetData8.defaultTableLeague()
        return all().first { $0.id == k }
    }
}

struct TableConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "League table"
    static var description = IntentDescription("A table from the leagues you follow.")
    @Parameter(title: "League") var league: LeagueEntity?
}

struct TableEntry: TimelineEntry {
    let date: Date
    let leagueKey: String
    let table: StandingsTable?
    let mine: Set<String>
}

struct TableProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TableEntry { TableEntry(date: Date(), leagueKey: "soccer/eng.1", table: nil, mine: []) }
    func snapshot(for configuration: TableConfigIntent, in context: Context) async -> TableEntry { await load(configuration) }
    func timeline(for configuration: TableConfigIntent, in context: Context) async -> Timeline<TableEntry> {
        let e = await load(configuration)
        return Timeline(entries: [e], policy: .after(Date().addingTimeInterval(3 * 3600)))
    }
    private func load(_ c: TableConfigIntent) async -> TableEntry {
        L.language = UserPrefs.load().language.resolved
        let key = c.league?.id ?? WidgetData8.defaultTableLeague()
        let (t, mine) = await WidgetData8.table(key, rows: 10)
        return TableEntry(date: Date(), leagueKey: key, table: t, mine: mine)
    }
}

struct TableWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "i20.table", intent: TableConfigIntent.self, provider: TableProvider()) { e in
            ProWidgetGate(families: nil) {   // b44: large widget is Pro
                WTableView(leagueKey: e.leagueKey, table: e.table, mine: e.mine)
                    .widgetURL(URL(string: "i20sport://league?key=" + e.leagueKey))
                    .containerBackground(for: .widget) { widgetBackground }
                    .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
            }
        }
        .configurationDisplayName("League table")
        .description("A table from the leagues you follow, with your team highlighted.")
        .supportedFamilies([.systemLarge])
    }
}
