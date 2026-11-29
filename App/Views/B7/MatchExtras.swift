import SwiftUI
import UIKit

// Build 7 game-page extras: people card, team comparison (radar + last 10 + W/D/L), fan ratings,
// "Who will win" vote, key angle. Every card hides itself when its data is missing.

// MARK: - Referee / venue / coaches (Stats tab)

struct MatchPeopleCard: View {
    let game: Game
    let mc: MatchCenterData
    var body: some View {
        let homeCoach = mc.homeCoachInfo ?? mc.homeCoach.map { MCCoach(id: nil, name: $0, age: nil, country: nil) }
        let awayCoach = mc.awayCoachInfo ?? mc.awayCoach.map { MCCoach(id: nil, name: $0, age: nil, country: nil) }
        if mc.info?.referee != nil || mc.info?.venue != nil || homeCoach != nil || awayCoach != nil {
            VStack(alignment: .leading, spacing: 6) {
                V2CardHeader(symbol: "person.3.fill", tint: Theme.secondary, title: L.s("People & place")).padding(.bottom, 4)
                if let r = mc.info?.referee {
                    InfoLinkRow(ref: .referee(r, league: game.leagueKey), symbol: "flag.fill", title: L.s("Referee"), value: r.name, tint: Theme.gold)
                }
                if let i = mc.info, let v = i.venue {
                    InfoLinkRow(ref: .venue(i, mc.weather, home: game.home?.name), symbol: "building.columns.fill", title: L.s("Venue"), value: v, tint: Theme.brand)
                }
                if let c = homeCoach, let t = game.home {
                    InfoLinkRow(ref: .coach(c, team: t.name, teamLogo: t.logoURL, colorHex: t.colorHex), symbol: "person.crop.square.fill",
                                title: L.f("%@ coach", t.shortName), value: c.name, tint: Color(hex: TeamColor.usable(t.colorHex, t.altColorHex)))
                }
                if let c = awayCoach, let t = game.away {
                    InfoLinkRow(ref: .coach(c, team: t.name, teamLogo: t.logoURL, colorHex: t.colorHex), symbol: "person.crop.square.fill",
                                title: L.f("%@ coach", t.shortName), value: c.name, tint: Color(hex: TeamColor.usable(t.colorHex, t.altColorHex)))
                }
            }
            .card()
        }
    }
}

// MARK: - Team comparison: radar + last 10 + W/D/L

struct TeamCompareCard: View {
    let game: Game
    let homeColor: Color
    let awayColor: Color
    private var hc: TeamCentre? { game.home.flatMap { CentreStore.shared.team(game.leagueKey, $0.name) } }
    private var ac: TeamCentre? { game.away.flatMap { CentreStore.shared.team(game.leagueKey, $0.name) } }

    struct Line { let title: String; let home: String; let away: String; let hv: Double; let av: Double; var lowerIsBetter = false }

    var body: some View {
        Group {
            if let h = hc, let a = ac, !h.last10.isEmpty, !a.last10.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    V2CardHeader(symbol: "hexagon.fill", tint: Theme.brand, title: L.s("Team comparison"), trailing: L.s("Last 10 matches"))
                    HStack(spacing: 14) {
                        legend(game.home, homeColor)
                        legend(game.away, awayColor)
                    }
                    RadarChart(axes: axes(h, a).map(\.0), home: axes(h, a).map(\.1), away: axes(h, a).map(\.2), homeColor: homeColor, awayColor: awayColor)
                        .frame(height: 230)
                    wdl(game.home, h, homeColor)
                    wdl(game.away, a, awayColor)
                    VStack(spacing: 0) {
                        ForEach(Array(lines(h, a).enumerated()), id: \.offset) { _, l in
                            HStack {
                                Text(l.home).font(.rounded(17, .heavy)).monospacedDigit().foregroundStyle(better(l, home: true) ? homeColor.readable : .white)
                                    .frame(width: 64, alignment: .leading)
                                Spacer()
                                Text(l.title).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary)
                                Spacer()
                                Text(l.away).font(.rounded(17, .heavy)).monospacedDigit().foregroundStyle(better(l, home: false) ? awayColor.readable : .white)
                                    .frame(width: 64, alignment: .trailing)
                            }
                            .padding(.vertical, 9)
                            Rectangle().fill(Theme.hairline).frame(height: 1)
                        }
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .card()
            } else {
                // Keeps the Group non-empty so .task below actually runs and loads both teams.
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
        }
        .task {
            guard let h = game.home, let a = game.away, CentreStore.supports(game.leagueKey) else { return }
            async let x: Void = CentreStore.shared.loadTeam(game.leagueKey, name: h.name)
            async let y: Void = CentreStore.shared.loadTeam(game.leagueKey, name: a.name)
            _ = await (x, y)
        }
    }

    private func better(_ l: Line, home: Bool) -> Bool {
        if l.hv == l.av { return false }
        let homeBetter = l.lowerIsBetter ? l.hv < l.av : l.hv > l.av
        return home ? homeBetter : !homeBetter
    }

    private func legend(_ c: Competitor?, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(c?.shortName ?? "").font(.rounded(14, .bold)).lineLimit(1)
        }
    }

    private func pts(_ t: TeamCentre) -> Int { t.last10.reduce(0) { $0 + ($1.result == "W" ? 3 : $1.result == "D" ? 1 : 0) } }

    private func axes(_ h: TeamCentre, _ a: TeamCentre) -> [(String, Double, Double)] {
        func n(_ t: TeamCentre) -> Double { Double(max(t.last10.count, 1)) }
        func attack(_ t: TeamCentre) -> Double { min(1, Double(t.goalsFor) / n(t) / 3) }
        func defence(_ t: TeamCentre) -> Double { max(0, 1 - Double(t.goalsAgainst) / n(t) / 3) }
        func form(_ t: TeamCentre) -> Double { Double(pts(t)) / (n(t) * 3) }
        func clean(_ t: TeamCentre) -> Double { Double(t.cleanSheets) / n(t) }
        func recent(_ t: TeamCentre) -> Double {
            let last5 = t.last10.suffix(5)
            return Double(last5.reduce(0) { $0 + ($1.result == "W" ? 3 : $1.result == "D" ? 1 : 0) }) / Double(max(last5.count, 1) * 3)
        }
        func table(_ t: TeamCentre) -> Double { t.tablePos.map { max(0, 1 - Double($0 - 1) / 19) } ?? 0.5 }
        return [(L.s("Attack"), attack(h), attack(a)), (L.s("Defence"), defence(h), defence(a)), (L.s("Form"), form(h), form(a)),
                (L.s("Clean sheets"), clean(h), clean(a)), (L.s("Last 5"), recent(h), recent(a)), (L.s("Table"), table(h), table(a))]
    }

    private func lines(_ h: TeamCentre, _ a: TeamCentre) -> [Line] {
        func per(_ v: Int, _ t: TeamCentre) -> Double { Double(v) / Double(max(t.last10.count, 1)) }
        var out: [Line] = [
            Line(title: L.s("Points"), home: "\(pts(h))", away: "\(pts(a))", hv: Double(pts(h)), av: Double(pts(a))),
            Line(title: L.s("Goals scored"), home: "\(h.goalsFor)", away: "\(a.goalsFor)", hv: Double(h.goalsFor), av: Double(a.goalsFor)),
            Line(title: L.s("Goals conceded"), home: "\(h.goalsAgainst)", away: "\(a.goalsAgainst)", hv: Double(h.goalsAgainst), av: Double(a.goalsAgainst), lowerIsBetter: true),
            Line(title: L.s("Goals per match"), home: String(format: "%.1f", per(h.goalsFor, h)), away: String(format: "%.1f", per(a.goalsFor, a)), hv: per(h.goalsFor, h), av: per(a.goalsFor, a)),
            Line(title: L.s("Clean sheets"), home: "\(h.cleanSheets)", away: "\(a.cleanSheets)", hv: Double(h.cleanSheets), av: Double(a.cleanSheets)),
        ]
        if let hp = h.tablePos, let ap = a.tablePos {
            out.append(Line(title: L.s("League position"), home: "\(hp)", away: "\(ap)", hv: Double(hp), av: Double(ap), lowerIsBetter: true))
        }
        return out
    }

    private func wdl(_ c: Competitor?, _ t: TeamCentre, _ color: Color) -> some View {
        let w = t.last10.filter { $0.result == "W" }.count, d = t.last10.filter { $0.result == "D" }.count, l = t.last10.filter { $0.result == "L" }.count
        let total = Double(max(w + d + l, 1))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TeamLogo(url: c?.logoURL, size: 22, fallbackText: c?.abbreviation ?? "")
                Text(c?.shortName ?? "").font(.rounded(15, .bold)).lineLimit(1)
                Spacer()
                Text(L.f("%dW %dD %dL", w, d, l)).font(.rounded(14, .heavy)).monospacedDigit().foregroundStyle(Theme.secondary)
            }
            GeometryReader { g in
                HStack(spacing: 2) {
                    if w > 0 { Capsule().fill(Color(red: 0.13, green: 0.68, blue: 0.38)).frame(width: max(6, (g.size.width - 4) * Double(w) / total)) }
                    if d > 0 { Capsule().fill(Color.white.opacity(0.35)).frame(width: max(6, (g.size.width - 4) * Double(d) / total)) }
                    if l > 0 { Capsule().fill(Color(red: 0.88, green: 0.26, blue: 0.24)) }
                }
            }
            .frame(height: 10)
            HStack(spacing: 4) {
                ForEach(Array(t.last10.reversed().enumerated()), id: \.offset) { _, f in
                    Text(L.s(f.result)).font(.rounded(11, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(f.result == "W" ? Color(red: 0.13, green: 0.62, blue: 0.36) : f.result == "L" ? Color(red: 0.86, green: 0.24, blue: 0.22) : Color.white.opacity(0.22)))
                }
            }
        }
    }
}

extension Color {
    /// Team colour lifted enough to read as text on the dark cards.
    var readable: Color {
        let u = UIColor(self); var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        u.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Color(hue: h, saturation: min(s, 0.85), brightness: max(b, 0.82))
    }
}

/// Six-axis radar, drawn once per data change (Canvas, no per-mark views).
struct RadarChart: View {
    let axes: [String]
    let home: [Double]
    let away: [Double]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        GeometryReader { geo in
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let r = min(geo.size.width, geo.size.height) / 2 - 26
            ZStack {
                Canvas { ctx, _ in
                    let n = axes.count
                    func pt(_ i: Int, _ v: Double) -> CGPoint {
                        let ang = -Double.pi / 2 + Double(i) * 2 * .pi / Double(n)
                        return CGPoint(x: c.x + CGFloat(cos(ang) * v) * r, y: c.y + CGFloat(sin(ang) * v) * r)
                    }
                    for ring in [0.25, 0.5, 0.75, 1.0] {
                        var p = Path(); p.move(to: pt(0, ring)); for i in 1..<n { p.addLine(to: pt(i, ring)) }; p.closeSubpath()
                        ctx.stroke(p, with: .color(.white.opacity(ring == 1 ? 0.18 : 0.08)), lineWidth: 1)
                    }
                    for i in 0..<n { var p = Path(); p.move(to: c); p.addLine(to: pt(i, 1)); ctx.stroke(p, with: .color(.white.opacity(0.08)), lineWidth: 1) }
                    for (vals, col) in [(away, awayColor), (home, homeColor)] {
                        var p = Path()
                        for i in 0..<n {
                            let v = max(0.04, min(1, vals[safe: i] ?? 0))
                            if i == 0 { p.move(to: pt(i, v)) } else { p.addLine(to: pt(i, v)) }
                        }
                        p.closeSubpath()
                        ctx.fill(p, with: .color(col.opacity(0.28)))
                        ctx.stroke(p, with: .color(col), lineWidth: 2)
                    }
                }
                ForEach(Array(axes.enumerated()), id: \.offset) { i, t in
                    let ang = -Double.pi / 2 + Double(i) * 2 * .pi / Double(axes.count)
                    Text(t).font(.rounded(12, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).fixedSize()
                        .position(x: c.x + CGFloat(cos(ang)) * (r + 16), y: c.y + CGFloat(sin(ang)) * (r + 12))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Who will win (one vote per device, relay)

struct WinVoteCard: View {
    let game: Game
    let homeColor: Color
    let awayColor: Color
    @State private var tally: VoteTally?
    @State private var sending = false
    var body: some View {
        let voted = tally?.mine != nil
        let open = game.state == .pre
        if open || (tally?.total ?? 0) > 0 {
            VStack(alignment: .leading, spacing: 12) {
                V2CardHeader(symbol: "hand.raised.fill", tint: Theme.gold, title: L.s("Who will win?"),
                             trailing: (tally?.total ?? 0) > 0 ? L.f("%d votes", tally?.total ?? 0) : nil)
                HStack(spacing: 8) {
                    option("home", game.home?.shortName ?? "", game.home?.logoURL, homeColor, voted: voted, open: open)
                    if game.sport == .soccer { option("draw", L.s("Draw"), nil, Color.white.opacity(0.5), voted: voted, open: open) }
                    option("away", game.away?.shortName ?? "", game.away?.logoURL, awayColor, voted: voted, open: open)
                }
                .environment(\.layoutDirection, .leftToRight)
                Text(voted ? L.s("Thanks. One vote per phone, no account.") : open ? L.s("Tap to vote. Results show after you vote.") : L.s("Voting closed at kick-off."))
                    .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
            }
            .card(tint: Theme.gold.opacity(0.4))
        } else {
            Color.clear.frame(height: 0).task { tally = await Votes.load(game) }
        }
    }
    private func option(_ key: String, _ title: String, _ logo: URL?, _ color: Color, voted: Bool, open: Bool) -> some View {
        let n = key == "away" ? tally?.away : key == "home" ? tally?.home : tally?.draw
        let pct = tally.map { $0.pct(n ?? 0) } ?? 0
        let mine = tally?.mine == key
        let show = voted || !open
        return Button {
            guard !voted, open, !sending else { return }
            sending = true
            Haptics.select()
            Task { if let t = await Votes.cast(game, key) { withAnimation(Theme.ease) { tally = t } }; sending = false }
        } label: {
            VStack(spacing: 6) {
                if let logo { TeamLogo(url: logo, size: 30) } else { Image(systemName: "equal").font(.system(size: 18, weight: .heavy)).frame(height: 30) }
                Text(title).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                if show { Text("\(pct)%").font(.rounded(20, .heavy)).monospacedDigit().contentTransition(.numericText()) }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(alignment: .bottom) {
                GeometryReader { g in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06))
                        if show {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color.opacity(mine ? 0.55 : 0.28))
                                .frame(height: g.size.height * CGFloat(pct) / 100)
                        }
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(mine ? color : Color.white.opacity(0.08), lineWidth: mine ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
        .task { if tally == nil { tally = await Votes.load(game) } }
        .accessibilityLabel(title + (show ? ", \(pct)%" : ""))
    }
}

// MARK: - Fan player ratings (relay, one rating per player per device)

@MainActor
@Observable
final class FanRatings {
    static let shared = FanRatings()
    struct Agg: Hashable { let avg: Double; let n: Int }
    private(set) var players: [String: [String: Agg]] = [:]   // game -> player -> agg
    private(set) var mine: [String: [String: Int]] = [:]

    func key(_ g: Game) -> String { g.leagueKey + ":" + g.eventId }
    func load(_ g: Game) async {
        guard let j = await RelayClient.shared.get("ratings", ["game": key(g), "device": RelayClient.shared.deviceId]) else { return }
        apply(g, j)
    }
    func rate(_ g: Game, player: String, rating: Int) async {
        guard let j = await RelayClient.shared.post("rate", ["game": key(g), "device": RelayClient.shared.deviceId, "player": player, "rating": rating]) else { return }
        apply(g, j)
    }
    private func apply(_ g: Game, _ j: J) {
        var p: [String: Agg] = [:]
        for (k, v) in j["players"].dict { if let a = v["avg"].double { p[k] = Agg(avg: a, n: v["n"].int ?? 0) } }
        var m: [String: Int] = [:]
        for (k, v) in j["mine"].dict { if let r = v.int { m[k] = r } }
        players[key(g)] = p; mine[key(g)] = m
    }
}

struct FanRatingsCard: View {
    let game: Game
    let mc: MatchCenterData
    let homeColor: Color
    let awayColor: Color
    @State private var showHome = true
    @State private var open: String?
    private var store: FanRatings { FanRatings.shared }

    var body: some View {
        let canRate = game.state == .post || (game.isLive && (game.clockSeconds ?? 0) > 60 * 60)
        if canRate, let h = mc.home, let a = mc.away, !h.starters.isEmpty {
            let side = showHome ? h : a
            let color = showHome ? homeColor : awayColor
            let players = side.starters + side.subs.filter { $0.subIn != nil }
            let k = store.key(game)
            VStack(alignment: .leading, spacing: 10) {
                V2CardHeader(symbol: "star.bubble.fill", tint: Theme.gold, title: L.s("Fan ratings"), trailing: L.s("Rate 1–10"))
                Segmented(items: [true, false], selection: $showHome) { $0 ? (game.home?.shortName ?? "") : (game.away?.shortName ?? "") }
                ForEach(players) { p in
                    let agg = store.players[k]?[p.id]
                    let my = store.mine[k]?[p.id]
                    VStack(spacing: 8) {
                        Button { withAnimation(Theme.ease) { open = open == p.id ? nil : p.id } } label: {
                            HStack(spacing: 10) {
                                PlayerFaceAsync(name: p.name, number: p.number, color: color, size: 32, photoId: p.id)
                                Text(p.name).font(.rounded(15, .semibold)).lineLimit(1).truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .layoutPriority(0)
                                HStack(spacing: 6) {
                                    if let r = p.rating { RatingBadge(rating: r).scaleEffect(1.25).padding(.horizontal, 3) }
                                    if let a = agg, a.n >= 1 {
                                        // Fans' average only once someone has rated.
                                        HStack(spacing: 3) {
                                            Text(L.s("Fans")).font(.rounded(11, .bold)).foregroundStyle(Theme.gold.opacity(0.85))
                                            Text(String(format: "%.1f", a.avg)).font(.rounded(13, .heavy)).monospacedDigit().foregroundStyle(Theme.gold)
                                        }
                                        .padding(.horizontal, 8).frame(height: 24)
                                        .background(Capsule().fill(Theme.gold.opacity(0.14)))
                                        .accessibilityLabel(L.f("Fans %@, %d ratings", String(format: "%.1f", a.avg), a.n))
                                    } else if my == nil {
                                        Text(L.s("Rate")).font(.rounded(12, .heavy)).foregroundStyle(.white)
                                            .padding(.horizontal, 10).frame(height: 24)
                                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1))
                                    }
                                }
                                .fixedSize()
                                .layoutPriority(1)
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                        if open == p.id {
                            if let my {
                                Text(L.f("Your rating: %d", my)).font(.rounded(14, .bold)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                HStack(spacing: 4) {
                                    ForEach(1...10, id: \.self) { v in
                                        Button {
                                            Haptics.select()
                                            Task { await store.rate(game, player: p.id, rating: v); withAnimation(Theme.ease) { open = nil } }
                                        } label: {
                                            Text("\(v)").font(.rounded(14, .heavy)).monospacedDigit().frame(maxWidth: .infinity).frame(height: 34)
                                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ratingColor(Double(v)).opacity(0.85)))
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(L.f("Rate %d", v))
                                    }
                                }
                            }
                        }
                    }
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
                Text(L.s("Anonymous. One rating per player per phone.")).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary)
            }
            .environment(\.layoutDirection, .leftToRight)
            .card()
            .task(id: game.state == .post) { await store.load(game) }
        }
    }

    private func ratingColor(_ v: Double) -> Color {
        v >= 8 ? Color(red: 0.13, green: 0.62, blue: 0.36) : v >= 6.5 ? Color(red: 0.45, green: 0.62, blue: 0.2) : v >= 5 ? Color(red: 0.85, green: 0.55, blue: 0.12) : Color(red: 0.82, green: 0.25, blue: 0.22)
    }
}
