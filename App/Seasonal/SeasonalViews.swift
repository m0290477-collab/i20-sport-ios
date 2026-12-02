import SwiftUI
import UIKit

// Build 26: the drawing side of seasonal themes (see SeasonalTheme.swift). Three hook-ins only:
//   Wordmark().seasonalWordmark()     header decoration (MainHeader)
//   SeasonalBanner()                  under the header, Home only (MainShellScreen)
//   .overlay(SeasonalParticles(...))  the once-per-open particle layer over the shell (MainShellScreen)

// MARK: - Wordmark decoration

extension View {
    /// Seasonal decoration on the header wordmark. Draws as overlays, so the header layout never moves.
    func seasonalWordmark(size: CGFloat = 23.5) -> some View { modifier(SeasonalWordmarkMod(size: size)) }
}

private struct SeasonalWordmarkMod: ViewModifier {
    let size: CGFloat
    @State private var store = SeasonalStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduce

    func body(content: Content) -> some View {
        let t = store.theme
        content
            .overlay {
                if let t, t.wordmark == "gold" || t.wordmark == "trophy" {
                    // Gold wordmark for El Clásico (Rivalries' champagne); a gold glint sweep for finals.
                    GoldWordmark(theme: t, reduce: reduce).mask(content).allowsHitTesting(false)
                }
            }
            .background(alignment: .leading) {
                if let t {
                    // Header accent: a soft glow of the theme's colour behind the "ı24".
                    Ellipse().fill(RadialGradient(colors: [t.primary.opacity(t.light ? 0.16 : 0.26), .clear], center: .center, startRadius: 0, endRadius: size * 1.6))
                        .frame(width: size * 3.4, height: size * 2.0)
                        .offset(x: -size * 0.5)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if let t { WordmarkDecor(theme: t, size: size, reduce: reduce).allowsHitTesting(false) }
            }
            .task { store.start() }
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityLabel(t.map { "i24 Sports · " + $0.text } ?? "i24 Sports")
    }
}

/// Gold fill over the wordmark: Clásico = static champagne; trophy = one glint across, then a quiet gold edge.
private struct GoldWordmark: View {
    let theme: SeasonalTheme
    let reduce: Bool
    @State private var x: CGFloat = -1.2
    var body: some View {
        GeometryReader { g in
            if theme.wordmark == "gold" {
                LinearGradient(colors: [Rivalry.goldLight, Rivalry.gold, Rivalry.goldDeep, Rivalry.gold], startPoint: .topLeading, endPoint: .bottomTrailing)
            } else {
                LinearGradient(colors: [.clear, theme.glow.opacity(0.95), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * 0.45)
                    .offset(x: x * g.size.width)
                    .onAppear {
                        guard !reduce else { x = 2; return }
                        withAnimation(.easeInOut(duration: 1.3).delay(0.6)) { x = 1.3 }
                    }
            }
        }
    }
}

/// The decoration drawn around "ı24" (a 23.5 pt wordmark is ~44 pt wide for "ı24").
private struct WordmarkDecor: View {
    let theme: SeasonalTheme
    let size: CGFloat
    let reduce: Bool
    @State private var on = false
    private struct Spot { let s: CGFloat; let x: CGFloat; let y: CGFloat; let o: Double }
    private static let flakes = [Spot(s: 0.34, x: 1.72, y: -0.28, o: 0.9), Spot(s: 0.24, x: 2.2, y: -0.4, o: 0.6), Spot(s: 0.28, x: -0.28, y: -0.12, o: 0.7)]
    private static let bursts = [Spot(s: 0.7, x: 0.15, y: -0.55, o: 0.95), Spot(s: 0.5, x: 1.05, y: -0.42, o: 0.8), Spot(s: 0.58, x: 1.75, y: -0.62, o: 0.9)]

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch theme.wordmark {
            case "santa":
                SantaHat().frame(width: size * 0.62, height: size * 0.52)
                    .rotationEffect(.degrees(-16))
                    .offset(x: -size * 0.16, y: -size * 0.29)
            case "sparkle":
                ForEach(0..<3, id: \.self) { i in
                    let k = Self.flakes[i]
                    Snowflake().stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                        .frame(width: size * k.s, height: size * k.s)
                        .offset(x: size * k.x, y: size * k.y)
                        .opacity(on || reduce ? k.o : 0)
                }
            case "crescent":
                Crescent().fill(LinearGradient(colors: [theme.glow, theme.primary], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.5, height: size * 0.5)
                    .shadow(color: theme.primary.opacity(0.7), radius: size * 0.12)
                    .offset(x: size * 1.4, y: -size * 0.36)
                // Build 27: -0.5 left the lantern ~2 pt from the screen edge beside the bigger Build 25 header mark.
                LanternHanging(theme: theme, size: size, sway: on && !reduce)
                    .offset(x: -size * 0.4, y: -size * 0.22)
            case "fireworks":
                ForEach(0..<3, id: \.self) { i in
                    let k = Self.bursts[i]
                    let col: Color = i == 0 ? theme.primary : (i == 1 ? theme.secondary : theme.glow)
                    let anim: Animation? = reduce ? nil : .easeOut(duration: 0.9).delay(0.25 + Double(i) * 0.35)
                    Burst(rays: 10)
                        .stroke(col, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                        .frame(width: size * k.s, height: size * k.s)
                        .scaleEffect(on || reduce ? 1 : 0.3)
                        .offset(x: size * k.x, y: size * k.y)
                        .opacity(on || reduce ? k.o : 0)
                        .animation(anim, value: on)
                }
            case "trophy":
                Image(systemName: "trophy.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [theme.glow, theme.primary], startPoint: .top, endPoint: .bottom))
                    .shadow(color: theme.primary.opacity(0.6), radius: size * 0.1)
                    .offset(x: size * 1.62, y: -size * 0.3)
            case "ribbon":
                Capsule().fill(LinearGradient(colors: [theme.primary, theme.primary.opacity(0.4)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: size * 1.8, height: max(2, size * 0.09))
                    .offset(x: size * 0.02, y: size * 1.18)
                Image(systemName: "star.fill").font(.system(size: size * 0.26)).foregroundStyle(theme.secondary)
                    .offset(x: size * 1.72, y: size * 1.02)
            default:
                EmptyView()
            }
        }
        .frame(width: 1, height: 1, alignment: .topLeading)
        .onAppear {
            if reduce { on = true } else { withAnimation(.easeOut(duration: 0.8).delay(0.3)) { on = true } }
        }
    }
}

// MARK: Shapes

/// A small Santa hat: red cone that flops to the right, white brim and pom-pom.
private struct SantaHat: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: w * 0.08, y: h * 0.8))
                    p.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.22), control: CGPoint(x: w * 0.38, y: -h * 0.1))
                    p.addQuadCurve(to: CGPoint(x: w * 0.9, y: h * 0.8), control: CGPoint(x: w * 0.78, y: h * 0.5))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(hex: "F0544A"), Color(hex: "B8231C")], startPoint: .top, endPoint: .bottom))
                Capsule().fill(Color.white).frame(width: w * 0.96, height: h * 0.26).position(x: w * 0.5, y: h * 0.82)
                Circle().fill(Color.white).frame(width: w * 0.24, height: w * 0.24).position(x: w * 0.9, y: h * 0.22)
            }
            .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
        }
    }
}

struct Crescent: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(ellipseIn: r)
        let cut = Path(ellipseIn: r.offsetBy(dx: r.width * 0.32, dy: -r.height * 0.12))
        p = p.subtracting(cut)
        return p
    }
}

/// A fanous lantern hung on a thin line (sways once when the theme appears).
private struct LanternHanging: View {
    let theme: SeasonalTheme
    let size: CGFloat
    let sway: Bool
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(theme.primary.opacity(0.7)).frame(width: 0.8, height: size * 0.32)
            Lantern().fill(LinearGradient(colors: [theme.glow, theme.primary], startPoint: .top, endPoint: .bottom))
                .overlay(Lantern().stroke(theme.primary.opacity(0.9), lineWidth: 0.6))
                .frame(width: size * 0.36, height: size * 0.6)
                .shadow(color: theme.glow.opacity(0.8), radius: size * 0.14)
        }
        .rotationEffect(.degrees(sway ? 0 : 7), anchor: .top)
        .animation(sway ? .interpolatingSpring(stiffness: 40, damping: 3.2) : nil, value: sway)
    }
}

struct Lantern: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height, x = r.minX, y = r.minY
        var p = Path()
        // cap
        p.move(to: CGPoint(x: x + w * 0.35, y: y))
        p.addLine(to: CGPoint(x: x + w * 0.65, y: y))
        p.addLine(to: CGPoint(x: x + w * 0.8, y: y + h * 0.16))
        p.addLine(to: CGPoint(x: x + w * 0.2, y: y + h * 0.16))
        p.closeSubpath()
        // body
        p.move(to: CGPoint(x: x + w * 0.2, y: y + h * 0.2))
        p.addQuadCurve(to: CGPoint(x: x + w * 0.2, y: y + h * 0.78), control: CGPoint(x: x - w * 0.12, y: y + h * 0.49))
        p.addLine(to: CGPoint(x: x + w * 0.8, y: y + h * 0.78))
        p.addQuadCurve(to: CGPoint(x: x + w * 0.8, y: y + h * 0.2), control: CGPoint(x: x + w * 1.12, y: y + h * 0.49))
        p.closeSubpath()
        // base + finial
        p.addRect(CGRect(x: x + w * 0.3, y: y + h * 0.82, width: w * 0.4, height: h * 0.07))
        p.addEllipse(in: CGRect(x: x + w * 0.44, y: y + h * 0.91, width: w * 0.12, height: h * 0.09))
        return p
    }
}

struct Snowflake: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<6 {
            let a = CGFloat(i) * CGFloat.pi / 3
            let e = CGPoint(x: c.x + R * cos(a), y: c.y + R * sin(a))
            p.move(to: c); p.addLine(to: e)
            let m = CGPoint(x: c.x + R * 0.6 * cos(a), y: c.y + R * 0.6 * sin(a))
            for s in [CGFloat(-1), CGFloat(1)] {
                let b: CGFloat = a + s * CGFloat.pi / 5
                p.move(to: m); p.addLine(to: CGPoint(x: m.x + R * 0.28 * cos(b), y: m.y + R * 0.28 * sin(b)))
            }
        }
        return p
    }
}

/// Firework burst: rays from the centre (drawn from 40 % out, like a burst that already opened).
private struct Burst: Shape {
    let rays: Int
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<rays {
            let a = CGFloat(i) / CGFloat(rays) * 2 * CGFloat.pi
            p.move(to: CGPoint(x: c.x + R * 0.42 * cos(a), y: c.y + R * 0.42 * sin(a)))
            p.addLine(to: CGPoint(x: c.x + R * cos(a), y: c.y + R * sin(a)))
        }
        return p
    }
}

// MARK: - Greeting banner (Home)

struct SeasonalBanner: View {
    @State private var store = SeasonalStore.shared
    @State private var hidden = false
    var body: some View {
        if let t = store.theme, !hidden, store.bannerVisible(t), !t.text.isEmpty {
            HStack(spacing: 9) {
                BannerGlyph(theme: t).frame(width: 22, height: 22)
                Text(t.text)
                    .font(.system(size: TypeScale.snap(13.5), weight: .semibold))
                    .foregroundStyle(DS.pearl)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Button {
                    store.dismissBanner(t)
                    withAnimation(.easeOut(duration: 0.2)) { hidden = true }
                } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(DS.mist)
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.pick(en: "Dismiss", ar: "إغلاق", tr: "Kapat", fr: "Fermer", es: "Cerrar"))
            }
            .padding(.leading, 11).padding(.trailing, 5).padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [t.primary.opacity(0.22), t.secondary.opacity(0.12)], startPoint: .leading, endPoint: .trailing))
            )
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(t.primary.opacity(0.35), lineWidth: 0.8))
            .padding(.horizontal, MainHeader.sidePad)
            .padding(.bottom, 6)
            .transition(.opacity)
            .onAppear { store.noteBannerShown(t) }
            .accessibilityElement(children: .combine)
        }
    }
}

private struct BannerGlyph: View {
    let theme: SeasonalTheme
    var body: some View {
        switch theme.kind {
        case "ramadan", "eidfitr", "eidadha":
            Crescent().fill(theme.primary).padding(3)
        case "christmas":
            Snowflake().stroke(theme.light ? Color.white : theme.primary, style: StrokeStyle(lineWidth: 1.3, lineCap: .round)).padding(2)
        case "newyear":
            Image(systemName: "sparkles").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.primary)
        case "republic":
            Image(systemName: "star.fill").font(.system(size: 13)).foregroundStyle(theme.primary)
        case "clasico":
            Image(systemName: "star.circle.fill").font(.system(size: 16)).foregroundStyle(Rivalry.gold)
        default:
            Image(systemName: "trophy.fill").font(.system(size: 14)).foregroundStyle(theme.primary)
        }
    }
}

// MARK: - Particle layer (Home, once per app open, a few seconds)

/// Snow / lanterns / confetti / stars drawn in one Canvas for ~4 s (light: ~3 s and half as many), then removed.
/// Never with Reduce Motion, never while the theme's decor is "none", never hit-testable.
struct SeasonalParticles: View {
    let onHome: Bool
    @State private var store = SeasonalStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var startDate: Date?

    var body: some View {
        if let t = store.theme, t.decor != "none", onHome, !reduce, !store.particlesDone || SeasonalStore.hold {
            let dur: Double = t.light ? 3.0 : 4.2
            let field = ParticleField(kind: t.decor, count: t.decor == "lanterns" ? (t.light ? 8 : 14) : (t.light ? 16 : 30), seed: t.id.hashValue, colors: [t.primary, t.secondary, t.glow])
            let hold = SeasonalStore.hold
            let t0 = startDate
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
                Canvas(opaque: false, rendersAsynchronously: true) { ctx, size in
                    let el = tl.date.timeIntervalSince(t0 ?? tl.date)
                    let tt = hold ? 1.6 + el.truncatingRemainder(dividingBy: 2.0) * 0.3 : el
                    field.draw(&ctx, size: size, t: tt, dur: dur)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .ignoresSafeArea()
            .onAppear {
                startDate = Date()
                guard !SeasonalStore.hold else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(dur + 0.2))
                    store.particlesDone = true
                }
            }
        }
    }
}

private struct ParticleField {
    struct P { let x: Double; let y0: Double; let speed: Double; let drift: Double; let size: Double; let phase: Double; let color: Int; let delay: Double }
    let kind: String
    let ps: [P]
    let colors: [Color]

    init(kind: String, count: Int, seed: Int, colors: [Color]) {
        self.kind = kind; self.colors = colors
        var g = SplitMix(UInt64(bitPattern: Int64(seed)))
        ps = (0..<count).map { _ in
            P(x: g.d(), y0: g.d(), speed: 0.55 + g.d() * 0.6, drift: g.d() * 2 - 1, size: 0.6 + g.d() * 0.8,
              phase: g.d() * 6.28, color: Int(g.d() * 3), delay: g.d() * 0.9)
        }
    }

    func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double, dur: Double) {
        let W = size.width, H = size.height
        for p in ps {
            let lt = t - p.delay
            guard lt > 0 else { continue }
            // Fade in over 0.4 s, out over the last 0.9 s of the run.
            let fade = min(1, lt / 0.4) * max(0, min(1, (dur - t) / 0.9))
            guard fade > 0.01 else { continue }
            switch kind {
            case "snow":
                let y = (p.y0 * 0.35 - 0.1) * H + lt * p.speed * 150
                let x = p.x * W + sin(lt * 1.4 + p.phase) * 14 * p.drift
                let r = 2.0 + p.size * 2.4
                ctx.opacity = 0.85 * fade
                ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(.white))
            case "lanterns":
                // Rise slowly from the lower half with a soft glow.
                let y = (0.55 + p.y0 * 0.45) * H - lt * p.speed * 70
                let x = p.x * W + sin(lt * 0.9 + p.phase) * 8
                let w = 6 + p.size * 4.5, h = w * 1.6
                let rect = CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
                ctx.opacity = 0.22 * fade
                ctx.fill(Path(ellipseIn: rect.insetBy(dx: -w * 0.9, dy: -w * 0.6)), with: .color(colors[2]))
                ctx.opacity = 0.9 * fade
                ctx.fill(Lantern().path(in: rect), with: .linearGradient(Gradient(colors: [colors[2], colors[0]]), startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
            case "confetti":
                let y = (p.y0 * 0.3 - 0.12) * H + lt * p.speed * 230
                let x = p.x * W + sin(lt * 2.2 + p.phase) * 18 * p.drift
                let w = 4 + p.size * 3, h = w * 1.8
                var c = ctx
                c.opacity = 0.9 * fade
                c.translateBy(x: x, y: y)
                c.rotate(by: .radians(lt * 3 * p.drift + p.phase))
                c.scaleBy(x: cos(lt * 4 + p.phase), y: 1)
                c.fill(Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: 1), with: .color(colors[p.color % colors.count]))
            default: // "stars": twinkle in place in the upper part of the screen
                let x = p.x * W, y = (0.06 + p.y0 * 0.5) * H
                let tw = 0.5 + 0.5 * sin(lt * 3 + p.phase)
                let r = (3 + p.size * 4) * (0.7 + 0.3 * tw)
                ctx.opacity = (0.35 + 0.6 * tw) * fade
                ctx.fill(star(CGPoint(x: x, y: y), r), with: .color(colors[p.color % colors.count]))
            }
        }
    }

    private func star(_ c: CGPoint, _ r: Double) -> Path {
        var p = Path()
        for i in 0..<8 {
            let a = Double(i) * .pi / 4 - .pi / 2
            let rr = i % 2 == 0 ? r : r * 0.32
            let pt = CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

private struct SplitMix {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func d() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

// MARK: - Settings: opt-in seasonal icon (inside the App icon sheet)

struct SeasonalIconToggle: View {
    @State private var on = SeasonalIcon.optedIn
    var body: some View {
        Toggle(isOn: $on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L.pick(en: "Seasonal icon", ar: "أيقونة المواسم", tr: "Sezon simgesi", fr: "Icône de saison", es: "Icono de temporada"))
                    .font(.rounded(15, .bold))
                Text(L.pick(en: "Switches the icon for Ramadan, Eid and the winter holidays, then back. iOS asks each time.",
                            ar: "تتبدّل الأيقونة في رمضان والعيدين وأعياد الشتاء ثم ترجع. يسألك iOS في كل مرة.",
                            tr: "Ramazan, bayramlar ve kış tatilinde simge değişir, sonra geri döner. iOS her seferinde sorar.",
                            fr: "Change l’icône pour le Ramadan, l’Aïd et les fêtes d’hiver, puis revient. iOS demande à chaque fois.",
                            es: "Cambia el icono en Ramadán, Eid y las fiestas de invierno, y luego vuelve. iOS pregunta cada vez."))
                    .font(.system(size: TypeScale.snap(12))).foregroundStyle(DS.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(DS.mint)
        .onChange(of: on) { _, v in
            SeasonalIcon.optedIn = v
            SeasonalIcon.apply(SeasonalStore.shared.theme)
        }
    }
}
