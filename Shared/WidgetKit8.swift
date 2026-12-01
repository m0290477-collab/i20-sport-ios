import SwiftUI
import UIKit

// MARK: - Build 8 widget content, shared by the widget extension and the app's debug gallery (so the
// screenshot run shows exactly what the widgets draw). Crests come from the App Group container; data
// loaders are cheap (one scoreboard per league, standings cached by the system for hours).

public enum WidgetData8 {
    /// Today's games (live first) across followed leagues and followed teams' leagues.
    public static func followedToday(limit: Int = 8) async -> [Game] {
        let prefs = UserPrefs.load()
        let ids = Set(prefs.followedTeams.map { $0.leagueKey + "#" + $0.teamId })
        let leagues = Array(Set(prefs.followedLeagues + prefs.followedTeams.map(\.leagueKey))).prefix(10)
        let day = ESPNDate.dayKey(Date())
        var games: [Game] = []
        await withTaskGroup(of: [Game].self) { g in
            for l in leagues {
                g.addTask {
                    if let sb = try? await ESPNClient.shared.scoreboard(l, dates: day) { return sb.games }
                    return await DiskCache.shared.read(ESPNClient.Scoreboard.self, key: "sb|\(l)|\(day)")?.value.games ?? []
                }
            }
            for await x in g { games += x }
        }
        games = games.filter { $0.competitors.count == 2 }
        games.sort { a, b in
            func rank(_ g: Game) -> Int {
                let mine = g.competitors.contains { ids.contains(g.leagueKey + "#" + $0.id) } ? 0 : 3
                return mine + (g.isLive ? 0 : (g.state == .pre ? 1 : 2))
            }
            return rank(a) != rank(b) ? rank(a) < rank(b) : a.date < b.date
        }
        let out = Array(games.prefix(limit))
        await ensureCrests(out.flatMap { $0.competitors.compactMap(\.logoURL) })
        return out
    }

    /// The favourite team's live game, else its next one (14 days).
    public static func nextFavourite() async -> Game? {
        let prefs = UserPrefs.load()
        guard let fav = prefs.followedTeams.first else { return nil }
        let range = ESPNDate.dayKey(Date()) + "-" + ESPNDate.dayKey(Date().addingTimeInterval(14 * 86_400))
        let games = (try? await ESPNClient.shared.scoreboard(fav.leagueKey, dates: range).games) ?? []
        let mine = games.filter { $0.competitors.contains { $0.id == fav.teamId } }
        let pick = mine.first(where: \.isLive) ?? mine.filter { $0.state == .pre && $0.date > Date() }.min { $0.date < $1.date }
        if let p = pick { await ensureCrests(p.competitors.compactMap(\.logoURL)) }
        return pick
    }

    /// One league table, first group, top `rows` (with the followed team kept in view).
    public static func table(_ key: String, rows: Int = 10) async -> (StandingsTable?, Set<String>) {
        let prefs = UserPrefs.load()
        let mine = Set(prefs.followedTeams.filter { $0.leagueKey == key }.map(\.teamId))
        guard var t = (try? await ESPNClient.shared.standings(key))?.first else { return (nil, mine) }
        var keep = Array(t.rows.prefix(rows))
        if let f = t.rows.first(where: { mine.contains($0.teamId) }), !keep.contains(f) { keep[keep.count - 1] = f }
        t.rows = keep
        await ensureCrests(keep.compactMap(\.logoURL))
        return (t, mine)
    }

    /// The league the table widget shows by default: the first followed league that has a table.
    public static func defaultTableLeague() -> String {
        let p = UserPrefs.load()
        return p.followedLeagues.first { LeagueCatalog.league($0)?.hasStandings == true } ?? "soccer/eng.1"
    }

    static func ensureCrests(_ urls: [URL]) async {
        await withTaskGroup(of: Void.self) { g in for u in Set(urls) { g.addTask { await LogoStore.ensure(u) } } }
    }
}

/// Crest from the App Group (widgets cannot download while drawing).
public struct WLogo: View {
    let url: URL?
    var size: CGFloat = 16
    public init(url: URL?, size: CGFloat = 16) { self.url = url; self.size = size }
    public var body: some View {
        if let img = LogoStore.image(named: LogoStore.fileName(for: url)) {
            Image(uiImage: img).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Circle().fill(Color.white.opacity(0.15)).frame(width: size, height: size)
        }
    }
}

private func wFont(_ size: CGFloat, _ w: Font.Weight) -> Font { .system(size: size, weight: w, design: .rounded) }
public let widgetBrand = Color(red: 0.0, green: 0.816, blue: 0.518)
public let widgetLive = Color(red: 1.0, green: 0.322, blue: 0.278)   // v3 coral #FF5247

/// Small: the favourite team's next game with a live countdown (or the live score).
public struct WNextGameView: View {
    let game: Game?
    let hidden: Bool
    public init(game: Game?, hidden: Bool) { self.game = game; self.hidden = hidden }
    public var body: some View {
        if let g = game {
            VStack(spacing: 6) {
                Text(LeagueCatalog.league(g.leagueKey)?.shortEn ?? "").font(wFont(11, .heavy)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                HStack {
                    side(g.leftSide, hidden ? .plain : GameText.tone(g.leftSide, in: g))
                    Spacer(minLength: 2)
                    if g.state == .pre {
                        Text("vs").font(wFont(13, .heavy)).foregroundStyle(.white.opacity(0.5))
                    } else {
                        (hidden ? Text("–") : GameText.toneScore(g, hidden: hidden)).font(wFont(24, .heavy)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Spacer(minLength: 2)
                    side(g.rightSide, hidden ? .plain : GameText.tone(g.rightSide, in: g))
                }
                if g.state == .pre {
                    Text(g.date, style: .relative).font(wFont(15, .heavy)).foregroundStyle(widgetBrand).monospacedDigit()
                        .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
                    Text(GameText.dayTime(g.date)).font(wFont(11, .semibold)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                } else {
                    Text(GameText.status(g)).font(wFont(13, .heavy)).foregroundStyle(g.isLive ? (GameText.breakState(g) != nil ? GameText.breakAmber : widgetLive) : .white.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.5)
                }
            }
            .foregroundStyle(.white)
            .environment(\.layoutDirection, .leftToRight)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "star.circle.fill").font(.system(size: 28)).foregroundStyle(widgetBrand)
                Text(L.s("Follow a team to see its next game")).font(wFont(12, .semibold)).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.75))
            }
        }
    }
    private func side(_ c: Competitor?, _ tone: ResultTone) -> some View {
        VStack(spacing: 4) {
            WLogo(url: c?.logoURL, size: 34)
            // Build 12: full name (Arabic in Arabic), scaled to fit, two lines at most.
            Text(c?.displayName ?? "").font(wFont(12, tone.isLoss ? .semibold : .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.55)
                .opacity(tone.opacity)
        }
    }
}

/// Medium: live and today's scores of what you follow (up to four rows).
public struct WLiveListView: View {
    let games: [Game]
    let prefs: UserPrefs
    let rows: Int
    public init(games: [Game], prefs: UserPrefs, rows: Int = 4) { self.games = games; self.prefs = prefs; self.rows = rows }
    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle().fill(games.contains(where: \.isLive) ? widgetLive : widgetBrand).frame(width: 7, height: 7)
                Text(L.s("Today")).font(wFont(13, .heavy))
                Spacer()
                Text("i24").font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(widgetBrand)
            }
            if games.isEmpty {
                Spacer()
                Text(L.s("No games today")).font(wFont(13, .semibold)).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(games.prefix(rows)) { g in row(g) }
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
    }
    private func row(_ g: Game) -> some View {
        let hidden = prefs.hidesScore(for: g)
        return Link(destination: Self.link(g)) {
            HStack(spacing: 6) {
                WLogo(url: g.leftSide?.logoURL, size: 18)
                Text(g.leftSide?.displayName ?? "").font(wFont(13, .bold)).lineLimit(1).minimumScaleFactor(0.55)
                    .opacity(hidden ? 1 : GameText.tone(g.leftSide, in: g).opacity)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if g.state == .pre {
                    Text(GameText.time(g.date)).font(wFont(13, .heavy)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
                } else {
                    (hidden ? Text("– : –") : GameText.toneScore(g, hidden: hidden, sep: " – ")).font(wFont(15, .heavy)).monospacedDigit()
                }
                Text(g.rightSide?.displayName ?? "").font(wFont(13, .bold)).lineLimit(1).minimumScaleFactor(0.55)
                    .opacity(hidden ? 1 : GameText.tone(g.rightSide, in: g).opacity)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                WLogo(url: g.rightSide?.logoURL, size: 18)
                Text(g.state == .pre ? "" : GameText.status(g)).font(wFont(10, .heavy)).foregroundStyle(g.isLive ? (GameText.breakState(g) != nil ? GameText.breakAmber : widgetLive) : .white.opacity(0.5)).lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: 34, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
    public static func link(_ g: Game) -> URL {
        var c = URLComponents()
        c.scheme = "i20sport"; c.host = "game"
        c.queryItems = [URLQueryItem(name: "league", value: g.leagueKey), URLQueryItem(name: "event", value: g.eventId)]
        return c.url ?? URL(string: "i20sport://home")!
    }
}

/// Large: a followed league's table with zone colours and the followed team highlighted.
public struct WTableView: View {
    let leagueKey: String
    let table: StandingsTable?
    let mine: Set<String>
    public init(leagueKey: String, table: StandingsTable?, mine: Set<String>) { self.leagueKey = leagueKey; self.table = table; self.mine = mine }
    public var body: some View {
        let def = LeagueCatalog.league(leagueKey)
        let cols = Array((table?.columns ?? []).suffix(3))
        let offset = (table?.columns.count ?? 0) - cols.count
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(def?.name(L.language) ?? "").font(wFont(15, .heavy)).lineLimit(1)
                Spacer()
                ForEach(cols, id: \.self) { c in
                    Text(L.s(c)).font(wFont(10, .heavy)).foregroundStyle(.white.opacity(0.5)).frame(width: 30, alignment: .trailing)
                }
            }
            .padding(.bottom, 2)
            if let t = table, !t.rows.isEmpty {
                ForEach(t.rows) { r in
                    let me = mine.contains(r.teamId)
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1.5).fill(r.zoneColorHex.map { Color(hex: $0) } ?? Color.clear).frame(width: 3, height: 16)
                        Text("\(r.rank)").font(wFont(12, .heavy)).monospacedDigit().frame(width: 20, alignment: .trailing).foregroundStyle(.white.opacity(0.7))
                        WLogo(url: r.logoURL, size: 16)
                        Text(r.name).font(wFont(13, me ? .heavy : .semibold)).lineLimit(1)
                        Spacer(minLength: 2)
                        ForEach(0..<cols.count, id: \.self) { i in
                            Text(r.values.indices.contains(offset + i) ? r.values[offset + i] : "–").font(wFont(12, i == cols.count - 1 ? .heavy : .semibold))
                                .monospacedDigit().frame(width: 30, alignment: .trailing)
                        }
                    }
                    .padding(.vertical, 1.5).padding(.horizontal, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(me ? widgetBrand.opacity(0.22) : Color.clear))
                }
                Spacer(minLength: 0)
            } else {
                Spacer()
                Text(L.s("Table not available yet")).font(wFont(13, .semibold)).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .foregroundStyle(.white)
    }
}

/// Lock Screen (rectangular): favourite team's live score or next kick-off.
public struct WLockRectView: View {
    let game: Game?
    let hidden: Bool
    public init(game: Game?, hidden: Bool) { self.game = game; self.hidden = hidden }
    public var body: some View {
        if let g = game {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if g.isLive { Circle().frame(width: 6, height: 6) }
                    Text(g.isLive ? GameText.status(g) : GameText.dayTime(g.date)).font(wFont(12, .heavy)).lineLimit(1).minimumScaleFactor(0.5)
                }
                // Build 12: one row per team, full name scaled to fit, score on the end.
                if g.state == .pre {
                    Text("\(g.leftSide?.displayName ?? "") v \(g.rightSide?.displayName ?? "")")
                        .font(wFont(15, .heavy)).lineLimit(2).minimumScaleFactor(0.55)
                } else {
                    rectRow(g.leftSide, g.leftSide?.score, hidden ? .plain : GameText.tone(g.leftSide, in: g))
                    rectRow(g.rightSide, g.rightSide?.score, hidden ? .plain : GameText.tone(g.rightSide, in: g))
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        } else {
            Text(L.s("Follow a team")).font(wFont(13, .semibold))
        }
    }
    private func rectRow(_ c: Competitor?, _ score: String?, _ tone: ResultTone) -> some View {
        HStack(spacing: 4) {
            Text(c?.displayName ?? "").font(wFont(14, tone.isLoss ? .semibold : .bold)).lineLimit(1).minimumScaleFactor(0.5)
            Spacer(minLength: 2)
            Text(hidden ? "–" : (score ?? "0")).font(wFont(15, .heavy)).monospacedDigit()
        }
        .opacity(tone.opacity)
    }
    private func line(_ g: Game) -> String {
        let l: String = g.leftSide.map { TeamNames.compact($0.name) } ?? ""
        let r: String = g.rightSide.map { TeamNames.compact($0.name) } ?? ""
        if g.state == .pre { return "\(l) vs \(r)" }
        if hidden { return "\(l) – \(r)" }
        let ls: String = g.leftSide?.score ?? "0"
        let rs: String = g.rightSide?.score ?? "0"
        return "\(l) \(ls)–\(rs) \(r)"
    }
}

/// Lock Screen (circular): score or kick-off time of the favourite team.
public struct WLockCircleView: View {
    let game: Game?
    let hidden: Bool
    public init(game: Game?, hidden: Bool) { self.game = game; self.hidden = hidden }
    public var body: some View {
        VStack(spacing: 0) {
            if let g = game {
                Text(g.state == .pre ? GameText.time(g.date) : (hidden ? "–" : "\(g.leftSide?.score ?? "0")-\(g.rightSide?.score ?? "0")"))
                    .font(wFont(g.state == .pre ? 11 : 15, .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(g.leftSide.map { TeamNames.compact($0.name) } ?? "").font(wFont(9, .bold)).lineLimit(1).minimumScaleFactor(0.5)
            } else {
                Image(systemName: "star.fill")
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}
