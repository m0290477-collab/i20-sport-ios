import SwiftUI
import UIKit

// v2 game page cards (mockups 09–16). Charts are Canvas drawings (one pass per data change, no per-mark views).

struct V2CardHeader: View {
    let symbol: String
    let tint: Color
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.opacity(0.2)).frame(width: 28.5, height: 28.5)
                .overlay(I20Icon(symbol, size: 12.5, weight: .bold).foregroundStyle(tint))
            Text(title).font(.rounded(20, .heavy)).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 6)
            // b42 (owner IMG_9193b: trailing text cut with "…"): up to two lines, never truncated mid-phrase.
            if let trailing { Text(trailing).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(2).minimumScaleFactor(0.8)
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

private func num(_ s: String) -> Double {
    let t = s.split(separator: " ").first.map(String.init) ?? s
    return Double(t.replacingOccurrences(of: "%", with: "")) ?? 0
}

// MARK: - Match stats (possession, xG tiles, big chances, top stats bars)

struct MatchStatsCard: View {
    let game: Game
    let mc: MatchCenterData
    let homeColor: Color
    let awayColor: Color
    /// Soccer gaps #2: the selected period's top stats (nil = the full-match set).
    var topStats: [MCStat]? = nil
    var body: some View {
        let stats = topStats ?? mc.topStats
        let poss = stats.first { $0.key.lowercased().contains("possesion") || $0.key.lowercased().contains("possession") }
        let xg = stats.first { $0.key == "expected_goals" }
        let big = stats.first { $0.key == "big_chance" }
        let bigMissed = stats.first { $0.key == "big_chance_missed_title" }
        VStack(alignment: .leading, spacing: 12.5) {
            V2CardHeader(symbol: "chart.bar.fill", tint: Color(red: 0.3, green: 0.55, blue: 1.0), title: L.s("Match stats"))
            if let p = poss {
                let h = num(p.home), a = num(p.away), t = max(h + a, 1)
                VStack(spacing: 7.5) {
                    HStack {
                        Text("\(Int(h))%").font(.num(19, .heavy)).monospacedDigit()
                        Spacer(); Text(L.s("Possession")).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary); Spacer()
                        Text("\(Int(a))%").font(.num(19, .heavy)).monospacedDigit()
                    }
                    GeometryReader { g in
                        HStack(spacing: 3.0) {
                            Capsule().fill(LinearGradient(colors: [homeColor, homeColor.opacity(0.8)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: min(g.size.width - 11, max(8, (g.size.width - 3) * h / t)))
                            Capsule().fill(awayColor)
                        }
                    }
                    .frame(height: 16.5)
                }
            }
            if xg != nil || big != nil {
                HStack(spacing: 7.5) {
                    if let x = xg {
                        tile(L.s("xG"), x.home, game.home?.shortName ?? "", highlight: nil)
                        tile(L.s("xG"), x.away, game.away?.shortName ?? "", highlight: awayColor)
                    }
                    if let b = big {
                        tile(L.s("Big chances"), "\(b.home) · \(b.away)", bigMissed.map { L.f("%@ missed", $0.home + "–" + $0.away) } ?? "", highlight: nil)
                    }
                }
            }
            ForEach(stats.filter { $0.key != poss?.key && $0.key != "expected_goals" }) { s in
                StatBar(stat: TeamStat(key: s.key, label: L.s(s.title), away: s.away, home: s.home, awayValue: num(s.away), homeValue: num(s.home)),
                        awayColor: awayColor, homeColor: homeColor, flip: true)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    private func tile(_ title: String, _ value: String, _ sub: String, highlight: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
            Text(value).font(.num(26, .heavy)).monospacedDigit().foregroundStyle(highlight ?? .white).lineLimit(1).minimumScaleFactor(0.6)
            Text(sub).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10.5)
        .background(RoundedRectangle(cornerRadius: 14.5, style: .continuous).fill((highlight ?? Color.white).opacity(highlight == nil ? 0.06 : 0.16)))
    }
}

/// Every stat group the match centre sends (shots, passes, defence, duels, discipline).
struct StatGroupsCard: View {
    let groups: [MCStatGroup]
    let homeColor: Color
    let awayColor: Color
    @State private var open: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "list.bullet.rectangle", tint: Theme.secondary, title: L.s("All stats"))
            ForEach(groups) { g in
                Button { withAnimation(Theme.ease) { open = open == g.key ? nil : g.key } } label: {
                    HStack {
                        Text(L.s(g.title)).font(.rounded(16, .bold))
                        Spacer()
                        I20Icon(open == g.key ? "chevron.up" : "chevron.down", size: 10.5, weight: .bold).foregroundStyle(Theme.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open == g.key {
                    ForEach(g.rows) { s in
                        StatBar(stat: TeamStat(key: s.key, label: L.s(s.title), away: s.away, home: s.home, awayValue: num(s.away), homeValue: num(s.home)),
                                awayColor: awayColor, homeColor: homeColor, flip: true)
                    }
                }
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

/// Soccer gaps #1: every player's full match stat sheet (groups as the data sends them), one team at a
/// time; a row expands in place. Players without a sheet (unused subs on some feeds) are left out.
struct PlayerStatsCard: View {
    let game: Game
    let mc: MatchCenterData
    let homeColor: Color
    let awayColor: Color
    @State private var showHome = true
    @State private var open: String?
    var body: some View {
        let side = showHome ? mc.home : mc.away
        let color = showHome ? homeColor : awayColor
        let players = ((side?.starters ?? []) + (side?.subs ?? [])).filter { !(mc.playerStats[$0.id] ?? []).isEmpty }
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "person.text.rectangle", tint: DS.mint, title: L.s("Player stats"))
            Segmented(items: game.homeFirst ? [true, false] : [false, true], selection: $showHome) { isHome in
                isHome ? (game.home?.abbreviation ?? "") : (game.away?.abbreviation ?? "")
            }
            ForEach(players) { p in
                Button { withAnimation(Theme.ease) { open = open == p.id ? nil : p.id } } label: {
                    HStack(spacing: 9) {
                        PlayerFaceAsync(name: p.name, number: p.number, color: color, size: 30.5, photoId: p.id)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).font(.rounded(15, .bold)).lineLimit(1)
                            if let pos = p.pos { Text(PositionName.text(pos)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                        }
                        Spacer(minLength: 6)
                        if let r = p.rating { RatingBadge(rating: r, star: p.name == mc.potmName).scaleEffect(1.3) }
                        I20Icon(open == p.id ? "chevron.up" : "chevron.down", size: 10.5, weight: .bold).foregroundStyle(Theme.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open == p.id, let groups = mc.playerStats[p.id] {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 5.5) {
                            Text(L.s(g.title)).font(.rounded(12, .heavy)).foregroundStyle(Theme.tertiary).textCase(.uppercase)
                            ForEach(g.rows) { r in
                                HStack(spacing: 9) {
                                    Text(L.s(r.label)).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                                    Spacer(minLength: 6)
                                    Text(r.value).font(.num(14.5, .bold)).monospacedDigit().lineLimit(1)
                                }
                            }
                        }
                        .padding(.leading, 39.5)
                    }
                }
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

/// Soccer gaps #4: attacking thirds — where each side's attacks went (left / centre / right), for the
/// period the Stats tab has selected. Proportional bar + the three percentages.
struct AttackZonesCard: View {
    let game: Game
    let zones: MCAttackZones
    let period: Int
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 12.5) {
            V2CardHeader(symbol: "arrow.left.and.right", tint: Color(red: 1, green: 0.62, blue: 0.2), title: L.s("Attacking zones"))
            if let z = zones.home { row(game.home?.shortName ?? "", values: pick(z), color: homeColor) }
            if let z = zones.away { row(game.away?.shortName ?? "", values: pick(z), color: awayColor) }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
    private func pick(_ z: MCZoneLine) -> [Int] { period == 1 ? z.fh : period == 2 ? z.sh : z.all }
    @ViewBuilder private func row(_ name: String, values: [Int], color: Color) -> some View {
        if values.count == 3 {
            VStack(alignment: .leading, spacing: 5.5) {
                HStack {
                    Text(name).font(.rounded(15, .bold)).lineLimit(1)
                    Spacer()
                    Text(L.f("Left %d%% · Centre %d%% · Right %d%%", values[0], values[1], values[2]))
                        .font(.rounded(12.5, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                GeometryReader { g in
                    let total = Double(max(values.reduce(0, +), 1))
                    HStack(spacing: 3.0) {
                        Capsule().fill(color).frame(width: max(8, (g.size.width - 6) * Double(values[0]) / total))
                        Capsule().fill(color.opacity(0.55)).frame(width: max(8, (g.size.width - 6) * Double(values[1]) / total))
                        Capsule().fill(color.opacity(0.8))
                    }
                }
                .frame(height: 13.5)
            }
        }
    }
}

/// Soccer gaps #11: ready-made stat facts about this match, each with its side's crest when it belongs to one.
/// Build 42 (owner IMG_9205 "too big / long"): grouped under each team's crest in two columns (header order), smaller
/// text, at most 3 per team then "More"; neutral facts under them. After full time they are labelled "Before the
/// match" (the feed's facts are pre-match facts).
struct InsightsCard: View {
    let game: Game
    let insights: [MCInsight]
    @State private var expanded = false

    var body: some View {
        let leftHome = game.homeFirst
        let left = insights.filter { $0.home == leftHome }, right = insights.filter { $0.home == !leftHome }
        let neutral = insights.filter { $0.home == nil }
        let cap = expanded ? Int.max : 3
        let more = max(0, left.count - 3) + max(0, right.count - 3) + max(0, neutral.count - 2)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                V2CardHeader(symbol: "lightbulb.fill", tint: Theme.gold, title: L.s("Insights"))
            }
            if game.state != .pre {
                Text(L.s("Before the match")).font(.system(size: TypeScale.snap(11.5), weight: .semibold)).foregroundStyle(DS.slate)
            }
            if !left.isEmpty || !right.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    column(game.leftSide, Array(left.prefix(cap)))
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    column(game.rightSide, Array(right.prefix(cap)))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(neutral.prefix(expanded ? Int.max : 2).enumerated()), id: \.offset) { _, x in
                HStack(alignment: .top, spacing: 7) {
                    Circle().fill(Theme.gold.opacity(0.7)).frame(width: 5, height: 5).padding(.top, 5.5)
                    Text(x.text).font(.system(size: TypeScale.snap(12.5), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if more > 0, !expanded {
                ShowAllButton(more: more) { expanded = true }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    private func column(_ team: Competitor?, _ xs: [MCInsight]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let team { TeamLogo(url: team.logoURL, size: 16, fallbackText: team.abbreviation) }
                Text(team?.displayShort ?? "").font(.system(size: TypeScale.snap(12.5), weight: .heavy)).foregroundStyle(DS.mist).lineLimit(1)
            }
            ForEach(Array(xs.enumerated()), id: \.offset) { _, x in
                Text(x.text).font(.system(size: TypeScale.snap(12.5), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.9))
                    .lineLimit(4).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Soccer gaps #20: the three best-rated players per side in this match, plus each club's season top scorer.
/// Build 42 (owner IMG_9205): two side-by-side columns (header order, 3 each), smaller avatar and text with the rating
/// pill, and the season top scorer as compact chips that fit (⚽ 3 · 🅰 2 · 12 apps) with correct plurals.
struct TopPlayersCard: View {
    let game: Game
    let mc: MatchCenterData
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let lh = game.homeFirst
        VStack(alignment: .leading, spacing: 10) {
            V2CardHeader(symbol: "star.fill", tint: Theme.gold, title: L.s("Top players"))
            HStack(alignment: .top, spacing: 10) {
                side(game.leftSide, players: lh ? mc.topPlayersHome : mc.topPlayersAway, scorer: lh ? mc.topScorerHome : mc.topScorerAway, color: lh ? homeColor : awayColor)
                Rectangle().fill(Theme.hairline).frame(width: 1)
                side(game.rightSide, players: lh ? mc.topPlayersAway : mc.topPlayersHome, scorer: lh ? mc.topScorerAway : mc.topScorerHome, color: lh ? awayColor : homeColor)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
    @ViewBuilder private func side(_ team: Competitor?, players: [MCTopPlayer], scorer: MCTopScorer?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5.5) {
                if let team { TeamLogo(url: team.logoURL, size: 16, fallbackText: team.abbreviation) }
                Text(team?.displayShort ?? "").font(.system(size: TypeScale.snap(13), weight: .heavy)).lineLimit(1)
            }
            ForEach(players.prefix(3)) { p in
                PlayerLink(ref: PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + p.id, name: p.name, fmId: p.id)) {
                    HStack(spacing: 6) {
                        PlayerFaceAsync(name: p.name, number: "", color: color, size: 24, photoId: p.id)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(LineupKit.surname(p.name)).font(.system(size: TypeScale.snap(13), weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                            if let pos = p.pos { Text(pos).font(.system(size: TypeScale.snap(10.5), weight: .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                        }
                        Spacer(minLength: 2)
                        if let r = p.rating { RatingBadge(rating: r).scaleEffect(1.1) }
                    }
                    .contentShape(Rectangle())
                }
            }
            if let sc = scorer {
                PlayerLink(ref: sc.id.map { PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + $0, name: sc.name, fmId: $0) }) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L.s("Top scorer")).font(.system(size: TypeScale.snap(10.5), weight: .semibold)).foregroundStyle(Theme.secondary)
                        Text(LineupKit.surname(sc.name)).font(.system(size: TypeScale.snap(13), weight: .bold)).lineLimit(1)
                        HStack(spacing: 4) {
                            statChip("soccerball", "\(sc.goals)", Plural.goals(sc.goals))
                            statChip("arrow.turn.up.right", "\(sc.assists)", Plural.assists(sc.assists))
                            statChip(nil, Plural.apps(sc.apps), Plural.apps(sc.apps))
                        }
                        .fixedSize()
                    }
                    .padding(.top, 2)
                    .contentShape(Rectangle())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statChip(_ icon: String?, _ text: String, _ spoken: String) -> some View {
        HStack(spacing: 2.5) {
            if let icon { I20Icon(icon, size: 9, weight: .bold).foregroundStyle(Theme.brand) }
            Text(text).font(.system(size: TypeScale.snap(11), weight: .bold)).monospacedDigit().foregroundStyle(DS.pearl)
        }
        .padding(.horizontal, 5.5).frame(height: 18)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

/// Soccer gaps #13: the shootout, kick by kick, for cup matches that went to penalties.
struct ShootoutCard: View {
    let game: Game
    let kicks: [MCShootoutKick]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            V2CardHeader(symbol: "target", tint: Theme.brand, title: L.s("Penalty shootout")).padding(.bottom, 7.5)
            ForEach(kicks) { k in
                HStack(spacing: 9) {
                    EventGlyph(name: k.scored ? "pen_goal" : "pen_miss", size: 19.5).frame(width: 19.5)
                    Text(k.player ?? "").font(.rounded(15, .bold)).lineLimit(1)
                    Spacer(minLength: 4)
                    if let h = k.penHome, let a = k.penAway { Text("\(h)–\(a)").font(.num(15, .heavy)).monospacedDigit() }
                    if let team = k.isHome ? game.home : game.away { TeamLogo(url: team.logoURL, size: 19.5, fallbackText: team.abbreviation) }
                }
                .padding(.vertical, 9).padding(.horizontal, 7.5)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

// MARK: - Event list

struct EventsListCard: View {
    let game: Game
    let events: [MCEvent]
    let homeColor: Color
    let awayColor: Color
    @State private var goalsOnly = false
    var body: some View {
        let list = Self.dedupe(Array(events.filter { goalsOnly ? $0.type == "Goal" : ["Goal", "Card", "Substitution", "VAR", "Half", "MissedPenalty", "AddedTime"].contains($0.type) }.reversed()))
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L.s("Events")).font(.rounded(20, .heavy))
                Spacer()
                Text(L.s("Goals only")).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                Toggle("", isOn: $goalsOnly.animation(Theme.ease)).labelsHidden().tint(Theme.brand).scaleEffect(0.85)
            }
            .padding(.bottom, 7.5)
            ForEach(list) { e in
                row(e)
                    .padding(.vertical, 9).padding(.horizontal, 7.5)
                    .background(RoundedRectangle(cornerRadius: 10.5, style: .continuous).fill(e.isRed ? Theme.live.opacity(0.14) : Color.clear))
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            if list.isEmpty {
                Text(L.s("Nothing yet")).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.vertical, 14.5)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    /// Soccer gaps #18: the player an event row opens (the scorer / carded player, or the player coming on).
    private func ref(_ e: MCEvent) -> PlayerRef? {
        if e.type == "Substitution", let id = e.subInId, !id.isEmpty { return PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + id, name: e.subIn ?? "", fmId: id) }
        guard let id = e.playerId, !id.isEmpty, let n = e.player, !n.isEmpty else { return nil }
        return PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + id, name: n, fmId: id)
    }

    @ViewBuilder private func row(_ e: MCEvent) -> some View {
        if let r = ref(e) { PlayerLink(ref: r) { rowBody(e) } } else { rowBody(e) }
    }

    private func rowBody(_ e: MCEvent) -> some View {
        let team = e.isHome ? game.home : game.away
        return HStack(alignment: .center, spacing: 9) {
            Text(e.type == "Half" ? (e.half ?? L.s("HT")) : e.clock).font(.num(15, .heavy)).monospacedDigit()
                .foregroundStyle(e.type == "Goal" ? Theme.brand : .white).frame(width: 45, alignment: .leading)
            Group {
                // v3: our colour-coded event icons.
                switch e.type {
                case "Goal": EventGlyph(name: e.ownGoal ? "own_goal" : (e.penalty ? "pen_goal" : "goal"), size: 19.5)
                case "Card": EventGlyph(name: e.card == "YellowRed" ? "second_yellow" : (e.isRed ? "red" : "yellow"), size: 19.5)
                case "Substitution": EventGlyph(name: "sub", size: 19.5)
                case "VAR": EventGlyph(name: "var", size: 19.5)
                case "MissedPenalty": EventGlyph(name: "pen_miss", size: 19.5)
                default: Glyph(name: "clock", size: 16.5).foregroundStyle(Theme.secondary)
                }
            }
            .font(.system(size: TypeScale.snap(12.5), weight: .bold)).frame(width: 19.5)
            VStack(alignment: .leading, spacing: 2) {
                if e.type == "Substitution", let inName = e.subIn, !inName.isEmpty {
                    // Build 15 (owner IMG_8933: "Karim Adeyemi ↔ Anthon…" cut off): in and out on their own lines.
                    HStack(spacing: 4.5) {
                        Image(systemName: "arrow.up").font(.system(size: 10, weight: .heavy)).foregroundStyle(DS.mint)
                        Text(inName).font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    if let outName = e.subOut, !outName.isEmpty {
                        HStack(spacing: 4.5) {
                            Image(systemName: "arrow.down").font(.system(size: 10, weight: .heavy)).foregroundStyle(DS.coral)
                            Text(outName).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    if let reason = e.subReason {
                        Text(L.s(reason.lowercased().contains("injur") ? "Injury" : "Tactical")).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1)
                    }
                } else {
                    Text(title(e)).font(.rounded(15, .bold)).lineLimit(1)
                    if let s = subtitle(e) { Text(s).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(2) }
                }
            }
            Spacer(minLength: 4)
            // b41 (owner): the goal's own clip, when it is out.
            if e.type == "Goal" { GoalClipButton(game: game, minute: e.minute, scorer: e.player) }
            if e.type != "Half", let team { TeamLogo(url: team.logoURL, size: 19.5, fallbackText: team.abbreviation) }
        }
    }

    /// Same type + minute + player sent twice: show it once (build 10).
    static func dedupe(_ events: [MCEvent]) -> [MCEvent] {
        var seen = Set<String>()
        return events.filter { seen.insert("\($0.type)|\($0.clock)|\($0.player ?? $0.subIn ?? $0.half ?? "")").inserted }
    }

    /// Type label + name; never a dangling " · " or an empty title.
    private func title(_ e: MCEvent) -> String {
        func join(_ a: String, _ b: String?) -> String { (b?.isEmpty == false) ? a + " · " + b! : a }
        switch e.type {
        case "Goal": return join(L.s("GOAL"), e.player)
        case "Card": return join(e.card == "YellowRed" ? L.s("Second yellow") : e.isRed ? L.s("Red card") : L.s("Yellow card"), e.player)
        case "Substitution":
            let s = (e.subIn ?? "") + (e.subOut.map { " ↔ " + $0 } ?? "")
            return s.isEmpty ? join(L.s("Substitution"), e.player) : s
        case "VAR": return join(L.s("VAR"), e.varText.map { L.s($0) })
        case "MissedPenalty": return join(L.s("Penalty missed"), e.player)
        case "AddedTime": return e.addedStr ?? join(L.s("Added time"), e.addedMinutes.map { "+\($0)" })
        default: return e.half == "FT" ? L.s("Full-time") : L.s("Half-time")
        }
    }
    private func subtitle(_ e: MCEvent) -> String? {
        switch e.type {
        case "Goal":
            var parts: [String] = []
            if let d = e.goalDesc { parts.append(d) }
            if let a = e.assist { parts.append(L.f("Assist: %@", a)) }   // build 41: "scorer · Assist: name"
            if e.penalty { parts.append(L.s("Penalty")) }
            if e.ownGoal { parts.append(L.s("Own goal")) }
            if let h = e.homeScore, let a = e.awayScore { parts.append(e.isHome ? "\(h + 1)–\(a)" : "\(h)–\(a + 1)") }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case "VAR": return e.player
        case "Card": return e.cardReason
        case "Half": if let h = e.homeScore, let a = e.awayScore { return "\(h)–\(a)" }; return nil
        default: return nil
        }
    }
}

// MARK: - Charts (Canvas)

struct MomentumCanvasCard: View, Equatable {
    let points: [(Int, Double)]
    let homeColor: Color
    let awayColor: Color
    /// Build 19 (review #2): unchanged data never re-runs the Canvas.
    static func == (a: Self, b: Self) -> Bool {
        a.homeColor == b.homeColor && a.awayColor == b.awayColor && a.points.count == b.points.count
            && zip(a.points, b.points).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "waveform", tint: Theme.brand, title: L.s("Momentum"))
            Canvas { ctx, size in
                guard let maxMin = points.map(\.0).max(), maxMin > 0 else { return }
                let mid = size.height / 2
                let bw = max(1.5, size.width / CGFloat(maxMin + 1) - 1)
                for (m, v) in points {
                    let x = size.width * CGFloat(m) / CGFloat(max(90, maxMin))
                    let h = CGFloat(min(abs(v), 100)) / 100 * (mid - 2)
                    let r = v >= 0 ? CGRect(x: x, y: mid - h, width: bw, height: h) : CGRect(x: x, y: mid, width: bw, height: h)
                    ctx.fill(Path(r), with: .color(v >= 0 ? homeColor : awayColor))
                }
                ctx.fill(Path(CGRect(x: 0, y: mid - 0.5, width: size.width, height: 1)), with: .color(.white.opacity(0.2)))
            }
            .frame(height: 99)
            HStack { Text("0'"); Spacer(); Text(L.s("HT")); Spacer(); Text("90'") }.font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct XGRaceCard: View, Equatable {
    // Synthesized == over every stored property — the same gate ShotMapCanvasCard already carries:
    // unchanged shots/names/colours never re-run the sort or the Canvas.
    let shots: [MCShot]
    let homeId: String
    let homeName: String
    let awayName: String
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let hx = shots.filter { $0.teamId == homeId }.reduce(0) { $0 + $1.xg }
        let ax = shots.filter { $0.teamId != homeId }.reduce(0) { $0 + $1.xg }
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "chart.line.uptrend.xyaxis", tint: Color(red: 0.3, green: 0.55, blue: 1.0), title: L.s("xG race"),
                         trailing: String(format: "%@ %.2f · %@ %.2f", homeName, hx, awayName, ax))
            Canvas { ctx, size in
                let maxMin = Double(max(90, shots.map(\.minute).max() ?? 90))
                let top = max(hx, ax, 0.5)
                let sorted = shots.sorted { $0.minute < $1.minute }
                for home in [false, true] {
                    var p = Path(); var y = 0.0; var goals: [CGPoint] = []
                    p.move(to: CGPoint(x: 0, y: size.height))
                    for s in sorted where (s.teamId == homeId) == home {
                        let x = size.width * s.minute.cgf / maxMin.cgf
                        p.addLine(to: CGPoint(x: x, y: size.height - size.height * (y / top).cgf))
                        y += s.xg
                        let pt = CGPoint(x: x, y: size.height - size.height * (y / top).cgf)
                        p.addLine(to: pt)
                        if s.type == "Goal" { goals.append(pt) }
                    }
                    p.addLine(to: CGPoint(x: size.width, y: size.height - size.height * (y / top).cgf))
                    ctx.stroke(p, with: .color(home ? homeColor : awayColor), lineWidth: 2.5)
                    for g in goals { ctx.fill(Path(ellipseIn: CGRect(x: g.x - 5, y: g.y - 5, width: 9, height: 9)), with: .color(.white)) }
                }
            }
            .frame(height: 108)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct ShotMapCanvasCard: View, Equatable {
    let shots: [MCShot]
    let homeId: String
    let homeName: String
    let awayName: String
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let hs = shots.filter { $0.teamId == homeId }.count
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "scope", tint: Theme.brand, title: L.s("Shot map"), trailing: L.f("%d · %d shots · size = xG", hs, shots.count - hs))
            Canvas { ctx, size in
                let r = CGRect(origin: .zero, size: size)
                ctx.fill(Path(roundedRect: r, cornerRadius: 10.5), with: .color(Color(red: 0.07, green: 0.30, blue: 0.17)))
                ctx.stroke(PitchMarkingsH().path(in: r), with: .color(.white.opacity(0.22)), lineWidth: 1)
                for s in shots {
                    let home = s.teamId == homeId
                    // Soccer gaps #6: a blocked shot is plotted where it was blocked, not where it was struck.
                    let px = s.blocked ? (s.blockX ?? s.x) : s.x
                    let py = s.blocked ? (s.blockY ?? s.y) : s.y
                    // Home attacks right, away attacks left.
                    let x = home ? px / 105 : 1 - px / 105
                    let y = home ? py / 68 : 1 - py / 68
                    let d = 7 + 26 * min(s.xg, 1)
                    let c = CGRect(x: x * size.width - d / 2, y: y * size.height - d / 2, width: d, height: d)
                    let color = home ? homeColor : awayColor
                    if s.type == "Goal" { ctx.fill(Path(ellipseIn: c), with: .color(color)) }
                    else { ctx.stroke(Path(ellipseIn: c), with: .color(color), lineWidth: 1.5) }
                }
            }
            .frame(height: 189)
            HStack(spacing: 10.5) {
                Label(L.s("filled = goal"), systemImage: "circle.fill")
                Label(L.s("outline = shot"), systemImage: "circle")
                Spacer()
                Text("← \(awayName) · \(homeName) →")
            }
            .font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

/// Soccer gaps #6: the shot map with its half filter (All / 1st / 2nd) — the relay has always forwarded
/// each shot's period; the model never read it until now.
struct ShotMapCard: View {
    let shots: [MCShot]
    let homeId: String
    let homeName: String
    let awayName: String
    let homeColor: Color
    let awayColor: Color
    @State private var period = 0
    var body: some View {
        let filtered = period == 0 ? shots : shots.filter { $0.period == (period == 1 ? "FirstHalf" : "SecondHalf") }
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5.5) {
                ForEach(0..<3, id: \.self) { p in
                    Button { withAnimation(Theme.ease) { period = p } } label: {
                        Text(p == 1 ? L.s("1st half") : p == 2 ? L.s("2nd half") : L.s("All")).font(.rounded(13, .heavy)).padding(.horizontal, 10.5).frame(height: 28.5)
                            .foregroundStyle(period == p ? Color.black : .white)
                            .background(Capsule().fill(period == p ? Color.white : Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            ShotMapCanvasCard(shots: filtered, homeId: homeId, homeName: homeName, awayName: awayName, homeColor: homeColor, awayColor: awayColor).equatable()
        }
    }
}

/// Soccer gaps #9: the pre-match 1X2 line as a probability bar (home · draw · away), from the match
/// summary's odds — percentages only, no odds and no provider name anywhere.
struct WinProb1X2Card: View {
    let game: Game
    let probs: [Double]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "percent", tint: Color(red: 0.3, green: 0.55, blue: 1.0), title: L.s("Win probability"))
            GeometryReader { g in
                HStack(spacing: 3.0) {
                    Capsule().fill(homeColor).frame(width: max(8, (g.size.width - 6) * probs[0]))
                    Capsule().fill(Color.white.opacity(0.3)).frame(width: max(8, (g.size.width - 6) * probs[1]))
                    Capsule().fill(awayColor)
                }
            }
            .frame(height: 13.5)
            HStack {
                Text("\(game.home?.abbreviation ?? "") \(Int((probs[0] * 100).rounded()))%").foregroundStyle(DS.pearl)
                Spacer()
                Text("\(L.s("Draw")) \(Int((probs[1] * 100).rounded()))%").foregroundStyle(Theme.secondary)
                Spacer()
                Text("\(Int((probs[2] * 100).rounded()))% \(game.away?.abbreviation ?? "")").foregroundStyle(DS.pearl)
            }
            .font(.num(14.5, .heavy)).monospacedDigit()
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

/// Build 18 (owner): win probability as one compact row inside Stats (no Win % tab): away % · mini line · home %.
/// One Canvas pass per update.
struct WinProbLine: View, Equatable {
    let game: Game
    let values: [Double]
    let awayColor: Color
    let homeColor: Color
    /// nfl-gaps: the tie share per point (football feeds only) — drawn as a soft band around the curve
    /// and named in the header when it is a real chance.
    var tieValues: [Double]? = nil
    var body: some View {
        let last = values.last ?? 0.5
        let home = Int((last * 100).rounded())
        let tiePct = Int(((tieValues?.last ?? 0) * 100).rounded())
        VStack(alignment: .leading, spacing: 7.5) {
            HStack(spacing: 7) {
                Text(L.s("Win probability")).font(.rounded(13, .heavy)).foregroundStyle(Theme.secondary)
                if tiePct > 0 { Text(L.f("Tie %d%%", tiePct)).font(.rounded(12, .bold)).foregroundStyle(Theme.tertiary) }
            }
            HStack(spacing: 9) {
                Text("\(game.away?.abbreviation ?? "") \(100 - home - tiePct)%").foregroundStyle(DS.pearl)
                    .frame(minWidth: 55.5, alignment: .leading)
                Canvas { ctx, size in
                    guard values.count > 1 else { return }
                    let mid = size.height / 2
                    func y(_ v: Double) -> CGFloat { size.height * CGFloat(1 - min(max(v, 0), 1)) }
                    if let ties = tieValues, ties.count == values.count, ties.contains(where: { $0 > 0.002 }) {
                        var band = Path()
                        for (i, v) in values.enumerated() {
                            let p = CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: y(v + ties[i] / 2))
                            if i == 0 { band.move(to: p) } else { band.addLine(to: p) }
                        }
                        for (i, v) in values.enumerated().reversed() {
                            band.addLine(to: CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: y(v - ties[i] / 2)))
                        }
                        band.closeSubpath()
                        ctx.fill(band, with: .color(.white.opacity(0.16)))
                    }
                    var line = Path()
                    for (i, v) in values.enumerated() {
                        let p = CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: size.height * CGFloat(1 - min(max(v, 0), 1)))
                        if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
                    }
                    var area = line
                    area.addLine(to: CGPoint(x: size.width, y: mid)); area.addLine(to: CGPoint(x: 0, y: mid)); area.closeSubpath()
                    var upper = ctx; upper.clip(to: Path(CGRect(x: 0, y: 0, width: size.width, height: mid)))
                    upper.fill(area, with: .color(homeColor.opacity(0.35)))
                    var lower = ctx; lower.clip(to: Path(CGRect(x: 0, y: mid, width: size.width, height: mid)))
                    lower.fill(area, with: .color(awayColor.opacity(0.35)))
                    ctx.fill(Path(CGRect(x: 0, y: mid - 0.5, width: size.width, height: 1)), with: .color(.white.opacity(0.25)))
                    ctx.stroke(line, with: .color(.white.opacity(0.9)), lineWidth: 1.5)
                }
                .frame(height: 30.5)
                Text("\(home)% \(game.home?.abbreviation ?? "")").foregroundStyle(DS.pearl)
                    .frame(minWidth: 55.5, alignment: .trailing)
            }
            .font(.num(15, .heavy)).monospacedDigit()
        }
        .environment(\.layoutDirection, .leftToRight)
        .card(padding: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.s("Win probability") + ": \(game.away?.abbreviation ?? "") \(100 - home)%, \(game.home?.abbreviation ?? "") \(home)%")
    }
}

extension Int { var cgf: CGFloat { CGFloat(self) } }
extension Double { var cgf: CGFloat { CGFloat(self) } }

// MARK: - Match info + referee

struct MatchInfoCard: View {
    let info: MCInfo
    let weather: MCWeather?
    /// Soccer gaps #8: the TV channel (parsed into Game.broadcast all along, never rendered until now).
    var broadcast: String? = nil
    var officials: [MCOfficial] = []
    /// b37: the game, for the venue / referee pages (existing InfoRef routes).
    var game: Game? = nil
    var weatherHome: String? = nil
    /// b42 (owner IMG_9196): the match centre, for the referee + coaches rows merged into this card.
    var mc: MatchCenterData? = nil
    /// b37 (owner IMG_9167): the shared Match info card — venue line, chips for the fields the match centre gives,
    /// the crew as a list (the referee opens his page when the match centre has his record).
    var body: some View {
        var chips: [InfoChip] = []
        if let k = info.kickoff { chips.append(InfoChip(icon: "clock", label: L.s("Kick-off"), value: k.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute().locale(L.language.locale)))) }
        if let a = info.attendance {
            let full = info.capacity.map { Double(a) / Double(max($0, 1)) }
            chips.append(InfoChip(icon: "person.3.fill", label: L.s("Attendance"), value: a.formatted() + (full.map { " · " + L.f("%d%% full", Int(($0 * 100).rounded())) } ?? ""), fraction: full))
        }
        if let c = info.capacity { chips.append(InfoChip(icon: "chair.fill", label: L.s("Capacity"), value: c.formatted())) }
        if let w = weather { chips.append(InfoChip(icon: "cloud.sun.fill", label: L.s("Weather"), value: "\(Int(w.temp.rounded()))°C" + (w.desc.map { " · " + L.s($0) } ?? ""))) }
        if let sf = info.surface?.trimmingCharacters(in: .whitespaces), !sf.isEmpty { chips.append(InfoChip(icon: "leaf.fill", label: L.s("Surface"), value: L.s(sf.capitalized))) }
        if let r = info.round, !r.isEmpty { chips.append(InfoChip(icon: "number", label: L.s("Round"), value: r)) }
        if let b = broadcast, !b.isEmpty { chips.append(InfoChip(icon: "tv.fill", label: L.s("TV"), value: b)) }
        let refName = info.referee?.name
        let offs = officials.map { o in
            InfoOfficial(name: o.name, role: L.s(o.role),
                         link: (game != nil && refName != nil && o.name == refName) ? info.referee.map { InfoRef.referee($0, league: game?.leagueKey ?? "") } : nil)
        }
        let city = [info.city, info.country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return MatchInfoV3(venue: info.venue, city: city.isEmpty ? nil : city,
                           venueLink: (game != nil && info.venue != nil) ? InfoRef.venue(info, weather, home: weatherHome ?? game?.home?.name) : nil,
                           chips: chips, officialsTitle: L.s("Match officials"), officials: offs, people: people)
    }

    /// b42 (owner IMG_9196): referee, home coach, away coach — one compact list with photos / crests, each opening its
    /// page (referee by his record, coaches by the match centre's coach record).
    private var people: [InfoPerson] {
        var out: [InfoPerson] = []
        if let r = info.referee {
            out.append(InfoPerson(role: L.s("Referee"), name: r.name, symbol: "flag.fill", tint: Theme.gold,
                                  link: game.map { InfoRef.referee(r, league: $0.leagueKey) }))
        }
        guard let m = mc, let g = game else { return out }
        let hc = m.homeCoachInfo ?? m.homeCoach.map { MCCoach(id: nil, name: $0, age: nil, country: nil) }
        let ac = m.awayCoachInfo ?? m.awayCoach.map { MCCoach(id: nil, name: $0, age: nil, country: nil) }
        for (c, t) in [(hc, g.home), (ac, g.away)] {
            guard let c, let t else { continue }
            out.append(InfoPerson(role: L.f("%@ coach", t.displayShort), name: c.name, photo: CentrePhoto.url(c.id), crest: t.logoURL, crestFallback: t.abbreviation,
                                  symbol: "person.crop.square.fill", tint: Color(hex: TeamColor.usable(t.colorHex, t.altColorHex)),
                                  link: .coach(c, team: t.name, teamLogo: t.logoURL, colorHex: t.colorHex)))
        }
        return out
    }
}

struct RefereeCard: View {
    let ref: MCReferee
    var body: some View {
        VStack(alignment: .leading, spacing: 12.5) {
            V2CardHeader(symbol: "person.fill.checkmark", tint: Theme.gold, title: L.s("Referee"),
                         trailing: ref.matches.map { L.f("Last %d league matches", $0) })
            HStack(spacing: 10.5) {
                Circle().fill(Color.white.opacity(0.1)).frame(width: 46.5, height: 46.5)
                    .overlay(Text(ref.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()).font(.rounded(18, .heavy)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ref.name).font(.rounded(19, .heavy))
                    Text([ref.country, ref.matches.map { L.f("%d matches", $0) }].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                }
            }
            HStack(alignment: .top, spacing: 14.5) {
                if let y = ref.yellows { meter(String(format: "%.2f", y), L.s("yellows / match"), fill: ref.yellowsFill, avg: ref.yellowsAvg, color: Theme.gold) }
                if let f = ref.fouls { meter(String(format: "%.2f", f), L.s("fouls / match"), fill: ref.foulsFill, avg: ref.foulsAvg, color: Color(red: 1, green: 0.62, blue: 0.2)) }
            }
            HStack(alignment: .top, spacing: 14.5) {
                if let r = ref.reds { big("\(r)", L.s("red cards")) }
                if let p = ref.penalties { big("\(p)", L.s("penalties given")) }
            }
        }
        .card()
    }
    private func meter(_ v: String, _ t: String, fill: Double?, avg: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            Text(v).font(.num(30, .heavy)).monospacedDigit()
            Text(t).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
            // The league-average tick is 12 pt tall, so the row is 12 pt (bar 6 pt, centred) and nothing overlaps the label below.
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1)).frame(height: 5.5)
                    Capsule().fill(color).frame(width: g.size.width * min(1, (fill ?? 0) / 100), height: 5.5)
                    Rectangle().fill(.white).frame(width: 2, height: 10.5).offset(x: g.size.width * 0.5 - 1)
                }
                .frame(height: 10.5)
            }
            .frame(height: 10.5)
            .padding(.top, 2)
            if let avg { Text(L.f("League avg %@", String(format: "%.2f", avg))).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func big(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.num(30, .heavy)).monospacedDigit()
            Text(t).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - H2H tab

struct H2HV2: View {
    let game: Game
    let mc: MatchCenterData?
    let detail: GameDetail?
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        VStack(spacing: 12.5) {
            if let h = mc?.h2h, h.count == 3, h.reduce(0, +) > 0 {
                let total = Double(h.reduce(0, +))
                VStack(alignment: .leading, spacing: 10.5) {
                    V2CardHeader(symbol: "person.2.fill", tint: Theme.brand, title: L.s("All-time record"), trailing: L.f("%d matches", Int(total)))
                    HStack {
                        stat("\(h[0])", game.home?.shortName ?? "", homeColor)
                        stat("\(h[1])", L.s("Draws"), Theme.secondary)
                        stat("\(h[2])", game.away?.shortName ?? "", awayColor)
                    }
                    GeometryReader { g in
                        HStack(spacing: 3.0) {
                            Capsule().fill(homeColor).frame(width: max(4, (g.size.width - 6) * Double(h[0]) / total))
                            Capsule().fill(Color.white.opacity(0.35)).frame(width: max(4, (g.size.width - 6) * Double(h[1]) / total))
                            Capsule().fill(awayColor)
                        }
                    }
                    .frame(height: 10.5)
                }
                .environment(\.layoutDirection, .leftToRight)
                .card()
            }
            // b37 (owner IMG_9166): one Previous meetings card for every sport — past results only, summary strip,
            // fixed columns. Match-centre rows (football) first, else the source's own previous games.
            if let m = mcMeetings, !m.rows.isEmpty {
                PreviousMeetingsCard(game: game, model: m).proLock(.stats)   // build 44: head-to-head is Pro
            } else if let d = detail {
                HeadToHeadCard(game: game, detail: d).proLock(.stats)
            }
            // b37 (owner IMG_9170): newest first in strip and rows alike, own score first, fixed columns.
            // b38 (owner style C): the two-team form view, every sport — match-centre form (football) first, else the
            // summary's own last five games per team.
            if let f = formLines, !f.0.isEmpty || !f.1.isEmpty { FormGoingInCard(game: game, home: f.0, away: f.1) }
        }
    }
    private var formLines: ([FormLine], [FormLine])? {
        if let f = mc?.form, f.count == 2, !f[0].isEmpty { return (FormLines.make(f[0]), FormLines.make(f[1])) }
        guard let fg = detail?.formGames, let h = game.home?.id, let a = game.away?.id else { return nil }
        let hl = FormLines.make(espn: fg[h] ?? []), al = FormLines.make(espn: fg[a] ?? [])
        return hl.isEmpty && al.isEmpty ? nil : (hl, al)
    }
    private var mcMeetings: MeetingsModel? {
        guard let ms = mc?.h2hMatches, !ms.isEmpty else { return nil }
        return PreviousMeetings.fromMatchCentre(game: game, meetings: ms)
    }
    private func stat(_ v: String, _ t: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.num(30, .heavy)).foregroundStyle(c.readable).monospacedDigit()
            Text(t).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - In-app event toast (mockup notif 08)

struct EventToast: View {
    let event: LiveEvent
    let game: Game
    var body: some View {
        let team: Competitor? = event.isHome.map { $0 ? game.home : game.away } ?? nil
        HStack(spacing: 9) {
            if let team { TeamLogo(url: team.logoURL, size: 27, fallbackText: team.abbreviation) }
            else { I20Icon(event.kind.symbol, size: 14.5, weight: .bold).foregroundStyle(event.kind.tint).frame(width: 27, height: 27) }
            VStack(alignment: .leading, spacing: 1) {
                Text(NotifCatalog.event(event.key)?.title.uppercased() ?? event.kind.title.uppercased())
                    .font(.rounded(12, .heavy)).foregroundStyle(event.kind.tint)
                Text(GameText.status(game)).font(.rounded(14, .bold)).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text("\(game.leftSide?.score ?? "") – \(game.rightSide?.score ?? "")").font(.num(22, .heavy)).monospacedDigit()
        }
        .padding(.horizontal, 12.5).padding(.vertical, 9)
        .background(Capsule().fill(DS.s2))
        .overlay(Capsule().strokeBorder(event.kind.tint.opacity(0.5)))
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 12.5)
        .accessibilityElement(children: .combine)
    }
}


/// Short club names for rows that come with full names ("Brighton & Hove Albion" → "Brighton").
enum ClubName {
    static let known: [String: String] = [
        "Manchester United": "Man United", "Manchester City": "Man City", "Brighton & Hove Albion": "Brighton",
        "Wolverhampton Wanderers": "Wolves", "Tottenham Hotspur": "Spurs", "Newcastle United": "Newcastle",
        "West Ham United": "West Ham", "Nottingham Forest": "Nott'm Forest", "Leeds United": "Leeds",
        "Sheffield United": "Sheffield Utd", "Leicester City": "Leicester", "Ipswich Town": "Ipswich",
        "AFC Bournemouth": "Bournemouth", "Crystal Palace": "C Palace", "Atletico Madrid": "Atlético", "Atlético Madrid": "Atlético",
        "Athletic Club": "Athletic", "Real Sociedad": "R Sociedad", "Paris Saint-Germain": "PSG", "Bayern München": "Bayern",
        "Borussia Dortmund": "Dortmund", "Bayer Leverkusen": "Leverkusen", "Borussia Mönchengladbach": "Gladbach",
        "Internazionale": "Inter", "Inter Milan": "Inter", "AC Milan": "Milan",
    ]
    static func short(_ full: String, game: Game) -> String {
        for c in game.competitors where Self.same(c.name, full) || Self.same(c.shortName, full) { return c.shortName }
        if let k = known[full] { return k }
        return full
    }
    /// b37: whether a full / short club name from a names-only source is this competitor.
    static func matches(_ name: String, _ c: Competitor) -> Bool { same(c.name, name) || same(c.shortName, name) || same(c.displayShort, name) }
    private static func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "fc", with: "").replacingOccurrences(of: "afc", with: "")
            .filter { $0.isLetter }
    }
    private static func same(_ a: String, _ b: String) -> Bool {
        let x = norm(a), y = norm(b)
        return !x.isEmpty && (x == y || (x.count >= 5 && (y.hasPrefix(x) || x.hasPrefix(y))))
    }
}
