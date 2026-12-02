import SwiftUI

// MARK: - Live pitch (build 7, rebuilt for build 30 as a "live court")
//
// A small live 2D pitch for live soccer games, drawn only from what the relay's match data already serves:
//   • attacking momentum (per-minute pressure values)  → the glowing pressure zone + attack arrow + pressure strip
//   • the shot map (position, minute, xG, on target, goal) → shot dots where they were taken (goals ringed in gold)
//   • the event list (goals, cards, VAR)                 → markers on a 0–90' timeline under the pitch
// Nothing is invented: there is no ball-tracking feed, so the zone is labelled as pressure, and whenever one of the
// three feeds is missing the card says so ("Partial data") and simply leaves that layer out. Redrawn only when new
// data arrives (no looping animation).

enum LivePitchData {
    /// Which of the three feeds this match has right now.
    struct Feeds: Equatable { let momentum: Bool; let shots: Bool; let events: Bool
        var any: Bool { momentum || shots || events }
        var all: Bool { momentum && shots && events }
    }
    static func feeds(_ m: MatchCenterData) -> Feeds {
        Feeds(momentum: !m.momentum.isEmpty, shots: !m.shots.isEmpty,
              events: m.events.contains { keyTypes.contains($0.type) })
    }
    static let keyTypes: Set<String> = ["Goal", "Card", "VAR"]
    /// The live pitch is offered on live soccer games once any real feed has arrived.
    static func available(_ g: Game, _ m: MatchCenterData?) -> Bool {
        guard g.sport == .soccer, g.isLive, let m else { return false }
        return feeds(m).any
    }
    /// Average of the last four momentum minutes: −100 (away) … 100 (home).
    static func pressure(_ m: MatchCenterData) -> Double? {
        let recent = m.momentum.suffix(4).map(\.1)
        guard !recent.isEmpty else { return nil }
        return recent.reduce(0, +) / Double(recent.count)
    }
    static func minute(_ g: Game, _ m: MatchCenterData) -> Int {
        if let s = g.clockSeconds { return Int(s / 60) }
        return max(m.momentum.last?.0 ?? 0, m.shots.map(\.minute).max() ?? 0, m.events.map(\.minute).max() ?? 0)
    }
    /// One honest line on what the pitch is built from (and what is missing).
    static func sourceLine(_ f: Feeds) -> String {
        if f.all { return L.s("Built from live momentum, shots and match events. Not player tracking.") }
        var have: [String] = []
        if f.momentum { have.append(L.s("momentum")) }
        if f.shots { have.append(L.s("shots")) }
        if f.events { have.append(L.s("events")) }
        return L.f("Partial data: this match only sends %@ so far. Not player tracking.", have.joined(separator: L.isArabic ? "، " : ", "))
    }
}

/// The Pitch tab: the full live court.
struct PitchTrackerCard: View {
    let game: Game
    let mc: MatchCenterData?
    let homeColor: Color
    let awayColor: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let m = mc, let hid = m.home?.id, LivePitchData.feeds(m).any {
            let f = LivePitchData.feeds(m)
            let value = LivePitchData.pressure(m)
            let minute = LivePitchData.minute(game, m)
            LazyVStack(alignment: .leading, spacing: 12.5) {
                VStack(alignment: .leading, spacing: 10.5) {
                    HStack(spacing: 9) {
                        V2CardHeader(symbol: "sportscourt.fill", tint: Theme.brand, title: L.s("Live pitch"), trailing: "\(minute)'")
                    }
                    if !f.all { PartialDataChip() }
                    if let value {
                        let push = value >= 0
                        HStack(spacing: 7.5) {
                            Circle().fill(push ? homeColor : awayColor).frame(width: 9, height: 9)
                            Text(Self.phase(value, team: (push ? game.home : game.away)?.shortName ?? ""))
                                .font(.rounded(17, .heavy)).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer()
                        }
                    }
                    TrackerPitch(value: value ?? 0, showZone: value != nil, shots: m.shots, minute: minute, homeId: hid,
                                 homeColor: homeColor, awayColor: awayColor,
                                 homeName: game.home?.abbreviation ?? "", awayName: game.away?.abbreviation ?? "")
                        .aspectRatio(1.55, contentMode: .fit)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: value ?? 0)
                        .environment(\.layoutDirection, .leftToRight)
                        .accessibilityElement()
                        .accessibilityLabel(Self.a11y(game: game, m: m, value: value))
                    PitchLegend(showZone: value != nil, showShots: f.shots)
                    if f.momentum {
                        Text(L.s("Attacking momentum")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                        PressureStrip(points: Array(m.momentum.suffix(15)), homeColor: homeColor, awayColor: awayColor)
                            .frame(height: 30.5)
                            .environment(\.layoutDirection, .leftToRight)
                    }
                }
                .card()
                if f.shots || f.events {
                    VStack(alignment: .leading, spacing: 10.5) {
                        V2CardHeader(symbol: "timeline.selection", tint: Theme.gold, title: L.s("Key events"))
                        if f.shots { ShotTally(game: game, m: m, homeId: hid, homeColor: homeColor, awayColor: awayColor) }
                        EventTimeline(events: m.events, shots: m.shots, homeId: hid, minute: minute, homeColor: homeColor, awayColor: awayColor,
                                      homeName: game.home?.abbreviation ?? "", awayName: game.away?.abbreviation ?? "")
                            .frame(height: 74)
                            .environment(\.layoutDirection, .leftToRight)
                        if let e = m.events.last(where: { LivePitchData.keyTypes.contains($0.type) }) {
                            LastEventRow(e: e, game: game)
                        }
                    }
                    .card()
                }
                Text(LivePitchData.sourceLine(f))
                    .font(.rounded(11, .medium)).foregroundStyle(Theme.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        } else if mc == nil {
            SkeletonCard(lines: 4)
        } else if game.isLive {
            EmptyCard(title: L.s("Live pitch starts shortly"), subtitle: L.s("It fills in once the match data starts flowing.")).card()
        } else {
            EmptyCard(title: L.s("Live pitch is shown during the match")).card()
        }
    }

    static func phase(_ value: Double, team: String) -> String {
        let strength = min(1, abs(value) / 70)
        if strength > 0.7 { return L.f("%@ camped in attack", team) }
        if strength > 0.35 { return L.f("%@ on the front foot", team) }
        if strength > 0.12 { return L.f("%@ have more of the ball", team) }
        return L.s("Even spell in midfield")
    }

    static func a11y(game: Game, m: MatchCenterData, value: Double?) -> String {
        var parts = [L.s("Live pitch")]
        if let value { parts.append(phase(value, team: (value >= 0 ? game.home : game.away)?.shortName ?? "")) }
        if let hid = m.home?.id {
            let h = m.shots.filter { $0.teamId == hid }.count, a = m.shots.count - h
            if !m.shots.isEmpty { parts.append(L.f("Shots %d – %d", h, a)) }
        }
        return parts.joined(separator: ". ")
    }
}

/// Build 30: the small live pitch at the top of a live soccer game's Summary. Tap opens the Pitch tab.
struct LivePitchMini: View {
    let game: Game
    let mc: MatchCenterData
    let homeColor: Color
    let awayColor: Color
    let open: () -> Void

    var body: some View {
        let f = LivePitchData.feeds(mc)
        let value = LivePitchData.pressure(mc)
        let minute = LivePitchData.minute(game, mc)
        Button { Haptics.select(); open() } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7.5) {
                    LiveDotMini()
                    Text(L.s("Live pitch")).font(.rounded(16, .heavy))
                    if !f.all { PartialDataChip(compact: true) }
                    Spacer(minLength: 4)
                    if let value {
                        Text(PitchTrackerCard.phase(value, team: (value >= 0 ? game.home : game.away)?.abbreviation ?? ""))
                            .font(.rounded(12.5, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    Image(systemName: L.isRTL ? "chevron.left" : "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.tertiary)
                }
                if let hid = mc.home?.id {
                    TrackerPitch(value: value ?? 0, showZone: value != nil, shots: mc.shots, minute: minute, homeId: hid,
                                 homeColor: homeColor, awayColor: awayColor,
                                 homeName: game.home?.abbreviation ?? "", awayName: game.away?.abbreviation ?? "", compact: true)
                        .aspectRatio(2.3, contentMode: .fit)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            .card(padding: 12.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityLabel(PitchTrackerCard.a11y(game: game, m: mc, value: value))
        .accessibilityHint(L.s("Opens the live pitch"))
    }
}

private struct LiveDotMini: View {
    var body: some View { Circle().fill(Theme.live).frame(width: 7.5, height: 7.5) }
}

/// "Partial data" — shown whenever momentum, shots or events are missing for this match.
struct PartialDataChip: View {
    var compact = false
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: compact ? 9.5 : 11, weight: .bold))
            Text(L.s("Partial data")).font(.rounded(compact ? 10.5 : 12, .bold)).lineLimit(1)
        }
        .foregroundStyle(DS.amber)
        .padding(.horizontal, compact ? 6 : 8).padding(.vertical, compact ? 2.5 : 4)
        .background(Capsule().fill(DS.amber.opacity(0.14)))
    }
}

/// Horizontal pitch: home attacks to the right. The glow sits where the pressure is (only with momentum data);
/// shot dots are the real shot positions (the last 10 minutes bright, earlier ones faded, goals ringed in gold).
struct TrackerPitch: View, Animatable {
    var value: Double
    var showZone: Bool = true
    let shots: [MCShot]
    var minute: Int = 0
    let homeId: String
    let homeColor: Color
    let awayColor: Color
    let homeName: String
    let awayName: String
    var compact = false
    var animatableData: Double { get { value } set { value = newValue } }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let inset: CGFloat = compact ? 6 : 8
            let r = CGRect(x: inset, y: inset, width: w - inset * 2, height: h - inset * 2)
            let lw: CGFloat = compact ? 1 : 1.3
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: compact ? 12 : 16.5),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.07, green: 0.28, blue: 0.16)]), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
            for i in 0..<8 where i % 2 == 0 {
                ctx.fill(Path(CGRect(x: r.minX + r.width * CGFloat(i) / 8, y: r.minY, width: r.width / 8, height: r.height)), with: .color(.white.opacity(0.03)))
            }
            // Pressure zone (momentum only).
            let x = r.minX + r.width * CGFloat(0.5 + max(-1, min(1, value / 100)) * 0.42)
            if showZone {
                let col = value >= 0 ? homeColor : awayColor
                let gr = r.height * 0.55
                ctx.fill(Path(ellipseIn: CGRect(x: x - gr, y: r.midY - gr, width: gr * 2, height: gr * 2)),
                         with: .radialGradient(Gradient(colors: [col.opacity(0.75), col.opacity(0.25), .clear]),
                                               center: CGPoint(x: x, y: r.midY), startRadius: 4, endRadius: gr))
            }
            let line = GraphicsContext.Shading.color(.white.opacity(0.5))
            ctx.stroke(Path(r), with: line, lineWidth: lw)
            var mid = Path(); mid.move(to: CGPoint(x: r.midX, y: r.minY)); mid.addLine(to: CGPoint(x: r.midX, y: r.maxY)); ctx.stroke(mid, with: line, lineWidth: lw)
            let cr = r.height * 0.13
            ctx.stroke(Path(ellipseIn: CGRect(x: r.midX - cr, y: r.midY - cr, width: cr * 2, height: cr * 2)), with: line, lineWidth: lw)
            for left in [true, false] {
                let bw = r.width * 16.5 / 105, bh = r.height * 40.3 / 68
                ctx.stroke(Path(CGRect(x: left ? r.minX : r.maxX - bw, y: r.midY - bh / 2, width: bw, height: bh)), with: line, lineWidth: lw)
                let sw = r.width * 5.5 / 105, sh = r.height * 18.3 / 68
                ctx.stroke(Path(CGRect(x: left ? r.minX : r.maxX - sw, y: r.midY - sh / 2, width: sw, height: sh)), with: line, lineWidth: lw)
                let gh = r.height * 7.3 / 68
                ctx.fill(Path(CGRect(x: left ? r.minX - 3 : r.maxX, y: r.midY - gh / 2, width: 3, height: gh)), with: .color(.white.opacity(0.7)))
            }
            // Attack arrow (momentum only).
            if showZone, abs(value) > 12 {
                let dir: CGFloat = value >= 0 ? 1 : -1
                let len: CGFloat = compact ? 18 : 26
                var a = Path()
                let ax = x + dir * len
                a.move(to: CGPoint(x: x - dir * 6, y: r.midY)); a.addLine(to: CGPoint(x: ax, y: r.midY))
                a.move(to: CGPoint(x: ax - dir * 9, y: r.midY - 7)); a.addLine(to: CGPoint(x: ax, y: r.midY)); a.addLine(to: CGPoint(x: ax - dir * 9, y: r.midY + 7))
                ctx.stroke(a, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: compact ? 2.4 : 3, lineCap: .round, lineJoin: .round))
            }
            // Shots where they were taken (home attack right, away attack left).
            for s in shots {
                let home = s.teamId == homeId
                let sx = home ? r.minX + r.width * CGFloat(s.x / 105) : r.maxX - r.width * CGFloat(s.x / 105)
                let sy = home ? r.minY + r.height * CGFloat(s.y / 68) : r.maxY - r.height * CGFloat(s.y / 68)
                let recent = minute - s.minute <= 10
                let base: CGFloat = compact ? 5 : 7
                let d: CGFloat = s.isGoal ? base + 5 : base + CGFloat(min(0.6, max(0, s.xg))) * 6
                let rect = CGRect(x: sx - d / 2, y: sy - d / 2, width: d, height: d)
                ctx.fill(Path(ellipseIn: rect), with: .color((home ? homeColor : awayColor).opacity(recent || s.isGoal ? 1 : 0.45)))
                ctx.stroke(Path(ellipseIn: rect), with: .color(s.isGoal ? Theme.gold : .white.opacity(recent ? (s.onTarget ? 0.95 : 0.55) : 0.3)),
                           lineWidth: s.isGoal ? 2.5 : 1)
            }
            if !compact {
                ctx.draw(Text(awayName).font(.rounded(12, .heavy)).foregroundColor(.white.opacity(0.7)), at: CGPoint(x: r.minX + 28, y: r.minY + 14))
                ctx.draw(Text(homeName).font(.rounded(12, .heavy)).foregroundColor(.white.opacity(0.7)), at: CGPoint(x: r.maxX - 28, y: r.minY + 14))
            }
        }
        .accessibilityHidden(true)
    }
}

/// What the marks on the pitch mean.
private struct PitchLegend: View {
    let showZone: Bool
    let showShots: Bool
    var body: some View {
        HStack(spacing: 12) {
            if showZone { item(AnyView(Circle().fill(Color.white.opacity(0.35)).blur(radius: 2)), L.s("Pressure zone")) }
            if showShots {
                item(AnyView(Circle().fill(Color.white.opacity(0.85))), L.s("Shot"))
                item(AnyView(Circle().strokeBorder(Theme.gold, lineWidth: 2)), L.s("Goal"))
            }
            Spacer(minLength: 0)
        }
        .font(.rounded(11.5, .semibold)).foregroundStyle(Theme.secondary)
    }
    private func item(_ mark: AnyView, _ t: String) -> some View {
        HStack(spacing: 4.5) { mark.frame(width: 9, height: 9); Text(t).lineLimit(1) }
    }
}

/// Shots (on target) and xG per side, from the shot map.
private struct ShotTally: View {
    let game: Game
    let m: MatchCenterData
    let homeId: String
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let hs = m.shots.filter { $0.teamId == homeId }
        let aws = m.shots.filter { $0.teamId != homeId }
        HStack(spacing: 8) {
            side(game.home?.abbreviation ?? "", hs, homeColor)
            Spacer(minLength: 4)
            side(game.away?.abbreviation ?? "", aws, awayColor)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
    private func side(_ name: String, _ s: [MCShot], _ c: Color) -> some View {
        let xg = s.reduce(0) { $0 + $1.xg }
        return HStack(spacing: 6) {
            Circle().fill(c).frame(width: 8, height: 8)
            Text(name).font(.rounded(13, .heavy))
            Text(L.f("Shots %d (%d on target)", s.count, s.filter(\.onTarget).count)).font(.rounded(12.5, .semibold)).foregroundStyle(Theme.secondary)
            Text("xG " + String(format: "%.2f", xg)).font(.num(12.5, .bold)).monospacedDigit().foregroundStyle(Theme.secondary)
        }
        .lineLimit(1).minimumScaleFactor(0.75)
    }
}

/// 0–90' (or longer) line: home events above, away below. Goals = ball, cards = card shapes, VAR = tag,
/// shots = small ticks. Only real events from the match data.
private struct EventTimeline: View {
    let events: [MCEvent]
    let shots: [MCShot]
    let homeId: String
    let minute: Int
    let homeColor: Color
    let awayColor: Color
    let homeName: String
    let awayName: String
    var body: some View {
        Canvas { ctx, size in
            let left: CGFloat = 32, right: CGFloat = 6
            let w = size.width - left - right
            let mid = size.height / 2
            let end = Double(max(90, minute, (events.map { $0.minute + ($0.added ?? 0) }.max() ?? 0)))
            func xAt(_ m: Int, _ added: Int?) -> CGFloat { left + w * CGFloat(min(1, Double(m + (added ?? 0)) / end)) }
            // Axis + elapsed part.
            var axis = Path(); axis.move(to: CGPoint(x: left, y: mid)); axis.addLine(to: CGPoint(x: left + w, y: mid))
            ctx.stroke(axis, with: .color(.white.opacity(0.18)), lineWidth: 2)
            var done = Path(); done.move(to: CGPoint(x: left, y: mid)); done.addLine(to: CGPoint(x: xAt(minute, nil), y: mid))
            ctx.stroke(done, with: .color(Theme.brand.opacity(0.8)), lineWidth: 2)
            for t in [45, 90] where Double(t) <= end {
                let x = xAt(t, nil)
                var p = Path(); p.move(to: CGPoint(x: x, y: mid - 5)); p.addLine(to: CGPoint(x: x, y: mid + 5))
                ctx.stroke(p, with: .color(.white.opacity(0.35)), lineWidth: 1)
                ctx.draw(Text("\(t)'").font(.rounded(11, .semibold)).foregroundColor(.white.opacity(0.45)), at: CGPoint(x: x, y: mid + 12))
            }
            ctx.draw(Text(homeName).font(.rounded(10.5, .heavy)).foregroundColor(.white.opacity(0.75)), at: CGPoint(x: 15, y: mid - 18))
            ctx.draw(Text(awayName).font(.rounded(10.5, .heavy)).foregroundColor(.white.opacity(0.75)), at: CGPoint(x: 15, y: mid + 18))
            // Shots as small ticks.
            for s in shots where !s.isGoal {
                let home = s.teamId == homeId
                let x = xAt(s.minute, s.added)
                var p = Path(); p.move(to: CGPoint(x: x, y: mid + (home ? -3 : 3))); p.addLine(to: CGPoint(x: x, y: mid + (home ? -10 : 10)))
                ctx.stroke(p, with: .color((home ? homeColor : awayColor).opacity(s.onTarget ? 0.95 : 0.5)), lineWidth: 2)
            }
            // Key events.
            for e in events where LivePitchData.keyTypes.contains(e.type) {
                let x = xAt(e.minute, e.added)
                let y = mid + (e.isHome ? -22 : 22)
                switch e.type {
                case "Goal":
                    let d: CGFloat = 13
                    let rect = CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)
                    ctx.fill(Path(ellipseIn: rect), with: .color(.white))
                    ctx.stroke(Path(ellipseIn: rect), with: .color(Theme.gold), lineWidth: 2)
                    ctx.draw(Text("⚽︎").font(.system(size: 8.5)), at: CGPoint(x: x, y: y))
                case "Card":
                    let rect = CGRect(x: x - 4, y: y - 6, width: 8, height: 12)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(e.isRed ? Color(red: 0.92, green: 0.2, blue: 0.2) : Color(red: 1, green: 0.84, blue: 0.1)))
                default:
                    let rect = CGRect(x: x - 9, y: y - 6, width: 18, height: 12)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Color.white.opacity(0.2)))
                    ctx.draw(Text("VAR").font(.rounded(7, .black)).foregroundColor(.white), at: CGPoint(x: x, y: y))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct LastEventRow: View {
    let e: MCEvent
    let game: Game
    var body: some View {
        HStack(spacing: 7.5) {
            Text(e.clock).font(.num(14, .heavy)).monospacedDigit().foregroundStyle(Theme.brand)
            Text(text).font(.rounded(14, .semibold)).lineLimit(1)
            Spacer()
            let t = e.isHome ? game.home : game.away
            TeamLogo(url: t?.logoURL, size: 18, fallbackText: t?.abbreviation ?? "")
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10.5, style: .continuous).fill(Color.white.opacity(0.06)))
    }
    private var text: String {
        switch e.type {
        case "Goal": return L.s("GOAL") + " · " + (e.player ?? "")
        case "Card": return (e.isRed ? L.s("Red card") : L.s("Yellow card")) + " · " + (e.player ?? "")
        default: return L.s("VAR") + (e.varText.map { " · " + L.s($0) } ?? "")
        }
    }
}

/// Last minutes of momentum as small bars (home up, away down).
struct PressureStrip: View {
    let points: [(Int, Double)]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        Canvas { ctx, size in
            guard !points.isEmpty else { return }
            let bw = size.width / CGFloat(points.count)
            let mid = size.height / 2
            for (i, p) in points.enumerated() {
                let hgt = CGFloat(min(abs(p.1), 100) / 100) * (mid - 1)
                let rect = p.1 >= 0 ? CGRect(x: CGFloat(i) * bw + 1, y: mid - hgt, width: bw - 2, height: hgt)
                                    : CGRect(x: CGFloat(i) * bw + 1, y: mid, width: bw - 2, height: hgt)
                ctx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(p.1 >= 0 ? homeColor : awayColor))
            }
            var l = Path(); l.move(to: CGPoint(x: 0, y: mid)); l.addLine(to: CGPoint(x: size.width, y: mid))
            ctx.stroke(l, with: .color(.white.opacity(0.2)), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}
