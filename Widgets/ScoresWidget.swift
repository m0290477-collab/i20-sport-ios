import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration

enum WidgetSource: String, AppEnum {
    case myTeams = "myTeams"
    case epl = "soccer/eng.1", laliga = "soccer/esp.1", seriea = "soccer/ita.1", bundesliga = "soccer/ger.1",
         ligue1 = "soccer/fra.1", ucl = "soccer/uefa.champions", uel = "soccer/uefa.europa", spl = "soccer/ksa.1",
         acl = "soccer/afc.champions", mls = "soccer/usa.1", nba = "basketball/nba", wnba = "basketball/wnba",
         nfl = "football/nfl", nhl = "hockey/nhl", mlb = "baseball/mlb"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Scores"
    static var caseDisplayRepresentations: [WidgetSource: DisplayRepresentation] = [
        .myTeams: "My Teams", .epl: "Premier League", .laliga: "LaLiga", .seriea: "Serie A", .bundesliga: "Bundesliga",
        .ligue1: "Ligue 1", .ucl: "Champions League", .uel: "Europa League", .spl: "Saudi Pro League",
        .acl: "AFC Champions League Elite", .mls: "MLS", .nba: "NBA", .wnba: "WNBA", .nfl: "NFL", .nhl: "NHL", .mlb: "MLB",
    ]
}

struct ScoresConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Scores"
    static var description = IntentDescription("Your teams or one league.")
    @Parameter(title: "Show", default: .myTeams) var source: WidgetSource
}

// MARK: - Timeline

struct ScoresEntry: TimelineEntry {
    let date: Date
    let title: String
    let games: [Game]
    let prefs: UserPrefs
}

struct ScoresProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ScoresEntry {
        ScoresEntry(date: Date(), title: "My Teams", games: [], prefs: UserPrefs())
    }

    func snapshot(for configuration: ScoresConfigIntent, in context: Context) async -> ScoresEntry {
        await entry(for: configuration, network: !context.isPreview)
    }

    func timeline(for configuration: ScoresConfigIntent, in context: Context) async -> Timeline<ScoresEntry> {
        let e = await entry(for: configuration, network: true)
        // Live: ask again in 5 min (WidgetKit budget decides the real cadence). Otherwise at the next kick-off or in 30 min.
        let next: Date
        if e.games.contains(where: \.isLive) { next = Date().addingTimeInterval(5 * 60) }
        else if let k = e.games.filter({ $0.state == .pre && $0.date > Date() }).map(\.date).min() { next = min(k, Date().addingTimeInterval(30 * 60)) }
        else { next = Date().addingTimeInterval(30 * 60) }
        return Timeline(entries: [e], policy: .after(next))
    }

    private func entry(for c: ScoresConfigIntent, network: Bool) async -> ScoresEntry {
        let prefs = UserPrefs.load()
        L.language = prefs.language.resolved
        let leagues: [String]
        let teamIds: Set<String>
        let title: String
        if c.source == .myTeams {
            leagues = Array(Set(prefs.followedTeams.map(\.leagueKey)))
            teamIds = Set(prefs.followedTeams.map { $0.leagueKey + "#" + $0.teamId })
            title = L.s("My Teams")
        } else {
            leagues = [c.source.rawValue]
            teamIds = []
            title = LeagueCatalog.league(c.source.rawValue)?.name(L.language) ?? ""
        }
        let day = ESPNDate.dayKey(Date())
        let range = day + "-" + ESPNDate.dayKey(Date().addingTimeInterval(6 * 86_400))
        var games: [Game] = []
        await withTaskGroup(of: [Game].self) { group in
            for l in leagues {
                group.addTask {
                    // The app caches today's board under "sb|league|YYYYMMDD"; use it if the network fails.
                    if network, let sb = try? await ESPNClient.shared.scoreboard(l, dates: range) { return sb.games }
                    return await DiskCache.shared.read(ESPNClient.Scoreboard.self, key: "sb|\(l)|\(day)")?.value.games ?? []
                }
            }
            for await g in group { games += g }
        }
        if !teamIds.isEmpty { games = games.filter { g in g.competitors.contains { teamIds.contains(g.leagueKey + "#" + $0.id) } } }
        // Live first, then soonest; finished games from today after upcoming ones.
        games.sort { a, b in
            func rank(_ g: Game) -> Int { g.isLive ? 0 : (g.state == .pre ? 1 : 2) }
            return rank(a) != rank(b) ? rank(a) < rank(b) : a.date < b.date
        }
        games = Array(games.prefix(16))
        // Widgets cannot download images while drawing: store small logo files first.
        await withTaskGroup(of: Void.self) { g in
            for u in Set(games.flatMap { $0.competitors.compactMap(\.logoURL) }) { g.addTask { await LogoStore.ensure(u) } }
        }
        return ScoresEntry(date: Date(), title: title, games: games, prefs: prefs)
    }
}

// MARK: - Views

struct ScoresWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScoresEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                Text(entry.title).font(.caption.weight(.bold)).lineLimit(1)
                Spacer()
                Image("BrandMark").resizable().frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
            }
            if entry.games.isEmpty {
                Spacer()
                Text(L.s("No games")).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                switch family {
                case .systemSmall:
                    SmallGame(game: entry.games[0], hidden: entry.prefs.hidesScore(for: entry.games[0]))
                case .systemMedium:
                    grid(Array(entry.games.prefix(6)), columns: 2)
                default:
                    grid(Array(entry.games.prefix(16)), columns: 2)
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.03, green: 0.20, blue: 0.14), Color(red: 0.047, green: 0.063, blue: 0.075)], startPoint: .top, endPoint: .bottom)
        }
        .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
    }

    private func grid(_ games: [Game], columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 6) {
            ForEach(games) { g in
                Link(destination: deepLink(g)) { CompactGame(game: g, hidden: entry.prefs.hidesScore(for: g)) }
            }
        }
    }
}

func deepLink(_ g: Game) -> URL {
    var c = URLComponents()
    c.scheme = "i20sport"; c.host = "game"
    c.queryItems = [URLQueryItem(name: "league", value: g.leagueKey), URLQueryItem(name: "event", value: g.eventId)]
    return c.url ?? URL(string: "i20sport://home")!
}

struct WidgetLogo: View {
    let url: URL?
    var size: CGFloat = 16
    var body: some View {
        if let img = LogoStore.image(named: LogoStore.fileName(for: url)) {
            Image(uiImage: img).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Circle().fill(.white.opacity(0.15)).frame(width: size, height: size)
        }
    }
}

struct CompactGame: View {
    let game: Game
    let hidden: Bool
    var body: some View {
        VStack(spacing: 2) {
            line(game.leftSide)
            line(game.rightSide)
            Text(game.state == .pre ? GameText.dayTime(game.date) : GameText.status(game)).lineLimit(1).minimumScaleFactor(0.5)
                .font(.system(size: 9, weight: .semibold)).foregroundStyle(game.isLive ? (GameText.breakState(game) != nil ? GameText.breakAmber : Color(red: 1, green: 0.322, blue: 0.278)) : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
        }
    }
    private func line(_ c: Competitor?) -> some View {
        let tone = hidden ? ResultTone.plain : GameText.tone(c, in: game)
        return HStack(spacing: 4) {
            WidgetLogo(url: c?.logoURL, size: 14)
            Text(c?.displayName ?? "").font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.55)
            Spacer(minLength: 2)
            if game.state != .pre {
                Text(hidden ? "–" : (c?.score ?? ""))
                    .font(.system(size: 13, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
            }
        }
        .opacity(tone.opacity)
    }
}

struct SmallGame: View {
    let game: Game
    let hidden: Bool
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                VStack { WidgetLogo(url: game.leftSide?.logoURL, size: 30); Text(game.leftSide?.displayName ?? "").font(.caption2.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.55).opacity(hidden ? 1 : GameText.tone(game.leftSide, in: game).opacity) }
                Spacer()
                VStack { WidgetLogo(url: game.rightSide?.logoURL, size: 30); Text(game.rightSide?.displayName ?? "").font(.caption2.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.55).opacity(hidden ? 1 : GameText.tone(game.rightSide, in: game).opacity) }
            }
            if game.state == .pre {
                Text(GameText.dayTime(game.date)).font(.caption.weight(.bold))
            } else {
                (hidden ? Text("– · –") : GameText.toneScore(game, hidden: false, sep: " – ", base: .primary))
                    .font(.system(size: 26, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                Text(GameText.status(game)).font(.caption2).foregroundStyle(game.isLive ? (GameText.breakState(game) != nil ? GameText.breakAmber : Color(red: 1, green: 0.322, blue: 0.278)) : .secondary).lineLimit(1).minimumScaleFactor(0.5)
            }
        }
        .widgetURL(deepLink(game))
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct ScoresWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "i20.scores", intent: ScoresConfigIntent.self, provider: ScoresProvider()) { entry in
            ProWidgetGate(families: [.systemLarge]) { ScoresWidgetView(entry: entry) }   // b44: large size is Pro
        }
        .configurationDisplayName("i24 Sports")
        .description("Live scores for your teams or a league.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
