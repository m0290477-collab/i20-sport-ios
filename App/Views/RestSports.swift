import SwiftUI

// Rest-gaps (owner, 2026-12-01): the remaining sports' missing surfaces, all from data the feeds
// already carry — hockey shot map / on-ice / injuries / officials, baseball's grouped stats, R/H/E
// line, pitch zone, probables and batting orders, golf's hole-by-hole cards, MMA's judges' cards
// and fight log. Nothing here invents a value: a card exists only when its data arrived.

/// Home / away record splits from the scoreboard's own records (total first, then the splits) —
/// the one part of the summary info the game-info card does not show. Officials, attendance,
/// broadcasts and injuries ride the basketball round's cards (GameInfoCard, Preview injuries).
struct RecordSplitsCard: View {
    let game: Game
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            V2CardHeader(symbol: "chart.bar.fill", tint: Theme.secondary, title: L.s("Record splits"))
            ForEach(game.competitors) { c in
                if let lines = c.recordLines, lines.count > 1 {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text(c.displayShort).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary).frame(width: 52, alignment: .leading)
                        Text(lines.enumerated().map { i, v in i == 0 ? v : (i == 1 ? L.s("Home") + " " + v : L.s("Away") + " " + v) }.joined(separator: " · "))
                            .font(.num(13.5, .medium)).monospacedDigit()
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
    static func hasContent(_ g: Game) -> Bool { g.competitors.contains { ($0.recordLines?.count ?? 0) > 1 } }
}

// MARK: - Hockey

/// Every shot of the game on the rink, from the plays' own coordinates (317 of 332 plays in the
/// audited game carried one). Goals are rings, saves/misses filled dots, blocks hollow.
struct HockeyShotMapCard: View {
    let game: Game
    let plays: [Play]
    let homeColor: Color
    let awayColor: Color
    private var shots: [Play] {
        plays.filter { $0.x != nil && $0.y != nil && ($0.isShot || $0.isScoring) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "scope", tint: Theme.secondary, title: L.s("Shot map"),
                         trailing: L.f("%d shots", shots.count))
            GeometryReader { geo in
                let w = geo.size.width, h = w * 0.44
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.82, green: 0.90, blue: 0.96).opacity(0.10))
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    // centre line + nets
                    Rectangle().fill(Color.red.opacity(0.35)).frame(width: 1.5).frame(maxHeight: .infinity)
                    RoundedRectangle(cornerRadius: 2).strokeBorder(Color.red.opacity(0.5), lineWidth: 1.5)
                        .frame(width: 10, height: h * 0.28).position(x: 7, y: h / 2)
                    RoundedRectangle(cornerRadius: 2).strokeBorder(Color.red.opacity(0.5), lineWidth: 1.5)
                        .frame(width: 10, height: h * 0.28).position(x: w - 7, y: h / 2)
                    ForEach(shots) { p in
                        let isHome = p.teamId == game.home?.id
                        let col = isHome ? homeColor : awayColor
                        let px = (p.x! + 100) / 200 * w
                        let py = (p.y! + 42.5) / 85 * h
                        if p.isScoring {
                            Circle().strokeBorder(col, lineWidth: 2).frame(width: 11, height: 11).position(x: px, y: py)
                        } else {
                            Circle().fill(col.opacity(0.75)).frame(width: 6, height: 6).position(x: px, y: py)
                        }
                    }
                }
                .frame(height: h)
            }
            .aspectRatio(1 / 0.44, contentMode: .fit)
            HStack(spacing: 14) {
                legend(game.away, awayColor); legend(game.home, homeColor)
                Spacer(minLength: 0)
                Text(L.s("Ring = goal")).font(.rounded(11.5, .medium)).foregroundStyle(Theme.tertiary)
            }
            .font(.rounded(12.5, .semibold))
        }
        .card()
    }
    private func legend(_ c: Competitor?, _ col: Color) -> some View {
        HStack(spacing: 5.5) {
            Circle().fill(col).frame(width: 8, height: 8)
            Text(c?.abbreviation ?? "").foregroundStyle(Theme.secondary)
            Text("\(shots.filter { $0.teamId == c?.id }.count)").monospacedDigit()
        }
    }
    static func hasShots(_ plays: [Play]) -> Bool { plays.contains { $0.x != nil && ($0.isShot || $0.isScoring) } }
}

/// Who is on the ice right now, per team (live summaries carry the onIce groups).
struct HockeyOnIceCard: View {
    let game: Game
    let onIce: [String: [String]]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                OnCourtDot(size: 8)
                Text(L.s("On the ice")).font(.rounded(15.5, .bold))
            }
            ForEach(game.competitors) { c in
                if let names = onIce[c.id], !names.isEmpty {
                    HStack(alignment: .top, spacing: 9) {
                        Text(c.abbreviation).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).frame(width: 40, alignment: .leading)
                        Text(names.joined(separator: ", ")).font(.rounded(14, .medium)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Shots per period per team, counted from the play feed itself.
struct ShotsByPeriodCard: View {
    let game: Game
    let plays: [Play]
    private var periods: [Int] { Array(Set(plays.compactMap(\.period))).sorted() }
    private func count(_ teamId: String?, _ period: Int) -> Int {
        plays.filter { $0.teamId == teamId && $0.period == period && ($0.isShot || $0.isScoring) }.count
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            V2CardHeader(symbol: "chart.bar.fill", tint: Theme.secondary, title: L.s("Shots by period"))
            let ps = periods.filter { $0 <= 3 }
            if !ps.isEmpty {
                HStack(spacing: 0) {
                    Text("").frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(ps, id: \.self) { p in Text("\(p)").frame(width: 36, alignment: .trailing) }
                    Text(L.s("T")).frame(width: 40, alignment: .trailing)
                }
                .font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                ForEach([game.away, game.home].compactMap { $0 }) { c in
                    HStack(spacing: 0) {
                        Text(c.abbreviation).font(.rounded(14.5, .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(ps, id: \.self) { p in Text("\(count(c.id, p))").frame(width: 36, alignment: .trailing) }
                        Text("\(ps.reduce(0) { $0 + count(c.id, $1) })").fontWeight(.bold).frame(width: 40, alignment: .trailing)
                    }
                    .font(.num(14.5, .regular)).monospacedDigit()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - Baseball

/// The R/H/E line: runs per inning plus each inning's hits and errors, totals on the right —
/// from the competitors' own counters and linescore entries.
struct BaseballLineCard: View {
    let game: Game
    var body: some View {
        let n = game.competitors.map(\.linescores.count).max() ?? 0
        VStack(spacing: 5.5) {
            let col: CGFloat = n > 9 ? 24 : 30
            HStack(spacing: 0) {
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(0..<n, id: \.self) { i in Text("\(i + 1)").frame(width: col, alignment: .trailing) }
                Text("R").frame(width: col + 4, alignment: .trailing)
                Text("H").frame(width: col, alignment: .trailing)
                Text("E").frame(width: col, alignment: .trailing)
            }
            .font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            ForEach([game.away, game.home].compactMap { $0 }) { c in
                HStack(spacing: 0) {
                    Text(c.abbreviation).font(.rounded(15, .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(0..<n, id: \.self) { i in Text(c.linescores[safe: i] ?? "").frame(width: col, alignment: .trailing) }
                    Text(c.score ?? "").fontWeight(.bold).frame(width: col + 4, alignment: .trailing)
                    Text(c.hits.map(String.init) ?? "").frame(width: col, alignment: .trailing)
                    Text(c.errors.map(String.init) ?? "").frame(width: col, alignment: .trailing)
                }
                .font(.num(15, .regular)).monospacedDigit()
                if let lh = c.lineHits, let le = c.lineErrors, lh.count == n {
                    HStack(spacing: 0) {
                        Text(L.s("Hits")).font(.rounded(11.5, .medium)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(0..<n, id: \.self) { i in Text("\(lh[safe: i] ?? 0)").frame(width: col, alignment: .trailing) }
                        Text("").frame(width: col + 4 + col + col)
                    }
                    .font(.num(12, .regular)).foregroundStyle(Theme.secondary).monospacedDigit()
                    HStack(spacing: 0) {
                        Text(L.s("Errors")).font(.rounded(11.5, .medium)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(0..<n, id: \.self) { i in Text("\(le[safe: i] ?? 0)").frame(width: col, alignment: .trailing) }
                        Text("").frame(width: col + 4 + col + col)
                    }
                    .font(.num(12, .regular)).foregroundStyle(Theme.secondary).monospacedDigit()
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

/// Every pitch of the game in the strike zone (the feed's own pitch coordinates; the zone box is
/// where this feed's called strikes actually land). Colour: strike / foul, ball, in play.
struct PitchZoneCard: View {
    let plays: [Play]
    private var pitches: [Play] { plays.filter { $0.x != nil && $0.y != nil && $0.pitch != nil } }
    private func tone(_ p: Play) -> Color {
        let t = p.text.lowercased()
        if t.contains("in play") || p.isScoring { return Theme.gold }
        if t.contains("strike") || t.contains("foul") { return Theme.brand }
        return Color.white.opacity(0.45)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "scope", tint: Theme.secondary, title: L.s("Pitch location"),
                         trailing: L.f("%d pitches", pitches.count))
            GeometryReader { geo in
                let w = min(geo.size.width, 240), h = w * 1.12
                // Feed space: x 0...250, y 0...300 (plate at the bottom). Zone from the strike cloud.
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.05))
                    let zx: (Double) -> CGFloat = { CGFloat(($0 - 40) / 170) * w }
                    let zy: (Double) -> CGFloat = { CGFloat(1 - ($0 - 90) / 210) * h }
                    RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                        .frame(width: zx(147) - zx(80), height: zy(140) - zy(215))
                        .position(x: (zx(80) + zx(147)) / 2, y: (zy(215) + zy(140)) / 2)
                    // home plate
                    Path { path in
                        let cx = zx(113.5), by = zy(96)
                        path.move(to: CGPoint(x: cx - 16, y: by - 8)); path.addLine(to: CGPoint(x: cx + 16, y: by - 8))
                        path.addLine(to: CGPoint(x: cx + 16, y: by)); path.addLine(to: CGPoint(x: cx, y: by + 9))
                        path.addLine(to: CGPoint(x: cx - 16, y: by)); path.closeSubpath()
                    }.stroke(Color.white.opacity(0.4), lineWidth: 1.2)
                    ForEach(pitches) { p in
                        Circle().fill(tone(p).opacity(0.8)).frame(width: 5.5, height: 5.5)
                            .position(x: zx(p.x!), y: zy(p.y!))
                    }
                }
                .frame(width: w, height: h)
                .frame(maxWidth: .infinity)
            }
            .frame(height: 240 * 1.12)
            HStack(spacing: 14) {
                dot(Theme.brand, L.s("Strike / foul")); dot(Color.white.opacity(0.45), L.s("Ball")); dot(Theme.gold, L.s("In play"))
            }
            .font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary)
        }
        .card()
    }
    private func dot(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) { Circle().fill(c).frame(width: 7, height: 7); Text(t) }
    }
    static func hasPitches(_ plays: [Play]) -> Bool { plays.contains { $0.pitch != nil && $0.x != nil } }
}

/// Team stats in the feed's own groups (Batting / Pitching / Fielding) with the usual paired bars.
struct TeamStatGroupsCard: View {
    let groups: [TeamStatGroup]
    let game: Game
    let awayColor: Color
    let homeColor: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(groups) { g in
                VStack(spacing: 12.5) {
                    Text(g.title).cardTitle()
                    ForEach(g.stats) { s in StatBar(stat: s, awayColor: awayColor, homeColor: homeColor, flip: game.homeFirst) }
                }
            }
        }
        .card()
    }
}

/// Probable starting pitchers, pre-game, with the season line the feed prints.
struct ProbablesCard: View {
    let game: Game
    let probables: [ProbablePitcher]
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "baseball.fill", tint: Theme.secondary, title: L.s("Probable pitchers"))
            ForEach(game.competitors) { c in
                if let p = probables.first(where: { $0.teamId == c.id }) {
                    HStack(spacing: 10.5) {
                        BoxHeadshot(url: p.headshotURL, jersey: nil, color: Color(hex: TeamColor.usable(c.colorHex, c.altColorHex)))
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(p.name).font(.rounded(15.5, .semibold))
                            Text(c.displayShort).font(.rounded(12.5, .medium)).foregroundStyle(Theme.tertiary)
                        }
                        Spacer(minLength: 6)
                        if let line = p.line { Text(line).font(.num(13, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.trailing) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// The batting order (Lineups tab for baseball): nine starters in order with positions, then the bench.
struct BattingOrderView: View {
    let game: Game
    let orders: [BattingOrder]
    @State private var teamId: String = ""
    var body: some View {
        VStack(spacing: 10.5) {
            Segmented(items: [game.leftSide, game.rightSide].compactMap { $0?.id }, selection: $teamId) { id in
                game.competitors.first { $0.id == id }?.shortName ?? ""
            }
            if let o = orders.first(where: { $0.teamId == teamId }) {
                VStack(alignment: .leading, spacing: 7.5) {
                    ForEach(Array(o.starters.enumerated()), id: \.offset) { i, p in
                        HStack(spacing: 10.5) {
                            Text("\(i + 1)").font(.num(14, .bold)).foregroundStyle(Theme.tertiary).frame(width: 18)
                            BoxHeadshot(url: p.headshotURL, jersey: p.jersey, color: Color(hex: TeamColor.usable(game.competitors.first { $0.id == teamId }?.colorHex, nil)))
                            Text(p.name).font(.rounded(15.5, .medium))
                            Spacer(minLength: 6)
                            Text(p.position).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary)
                        }
                    }
                    if !o.bench.isEmpty {
                        Text(L.s("Bench")).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary).padding(.top, 5)
                        ForEach(o.bench) { p in
                            HStack(spacing: 10.5) {
                                Text("").frame(width: 18)
                                BoxHeadshot(url: p.headshotURL, jersey: p.jersey, color: Color(hex: TeamColor.usable(game.competitors.first { $0.id == teamId }?.colorHex, nil)))
                                Text(p.name).font(.rounded(15, .regular)).foregroundStyle(.white.opacity(0.85))
                                Spacer(minLength: 6)
                                Text(p.position).font(.rounded(12.5, .semibold)).foregroundStyle(Theme.tertiary)
                            }
                        }
                    }
                }
                .card()
            } else {
                EmptyCard(title: L.s("No lineups yet")).card()
            }
        }
        .onAppear { if teamId.isEmpty { teamId = game.leftSide?.id ?? "" } }
    }
}

/// The live diamond with names: batter, pitcher, on deck, in the hole (from the summary / MLB feed).
struct LiveSituationCard: View {
    let situation: LiveSituation
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            V2CardHeader(symbol: "diamond.fill", tint: Theme.secondary, title: L.s("At the plate"))
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(spacing: 9) {
                    Text(r.0).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary).frame(width: 74, alignment: .leading)
                    Text(r.1).font(.rounded(15, .semibold))
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
    private var rows: [(String, String)] {
        [(L.s("Batter"), situation.batter), (L.s("Pitcher"), situation.pitcher),
         (L.s("On deck"), situation.onDeck), (L.s("In the hole"), situation.inHole)].compactMap { t in t.1.map { (t.0, $0) } }
    }
}

// MARK: - Golf

/// Golf scoring helpers: positions with real ties, and the counters a round card gives.
enum GolfMath {
    /// Position label for the competitor at sorted index `i` among `sorted` (by the feed's order):
    /// equal total scores share the position with a "T".
    static func position(_ sorted: [Competitor], _ i: Int) -> String {
        guard sorted.indices.contains(i) else { return "" }
        let mine = scoreValue(sorted[i])
        var first = i
        while first > 0, scoreValue(sorted[first - 1]) == mine { first -= 1 }
        var last = i
        while last + 1 < sorted.count, scoreValue(sorted[last + 1]) == mine { last += 1 }
        return first == last ? "\(first + 1)" : "T\(first + 1)"
    }
    static func scoreValue(_ c: Competitor) -> Int {
        let s = (c.score ?? "").trimmingCharacters(in: .whitespaces)
        if s == "E" { return 0 }
        return Int(s) ?? Int.max
    }
    /// Birdies / bogeys / eagles in one round card, from each hole's own score type.
    static func counters(_ r: GolfRound) -> (eagles: Int, birdies: Int, pars: Int, bogeys: Int, worse: Int) {
        var e = 0, b = 0, p = 0, bo = 0, w = 0
        for h in r.holes {
            switch Int(h.scoreType) ?? 0 {
            case ..<(-1): e += 1
            case -1: b += 1
            case 0: p += 1
            case 1: bo += 1
            default: w += 1
            }
        }
        return (e, b, p, bo, w)
    }
    static func holeColor(_ scoreType: String) -> Color {
        switch Int(scoreType) ?? 0 {
        case ..<(-1): return Theme.gold
        case -1: return DS.mint
        case 1: return Color.orange.opacity(0.85)
        case 2...: return Theme.live
        default: return Color.white.opacity(0.16)
        }
    }
}

/// The golf leaderboard: real tied positions, the winner marked, rounds as strokes + to-par,
/// "Thru" for a round in progress, and a tap-through to the hole-by-hole card where one exists.
struct GolfLeaderboard: View {
    let game: Game
    let hidden: Bool
    @State private var openId: String? = nil
    private var sorted: [Competitor] { game.competitors.sorted { ($0.order ?? Int.max) < ($1.order ?? Int.max) } }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(sorted.enumerated()), id: \.offset) { i, c in
                let isWinner = game.state == .post && (c.order ?? Int.max) == 1
                VStack(spacing: 0) {
                    Button {
                        withAnimation(Theme.ease) { openId = openId == c.id ? nil : c.id }
                    } label: {
                        HStack(spacing: 9) {
                            Text(hidden ? "•" : GolfMath.position(sorted, i)).font(.rounded(14.5, .bold)).frame(width: 30, alignment: .leading).foregroundStyle(Theme.secondary)
                            TeamLogo(url: c.headshotURL ?? c.logoURL, size: 23.5, fallbackText: c.abbreviation)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.displayName).font(.subheadline.weight(isWinner ? .bold : .regular))
                                if let thru = thruText(c) { Text(thru).font(.rounded(11.5, .medium)).foregroundStyle(Theme.tertiary) }
                            }
                            Spacer(minLength: 6)
                            if !hidden {
                                if let rounds = c.rounds, !rounds.isEmpty {
                                    HStack(spacing: 7) {
                                        ForEach(rounds) { r in
                                            VStack(spacing: 0) {
                                                Text(r.strokes.map(String.init) ?? "–").font(.num(14, .semibold)).monospacedDigit()
                                                Text(r.toPar).font(.num(10.5, .medium)).foregroundStyle(Theme.tertiary).monospacedDigit()
                                            }
                                        }
                                    }
                                } else if !c.linescores.isEmpty {
                                    Text(c.linescores.joined(separator: "  ")).font(.num(13.5, .medium)).monospacedDigit().foregroundStyle(Theme.secondary)
                                }
                                Text(c.score ?? "").font(.num(16.5, .heavy)).monospacedDigit().frame(width: 40, alignment: .trailing)
                            }
                            if isWinner, !hidden { Image(systemName: "trophy.fill").foregroundStyle(Theme.gold).font(.rounded(12, .regular)) }
                        }
                        .padding(.vertical, 7.5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if openId == c.id, let rounds = c.rounds {
                        GolfRoundsView(rounds: rounds)
                            .padding(.bottom, 9)
                    }
                }
                Divider().overlay(Theme.hairline)
            }
        }
        .card()
    }
    /// "Thru 14 · R3" while a round is being played (PGA / Champions cards only).
    private func thruText(_ c: Competitor) -> String? {
        guard game.state == .live, let r = c.rounds?.last, !r.holes.isEmpty, r.holes.count < 18 else { return nil }
        return L.f("Thru %d", r.holes.count) + " · " + L.f("Round %d", r.number)
    }
}

/// One player's rounds: counters per round and the 18-hole card, coloured by each hole's score type.
struct GolfRoundsView: View {
    let rounds: [GolfRound]
    @State private var roundIdx: Int = 0
    var body: some View {
        let idx = min(roundIdx, max(0, rounds.count - 1))
        let r = rounds[safe: idx]
        VStack(alignment: .leading, spacing: 9) {
            if rounds.count > 1 {
                Segmented(items: rounds.map(\.number), selection: Binding(get: { rounds[safe: idx]?.number ?? 1 }, set: { n in roundIdx = rounds.firstIndex { $0.number == n } ?? 0 })) { n in L.f("Round %d", n) }
            }
            if let r {
                let k = GolfMath.counters(r)
                HStack(spacing: 12) {
                    if k.eagles > 0 { tag(L.s("Eagles"), k.eagles, Theme.gold) }
                    if k.birdies > 0 { tag(L.s("Birdies"), k.birdies, DS.mint) }
                    if k.bogeys > 0 { tag(L.s("Bogeys"), k.bogeys, Color.orange.opacity(0.85)) }
                    if k.worse > 0 { tag(L.s("Double+"), k.worse, Theme.live) }
                    Spacer(minLength: 0)
                    if let s = r.strokes { Text(L.f("%d strokes", s) + " · " + r.toPar).font(.num(13, .bold)).monospacedDigit().foregroundStyle(Theme.secondary) }
                }
                if r.holes.isEmpty {
                    Text(L.s("Hole-by-hole is not in this tour's feed.")).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
                } else {
                    holeRow(r.holes.filter { $0.hole <= 9 })
                    holeRow(r.holes.filter { $0.hole > 9 })
                }
            }
        }
    }
    private func tag(_ t: String, _ n: Int, _ c: Color) -> some View {
        HStack(spacing: 4.5) { Circle().fill(c).frame(width: 7, height: 7); Text("\(t) \(n)").font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary) }
    }
    private func holeRow(_ holes: [GolfHole]) -> some View {
        HStack(spacing: 2.5) {
            ForEach(holes) { h in
                VStack(spacing: 2) {
                    Text("\(h.hole)").font(.num(9.5, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(h.strokes.map(String.init) ?? "–").font(.num(12.5, .bold)).monospacedDigit()
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(GolfMath.holeColor(h.scoreType).opacity(0.25)))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(GolfMath.holeColor(h.scoreType), lineWidth: 1))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - MMA

/// The judges' cards, labelled: per fighter, one row per judge with the round scores and the total.
/// (The flat linescores the feed sends are these totals — "89.0" bare meant nothing.)
struct JudgesCard: View {
    let game: Game
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "list.clipboard.fill", tint: Theme.secondary, title: L.s("Judges' scorecards"))
            ForEach(game.competitors) { c in
                if let cards = c.judgeCards, !cards.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(c.displayName).font(.rounded(14.5, .bold))
                        ForEach(Array(cards.enumerated()), id: \.offset) { j, rounds in
                            HStack(spacing: 7.5) {
                                Text(L.f("Judge %d", j + 1)).font(.rounded(12.5, .semibold)).foregroundStyle(Theme.tertiary).frame(width: 56, alignment: .leading)
                                Text(rounds.map(String.init).joined(separator: " · ")).font(.num(13.5, .medium)).monospacedDigit().foregroundStyle(Theme.secondary)
                                Spacer(minLength: 6)
                                if let t = c.judgeTotals?[safe: j] { Text("\(t)").font(.num(15, .heavy)).monospacedDigit() }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
    static func hasCards(_ g: Game) -> Bool { g.competitors.contains { ($0.judgeCards?.isEmpty == false) } }
}

/// The fight log the feed itself keeps: knockdowns, takedowns, submission attempts, reversals —
/// counted, in the order they were logged. No athlete or clock: the feed has none for these.
struct FightLogCard: View {
    let log: [String]
    var body: some View {
        let counts: [(String, Int)] = {
            var order: [String] = [], map: [String: Int] = [:]
            for t in log { if map[t] == nil { order.append(t) }; map[t, default: 0] += 1 }
            return order.map { (L.s($0), map[$0] ?? 0) }
        }()
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "bolt.fill", tint: Theme.live, title: L.s("Fight log"))
            HStack(spacing: 16.5) {
                ForEach(Array(counts.enumerated()), id: \.offset) { _, x in
                    VStack(spacing: 1) {
                        Text("\(x.1)").font(.num(19, .heavy)).monospacedDigit()
                        Text(x.0).font(.rounded(11.5, .semibold)).foregroundStyle(Theme.tertiary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - Official-feed extras (Category B: NHL gamecenter / MLB live feed, via OfficialExtras)

/// Loads the NHL extras for an NHL game and renders what arrived: three stars, goalie decisions
/// with strength splits, goal replays, the shift chart (ice time per player) and the recap.
struct NHLExtrasSection: View {
    let game: Game
    @State private var extras: NHLExtras? = nil
    @State private var tried = false
    var body: some View {
        Group {
            if let x = extras {
                VStack(spacing: 12.5) {
                    if !x.stars.isEmpty {
                        VStack(alignment: .leading, spacing: 9) {
                            V2CardHeader(symbol: "star.fill", tint: Theme.gold, title: L.s("Three stars"))
                            ForEach(Array(x.stars.enumerated()), id: \.offset) { i, s in
                                HStack(spacing: 9) {
                                    Text("\(i + 1)").font(.num(15, .heavy)).foregroundStyle(Theme.gold).frame(width: 16)
                                    BoxHeadshot(url: s.headshot, jersey: nil, color: Color.white.opacity(0.15))
                                    Text(s.name).font(.rounded(15, .semibold))
                                    Spacer(minLength: 6)
                                    Text(s.meta).font(.rounded(12.5, .medium)).foregroundStyle(Theme.tertiary)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                    if !x.goalies.isEmpty {
                        VStack(alignment: .leading, spacing: 9) {
                            V2CardHeader(symbol: "shield.fill", tint: Theme.secondary, title: L.s("Goaltenders"))
                            ForEach(x.goalies) { g in
                                VStack(alignment: .leading, spacing: 1.5) {
                                    HStack(spacing: 7) {
                                        Text(g.name).font(.rounded(15, .semibold))
                                        if !g.decision.isEmpty {
                                            Text(g.decision).font(.rounded(11.5, .heavy)).foregroundStyle(.black)
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Capsule().fill(g.decision == "W" ? DS.mint : Theme.live))
                                        }
                                        Spacer(minLength: 6)
                                        Text(g.line).font(.num(12.5, .medium)).foregroundStyle(Theme.secondary)
                                    }
                                    Text(g.splits).font(.num(11.5, .regular)).foregroundStyle(Theme.tertiary)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                    if !x.clips.isEmpty || x.recapURL != nil {
                        VStack(alignment: .leading, spacing: 9) {
                            V2CardHeader(symbol: "play.rectangle.fill", tint: Theme.secondary, title: L.s("Goal replays"))
                            ForEach(x.clips) { c in
                                Link(destination: c.url) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "play.circle.fill").foregroundStyle(Theme.brand)
                                        Text(c.label).font(.rounded(14.5, .medium)).foregroundStyle(.white)
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                            if let r = x.recapURL {
                                Link(destination: r) {
                                    HStack(spacing: 8) {
                                        Image(systemName: "film.fill").foregroundStyle(Theme.gold)
                                        Text(L.s("3-minute recap")).font(.rounded(14.5, .semibold)).foregroundStyle(.white)
                                        Spacer(minLength: 0)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                    if !x.shifts.isEmpty { ShiftChartCard(lines: x.shifts) }
                }
            }
        }
        .task {
            if !tried { tried = true; extras = await OfficialExtras.nhlGame(game) }
        }
    }
}

/// Ice time per player from the shift chart: one bar per skater, length = time on ice,
/// ticks = the shifts themselves on the game clock.
struct ShiftChartCard: View {
    let lines: [NHLShiftLine]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "chart.bar.xaxis", tint: Theme.secondary, title: L.s("Ice time"))
            ForEach(lines.prefix(24)) { l in
                HStack(spacing: 8) {
                    Text(l.name).font(.rounded(12.5, .medium)).lineLimit(1).frame(width: 118, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2.5).fill(Color.white.opacity(0.07))
                            ForEach(Array(l.segments.enumerated()), id: \.offset) { _, seg in
                                let total: Double = 3900
                                RoundedRectangle(cornerRadius: 1.5).fill(DS.sky.opacity(0.75))
                                    .frame(width: max(2, (seg.1 - seg.0) / total * geo.size.width))
                                    .offset(x: seg.0 / total * geo.size.width)
                            }
                        }
                    }
                    .frame(height: 11)
                    Text("\(l.toi / 60):\(String(format: "%02d", l.toi % 60))").font(.num(11.5, .semibold)).monospacedDigit().foregroundStyle(Theme.secondary).frame(width: 34, alignment: .trailing)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Loads the MLB extras for an MLB game: decisions, weather, Statcast lines, the defensive
/// alignment and the official box notes.
struct MLBExtrasSection: View {
    let game: Game
    @State private var extras: MLBExtras? = nil
    @State private var tried = false
    var body: some View {
        Group {
            if let x = extras {
                VStack(spacing: 12.5) {
                    if !x.decisions.isEmpty || x.weather != nil || !x.statcast.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            V2CardHeader(symbol: "baseball.fill", tint: Theme.secondary, title: L.s("From the official feed"))
                            ForEach(Array(x.decisions.enumerated()), id: \.offset) { _, d in
                                Text(d).font(.rounded(14.5, .semibold))
                            }
                            if let w = x.weather { Text(w).font(.rounded(13.5, .medium)).foregroundStyle(Theme.secondary) }
                            ForEach(Array(x.statcast.enumerated()), id: \.offset) { _, s in
                                Text(s).font(.num(13.5, .medium)).foregroundStyle(Theme.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                    if !x.defense.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            V2CardHeader(symbol: "diamond.fill", tint: Theme.secondary, title: L.s("Defense"))
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 7.5) {
                                ForEach(Array(x.defense.enumerated()), id: \.offset) { _, d in
                                    VStack(spacing: 1) {
                                        Text(d.0).font(.rounded(11, .heavy)).foregroundStyle(Theme.tertiary)
                                        Text(d.1).font(.rounded(13, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.05)))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                    if !x.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 7.5) {
                            V2CardHeader(symbol: "note.text", tint: Theme.secondary, title: L.s("Game notes"))
                            ForEach(Array(x.notes.enumerated()), id: \.offset) { _, n in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(n.0).font(.rounded(12.5, .bold)).foregroundStyle(Theme.tertiary).frame(width: 104, alignment: .leading)
                                    Text(n.1).font(.rounded(13, .regular)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                }
            }
        }
        .task {
            if !tried { tried = true; extras = await OfficialExtras.mlbGame(game) }
        }
    }
}
