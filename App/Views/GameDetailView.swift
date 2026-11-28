import SwiftUI

/// Game page as a sheet; swipe sideways to the previous / next game in the same list.
/// Neighbouring games peek as thin strips at the edges.
struct GameSheet: View {
    let context: GameSheetContext
    @State private var current: String?

    var body: some View {
        SheetNav {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(context.games) { g in
                        GameDetailView(game: g, isCurrent: current == g.id)
                            .containerRelativeFrame(.horizontal) { w, _ in w - 20 }
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .id(g.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 10, for: .scrollContent)
            .scrollPosition(id: $current)
            .background(Theme.base.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
        .onAppear { current = context.games[safe: context.index]?.id ?? context.games.first?.id }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.base)
        .presentationCornerRadius(28)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

enum DetailTab: String, Hashable {
    case stats, plays, lineup, box, table, series, results
    var title: String {
        switch self {
        case .stats: L.s("Stats")
        case .plays: L.s("Play-By-Play")
        case .lineup: L.s("Lineup")
        case .box: L.s("Box Score")
        case .table: L.s("Table")
        case .series: L.s("Series")
        case .results: L.s("Results")
        }
    }
}

struct GameDetailView: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let isCurrent: Bool
    @State private var tab: DetailTab = .stats
    @State private var collapsed = false

    private var detail: GameDetail? { store.details[game.id] }
    /// Freshest copy: summary header > latest scoreboard > the row we were opened from.
    private var g: Game {
        if let d = detail?.game { return d }
        for day in DayTab.allCases { if let x = store.games(game.leagueKey, day).first(where: { $0.id == game.id }) { return x } }
        return game
    }
    private var awayColor: Color { Color(hex: TeamColor.usable(g.away?.colorHex, g.away?.altColorHex)) }
    private var homeColor: Color { Color(hex: TeamColor.usable(g.home?.colorHex, g.home?.altColorHex)) }
    private var hidden: Bool { store.scoreHidden(g) }

    private var tabs: [DetailTab] {
        guard g.sport.isTeamSport else { return [.results] }
        switch g.sport {
        case .soccer: return [.stats, .plays, .lineup, .table]
        case .basketball: return (detail?.previousMeetings.isEmpty == false ? [.stats, .plays, .box, .series, .table] : [.stats, .plays, .box, .table])
        default: return [.stats, .plays, .box, .table]
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                PillTabs(items: tabs, selection: $tab) { $0.title }
                content.padding(.horizontal, 12)
            }
            .padding(.bottom, 40)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 170 } action: { _, v in
            withAnimation(.easeOut(duration: 0.18)) { collapsed = v }
        }
        .overlay(alignment: .top) { if collapsed { compactHeader.transition(.move(edge: .top).combined(with: .opacity)) } }
        .background(Theme.base)
        .task(id: isCurrent) {
            guard isCurrent else { return }
            if !tabs.contains(tab) { tab = tabs.first ?? .stats }
            await store.loadDetail(game)
            while !Task.isCancelled && g.isLive {
                try? await Task.sleep(for: .seconds(12))
                await store.loadDetail(game)
            }
        }
        .onChange(of: store.scoreTick[game.id] ?? 0) { _, _ in
            if isCurrent && store.prefs.goalHaptics && !hidden { Haptics.goal() }
        }
    }

    // MARK: header

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Text(([LeagueCatalog.league(g.leagueKey)?.name(L.language), g.note].compactMap { $0 }).joined(separator: " · "))
                    .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                Spacer()
                LiveActivityButton(game: g)
                ShareCardButton(game: g, hidden: hidden)
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up").font(.subheadline.weight(.semibold))
                        .frame(width: 34, height: 34).background(Circle().fill(.white.opacity(0.15)))
                }
            }
            if g.sport.isTeamSport, g.competitors.count == 2 {
                HStack(alignment: .center) {
                    bigSide(g.away)
                    VStack(spacing: 4) {
                        HStack(spacing: 4) {
                            if g.isLive { Circle().fill(Color.red).frame(width: 7, height: 7) }
                            Text(g.state == .pre ? GameText.dayTime(g.date) : GameText.status(g))
                                .font(.headline).multilineTextAlignment(.center)
                        }
                        if let sub = GameText.subStatus(g, showOdds: store.prefs.showOdds, format: store.prefs.oddsFormat) {
                            Text(sub).font(.caption).foregroundStyle(.white.opacity(0.7))
                        }
                        if g.isLive, g.sport == .baseball, let s = g.situation { BasesView(s: s) }
                    }
                    .frame(width: 110)
                    bigSide(g.home)
                }
                scorersLine
            } else {
                Text(g.eventName ?? g.name).font(.title3.weight(.bold)).multilineTextAlignment(.center)
                Text(g.state == .pre ? GameText.dayTime(g.date) : GameText.status(g)).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            if let b = g.broadcast {
                Label(L.f("Watch on %@", b), systemImage: "tv").font(.caption.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(.white.opacity(0.14)))
            }
            if let v = g.venue { Text(v).font(.caption2).foregroundStyle(.white.opacity(0.6)) }
        }
        .padding(16)
        .padding(.top, 12)
        .background(
            LinearGradient(colors: [awayColor, awayColor.opacity(0.6), homeColor.opacity(0.6), homeColor],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(LinearGradient(colors: [.clear, Theme.base], startPoint: .center, endPoint: .bottom))
        )
    }

    private func bigSide(_ c: Competitor?) -> some View {
        VStack(spacing: 6) {
            if let c {
                TeamLogo(url: c.logoURL, size: 60, fallbackText: c.abbreviation)
                Text((c.seed.map { $0 + " " } ?? "") + c.shortName).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                if g.state == .pre {
                    Text(c.record ?? "").font(.caption).foregroundStyle(.white.opacity(0.7))
                } else {
                    SpoilerScore(text: c.score ?? "0", hidden: hidden, size: 56, dim: GameText.isLoser(c, in: g)) { store.revealed.insert(g.id) }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var scorersLine: some View {
        if let d = detail, !hidden, !d.scorers.isEmpty {
            HStack(alignment: .top) {
                Text((d.scorers[g.away?.id ?? ""] ?? []).joined(separator: "\n")).frame(maxWidth: .infinity)
                Image(systemName: "soccerball").font(.caption2).foregroundStyle(.white.opacity(0.6))
                Text((d.scorers[g.home?.id ?? ""] ?? []).joined(separator: "\n")).frame(maxWidth: .infinity)
            }
            .font(.caption2).foregroundStyle(.white.opacity(0.8))
        }
    }

    private var compactHeader: some View {
        HStack(spacing: 10) {
            TeamLogo(url: g.away?.logoURL, size: 24)
            if g.state != .pre { SpoilerScore(text: g.away?.score ?? "0", hidden: hidden, size: 22) { store.revealed.insert(g.id) } }
            Spacer()
            Text(g.state == .pre ? L.s("Starting Soon") : GameText.status(g)).font(.subheadline.weight(.semibold))
            Spacer()
            if g.state != .pre { SpoilerScore(text: g.home?.score ?? "0", hidden: hidden, size: 22) { store.revealed.insert(g.id) } }
            TeamLogo(url: g.home?.logoURL, size: 24)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var shareText: String {
        let a = g.away?.shortName ?? "", h = g.home?.shortName ?? ""
        if g.state == .pre || hidden { return "\(a) vs \(h) · \(GameText.dayTime(g.date)) — i20 Sport" }
        return "\(a) \(g.away?.score ?? "") – \(g.home?.score ?? "") \(h) · \(GameText.status(g)) — i20 Sport"
    }

    // MARK: tabs

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .stats: StatsTab(game: g, detail: detail, awayColor: awayColor, homeColor: homeColor)
        case .plays: PlaysTab(game: g, plays: detail?.plays ?? [], awayColor: awayColor, homeColor: homeColor, hidden: hidden)
        case .lineup: LineupTab(game: g, lineups: detail?.lineups ?? [], awayColor: awayColor, homeColor: homeColor)
        case .box: BoxScoreTab(game: g, tables: detail?.boxScore ?? [])
        case .table:
            StandingsSection(leagueKey: g.leagueKey, highlight: Set(g.competitors.map(\.id)),
                             tables: (detail?.standings.isEmpty == false) ? detail?.standings : nil, pushTeams: true)
        case .series: SeriesTab(game: g, detail: detail)
        case .results: ResultsTab(game: g, hidden: hidden)
        }
    }
}

// MARK: - Live Activity button

struct LiveActivityButton: View {
    @Environment(DataStore.self) private var store
    let game: Game
    @State private var running = false
    var body: some View {
        if game.sport.isTeamSport, game.state != .post {
            Button {
                Task {
                    if running { await LiveActivityManager.shared.end(game.id) }
                    else { await LiveActivityManager.shared.start(game, store: store) }
                    running = LiveActivityManager.shared.isRunning(game.id)
                    Haptics.select()
                }
            } label: {
                Image(systemName: running ? "bell.and.waves.left.and.right.fill" : "bell.badge")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34).background(Circle().fill(.white.opacity(running ? 0.35 : 0.15)))
            }
            .accessibilityLabel(running ? L.s("Stop Live Activity") : L.s("Live Activity"))
            .onAppear { running = LiveActivityManager.shared.isRunning(game.id) }
        }
    }
}

// MARK: - Stats tab

struct StatsTab: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let detail: GameDetail?
    let awayColor: Color
    let homeColor: Color

    var body: some View {
        VStack(spacing: 14) {
            if game.state == .post, let d = detail, !store.scoreHidden(game) { CatchUpCard(game: game, detail: d) }
            if let wp = detail?.winProbability, wp.count > 2, !store.scoreHidden(game) {
                WinProbabilityCard(game: game, values: wp, awayColor: awayColor, homeColor: homeColor)
            }
            if game.state == .pre, let d = detail, !d.previousMeetings.isEmpty || d.form != nil { HeadToHeadCard(game: game, detail: d) }
            if store.prefs.showOdds, let o = game.odds { OddsCard(game: game, odds: o) }
            if game.sport != .soccer, game.competitors.contains(where: { !$0.linescores.isEmpty }), !store.scoreHidden(game) { linescore }
            if let stats = detail?.teamStats, !stats.isEmpty, !store.scoreHidden(game) {
                VStack(spacing: 14) {
                    Text(L.s("Team Stats")).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(stats.prefix(14)) { s in StatBar(stat: s, awayColor: awayColor, homeColor: homeColor) }
                }
                .card()
            } else if detail != nil {
                EmptyCard(title: L.s("No stats yet")).card()
            } else {
                ProgressView().padding(30)
            }
        }
    }

    private var linescore: some View {
        let n = game.competitors.map(\.linescores.count).max() ?? 0
        return VStack(spacing: 6) {
            HStack {
                Text("").frame(width: 50, alignment: .leading)
                ForEach(0..<n, id: \.self) { i in Text("\(i + 1)").frame(maxWidth: .infinity) }
                Text("T").frame(width: 34)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary)
            ForEach([game.away, game.home].compactMap { $0 }) { c in
                HStack {
                    Text(c.abbreviation).font(.subheadline.weight(.semibold)).frame(width: 50, alignment: .leading)
                    ForEach(0..<n, id: \.self) { i in Text(c.linescores[safe: i] ?? "").frame(maxWidth: .infinity) }
                    Text(c.score ?? "").fontWeight(.bold).frame(width: 34)
                }
                .font(.subheadline).monospacedDigit()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct StatBar: View {
    let stat: TeamStat
    let awayColor: Color
    let homeColor: Color
    var body: some View {
        let total = max(stat.awayValue + stat.homeValue, 0.0001)
        VStack(spacing: 6) {
            HStack {
                Text(stat.away).font(.subheadline.weight(.bold)).monospacedDigit()
                Spacer()
                Text(stat.label).font(.caption).foregroundStyle(Theme.secondary)
                Spacer()
                Text(stat.home).font(.subheadline.weight(.bold)).monospacedDigit()
            }
            GeometryReader { geo in
                HStack(spacing: 4) {
                    Capsule().fill(awayColor).frame(width: max(4, (geo.size.width - 4) * stat.awayValue / total))
                    Capsule().fill(homeColor).frame(width: max(4, (geo.size.width - 4) * stat.homeValue / total))
                }
            }
            .frame(height: 6)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct OddsCard: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let odds: OddsLine
    var body: some View {
        let f = store.prefs.oddsFormat
        VStack(alignment: .leading, spacing: 10) {
            Text(L.s("Betting Odds")).font(.headline)
            HStack {
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                if game.sport != .soccer { Text(L.s("Spread")).frame(width: 70) }
                Text(L.s("Moneyline")).frame(width: 90)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary)
            row(game.away, ml: odds.awayMoneyline, spread: odds.awaySpread, f: f)
            if game.sport == .soccer, let d = odds.drawMoneyline {
                HStack { Text(L.s("Draw")).frame(maxWidth: .infinity, alignment: .leading); Text(f.format(d)).frame(width: 90) }
                    .font(.subheadline).monospacedDigit()
            }
            row(game.home, ml: odds.homeMoneyline, spread: odds.homeSpread, f: f)
            if let ou = odds.overUnder {
                HStack { Text(L.s("Total")); Spacer(); Text("O/U \(ou.formatted())").monospacedDigit() }.font(.subheadline)
            }
            Text(L.f("Odds provided by %@ via ESPN", odds.provider ?? "ESPN")).font(.caption2).foregroundStyle(Theme.tertiary)
        }
        .card()
    }

    private func row(_ c: Competitor?, ml: Int?, spread: String?, f: OddsFormat) -> some View {
        HStack {
            HStack(spacing: 6) { TeamLogo(url: c?.logoURL, size: 18); Text(c?.shortName ?? "") }
                .frame(maxWidth: .infinity, alignment: .leading)
            if game.sport != .soccer { Text(spread ?? "–").frame(width: 70) }
            Text(f.format(ml)).frame(width: 90)
        }
        .font(.subheadline).monospacedDigit()
    }
}

// MARK: - Play-by-play

struct PlaysTab: View {
    let game: Game
    let plays: [Play]
    let awayColor: Color
    let homeColor: Color
    let hidden: Bool
    @State private var keyOnly = false

    var body: some View {
        VStack(spacing: 10) {
            Picker("", selection: $keyOnly) {
                Text(L.s("All Plays")).tag(false)
                Text(L.s("Key Plays")).tag(true)
            }
            .pickerStyle(.segmented)
            let list = keyOnly ? plays.filter(\.isKey) : plays
            if hidden {
                EmptyCard(title: L.s("Score hidden"), subtitle: L.s("Tap to reveal")).card()
            } else if list.isEmpty {
                EmptyCard(title: L.s("No plays yet")).card()
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(list.prefix(300)) { p in card(p) }
                }
            }
        }
    }

    private func card(_ p: Play) -> some View {
        let isHome = p.teamId != nil && p.teamId == game.home?.id
        let isAway = p.teamId != nil && p.teamId == game.away?.id
        return HStack(spacing: 10) {
            if isAway { Capsule().fill(awayColor).frame(width: 4) }
            VStack(alignment: .leading, spacing: 4) {
                Text(p.text).font(.subheadline.weight(p.isScoring ? .semibold : .regular)).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(p.clock + (p.period.map { " · P\($0)" } ?? "")).font(.caption).foregroundStyle(Theme.tertiary)
                    if p.isScoring, let a = p.awayScore, let h = p.homeScore {
                        Text("\(a) · \(h)").font(.caption.weight(.bold)).monospacedDigit()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isHome { Capsule().fill(homeColor).frame(width: 4) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - Box score

struct BoxScoreTab: View {
    let game: Game
    let tables: [BoxScoreTable]
    @State private var teamId: String = ""

    var body: some View {
        VStack(spacing: 12) {
            Picker("", selection: $teamId) {
                ForEach([game.away, game.home].compactMap { $0 }) { c in Text(c.shortName).tag(c.id) }
            }
            .pickerStyle(.segmented)
            let mine = tables.filter { $0.teamId == teamId }
            if mine.isEmpty { EmptyCard(title: L.s("No stats yet")).card() }
            ForEach(mine) { t in
                VStack(alignment: .leading, spacing: 6) {
                    Text(t.title == "Starters" ? L.s("Starters") : t.title == "Bench" ? L.s("Bench") : t.title).font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                            GridRow {
                                Text("").gridColumnAlignment(.leading)
                                ForEach(t.labels, id: \.self) { Text($0) }
                            }
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary)
                            ForEach(t.rows) { r in
                                GridRow {
                                    Text(r.name).lineLimit(1).frame(minWidth: 110, alignment: .leading)
                                    ForEach(Array(r.values.enumerated()), id: \.offset) { _, v in Text(v) }
                                }
                                .font(.subheadline).monospacedDigit()
                            }
                        }
                    }
                }
                .card()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { if teamId.isEmpty { teamId = game.away?.id ?? "" } }
    }
}

// MARK: - Series / previous meetings

struct SeriesTab: View {
    let game: Game
    let detail: GameDetail?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let s = detail?.seriesSummary { Text(s).font(.headline) }
            Text(L.s("Previous Matches")).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.secondary)
            ForEach(detail?.previousMeetings ?? []) { m in
                NavigationLink(value: m) { GameRow(game: m) }.buttonStyle(.plain)
                Divider().overlay(Theme.hairline)
            }
            StandingsSection(leagueKey: game.leagueKey, highlight: Set(game.competitors.map(\.id)), pushTeams: true)
        }
        .card()
    }
}

// MARK: - Individual sports results (F1 sessions, UFC fights, tennis, golf)

struct ResultsTab: View {
    let game: Game
    let hidden: Bool
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(game.competitors.enumerated()), id: \.offset) { i, c in
                HStack(spacing: 10) {
                    Text("\(i + 1)").font(.subheadline.weight(.bold)).frame(width: 26).foregroundStyle(Theme.secondary)
                    TeamLogo(url: c.headshotURL ?? c.logoURL, size: 26, fallbackText: c.abbreviation)
                    VStack(alignment: .leading) {
                        Text(c.name).font(.subheadline.weight(c.isWinner == true ? .bold : .regular))
                        if let r = c.record { Text(r).font(.caption).foregroundStyle(Theme.tertiary) }
                    }
                    Spacer()
                    if !hidden { Text(c.linescores.isEmpty ? (c.score ?? "") : c.linescores.joined(separator: "  ")).monospacedDigit() }
                    if c.isWinner == true, !hidden { Image(systemName: "trophy.fill").foregroundStyle(Theme.gold).font(.caption) }
                }
                .padding(.vertical, 8)
                Divider().overlay(Theme.hairline)
            }
        }
        .card()
    }
}
