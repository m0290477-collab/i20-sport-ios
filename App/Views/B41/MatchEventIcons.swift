import SwiftUI

// Build 41 (owner IMG_9185: the goal looked like a flower, the assist like footprints): one shared, realistic match-
// event icon set, drawn in SwiftUI (our own vector shapes, no third-party art, crisp at any size). Used by the lineup
// faces, the legend, the Summary timeline and every other place that draws an EventIcon.
//   goal          classic black-and-white football on a GREEN chip
//   assist        football boot on a RED chip
//   own goal      football with a red "OG" tag
//   missed pen.   football with a red ✕
//   saved pen.    goalkeeper glove
//   substitution  green up + red down arrows
//   cards         real tilted card shapes (yellow / red / yellow behind red)
//   injured       medical cross

struct MatchEventIcon: View {
    let kind: EventIcon
    var size: CGFloat = 16

    var body: some View {
        Group {
            switch kind {
            case .goal:
                Circle().fill(LineupChipColors.goal)
                    .overlay(FootballGlyph().padding(size * 0.14))
            case .assist:
                Circle().fill(LineupChipColors.assist)
                    .overlay(BootShape().fill(.white).padding(.horizontal, size * 0.15).padding(.vertical, size * 0.2))
            case .ownGoal:
                FootballGlyph()
                    .overlay(alignment: .bottomTrailing) {
                        Text("OG").font(.system(size: size * 0.42, weight: .black)).foregroundStyle(.white)
                            .padding(.horizontal, size * 0.06)
                            .background(RoundedRectangle(cornerRadius: size * 0.1).fill(LineupChipColors.assist))
                            .offset(x: size * 0.28, y: size * 0.12)
                    }
            case .missedPenalty:
                FootballGlyph()
                    .overlay(XMark().stroke(LineupChipColors.assist, style: StrokeStyle(lineWidth: max(1.4, size * 0.14), lineCap: .round)).padding(size * 0.08))
            case .savedPenalty:
                GloveShape().fill(Color(red: 0.30, green: 0.62, blue: 0.98))
                    .overlay(GloveShape().stroke(Color.white.opacity(0.85), lineWidth: max(0.6, size * 0.05)))
            case .sub:
                HStack(spacing: size * 0.04) {
                    ArrowShape(up: true).fill(LineupChipColors.goal)
                    ArrowShape(up: false).fill(LineupChipColors.assist)
                }
            case .yellow: CardGlyph(color: .yellow)
            case .red: CardGlyph(color: Color(red: 0.92, green: 0.16, blue: 0.16))
            case .secondYellow:
                ZStack {
                    CardGlyph(color: .yellow).offset(x: -size * 0.12, y: -size * 0.04)
                    CardGlyph(color: Color(red: 0.92, green: 0.16, blue: 0.16)).offset(x: size * 0.12, y: size * 0.04)
                }
            case .injured:
                RoundedRectangle(cornerRadius: size * 0.22).fill(LineupChipColors.assist)
                    .overlay(CrossShape().fill(.white).padding(size * 0.2))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(kind.title)
    }
}

/// Classic truncated-icosahedron football: white ball, black centre pentagon, five edge patches, seams.
struct FootballGlyph: View {
    var body: some View {
        Canvas { ctx, sz in
            let r = min(sz.width, sz.height) / 2, c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let ball = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(ball, with: .color(.white))
            ctx.clip(to: ball)
            func pent(_ center: CGPoint, _ rad: CGFloat, rot: CGFloat) -> Path {
                var p = Path()
                for i in 0..<5 {
                    let a = rot + CGFloat(i) * 2 * .pi / 5
                    let pt = CGPoint(x: center.x + rad * sin(a), y: center.y - rad * cos(a))
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.closeSubpath(); return p
            }
            let inner = r * 0.34
            ctx.fill(pent(c, inner, rot: 0), with: .color(.black))
            let seam = max(0.6, r * 0.07)
            for i in 0..<5 {
                let a = CGFloat(i) * 2 * .pi / 5
                let v = CGPoint(x: c.x + inner * sin(a), y: c.y - inner * cos(a))
                let far = CGPoint(x: c.x + r * 0.98 * sin(a), y: c.y - r * 0.98 * cos(a))
                var s = Path(); s.move(to: v); s.addLine(to: CGPoint(x: (v.x + far.x) / 2, y: (v.y + far.y) / 2))
                ctx.stroke(s, with: .color(.black), lineWidth: seam)
                let pc = CGPoint(x: c.x + r * 0.98 * sin(a + .pi / 5), y: c.y - r * 0.98 * cos(a + .pi / 5))
                ctx.fill(pent(pc, r * 0.33, rot: a + .pi / 5 + .pi), with: .color(.black))
            }
            ctx.stroke(ball, with: .color(.black.opacity(0.55)), lineWidth: max(0.6, r * 0.08))
        }
    }
}

/// A football boot in profile (toe to the right), with studs.
struct BootShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, x0 = rect.minX, y0 = rect.minY
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * w, y: y0 + y * h) }
        var b = Path()
        b.move(to: p(0.06, 0.12))
        b.addLine(to: p(0.36, 0.12))
        b.addQuadCurve(to: p(0.52, 0.42), control: p(0.38, 0.34))
        b.addQuadCurve(to: p(0.90, 0.52), control: p(0.74, 0.40))
        b.addQuadCurve(to: p(0.98, 0.70), control: p(1.0, 0.56))
        b.addQuadCurve(to: p(0.86, 0.80), control: p(0.98, 0.80))
        b.addLine(to: p(0.10, 0.80))
        b.addQuadCurve(to: p(0.02, 0.62), control: p(0.0, 0.80))
        b.addLine(to: p(0.06, 0.12))
        b.closeSubpath()
        for sx in [0.12, 0.32, 0.58, 0.80] as [CGFloat] {
            b.addRoundedRect(in: CGRect(x: x0 + sx * w, y: y0 + 0.80 * h, width: 0.09 * w, height: 0.16 * h), cornerSize: CGSize(width: 0.02 * w, height: 0.02 * w))
        }
        return b
    }
}

/// Goalkeeper glove: wide cuff, palm, four fingers and a thumb.
struct GloveShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, x0 = rect.minX, y0 = rect.minY
        func r(_ x: CGFloat, _ y: CGFloat, _ ww: CGFloat, _ hh: CGFloat) -> CGRect { CGRect(x: x0 + x * w, y: y0 + y * h, width: ww * w, height: hh * h) }
        var g = Path()
        g.addRoundedRect(in: r(0.18, 0.38, 0.62, 0.42), cornerSize: CGSize(width: 0.14 * w, height: 0.14 * w))     // palm
        for (i, top) in ([0.06, 0.0, 0.03, 0.12] as [CGFloat]).enumerated() {                                       // fingers
            g.addRoundedRect(in: r(0.19 + CGFloat(i) * 0.155, top, 0.14, 0.50 - top), cornerSize: CGSize(width: 0.07 * w, height: 0.07 * w))
        }
        g.addRoundedRect(in: r(0.0, 0.40, 0.30, 0.16), cornerSize: CGSize(width: 0.08 * w, height: 0.08 * w))       // thumb
        g.addRoundedRect(in: r(0.22, 0.80, 0.54, 0.18), cornerSize: CGSize(width: 0.04 * w, height: 0.04 * w))      // cuff
        return g
    }
}

struct XMark: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.move(to: CGPoint(x: rect.maxX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return p
    }
}

struct CrossShape: Shape {
    func path(in rect: CGRect) -> Path {
        let t = min(rect.width, rect.height) * 0.34
        var p = Path()
        p.addRoundedRect(in: CGRect(x: rect.midX - t / 2, y: rect.minY, width: t, height: rect.height), cornerSize: CGSize(width: t * 0.2, height: t * 0.2))
        p.addRoundedRect(in: CGRect(x: rect.minX, y: rect.midY - t / 2, width: rect.width, height: t), cornerSize: CGSize(width: t * 0.2, height: t * 0.2))
        return p
    }
}

/// One arrow (shaft + head), up or down.
struct ArrowShape: Shape {
    let up: Bool
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height, x0 = rect.minX, y0 = rect.minY
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x0 + x * w, y: y0 + (up ? y : 1 - y) * h) }
        var a = Path()
        a.move(to: p(0.5, 0.04)); a.addLine(to: p(0.98, 0.5)); a.addLine(to: p(0.66, 0.5)); a.addLine(to: p(0.66, 0.96))
        a.addLine(to: p(0.34, 0.96)); a.addLine(to: p(0.34, 0.5)); a.addLine(to: p(0.02, 0.5)); a.closeSubpath()
        return a
    }
}

/// A referee card: portrait, rounded corners, a little tilt, thin dark edge.
struct CardGlyph: View {
    let color: Color
    var body: some View {
        GeometryReader { g in
            let h = min(g.size.height, g.size.width) * 0.92, w = h * 0.68
            RoundedRectangle(cornerRadius: h * 0.1).fill(color)
                .overlay(RoundedRectangle(cornerRadius: h * 0.1).strokeBorder(Color.black.opacity(0.35), lineWidth: max(0.5, h * 0.05)))
                .frame(width: w, height: h)
                .rotationEffect(.degrees(12))
                .frame(width: g.size.width, height: g.size.height)
        }
    }
}
