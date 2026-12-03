import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Shared: next / live game for My Teams

struct NextGameEntry: TimelineEntry {
    let date: Date
    let game: Game?
    let hidden: Bool
}

struct NextGameProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextGameEntry { NextGameEntry(date: Date(), game: nil, hidden: false) }
    func getSnapshot(in context: Context, completion: @escaping (NextGameEntry) -> Void) {
        Task { completion(await load()) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NextGameEntry>) -> Void) {
        Task {
            let e = await load()
            var entries = [e]
            // Countdown text uses Text(date, style: .timer), so one entry per refresh is enough.
            if let g = e.game, g.state == .pre { entries.append(NextGameEntry(date: g.date, game: g, hidden: e.hidden)) }
            let next = e.game?.isLive == true ? Date().addingTimeInterval(5 * 60) : min(e.game?.date ?? .distantFuture, Date().addingTimeInterval(30 * 60))
            completion(Timeline(entries: entries, policy: .after(next)))
        }
    }

    private func load() async -> NextGameEntry {
        let prefs = UserPrefs.load()
        L.language = prefs.language.resolved
        let ids = Set(prefs.followedTeams.map { $0.leagueKey + "#" + $0.teamId })
        let leagues = Array(Set(prefs.followedTeams.map(\.leagueKey)))
        let range = ESPNDate.dayKey(Date()) + "-" + ESPNDate.dayKey(Date().addingTimeInterval(14 * 86_400))
        var games: [Game] = []
        await withTaskGroup(of: [Game].self) { g in
            for l in leagues { g.addTask { (try? await ESPNClient.shared.scoreboard(l, dates: range).games) ?? [] } }
            for await x in g { games += x }
        }
        let mine = games.filter { g in g.competitors.contains { ids.contains(g.leagueKey + "#" + $0.id) } }
        let pick = mine.first(where: \.isLive) ?? mine.filter { $0.state == .pre && $0.date > Date() }.min { $0.date < $1.date }
        if let p = pick { for c in p.competitors { await LogoStore.ensure(c.logoURL) } }
        return NextGameEntry(date: Date(), game: pick, hidden: pick.map(prefs.hidesScore) ?? false)
    }
}

// MARK: - Countdown to next match

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "i20.countdown", provider: NextGameProvider()) { e in CountdownView(entry: e) }
            .configurationDisplayName("Next match")
            .description("Countdown to your team's next match.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct CountdownView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextGameEntry
    var body: some View {
        Group {
            if let g = entry.game {
                switch family {
                case .accessoryInline:
                    Text("\(g.leftSide.map { TeamNames.compact($0.name) } ?? "") v \(g.rightSide.map { TeamNames.compact($0.name) } ?? "") · \(g.date, style: .relative)")
                case .accessoryRectangular:
                    VStack(alignment: .leading) {
                        Text("\(g.leftSide?.displayName ?? "") v \(g.rightSide?.displayName ?? "")").font(.headline).lineLimit(2).minimumScaleFactor(0.55)
                        if g.isLive { Text(entry.hidden ? "–" : "\(g.leftSide?.score ?? "") – \(g.rightSide?.score ?? "")") }
                        else { Text(g.date, style: .timer).monospacedDigit() }
                    }
                default:
                    VStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image("BrandMark").resizable().frame(width: 14, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
                            Text(L.s("Next match")).font(.caption2.weight(.bold))
                            Spacer()
                        }
                        HStack {
                            WidgetLogo(url: g.leftSide?.logoURL, size: 30)
                            Spacer()
                            if g.isLive {
                                Text(entry.hidden ? "–" : "\(g.leftSide?.score ?? "")–\(g.rightSide?.score ?? "")").font(.system(size: 22, weight: .heavy)).monospacedDigit()
                            } else {
                                Text(g.date, style: .timer).font(.system(size: family == .systemSmall ? 18 : 24, weight: .heavy)).monospacedDigit().multilineTextAlignment(.center)
                            }
                            Spacer()
                            WidgetLogo(url: g.rightSide?.logoURL, size: 30)
                        }
                        Text(GameText.dayTime(g.date)).font(.caption2).foregroundStyle(.secondary)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
            } else {
                Text(L.s("No games")).font(.caption)
            }
        }
        .widgetURL(entry.game.map(deepLink))
        .containerBackground(for: .widget) { LinearGradient(colors: [Color(red: 0.03, green: 0.20, blue: 0.14), Color(red: 0.047, green: 0.063, blue: 0.075)], startPoint: .top, endPoint: .bottom) }
    }
}

// MARK: - StandBy-friendly live score (huge numerals, accentable, background removable)

struct StandByScoreWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "i20.standby", provider: NextGameProvider()) { e in ProWidgetGate(families: [.systemSmall]) { StandByView(entry: e) } }   // b44: StandBy is Pro
            .configurationDisplayName("Live score (big)")
            .description("Big, readable live score for StandBy and the Lock Screen.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
            .containerBackgroundRemovable(true)
    }
}

struct StandByView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.showsWidgetContainerBackground) private var hasBackground
    let entry: NextGameEntry
    var body: some View {
        Group {
            if let g = entry.game {
                if family == .accessoryCircular {
                    VStack(spacing: 0) {
                        Text(g.isLive && !entry.hidden ? "\(g.leftSide?.score ?? "")-\(g.rightSide?.score ?? "")" : (g.rightSide.map { TeamNames.compact($0.name) } ?? ""))
                            .font(.system(size: 16, weight: .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
                        Text(g.isLive ? GameText.status(g) : GameText.time(g.date)).font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .widgetAccentable()
                } else {
                    VStack(spacing: 2) {
                        Text("\(g.leftSide?.displayName ?? "") · \(g.rightSide?.displayName ?? "")").font(.system(size: 16, weight: .bold)).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.5)
                        (g.state == .pre ? Text(GameText.time(g.date)) : (entry.hidden ? Text("– –") : GameText.toneScore(g, hidden: false, base: .primary)))
                            .font(.system(size: 54, weight: .black)).fontWidth(.condensed).monospacedDigit().minimumScaleFactor(0.5)
                            .widgetAccentable()
                        Text(g.state == .pre ? GameText.shortDate(g.date) : GameText.status(g)).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                            .foregroundStyle(g.isLive ? Color(red: 1, green: 0.322, blue: 0.278) : .secondary)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
            } else { Text("i24").font(.title.weight(.black)).italic() }
        }
        .widgetURL(entry.game.map(deepLink))
        .containerBackground(for: .widget) { Color(red: 0.047, green: 0.063, blue: 0.075) }
    }
}

// MARK: - Control Center control (iOS 18): opens My Teams / the pinned live game

struct OpenMyTeamsIntent: AppIntent {
    static var title: LocalizedStringResource = "Open My Teams"
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "i20sport://myteams")!))
    }
}

struct MyTeamLiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "i24.control.myteamlive") {
            ControlWidgetButton(action: OpenMyTeamLiveIntent()) {
                Label("My team live", systemImage: "dot.radiowaves.left.and.right")
            }
        }
        .displayName("My team live")
        .description("Open your team's live game.")
    }
}

struct ScoreControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "i20.control.myteams") {
            ControlWidgetButton(action: OpenMyTeamsIntent()) {
                Label("i24 Sports", systemImage: "sportscourt.fill")
            }
        }
        .displayName("i24 Sports")
        .description("Jump straight to your teams' live scores.")
    }
}
