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
    case facts, stats, plays, lineup, box, table, series, results, h2h
    var title: String {
        switch self {
        case .facts: L.s("Timeline")
        case .h2h: L.s("H2H")
        case .stats: L.s("Stats")
        case .plays: L.s("Plays")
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
    @Environment(\.dismiss) private var dismiss
    @State private var tab: DetailTab = .stats
    @State private var collapsed = false

    @State private var showTimeMachine = false
    private var mc: MatchCenterData? { MatchCenterStore.shared.data[game.id] }
    private var rawDetail: GameDetail? { store.details[game.id] }
    /// Freshest copy: summary header > latest scoreboard > the row we were opened from.
    private var rawG: Game {
        if let d = rawDetail?.game { return d }
        for day in DayTab.allCases { if let x = store.games(game.leagueKey, day).first(where: { $0.id == game.id }) { return x } }
        return game
    }
    /// What is shown: delayed by the user's stream delay so nothing gets ahead of their TV.
    private var g: Game { StreamDelay.shared.delayed(rawG, rawDetail).0 }
    private var detail: GameDetail? { StreamDelay.shared.delay(game.id) > 0 ? StreamDelay.shared.delayed(rawG, rawDetail).1 : rawDetail }
    private var awayColor: Color { Color(hex: TeamColor.usable(g.away?.colorHex, g.away?.altColorHex)) }
    private var homeColor: Color { Color(hex: TeamColor.usable(g.home?.colorHex, g.home?.altColorHex)) }
    private var hidden: Bool { store.scoreHidden(g) }

    private var tabs: [DetailTab] {
        guard g.sport.isTeamSport else { return [.results] }
        switch g.sport {
        case .soccer: return g.state == .pre ? [.lineup, .table, .h2h, .stats] : [.stats, .lineup, .plays, .table, .facts, .h2h]
        case .basketball: return (detail?.previousMeetings.isEmpty == false ? [.stats, .box, .plays, .series, .table] : [.stats, .box, .plays, .table])
        default: return [.stats, .box, .plays, .table]
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                PillTabs(items: tabs, selection: $tab) { $0.title }
                content.padding(.horizontal, 12)
                    .animation(Theme.spring, value: tab)
            }
            .padding(.bottom, 48)
        }
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 170 } action: { _, v in
            withAnimation(.easeOut(duration: 0.18)) { collapsed = v }
        }
        .overlay(alignment: .top) { if collapsed { compactHeader.transition(.move(edge: .top).combined(with: .opacity)) } }
        .background(Theme.base)
        .fontDesign(.rounded)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showTimeMachine) { if let d = rawDetail { TimeMachineView(game: rawG, detail: d) } }
        .onChange(of: rawG) { _, new in StreamDelay.shared.record(new, rawDetail) }
        .task(id: isCurrent) {
            guard isCurrent else { return }
            if !tabs.contains(tab) { tab = tabs.first ?? .stats }
            #if DEBUG
            if let t = UserDefaults.standard.string(forKey: "tab"), let dt = DetailTab(rawValue: t), tabs.contains(dt) { tab = dt }
            #endif
            async let mcLoad: Void = MatchCenterStore.shared.load(game)
            await store.loadDetail(game)
            await mcLoad
            await store.pollGame(game)
        }
        .task(id: isCurrent && g.isLive) {
            // Match-centre extras refresh on their own slower cadence (cached on the relay).
            while isCurrent && g.isLive && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                await MatchCenterStore.shared.load(game)
            }
        }
        .onChange(of: store.scoreTick[game.id] ?? 0) { _, _ in
            if isCurrent && store.prefs.goalHaptics && !hidden { Haptics.goal() }
        }
    }

    // MARK: header

    private var header: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                CircleIconButton(systemImage: "chevron.down", size: 44) { dismiss() }
                Spacer()
                LiveActivityButton(game: g)
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .bold))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(.ultraThinMaterial))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.14)))
                }
                .buttonStyle(.plain)
            }
            Text(([LeagueCatalog.league(g.leagueKey)?.name(L.language), GameText.note(g), g.venue].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · "))
                .font(.rounded(15, .bold)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
            if g.sport.isTeamSport, g.competitors.count == 2 {
                HStack(alignment: .top, spacing: 0) {
                    bigSide(g.away)
                    VStack(spacing: 6) {
                        if g.isLive {
                            LivePill(text: GameText.status(g), size: 24)
                        } else {
                            Text(g.state == .pre ? GameText.time(g.date) : GameText.status(g))
                                .font(.rounded(g.state == .pre ? 24 : 20, .heavy)).multilineTextAlignment(.center)
                                .lineLimit(1).minimumScaleFactor(0.6)
                            if g.state == .pre {
                                Text(GameText.shortDate(g.date)).font(.rounded(15, .semibold)).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        if let sub = GameText.subStatus(g, showOdds: store.prefs.showOdds, format: store.prefs.oddsFormat) {
                            Text(sub).font(.rounded(15, .semibold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        if g.isLive, g.sport == .baseball, let s = g.situation { BasesView(s: s) }
                    }
                    .frame(width: 104)
                    .padding(.top, g.state == .pre ? 26 : 30)
                    bigSide(g.home)
                }
                .environment(\.layoutDirection, .leftToRight)
                scorersLine
            } else {
                Text(g.eventName ?? g.name).font(.rounded(24, .heavy)).multilineTextAlignment(.center)
                Text(g.state == .pre ? GameText.dayTime(g.date) : GameText.status(g)).font(.rounded(17, .bold)).foregroundStyle(.white.opacity(0.8))
            }
            if let b = g.broadcast, !b.isEmpty {
                Label(L.f("Watch on %@", b), systemImage: "tv").font(.rounded(15, .bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Capsule().fill(.ultraThinMaterial))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14).padding(.bottom, 8)
        .background(alignment: .top) { headerBackground }
    }

    /// Team-colour wash: away colour on the left, home on the right, soft stripes, fading into black.
    private var headerBackground: some View {
        ZStack {
            LinearGradient(colors: [awayColor, awayColor.opacity(0.8), homeColor.opacity(0.8), homeColor],
                           startPoint: .leading, endPoint: .trailing)
            HStack(spacing: 0) {
                ForEach(0..<10, id: \.self) { i in
                    Rectangle().fill(Color.black.opacity(i % 2 == 0 ? 0.0 : 0.09))
                }
            }
            Color.black.opacity(0.18)
        }
        .mask(LinearGradient(stops: [.init(color: .white, location: 0),
                                     .init(color: .white.opacity(0.85), location: 0.45),
                                     .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .padding(.bottom, -40)
        .ignoresSafeArea(edges: .top)
    }

    private func bigSide(_ c: Competitor?) -> some View {
        VStack(spacing: 8) {
            if let c {
                if g.state == .pre || g.state == .postponed {
                    TeamLogo(url: c.logoURL, size: 76, fallbackText: c.abbreviation).padding(.top, 6)
                } else {
                    SpoilerScore(text: c.score ?? "0", hidden: hidden, size: 84, dim: GameText.isLoser(c, in: g)) { store.revealed.insert(g.id) }
                        .frame(height: 92)
                    TeamLogo(url: c.logoURL, size: 60, fallbackText: c.abbreviation)
                }
                Text((c.seed.map { $0 + " " } ?? "") + c.shortName).font(.rounded(21, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                if let r = c.record, !r.isEmpty {
                    Text(r).font(.rounded(16, .bold)).foregroundStyle(.white.opacity(0.7)).monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
    }

    @ViewBuilder
    private var scorersLine: some View {
        if let d = detail, !hidden, !d.scorers.isEmpty {
            HStack(alignment: .top) {
                Text((d.scorers[g.away?.id ?? ""] ?? []).joined(separator: "\n")).frame(maxWidth: .infinity)
                Image(systemName: "soccerball").font(.caption2).foregroundStyle(.white.opacity(0.6))
                Text((d.scorers[g.home?.id ?? ""] ?? []).joined(separator: "\n")).frame(maxWidth: .infinity)
            }
            .font(.rounded(13, .semibold)).foregroundStyle(.white.opacity(0.85))
        }
    }

    private var compactHeader: some View {
        HStack(spacing: 10) {
            TeamLogo(url: g.away?.logoURL, size: 28)
            if g.state != .pre { SpoilerScore(text: g.away?.score ?? "0", hidden: hidden, size: 26) { store.revealed.insert(g.id) } }
            Spacer()
            if g.isLive { LivePill(text: GameText.status(g), size: 16) } else {
                Text(g.state == .pre ? GameText.time(g.date) : GameText.status(g)).font(.rounded(16, .heavy))
            }
            Spacer()
            if g.state != .pre { SpoilerScore(text: g.home?.score ?? "0", hidden: hidden, size: 26) { store.revealed.insert(g.id) } }
            TeamLogo(url: g.home?.logoURL, size: 28)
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
        case .facts: factsTab
        case .h2h:
            VStack(spacing: 14) {
                if let d = detail { HeadToHeadCard(game: g, detail: d) }
                if let h = mc?.h2h, h.count == 3 {
                    HStack {
                        Text("\(g.home?.abbreviation ?? "") \(h[0])"); Spacer(); Text("\(L.s("Draw")) \(h[1])"); Spacer(); Text("\(g.away?.abbreviation ?? "") \(h[2])")
                    }
                    .font(.headline.monospacedDigit()).card()
                }
            }
        case .stats:
            VStack(spacing: 14) {
                if let m = mc, !store.scoreHidden(g) {
                    if !m.topStats.isEmpty { TopStatsCard(stats: m.topStats, homeColor: homeColor, awayColor: awayColor) }
                    if !m.shots.isEmpty, let hid = m.home?.id { ShotMapView(shots: m.shots, homeId: hid, homeColor: homeColor, awayColor: awayColor) }
                }
                StatsTab(game: g, detail: detail, awayColor: awayColor, homeColor: homeColor)
            }
        case .plays: PlaysTab(game: g, plays: detail?.plays ?? [], awayColor: awayColor, homeColor: homeColor, hidden: hidden)
        case .lineup:
            if let m = mc, let h = m.home, let a = m.away, h.starters.contains(where: { $0.x != nil }) {
                RatedLineupTab(game: g, home: h, away: a, potm: m.potmName, homeColor: homeColor, awayColor: awayColor)
            } else {
                LineupTab(game: g, lineups: detail?.lineups ?? [], awayColor: awayColor, homeColor: homeColor)
            }
        case .box: BoxScoreTab(game: g, tables: detail?.boxScore ?? [])
        case .table:
            StandingsSection(leagueKey: g.leagueKey, highlight: Set(g.competitors.map(\.id)),
                             tables: (detail?.standings.isEmpty == false) ? detail?.standings : nil, pushTeams: true)
        case .series: SeriesTab(game: g, detail: detail)
        case .results: ResultsTab(game: g, hidden: hidden)
        }
    }
}

extension GameDetailView {
    @ViewBuilder
    var factsTab: some View {
        VStack(spacing: 14) {
            let hiddenNow = store.scoreHidden(g)
            if FeatureFlags.moments, !hiddenNow, let m = MomentFactory.latest(game: g, detail: detail) { MomentPlayer(game: g, moment: m).id(m.id) }
            if g.state == .post, let d = detail, !hiddenNow { CatchUpCard(game: g, detail: d) }
            if g.state == .post, let s = detail?.teamStats, !s.isEmpty, !hiddenNow { StatsRecap(game: g, stats: s, awayColor: awayColor, homeColor: homeColor) }
            if let clips = detail?.videos, !hiddenNow { ClipsRow(clips: clips) }
            if let m = mc, !m.momentum.isEmpty, !hiddenNow { MomentumChart(points: m.momentum, homeColor: homeColor, awayColor: awayColor) }
            if let m = mc, !hiddenNow { FactsTimeline(events: m.events, homeColor: homeColor, awayColor: awayColor) }
            if let wp = detail?.winProbability, wp.count > 2, !hiddenNow { WinProbabilityCard(game: g, values: wp, awayColor: awayColor, homeColor: homeColor) }
            if FeatureFlags.votes { VoteCard(game: g) }
            if let m = mc {
                UnavailableGrid(title: (m.home?.name ?? "") + " · " + L.s("Injured and suspended"), players: m.home?.unavailable ?? [], color: homeColor)
                UnavailableGrid(title: (m.away?.name ?? "") + " · " + L.s("Injured and suspended"), players: m.away?.unavailable ?? [], color: awayColor)
            }
            if FeatureFlags.watchParty, g.state != .post { WatchPartyBar() }
            if FeatureFlags.streamDelay, g.isLive { StreamDelayControl(game: g) }
            if FeatureFlags.timeMachine, g.state == .post, rawDetail != nil {
                Button { showTimeMachine = true } label: {
                    Label(L.s("Time Machine"), systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity).card(padding: 12)
                }
                .buttonStyle(.plain).font(.rounded(18, .heavy))
            }
        }
    }
}

struct RatedLineupTab: View {
    let game: Game
    let home: MCSide
    let away: MCSide
    let potm: String?
    let homeColor: Color
    let awayColor: Color
    @State private var showHome = true
    var body: some View {
        let side = showHome ? home : away
        let color = showHome ? homeColor : awayColor
        VStack(spacing: 12) {
            Picker("", selection: $showHome) {
                Text("\(game.home?.abbreviation ?? "") \(home.formation ?? "")").tag(true)
                Text("\(game.away?.abbreviation ?? "") \(away.formation ?? "")").tag(false)
            }
            .pickerStyle(.segmented)
            if side.lineupType == "predicted" { Text(L.s("Predicted lineup")).font(.caption.weight(.bold)).foregroundStyle(Theme.gold) }
            RatedPitch(side: side, color: color, potm: potm).card(padding: 8)
            VStack(alignment: .leading, spacing: 8) {
                Text(L.s("Bench")).font(.rounded(18, .heavy))
                ForEach(side.subs) { p in
                    HStack(spacing: 10) {
                        PlayerFaceAsync(name: p.name, number: p.number, color: color, size: 30)
                        Text("\(p.number) \(p.name)").font(.subheadline)
                        Spacer()
                        if let m = p.subIn { Label("\(m)'", systemImage: "arrow.up").font(.caption.weight(.semibold)).foregroundStyle(.green) }
                        if let r = p.rating { RatingBadge(rating: r) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            UnavailableGrid(title: L.s("Injured and suspended"), players: side.unavailable, color: color)
            EventLegend()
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
                Image(systemName: "rectangle.inset.filled")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(running ? Color.black : Color.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(running ? AnyShapeStyle(Color.white) : AnyShapeStyle(.ultraThinMaterial)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(running ? 0 : 0.14)))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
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
            if game.state == .pre, let d = detail, !d.previousMeetings.isEmpty || d.form != nil { HeadToHeadCard(game: game, detail: d) }
            if game.state == .pre, store.prefs.showOdds, let o = game.odds { OddsCard(game: game, odds: o) }
            if game.sport != .soccer, game.competitors.contains(where: { !$0.linescores.isEmpty }), !store.scoreHidden(game) { linescore }
            if let stats = detail?.teamStats, !stats.isEmpty, !store.scoreHidden(game) {
                VStack(spacing: 14) {
                    Text(L.s("Team Stats")).cardTitle()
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
        let sum = stat.awayValue + stat.homeValue
        let total = max(sum, 0.0001)
        VStack(spacing: 6) {
            HStack {
                Text(stat.away).font(.rounded(24, .heavy)).monospacedDigit().contentTransition(.numericText())
                Spacer(minLength: 6)
                Text(L.s(stat.label)).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 6)
                Text(stat.home).font(.rounded(24, .heavy)).monospacedDigit().contentTransition(.numericText())
            }
            GeometryReader { geo in
                if sum > 0, sum.isFinite {
                    HStack(spacing: 4) {
                        Capsule().fill(awayColor).frame(width: max(6, (geo.size.width - 4) * min(1, max(0, stat.awayValue / total))))
                        Capsule().fill(homeColor).frame(width: max(6, (geo.size.width - 4) * min(1, max(0, stat.homeValue / total))))
                    }
                    .animation(Theme.spring, value: stat.awayValue)
                } else {
                    Capsule().fill(Color.white.opacity(0.10))
                }
            }
            .frame(height: 8)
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
            Text(L.s("Betting Odds")).font(.rounded(18, .heavy))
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
                VStack(spacing: 8) {
                    let shown = Self.clean(list)
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, p in card(p) }
                }
            }
        }
    }

    /// ESPN sometimes repeats a play and sends blank ones; show each once.
    static func clean(_ plays: [Play]) -> [Play] {
        var seen = Set<String>()
        return Array(plays.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && seen.insert($0.id).inserted }.prefix(120))
    }

    private func card(_ p: Play) -> some View {
        let isHome = p.teamId != nil && p.teamId == game.home?.id
        let isAway = p.teamId != nil && p.teamId == game.away?.id
        return HStack(spacing: 10) {
            if isAway { Capsule().fill(awayColor).frame(width: 4) }
            VStack(alignment: .leading, spacing: 4) {
                Text(p.text).font(.rounded(16, p.isScoring ? .bold : .medium)).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(game.sport == .soccer ? p.clock : p.clock + (p.period.map { " · P\($0)" } ?? "")).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary)
                    if p.isScoring, let a = p.awayScore, let h = p.homeScore {
                        Text("\(a) · \(h)").font(.caption.weight(.bold)).monospacedDigit()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isHome { Capsule().fill(homeColor).frame(width: 4) }
        }
        .padding(14)
        .background(CardBackground(radius: 18))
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
                    Text(t.title == "Starters" ? L.s("Starters") : t.title == "Bench" ? L.s("Bench") : t.title).font(.rounded(18, .heavy))
                    ScrollView(.horizontal, showsIndicators: false) {
                        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 8) {
                            GridRow {
                                Text("").gridColumnAlignment(.leading)
                                ForEach(t.labels, id: \.self) { Text($0) }
                            }
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary)
                            ForEach(t.rows) { r in
                                GridRow {
                                    NavigationLink(value: PlayerRef(leagueKey: game.leagueKey, athleteId: r.id, name: r.name)) {
                                        Text(r.name).lineLimit(1).frame(minWidth: 110, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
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
            if let s = detail?.seriesSummary { Text(s).font(.rounded(18, .heavy)) }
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
