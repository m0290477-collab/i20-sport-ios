import SwiftUI

// MARK: - Build 14 match day mode (owner item 1)
//
// On a followed team's match day Home opens with one big card: countdown, the weather at the ground, what's at stake
// and the team's run, the lineup once it is out. During the game the same card is the live card (score, ticking
// clock, scorers); after the final whistle it shows the result for three hours. Tap = the game card.

/// Build 25 (owner IMG_9060): Home's "Featured" game when no followed team plays today — the first live game of the
/// user's leagues in their own order (a live game with a followed team first), else the next kick-off today.
enum FeaturedPick {
    @MainActor static func pick(store: DataStore) -> Game? {
        let leagues = store.prefs.homeLeagues
        // b25c (QA: a US night game still live after midnight in the phone's zone sits on yesterday's list — it was
        // never featured): live games from yesterday's lists count too.
        let games = (leagues.flatMap { store.games($0, .today) } + leagues.flatMap { store.games($0, .yesterday) }.filter(\.isLive))
            .filter { $0.sport.isTeamSport && $0.competitors.count == 2 }
        let followed = Set(store.prefs.followedTeams.map { $0.leagueKey + "#" + $0.teamId })
        let mine: (Game) -> Bool = { g in g.competitors.contains { followed.contains(g.leagueKey + "#" + $0.id) } }
        let rank: (Game) -> Int = { leagues.firstIndex(of: $0.leagueKey) ?? 99 }
        let live = games.filter(\.isLive).sorted { (mine($0) ? 0 : 1, rank($0)) < (mine($1) ? 0 : 1, rank($1)) }
        if let g = live.first { return g }
        return games.filter { $0.state == .pre && $0.date > Date() && Calendar.current.isDateInToday($0.date) }
            .sorted { ($0.date, rank($0)) < ($1.date, rank($1)) }.first
    }
}

/// Build 25: a live card's edge — the two team colours, gently breathing (static with Reduce Motion).
struct LiveGlowBorder: View {
    let left: Color
    let right: Color
    var radius: CGFloat = 16
    var width: CGFloat = 1.5
    /// Build 25: at a break the edge holds still (no breathing).
    var paused: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false
    /// Glow-fix: the breathing runs only while the row is actually on screen — a row kept alive on a covered
    /// page stops instead of compositing its animated shadow forever at opacity 0.
    @State private var visible = false
    /// Glow-fix: the heat gate is kept live, not sampled once on appear — a thermal / Low Power change
    /// stops the breathing mid-visibility and lets it resume when it clears.
    @State private var heatConstrained = Heat.constrained
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(LinearGradient(colors: [left, DS.coral, right], startPoint: .leading, endPoint: .trailing), lineWidth: width)
            .opacity(reduceMotion || paused ? 0.6 : (on ? 0.95 : 0.35))
            .shadow(color: DS.coral.opacity(reduceMotion || paused ? 0 : (on ? 0.35 : 0)), radius: 8)
            .allowsHitTesting(false)
            // Perf-rocket5: same heat gate as LiveDot — no endless animation while the device is hot or in
            // Low Power (build 14 policy); the edge just holds its dim state, like a break does.
            .onAppear { visible = true; heatConstrained = Heat.constrained; sync() }
            // Perf-rocket4 pattern (HighlightsComingSoon): resetting the state on disappear ends the
            // repeatForever animation; onAppear restarts it as before.
            .onDisappear { visible = false; sync() }
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in heatConstrained = Heat.constrained; sync() }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in heatConstrained = Heat.constrained; sync() }
            .onChange(of: paused) { _, _ in sync() }
            .onChange(of: reduceMotion) { _, _ in sync() }
    }

    /// Start or stop the breathing from the current gates: on screen, not at a break, no Reduce Motion, not
    /// heat-constrained. Stopping resets `on`, so the edge holds its dim state (0.35, no shadow) — the same
    /// state a row that appears while constrained has always shown.
    private func sync() {
        if visible, !reduceMotion, !paused, !heatConstrained {
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { on = true }
        } else {
            on = false
        }
    }
}

enum MatchDayPick {
    /// The followed team's game to feature today: live first, then the next kick-off today, then a result from
    /// the last three hours.
    @MainActor static func pick(store: DataStore) -> (Game, String)? {
        let followed = store.prefs.followedTeams
        guard !followed.isEmpty else { return demo(store: store) }
        let now = Date()
        let games = store.myTeamsGames(.today).filter { $0.sport.isTeamSport && $0.competitors.count == 2 }
        func team(_ g: Game) -> String? {
            g.competitors.first { c in followed.contains { $0.teamId == c.id && $0.leagueKey == g.leagueKey } }?.id
        }
        let order = games.sorted { a, b in
            if a.isLive != b.isLive { return a.isLive }
            return a.date < b.date
        }
        if let g = order.first(where: { $0.isLive }), let t = team(g) { return (g, t) }
        if let g = order.first(where: { $0.state == .pre && Calendar.current.isDateInToday($0.date) }), let t = team(g) { return (g, t) }
        if let g = order.last(where: { $0.state == .post && now.timeIntervalSince($0.date) < 6 * 3600 }), let t = team(g) { return (g, t) }
        return demo(store: store)
    }

    /// Debug screenshots (`-matchdaydemo pre|live|post`): any game of the right kind on Home, its left side as "ours".
    @MainActor private static func demo(store: DataStore) -> (Game, String)? {
        #if DEBUG
        guard let want = UserDefaults.standard.string(forKey: "matchdaydemo"), !want.isEmpty else { return nil }
        let pool = store.prefs.homeLeagues.flatMap { k in DayTab.allCases.flatMap { store.games(k, $0) } }
            .filter { $0.sport.isTeamSport && $0.competitors.count == 2 }
        let st: GameState = want == "live" ? .live : (want == "post" ? .post : .pre)
        let g = pool.first(where: { $0.state == st && $0.sport == .soccer }) ?? pool.first(where: { $0.state == st }) ?? pool.first
        if let g, let id = g.leftSide?.id { return (g, id) }
        #endif
        return nil
    }
}

struct MatchDayCard: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let game: Game
    let teamId: String
    /// Build 25 (owner IMG_9060): the same big card as Home's "Featured" game when no followed team plays today.
    var featured: Bool = false
    @State private var weather: MatchWeather?

    private var g: Game { store.freshest(game) }
    private var mc: MatchCenterData? { MatchCenterStore.shared.data[game.id] }
    private var hidden: Bool { store.scoreHidden(g) }

    var body: some View {
        let g = self.g
        let left = Color(hex: TeamColor.usable(g.leftSide?.colorHex, g.leftSide?.altColorHex))
        let right = Color(hex: TeamColor.usable(g.rightSide?.colorHex, g.rightSide?.altColorHex))
        Button { Haptics.select(); router.open([g], at: g) } label: {
            VStack(alignment: .leading, spacing: 12.5) {
                topLine(g)
                teams(g)
                scorers(g)
                if g.state == .pre, let st = (store.details[g.id]?.standings).flatMap({ Stakes.compute(game: g, teamId: teamId, tables: $0) })
                    ?? Stakes.compute(game: g, teamId: teamId, tables: store.standings[g.leagueKey] ?? []), !st.settled {
                    VStack(alignment: .leading, spacing: 5.5) {
                        Text(L.s("What's at stake")).overlineStyle()
                        StakesLine(stakes: st, compact: true)
                    }
                }
                if g.state != .post, let lu = lineup(g) { lineupBlock(lu) }
                // b41 (owner IMG_9187): the chips are the followed team's, so they carry its crest and sit under its side.
                if !featured {
                    let mine = g.competitors.first { $0.id == teamId }
                    TeamStreakChips(leagueKey: g.leagueKey, teamId: teamId, sport: g.sport, max: 3, team: mine,
                                    edge: g.rightSide?.id == teamId ? .trailing : .leading, game: g)
                }
            }
            .padding(16.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 25.5, style: .continuous).fill(DS.night)
                    RoundedRectangle(cornerRadius: 25.5, style: .continuous)
                        .fill(LinearGradient(colors: [left.opacity(0.55), right.opacity(0.55)], startPoint: .topLeading, endPoint: .topTrailing))
                        .mask(LinearGradient(colors: [.black, .black.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay {
                if g.isLive { LiveGlowBorder(left: left, right: right, radius: 25.5, paused: GameText.breakState(g) != nil).id(GameText.breakState(g) != nil) }
                else { RoundedRectangle(cornerRadius: 25.5, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 25.5, style: .continuous))
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityHint(L.s("Opens the game"))
        .task(id: game.id) { await load() }
    }

    // MARK: parts

    private func topLine(_ g: Game) -> some View {
        HStack(spacing: 7.5) {
            if g.isLive {
                LiveCapsule(text: L.s("Live"), size: 10.5)
            } else {
                Text(g.state == .post ? L.s("Full time") : (featured ? L.s("Featured") : L.s("Match day"))).overlineStyle(g.state == .post ? DS.mist : DS.champagne)
            }
            Text(LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "").font(.system(size: TypeScale.snap(12.0), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
            Spacer(minLength: 6)
            if g.state == .pre, let w = weather {
                HStack(spacing: 4.5) {
                    Image(systemName: w.symbol).symbolRenderingMode(.multicolor).font(.system(size: 12.5, weight: .semibold))
                    if let t = w.temp { Text(t).font(.num(14, .bold)).foregroundStyle(DS.pearl) } else { Text(w.text).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.pearl) }
                    if let r = w.rain, r >= 20 { Text("\(r)%").font(.num(12, .semibold)).foregroundStyle(DS.sky) }
                }
                .padding(.horizontal, 9).frame(height: 25.5)
                .background(Capsule().fill(Color.black.opacity(0.25)))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L.s("Weather at kick-off") + ": " + [w.text, w.temp].compactMap { $0 }.joined(separator: ", "))
            }
        }
    }

    private func teams(_ g: Game) -> some View {
        // b41 (owner IMG_9187: "Final" cut by the team names): the score column is top-aligned with the crests and its
        // status line ends above the names' line, so the two never meet.
        HStack(alignment: .top, spacing: 7.5) {
            side(g.leftSide)
            VStack(spacing: 2.5) {
                switch g.state {
                case .pre:
                    Text(GameText.time(g.date)).font(.num(26, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.6)
                    // b37 (owner IMG_9165: "11:24:27" frozen): the countdown shows seconds, so it ticks every second at any
                    // distance from kick-off (was the 30 s shared clock when > 1 h away, chosen once per redraw). Its own
                    // TimelineView around just this Text: the rest of the card never redraws, the system pauses it off
                    // screen / in the background and recomputes from the wall clock on return. Every 5 s when hot / Low Power.
                    TimelineView(.periodic(from: .now, by: Heat.constrained ? 5 : 1)) { ctx in
                        let p = KickoffCard.parts(to: g.date, now: ctx.date)
                        Text(p.days.map { $0 + " " + p.clock } ?? p.clock).font(.num(15, .bold)).monospacedDigit().foregroundStyle(DS.champagne)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                default:
                    let lt = hidden ? ResultTone.plain : GameText.tone(g.leftSide, in: g), rt = hidden ? ResultTone.plain : GameText.tone(g.rightSide, in: g)
                    HStack(spacing: 7.5) {
                        SpoilerScore(text: g.leftSide?.score ?? "0", hidden: hidden, size: 36, tone: lt, animated: true) { store.revealed.insert(g.id) }
                        Text("–").font(.num(24, .medium)).foregroundStyle(DS.slate)
                        SpoilerScore(text: g.rightSide?.score ?? "0", hidden: hidden, size: 36, tone: rt, animated: true) { store.revealed.insert(g.id) }
                    }
                    .fixedSize()
                    if g.isLive { LiveClockPill(game: g, size: 12.5) }
                    else { Text(GameText.status(g)).font(.system(size: TypeScale.snap(12.0), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1).fixedSize() }
                }
            }
            .padding(.top, 1)
            .frame(width: 115.5)
            side(g.rightSide)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Scorers under the live / final score (football), ours first.
    @ViewBuilder
    private func scorers(_ g: Game) -> some View {
        if g.state != .pre, !hidden, let goals = g.goals, !goals.isEmpty {
            // b41 (owner IMG_9188): short surnames, one entry per player, "+N" when long — the rows' shared line.
            let other = g.competitors.first { $0.id != teamId }?.id
            let mine = ScorerLine.text(goals, teamId: teamId), theirs = ScorerLine.text(goals, teamId: other)
            VStack(alignment: .leading, spacing: 3.0) {
                if !mine.isEmpty { Label { Text(mine) } icon: { FootballMark(size: 12.0) }.foregroundStyle(DS.pearl) }
                if !theirs.isEmpty { Label { Text(theirs) } icon: { FootballMark(size: 12.0) }.foregroundStyle(DS.mist) }
            }
            .font(.system(size: TypeScale.snap(12.0), weight: .medium)).lineLimit(2)
        }
    }

    private func side(_ c: Competitor?) -> some View {
        VStack(spacing: 7.5) {
            if let c {
                TeamLogo(url: c.logoURL, size: 54, fallbackText: c.abbreviation)
                    .frame(width: 59.5, height: 59.5)
                    .overlay(alignment: .topTrailing) {
                        if c.id == teamId {
                            Glyph(name: "star_on", size: 10.5).foregroundStyle(DS.mint).padding(3.0).background(Circle().fill(DS.night)).offset(x: 3.5, y: -2)
                        }
                    }
                Text(c.displayShort).font(.system(size: TypeScale.snap(14.0), weight: .bold)).foregroundStyle(DS.pearl)
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private struct LineupInfo { let title: String; let formation: String?; let names: [String] }

    /// Our team's starting XI: confirmed from the match centre or the summary; predicted only when labelled so.
    private func lineup(_ g: Game) -> LineupInfo? {
        guard g.sport == .soccer else { return nil }
        let ours = g.home?.id == teamId
        if let m = mc, let side = ours ? m.home : m.away, side.starters.count >= 11 {
            let names = side.starters.map { p in p.name.split(separator: " ").last.map(String.init) ?? p.name }
            if side.lineupType == "predicted" {
                return g.date.timeIntervalSinceNow < 3 * 3600 ? LineupInfo(title: L.s("Predicted lineup"), formation: side.formation, names: names) : nil
            }
            return LineupInfo(title: L.s("Lineup is out"), formation: side.formation, names: names)
        }
        if let l = store.details[g.id]?.lineups.first(where: { $0.teamId == teamId }), l.starters.count >= 11 {
            let names = l.starters.map { $0.shortName.isEmpty ? $0.name : $0.shortName }
            return LineupInfo(title: L.s("Lineup is out"), formation: l.formation, names: names)
        }
        return nil
    }

    private func lineupBlock(_ lu: LineupInfo) -> some View {
        VStack(alignment: .leading, spacing: 5.5) {
            HStack(spacing: 5.5) {
                Text(lu.title).overlineStyle(DS.mint)
                if let f = lu.formation { Text(f).font(.num(12, .bold)).foregroundStyle(DS.mist) }
            }
            Text(lu.names.joined(separator: " · "))
                .font(.system(size: TypeScale.snap(12.5), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.85))
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: data

    private func load() async {
        let g = self.g
        async let st: Void = store.loadStandings(g.leagueKey)
        // Lineups come about an hour before kick-off: check the game now and every few minutes until it starts.
        if g.sport == .soccer { await MatchCenterStore.shared.load(g) }
        if g.state != .post, g.date.timeIntervalSinceNow < 3 * 3600 { await store.loadDetail(g) }
        await st
        if g.state == .pre {
            let info = mc?.info
            weather = await WeatherService.shared.forecast(g, lat: info?.lat, lon: info?.lon, city: info?.city)
        }
        while !Task.isCancelled, self.g.state == .pre, self.g.date.timeIntervalSinceNow < 3 * 3600, lineup(self.g) == nil {
            try? await Task.sleep(for: .seconds(300 * Heat.factor))
            guard !Task.isCancelled else { return }
            await DataStore.shared.waitForForeground()
            if g.sport == .soccer { await MatchCenterStore.shared.load(self.g) }
            await store.loadDetail(self.g)
        }
    }
}
