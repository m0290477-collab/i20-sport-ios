import SwiftUI

/// Live pitch view (approximate): where the pressure is right now, from the match momentum and the latest
/// events, redrawn only when new data arrives (no looping animation). Clearly labelled as illustrative.
struct PitchTrackerCard: View {
    let game: Game
    let mc: MatchCenterData?
    let homeColor: Color
    let awayColor: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let m = mc, !m.momentum.isEmpty, let hid = m.home?.id {
            let now = m.momentum.last ?? (0, 0)
            let recent = m.momentum.suffix(4).map(\.1)
            let value = recent.isEmpty ? 0 : recent.reduce(0, +) / Double(recent.count)   // -100 (away) … 100 (home)
            let homePush = value >= 0
            let strength = min(1, abs(value) / 70)
            let minute = game.clockSeconds.map { Int($0 / 60) } ?? now.0
            let shots = m.shots.filter { $0.minute >= minute - 10 }
            let last = m.events.last { ["Goal", "Card", "Substitution", "VAR"].contains($0.type) }
            VStack(alignment: .leading, spacing: 10.5) {
                V2CardHeader(symbol: "sportscourt.fill", tint: Theme.brand, title: L.s("Live pitch"), trailing: "\(minute)'")
                HStack(spacing: 7.5) {
                    Circle().fill(homePush ? homeColor : awayColor).frame(width: 9, height: 9)
                    Text(phase(strength: strength, team: (homePush ? game.home : game.away)?.shortName ?? ""))
                        .font(.rounded(17, .heavy)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                }
                TrackerPitch(value: value, shots: shots, homeId: hid, homeColor: homeColor, awayColor: awayColor,
                             homeName: game.home?.abbreviation ?? "", awayName: game.away?.abbreviation ?? "")
                    .aspectRatio(1.55, contentMode: .fit)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: value)
                    .environment(\.layoutDirection, .leftToRight)
                PressureStrip(points: Array(m.momentum.suffix(15)), homeColor: homeColor, awayColor: awayColor)
                    .frame(height: 30.5)
                    .environment(\.layoutDirection, .leftToRight)
                if let e = last {
                    HStack(spacing: 7.5) {
                        Text(e.clock).font(.num(14, .heavy)).monospacedDigit().foregroundStyle(Theme.brand)
                        Text(lastText(e)).font(.rounded(14, .semibold)).lineLimit(1)
                        Spacer()
                        let t = e.isHome ? game.home : game.away
                        TeamLogo(url: t?.logoURL, size: 18, fallbackText: t?.abbreviation ?? "")
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 10.5, style: .continuous).fill(Color.white.opacity(0.06)))
                }
                Text(L.s("Illustrative: built from match momentum and events, not player tracking. Updates every few seconds."))
                    .font(.rounded(11, .medium)).foregroundStyle(Theme.tertiary)
            }
            .card()
        } else if mc == nil {
            SkeletonCard(lines: 4)
        } else if game.isLive {
            EmptyCard(title: L.s("Live pitch starts shortly"), subtitle: L.s("It fills in once the match data starts flowing.")).card()
        } else {
            EmptyCard(title: L.s("Live pitch is shown during the match")).card()
        }
    }

    private func phase(strength: Double, team: String) -> String {
        if strength > 0.7 { return L.f("%@ camped in attack", team) }
        if strength > 0.35 { return L.f("%@ on the front foot", team) }
        if strength > 0.12 { return L.f("%@ have more of the ball", team) }
        return L.s("Even spell in midfield")
    }

    private func lastText(_ e: MCEvent) -> String {
        switch e.type {
        case "Goal": return L.s("GOAL") + " · " + (e.player ?? "")
        case "Card": return (e.isRed ? L.s("Red card") : L.s("Yellow card")) + " · " + (e.player ?? "")
        case "Substitution": return L.s("Substitution") + " · " + (e.subIn ?? "")
        default: return L.s("VAR") + (e.varText.map { " · " + L.s($0) } ?? "")
        }
    }
}

/// Horizontal pitch: home attacks to the right. The glow sits where the pressure is.
struct TrackerPitch: View, Animatable {
    var value: Double
    let shots: [MCShot]
    let homeId: String
    let homeColor: Color
    let awayColor: Color
    let homeName: String
    let awayName: String
    var animatableData: Double { get { value } set { value = newValue } }

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let r = CGRect(x: 8, y: 8, width: w - 16, height: h - 16)
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 16.5),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.07, green: 0.28, blue: 0.16)]), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
            for i in 0..<8 where i % 2 == 0 {
                ctx.fill(Path(CGRect(x: r.minX + r.width * CGFloat(i) / 8, y: r.minY, width: r.width / 8, height: r.height)), with: .color(.white.opacity(0.03)))
            }
            // Pressure glow.
            let x = r.minX + r.width * CGFloat(0.5 + max(-1, min(1, value / 100)) * 0.42)
            let col = value >= 0 ? homeColor : awayColor
            let glow = CGRect(x: x - r.height * 0.55, y: r.midY - r.height * 0.55, width: r.height * 1.1, height: r.height * 1.1)
            ctx.fill(Path(ellipseIn: glow), with: .radialGradient(Gradient(colors: [col.opacity(0.75), col.opacity(0.25), .clear]),
                                                                    center: CGPoint(x: x, y: r.midY), startRadius: 4, endRadius: r.height * 0.55))
            let line = GraphicsContext.Shading.color(.white.opacity(0.5))
            ctx.stroke(Path(r), with: line, lineWidth: 1.3)
            var mid = Path(); mid.move(to: CGPoint(x: r.midX, y: r.minY)); mid.addLine(to: CGPoint(x: r.midX, y: r.maxY)); ctx.stroke(mid, with: line, lineWidth: 1.3)
            let cr = r.height * 0.13
            ctx.stroke(Path(ellipseIn: CGRect(x: r.midX - cr, y: r.midY - cr, width: cr * 2, height: cr * 2)), with: line, lineWidth: 1.3)
            for left in [true, false] {
                let bw = r.width * 16.5 / 105, bh = r.height * 40.3 / 68
                let box = CGRect(x: left ? r.minX : r.maxX - bw, y: r.midY - bh / 2, width: bw, height: bh)
                ctx.stroke(Path(box), with: line, lineWidth: 1.3)
                let sw = r.width * 5.5 / 105, sh = r.height * 18.3 / 68
                ctx.stroke(Path(CGRect(x: left ? r.minX : r.maxX - sw, y: r.midY - sh / 2, width: sw, height: sh)), with: line, lineWidth: 1.3)
            }
            // Attack arrow.
            let dir: CGFloat = value >= 0 ? 1 : -1
            if abs(value) > 12 {
                var a = Path()
                let ax = x + dir * 26
                a.move(to: CGPoint(x: x - dir * 6, y: r.midY)); a.addLine(to: CGPoint(x: ax, y: r.midY))
                a.move(to: CGPoint(x: ax - dir * 10, y: r.midY - 8)); a.addLine(to: CGPoint(x: ax, y: r.midY)); a.addLine(to: CGPoint(x: ax - dir * 10, y: r.midY + 8))
                ctx.stroke(a, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            // Recent shots (home attack right, away attack left).
            for s in shots {
                let home = s.teamId == homeId
                let sx = home ? r.minX + r.width * CGFloat(s.x / 105) : r.maxX - r.width * CGFloat(s.x / 105)
                let sy = home ? r.minY + r.height * CGFloat(s.y / 68) : r.maxY - r.height * CGFloat(s.y / 68)
                let d: CGFloat = s.isGoal ? 12 : 8
                ctx.fill(Path(ellipseIn: CGRect(x: sx - d / 2, y: sy - d / 2, width: d, height: d)), with: .color(home ? homeColor : awayColor))
                ctx.stroke(Path(ellipseIn: CGRect(x: sx - d / 2, y: sy - d / 2, width: d, height: d)), with: .color(s.isGoal ? Theme.gold : .white), lineWidth: s.isGoal ? 2.5 : 1)
            }
            ctx.draw(Text(awayName).font(.rounded(12, .heavy)).foregroundColor(.white.opacity(0.7)), at: CGPoint(x: r.minX + 28, y: r.minY + 14))
            ctx.draw(Text(homeName).font(.rounded(12, .heavy)).foregroundColor(.white.opacity(0.7)), at: CGPoint(x: r.maxX - 28, y: r.minY + 14))
        }
        .accessibilityHidden(true)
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
