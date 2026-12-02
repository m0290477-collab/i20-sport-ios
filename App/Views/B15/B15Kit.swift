import SwiftUI

// MARK: - Build 15: our own football (owner IMG_8933 "this is not a football, why not a real football")

/// A classic football drawn as a vector: white leather with a soft light from the top left, a black pentagon in the
/// middle, five black pentagons around the rim (cut by the edge as on a real ball) and the seams between the panels.
/// One `Canvas` (no images, no layers), so it costs nothing in a scrolling list. Used everywhere a goal is shown.
struct FootballMark: View {
    var size: CGFloat = 14.5
    /// b41 (owner IMG_9187: the scorer mark on game rows still looked like a flower): every scorer mark is the shared
    /// realistic football on its green chip (MatchEventIcon .goal) — Home / league rows, the match-day card, the
    /// game header scorers and every EventGlyph "goal". The older drawing stays below as `legacy` (unused).
    var body: some View { MatchEventIcon(kind: .goal, size: size).accessibilityHidden(true) }
    var legacy: some View {
        Canvas(rendersAsynchronously: false) { ctx, sz in
            let r = min(sz.width, sz.height) / 2 - 0.5
            let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let ball = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(ball, with: .radialGradient(Gradient(colors: [.white, Color(white: 0.93), Color(white: 0.70)]),
                                                 center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.55))
            var inner = ctx
            inner.clip(to: ball)
            let ink = Color(white: 0.08)
            func pentagon(_ p: CGPoint, _ rad: CGFloat, _ rot: Double) -> (Path, [CGPoint]) {
                var pts: [CGPoint] = []
                for i in 0..<5 {
                    let a = rot + Double(i) * 2 * .pi / 5
                    pts.append(CGPoint(x: p.x + rad * CGFloat(cos(a)), y: p.y + rad * CGFloat(sin(a))))
                }
                var path = Path(); path.addLines(pts); path.closeSubpath()
                return (path, pts)
            }
            let up = -Double.pi / 2
            let (mid, midPts) = pentagon(c, r * 0.34, up)
            inner.fill(mid, with: .color(ink))
            let seam = max(0.6, r * 0.07)
            for i in 0..<5 {
                // Rim pentagons sit between the middle one's corners, pointing outwards.
                let a = up + .pi / 5 + Double(i) * 2 * .pi / 5
                let pc = CGPoint(x: c.x + r * 0.98 * CGFloat(cos(a)), y: c.y + r * 0.98 * CGFloat(sin(a)))
                let (rim, rimPts) = pentagon(pc, r * 0.36, a + .pi)
                inner.fill(rim, with: .color(ink))
                // Seams: from each middle corner out to the two rim pentagons beside it.
                var s = Path()
                let from = midPts[i], next = midPts[(i + 1) % 5]
                s.move(to: from); s.addLine(to: rimPts[2])
                s.move(to: next); s.addLine(to: rimPts[3])
                inner.stroke(s, with: .color(ink.opacity(0.75)), lineWidth: seam)
            }
            ctx.stroke(ball, with: .color(Color.black.opacity(0.35)), lineWidth: max(0.5, r * 0.06))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Build 15: the game page never shows placeholders when the list already knows the game

/// What the scoreboard row already knows about a game (goals with minutes, where, status), drawn as a real card in
/// the first frame of a game page — and on the light page shown while swiping — instead of grey placeholder blocks.
/// The full Summary replaces it once the game's detail is in.
struct BoardFactsCard: View {
    let game: Game
    var hidden: Bool = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            if !hidden, let goals = game.goals, !goals.isEmpty {
                Text(L.s("Goals")).font(.system(size: TypeScale.snap(15.0), weight: .semibold)).foregroundStyle(DS.pearl)
                ForEach(Array(goals.enumerated()), id: \.offset) { _, gl in
                    goalRow(gl)
                }
            }
            VStack(alignment: .leading, spacing: 5.5) {
                line("clock", game.state == .pre ? GameText.dayTime(game.date) : GameText.status(game))
                if let v = game.venue, !v.isEmpty { line("sportscourt.fill", v) }
                if let n = GameText.note(game), !n.isEmpty { line("trophy", n) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func goalText(_ gl: RowGoal) -> String {
        var t = gl.name
        if gl.penalty { t += " (" + L.s("pen") + ")" }
        if gl.ownGoal { t += " (" + L.s("OG") + ")" }
        return t
    }

    @ViewBuilder
    private func goalRow(_ gl: RowGoal) -> some View {
        let left: Bool = gl.teamId == game.leftSide?.id
        HStack(spacing: 9) {
            if !left { Spacer(minLength: 0) }
            if left { FootballMark(size: 14.5) }
            Text(goalText(gl)).font(.system(size: TypeScale.snap(13.5), weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1)
            Text(gl.minute).font(.num(14, .semibold)).foregroundStyle(DS.mist)
            if !left { FootballMark(size: 14.5) }
            if left { Spacer(minLength: 0) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func line(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 9) {
            I20Icon(icon, size: 12.5, weight: .semibold).foregroundStyle(DS.mist).frame(width: 18)
            Text(text).font(.system(size: TypeScale.snap(13.5), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.85)).lineLimit(2)
        }
    }
}
