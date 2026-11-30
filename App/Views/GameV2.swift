import SwiftUI
import UIKit

// v2 game page cards (mockups 09–16). Charts are Canvas drawings (one pass per data change, no per-mark views).

struct V2CardHeader: View {
    let symbol: String
    let tint: Color
    let title: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.opacity(0.2)).frame(width: 32, height: 32)
                .overlay(I20Icon(symbol, size: 14, weight: .bold).foregroundStyle(tint))
            Text(title).font(.rounded(20, .heavy)).lineLimit(1)
            Spacer(minLength: 6)
            if let trailing { Text(trailing).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75) }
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
    var body: some View {
        let stats = mc.topStats
        let poss = stats.first { $0.key.lowercased().contains("possesion") || $0.key.lowercased().contains("possession") }
        let xg = stats.first { $0.key == "expected_goals" }
        let big = stats.first { $0.key == "big_chance" }
        let bigMissed = stats.first { $0.key == "big_chance_missed_title" }
        VStack(alignment: .leading, spacing: 14) {
            V2CardHeader(symbol: "chart.bar.fill", tint: Color(red: 0.3, green: 0.55, blue: 1.0), title: L.s("Match stats"))
            if let p = poss {
                let h = num(p.home), a = num(p.away), t = max(h + a, 1)
                VStack(spacing: 8) {
                    HStack {
                        Text("\(Int(h))%").font(.num(19, .heavy)).monospacedDigit()
                        Spacer(); Text(L.s("Possession")).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary); Spacer()
                        Text("\(Int(a))%").font(.num(19, .heavy)).monospacedDigit()
                    }
                    GeometryReader { g in
                        HStack(spacing: 3) {
                            Capsule().fill(LinearGradient(colors: [homeColor, homeColor.opacity(0.8)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: min(g.size.width - 11, max(8, (g.size.width - 3) * h / t)))
                            Capsule().fill(awayColor)
                        }
                    }
                    .frame(height: 18)
                }
            }
            if xg != nil || big != nil {
                HStack(spacing: 8) {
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
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill((highlight ?? Color.white).opacity(highlight == nil ? 0.06 : 0.16)))
    }
}

/// Every stat group the match centre sends (shots, passes, defence, duels, discipline).
struct StatGroupsCard: View {
    let groups: [MCStatGroup]
    let homeColor: Color
    let awayColor: Color
    @State private var open: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "list.bullet.rectangle", tint: Theme.secondary, title: L.s("All stats"))
            ForEach(groups) { g in
                Button { withAnimation(Theme.ease) { open = open == g.key ? nil : g.key } } label: {
                    HStack {
                        Text(L.s(g.title)).font(.rounded(16, .bold))
                        Spacer()
                        I20Icon(open == g.key ? "chevron.up" : "chevron.down", size: 12, weight: .bold).foregroundStyle(Theme.tertiary)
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

// MARK: - Match flow (timeline bar) + event list

struct MatchFlowCard: View {
    let game: Game
    let events: [MCEvent]
    let homeColor: Color
    let awayColor: Color
    let currentMinute: Int?

    var body: some View {
        let shown = events.filter { ["Goal", "Card", "VAR"].contains($0.type) }
        VStack(alignment: .leading, spacing: 10) {
            V2CardHeader(symbol: "waveform.path.ecg", tint: Theme.brand, title: L.s("Match flow"),
                         trailing: [game.home?.abbreviation, game.away?.abbreviation].compactMap { $0 }.joined(separator: " ▲ · ▼ "))
            GeometryReader { geo in
                let w = geo.size.width, mid = geo.size.height / 2
                let end = Double(max(90, (events.map(\.minute).max() ?? 90)))
                ZStack(alignment: .topLeading) {
                    Capsule().fill(Color.white.opacity(0.12)).frame(width: w, height: 4).position(x: w / 2, y: mid)
                    if let m = currentMinute {
                        Capsule().fill(Theme.brand).frame(width: w * min(1, Double(m) / end), height: 4)
                            .position(x: w * min(1, Double(m) / end) / 2, y: mid)
                    }
                    Rectangle().fill(Color.white.opacity(0.3)).frame(width: 1, height: 14).position(x: w * 45 / end, y: mid)
                    let lanes = Self.lanes(shown, width: w, end: end)
                    let labelled = Self.labelled(shown, width: w, end: end, lanes: lanes)
                    ForEach(shown) { e in
                        let x = w * min(1, Double(e.minute) / end)
                        let lane = CGFloat(lanes[e.id] ?? 0)
                        let showLabel = labelled.contains(e.id)
                        VStack(spacing: 2) {
                            if !e.isHome && showLabel { Text(e.clock).font(.rounded(10, .bold)).foregroundStyle(Theme.secondary).fixedSize() }
                            icon(e).frame(width: 22, height: 22)
                            if e.isHome && showLabel { Text(e.clock).font(.rounded(10, .bold)).foregroundStyle(Theme.secondary).fixedSize() }
                        }
                        .position(x: min(max(x, 12), w - 12), y: e.isHome ? mid - 22 : mid + 22)
                        .offset(x: lane * 13)
                    }
                }
            }
            .frame(height: 84)
            HStack { Text("0'"); Spacer(); Text(L.s("HT")); Spacer(); Text("90'") }
                .font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    /// Events closer than one icon width on the same side step sideways so nothing overlaps.
    static func lanes(_ events: [MCEvent], width: CGFloat, end: Double) -> [String: Int] {
        var out: [String: Int] = [:]
        for home in [true, false] {
            var lastX: CGFloat = -100; var lane = 0
            for e in events.filter({ $0.isHome == home }).sorted(by: { $0.minute < $1.minute }) {
                let x = width * min(1, Double(e.minute) / end)
                lane = (x - lastX < 20) ? lane + 1 : 0
                if lane == 0 { lastX = x }
                out[e.id] = min(lane, 3)
            }
        }
        return out
    }

    /// Minute labels that fit: a label is drawn only when it does not run into the previous label on the same side
    /// (build 10: "82'" and "90+1'" were drawn on top of each other at the right edge).
    static func labelled(_ events: [MCEvent], width: CGFloat, end: Double, lanes: [String: Int]) -> Set<String> {
        func labelW(_ e: MCEvent) -> CGFloat { CGFloat(e.clock.count) * 6.2 + 4 }
        var out = Set<String>()
        for home in [true, false] {
            var last: (x: CGFloat, w: CGFloat)?
            for e in events.filter({ $0.isHome == home && (lanes[$0.id] ?? 0) == 0 }).sorted(by: { $0.minute < $1.minute }) {
                let x: CGFloat = min(max(width * CGFloat(min(1, Double(e.minute) / end)), 12), width - 12)
                let w = labelW(e)
                if let l = last, x - l.x < (l.w + w) / 2 + 3 { continue }
                out.insert(e.id); last = (x, w)
            }
        }
        return out
    }

    @ViewBuilder private func icon(_ e: MCEvent) -> some View {
        switch e.type {
        case "Goal": EventGlyph(name: e.ownGoal ? "own_goal" : "goal", size: 20)
                .frame(width: 24, height: 24).background(Circle().fill(e.isHome ? homeColor : awayColor).opacity(0.35))
        case "Card": EventGlyph(name: e.isRed ? "red" : "yellow", size: 18)
        default: I20Icon("display", size: 11, weight: .bold).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.2))
        }
    }
}

struct EventsListCard: View {
    let game: Game
    let events: [MCEvent]
    let homeColor: Color
    let awayColor: Color
    @State private var goalsOnly = false
    var body: some View {
        let list = Self.dedupe(Array(events.filter { goalsOnly ? $0.type == "Goal" : ["Goal", "Card", "Substitution", "VAR", "Half", "MissedPenalty"].contains($0.type) }.reversed()))
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L.s("Events")).font(.rounded(20, .heavy))
                Spacer()
                Text(L.s("Goals only")).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                Toggle("", isOn: $goalsOnly.animation(Theme.ease)).labelsHidden().tint(Theme.brand).scaleEffect(0.85)
            }
            .padding(.bottom, 8)
            ForEach(list) { e in
                row(e)
                    .padding(.vertical, 10).padding(.horizontal, 8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(e.isRed ? Theme.live.opacity(0.14) : Color.clear))
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            if list.isEmpty {
                Text(L.s("Nothing yet")).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.vertical, 16)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    private func row(_ e: MCEvent) -> some View {
        let team = e.isHome ? game.home : game.away
        return HStack(alignment: .center, spacing: 10) {
            Text(e.type == "Half" ? (e.half ?? L.s("HT")) : e.clock).font(.num(15, .heavy)).monospacedDigit()
                .foregroundStyle(e.type == "Goal" ? Theme.brand : .white).frame(width: 50, alignment: .leading)
            Group {
                // v3: our colour-coded event icons.
                switch e.type {
                case "Goal": EventGlyph(name: e.ownGoal ? "own_goal" : (e.penalty ? "pen_goal" : "goal"), size: 22)
                case "Card": EventGlyph(name: e.card == "YellowRed" ? "second_yellow" : (e.isRed ? "red" : "yellow"), size: 22)
                case "Substitution": EventGlyph(name: "sub", size: 22)
                case "VAR": EventGlyph(name: "var", size: 22)
                case "MissedPenalty": EventGlyph(name: "pen_miss", size: 22)
                default: Glyph(name: "clock", size: 18).foregroundStyle(Theme.secondary)
                }
            }
            .font(.system(size: 14, weight: .bold)).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                if e.type == "Substitution", let inName = e.subIn, !inName.isEmpty {
                    // Build 15 (owner IMG_8933: "Karim Adeyemi ↔ Anthon…" cut off): in and out on their own lines.
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up").font(.system(size: 11, weight: .heavy)).foregroundStyle(DS.mint)
                        Text(inName).font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    if let outName = e.subOut, !outName.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down").font(.system(size: 11, weight: .heavy)).foregroundStyle(DS.coral)
                            Text(outName).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                } else {
                    Text(title(e)).font(.rounded(15, .bold)).lineLimit(1)
                    if let s = subtitle(e) { Text(s).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(2) }
                }
            }
            Spacer(minLength: 4)
            if e.type != "Half", let team { TeamLogo(url: team.logoURL, size: 22, fallbackText: team.abbreviation) }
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
        default: return e.half == "FT" ? L.s("Full-time") : L.s("Half-time")
        }
    }
    private func subtitle(_ e: MCEvent) -> String? {
        switch e.type {
        case "Goal":
            var parts: [String] = []
            if let a = e.assist { parts.append(L.s("Assist") + " " + a) }
            if e.penalty { parts.append(L.s("Penalty")) }
            if e.ownGoal { parts.append(L.s("Own goal")) }
            if let h = e.homeScore, let a = e.awayScore { parts.append(e.isHome ? "\(h + 1)–\(a)" : "\(h)–\(a + 1)") }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case "VAR": return e.player
        case "Half": if let h = e.homeScore, let a = e.awayScore { return "\(h)–\(a)" }; return nil
        default: return nil
        }
    }
}

// MARK: - Charts (Canvas)

struct MomentumCanvasCard: View {
    let points: [(Int, Double)]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
            .frame(height: 110)
            HStack { Text("0'"); Spacer(); Text(L.s("HT")); Spacer(); Text("90'") }.font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct XGRaceCard: View {
    let shots: [MCShot]
    let homeId: String
    let homeName: String
    let awayName: String
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let hx = shots.filter { $0.teamId == homeId }.reduce(0) { $0 + $1.xg }
        let ax = shots.filter { $0.teamId != homeId }.reduce(0) { $0 + $1.xg }
        VStack(alignment: .leading, spacing: 10) {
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
                    for g in goals { ctx.fill(Path(ellipseIn: CGRect(x: g.x - 5, y: g.y - 5, width: 10, height: 10)), with: .color(.white)) }
                }
            }
            .frame(height: 120)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct ShotMapCanvasCard: View {
    let shots: [MCShot]
    let homeId: String
    let homeName: String
    let awayName: String
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let hs = shots.filter { $0.teamId == homeId }.count
        VStack(alignment: .leading, spacing: 10) {
            V2CardHeader(symbol: "scope", tint: Theme.brand, title: L.s("Shot map"), trailing: L.f("%d · %d shots · size = xG", hs, shots.count - hs))
            Canvas { ctx, size in
                let r = CGRect(origin: .zero, size: size)
                ctx.fill(Path(roundedRect: r, cornerRadius: 12), with: .color(Color(red: 0.07, green: 0.30, blue: 0.17)))
                ctx.stroke(PitchMarkingsH().path(in: r), with: .color(.white.opacity(0.22)), lineWidth: 1)
                for s in shots {
                    let home = s.teamId == homeId
                    // Home attacks right, away attacks left.
                    let x = home ? s.x / 105 : 1 - s.x / 105
                    let y = home ? s.y / 68 : 1 - s.y / 68
                    let d = 7 + 26 * min(s.xg, 1)
                    let c = CGRect(x: x * size.width - d / 2, y: y * size.height - d / 2, width: d, height: d)
                    let color = home ? homeColor : awayColor
                    if s.type == "Goal" { ctx.fill(Path(ellipseIn: c), with: .color(color)) }
                    else { ctx.stroke(Path(ellipseIn: c), with: .color(color), lineWidth: 1.5) }
                }
            }
            .frame(height: 210)
            HStack(spacing: 12) {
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

/// Win probability as a Canvas area (US sports). Drawn once per update.
struct WinProbCanvasCard: View {
    let game: Game
    let values: [Double]
    let awayColor: Color
    let homeColor: Color
    var body: some View {
        let last = values.last ?? 0.5
        VStack(alignment: .leading, spacing: 10) {
            V2CardHeader(symbol: "percent", tint: Theme.brand, title: L.s("Win probability"),
                         trailing: "\(game.home?.abbreviation ?? "") \(Int((last * 100).rounded()))%")
            HStack {
                HStack(spacing: 6) { Circle().fill(awayColor).frame(width: 10, height: 10).overlay(Circle().strokeBorder(.white.opacity(0.5)))
                    Text("\(game.away?.abbreviation ?? "") \(Int(((1 - last) * 100).rounded()))%") }
                Spacer()
                HStack(spacing: 6) { Text("\(game.home?.abbreviation ?? "") \(Int((last * 100).rounded()))%")
                    Circle().fill(homeColor).frame(width: 10, height: 10).overlay(Circle().strokeBorder(.white.opacity(0.5))) }
            }
            .font(.num(28, .heavy)).monospacedDigit().foregroundStyle(.white)
            Canvas { ctx, size in
                guard values.count > 1 else { return }
                let mid = size.height / 2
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
                ctx.stroke(line, with: .color(.white), lineWidth: 2)
            }
            .frame(height: 150)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

extension Int { var cgf: CGFloat { CGFloat(self) } }
extension Double { var cgf: CGFloat { CGFloat(self) } }

// MARK: - Match info + referee

struct MatchInfoCard: View {
    let info: MCInfo
    let weather: MCWeather?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "info.circle.fill", tint: Theme.secondary, title: L.s("Match info"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                if let v = info.venue { tile(L.s("Venue"), v, [info.city, info.capacity.map { L.f("%@ seats", $0.formatted()) }].compactMap { $0 }.joined(separator: " · ")) }
                if let a = info.attendance { tile(L.s("Attendance"), a.formatted(), info.capacity.map { L.f("%d%% full", Int(Double(a) / Double(max($0, 1)) * 100)) } ?? "") }
                if let k = info.kickoff { tile(L.s("Kick-off"), k.formatted(date: .omitted, time: .shortened), k.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(L.language.locale))) }
                if let w = weather { tile(L.s("Weather"), "\(Int(w.temp.rounded()))°C" + (w.desc.map { " · " + L.s($0) } ?? ""),
                                         [w.humidity.map { L.f("Humidity %d%%", $0) }, w.wind.map { L.f("wind %@ m/s", String(format: "%.0f", $0)) }].compactMap { $0 }.joined(separator: " · ")) }
            }
        }
        .card()
    }
    private func tile(_ t: String, _ v: String, _ s: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(t).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            Text(v).font(.rounded(17, .bold)).lineLimit(2).minimumScaleFactor(0.7)
            if !s.isEmpty { Text(s).font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

struct RefereeCard: View {
    let ref: MCReferee
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            V2CardHeader(symbol: "person.fill.checkmark", tint: Theme.gold, title: L.s("Referee"),
                         trailing: ref.matches.map { L.f("Last %d league matches", $0) })
            HStack(spacing: 12) {
                Circle().fill(Color.white.opacity(0.1)).frame(width: 52, height: 52)
                    .overlay(Text(ref.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()).font(.rounded(18, .heavy)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(ref.name).font(.rounded(19, .heavy))
                    Text([ref.country, ref.matches.map { L.f("%d matches", $0) }].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                }
            }
            HStack(alignment: .top, spacing: 16) {
                if let y = ref.yellows { meter(String(format: "%.2f", y), L.s("yellows / match"), fill: ref.yellowsFill, avg: ref.yellowsAvg, color: Theme.gold) }
                if let f = ref.fouls { meter(String(format: "%.2f", f), L.s("fouls / match"), fill: ref.foulsFill, avg: ref.foulsAvg, color: Color(red: 1, green: 0.62, blue: 0.2)) }
            }
            HStack(alignment: .top, spacing: 16) {
                if let r = ref.reds { big("\(r)", L.s("red cards")) }
                if let p = ref.penalties { big("\(p)", L.s("penalties given")) }
            }
        }
        .card()
    }
    private func meter(_ v: String, _ t: String, fill: Double?, avg: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(v).font(.num(30, .heavy)).monospacedDigit()
            Text(t).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
            // The league-average tick is 12 pt tall, so the row is 12 pt (bar 6 pt, centred) and nothing overlaps the label below.
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1)).frame(height: 6)
                    Capsule().fill(color).frame(width: g.size.width * min(1, (fill ?? 0) / 100), height: 6)
                    Rectangle().fill(.white).frame(width: 2, height: 12).offset(x: g.size.width * 0.5 - 1)
                }
                .frame(height: 12)
            }
            .frame(height: 12)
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
        VStack(spacing: 14) {
            if let h = mc?.h2h, h.count == 3, h.reduce(0, +) > 0 {
                let total = Double(h.reduce(0, +))
                VStack(alignment: .leading, spacing: 12) {
                    V2CardHeader(symbol: "person.2.fill", tint: Theme.brand, title: L.s("All-time record"), trailing: L.f("%d matches", Int(total)))
                    HStack {
                        stat("\(h[0])", game.home?.shortName ?? "", homeColor)
                        stat("\(h[1])", L.s("Draws"), Theme.secondary)
                        stat("\(h[2])", game.away?.shortName ?? "", awayColor)
                    }
                    GeometryReader { g in
                        HStack(spacing: 3) {
                            Capsule().fill(homeColor).frame(width: max(4, (g.size.width - 6) * Double(h[0]) / total))
                            Capsule().fill(Color.white.opacity(0.35)).frame(width: max(4, (g.size.width - 6) * Double(h[1]) / total))
                            Capsule().fill(awayColor)
                        }
                    }
                    .frame(height: 12)
                }
                .environment(\.layoutDirection, .leftToRight)
                .card()
            }
            if let ms = mc?.h2hMatches, !ms.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    V2CardHeader(symbol: "clock.arrow.circlepath", tint: Theme.brand, title: L.s("Last 5 meetings")).padding(.bottom, 8)
                    ForEach(ms) { m in
                        let t = ResultTone.pair(text: m.score)
                        HStack(spacing: 8) {
                            Text(m.date.map { $0.formatted(.dateTime.month(.abbreviated).day().year().locale(L.language.locale)) } ?? "").font(.rounded(13, .semibold))
                                .foregroundStyle(Theme.tertiary).frame(width: 96, alignment: .leading)
                            Text(ClubName.short(m.home, game: game)).font(.rounded(15, t.0.weight(.semibold))).lineLimit(1).minimumScaleFactor(0.8).opacity(t.0.opacity).frame(maxWidth: .infinity, alignment: .trailing)
                            ToneScore(text: m.score, size: 17).frame(width: 56)
                            Text(ClubName.short(m.away, game: game)).font(.rounded(15, t.1.weight(.semibold))).lineLimit(1).minimumScaleFactor(0.8).opacity(t.1.opacity).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 11)
                        Rectangle().fill(Theme.hairline).frame(height: 1)
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                .card()
            } else if let d = detail {
                HeadToHeadCard(game: game, detail: d)
            }
            if let f = mc?.form, f.count == 2, !f[0].isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    V2CardHeader(symbol: "flame.fill", tint: Color(red: 1, green: 0.62, blue: 0.2), title: L.s("Form going in"), trailing: L.s("Last 5, newest first"))
                    formRow(game.home, f[0])
                    formRow(game.away, f[1])
                }
                .environment(\.layoutDirection, .leftToRight)
                .card()
            }
        }
    }
    private func stat(_ v: String, _ t: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.num(30, .heavy)).foregroundStyle(c.readable).monospacedDigit()
            Text(t).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
    private func formRow(_ c: Competitor?, _ f: [String]) -> some View {
        Group {
            if let c {
                NavigationLink(value: TeamRef(leagueKey: game.leagueKey, teamId: c.id)) { formRowBody(c, f).contentShape(Rectangle()) }
                    .buttonStyle(PressableRowStyle())
            } else { formRowBody(c, f) }
        }
    }
    private func formRowBody(_ c: Competitor?, _ f: [String]) -> some View {
        HStack(spacing: 8) {
            TeamLogo(url: c?.logoURL, size: 24, fallbackText: c?.abbreviation ?? "")
            Text(c?.displayShort ?? "").font(.rounded(16, .bold)).lineLimit(1).frame(width: 110, alignment: .leading)
            Spacer(minLength: 0)
            ForEach(Array(f.prefix(5).enumerated()), id: \.offset) { _, r in
                Text(L.s(r)).font(.rounded(14, .heavy)).foregroundStyle(.white).frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(r == "W" ? Color(red: 0.13, green: 0.62, blue: 0.36) : r == "L" ? Color(red: 0.86, green: 0.24, blue: 0.22) : Color.white.opacity(0.25)))
            }
        }
    }
}

// MARK: - In-app event toast (mockup notif 08)

struct EventToast: View {
    let event: LiveEvent
    let game: Game
    var body: some View {
        let team: Competitor? = event.isHome.map { $0 ? game.home : game.away } ?? nil
        HStack(spacing: 10) {
            if let team { TeamLogo(url: team.logoURL, size: 30, fallbackText: team.abbreviation) }
            else { I20Icon(event.kind.symbol, size: 16, weight: .bold).foregroundStyle(event.kind.tint).frame(width: 30, height: 30) }
            VStack(alignment: .leading, spacing: 1) {
                Text(NotifCatalog.event(event.key)?.title.uppercased() ?? event.kind.title.uppercased())
                    .font(.rounded(12, .heavy)).foregroundStyle(event.kind.tint)
                Text(GameText.status(game)).font(.rounded(14, .bold)).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text("\(game.leftSide?.score ?? "") – \(game.rightSide?.score ?? "")").font(.num(22, .heavy)).monospacedDigit()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Capsule().fill(DS.s2))
        .overlay(Capsule().strokeBorder(event.kind.tint.opacity(0.5)))
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 14)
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
