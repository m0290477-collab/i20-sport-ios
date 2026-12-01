import SwiftUI

// MARK: - Build 25 (owner IMG_9070): the opening screen comes alive.
// The system launch screen (UILaunchScreen → "Splash") cannot animate, so this view draws the very same picture from
// three pieces cut out of it — SplashBG (the gradient + ring + "Sports", with the ball and "i24" painted out),
// SplashBall and SplashI24 — placed at their exact pixel origins. Its first frame is pixel-identical to the launch
// screen (checked: max error 0), so the hand-off has no flash. Then: the ball rolls continuously with a slight
// bounce, "i24" floats 1.0 ↔ 1.04 with a gold/white shimmer every ~2.8 s and the coral dot fades in and breathes.
// Scale only grows, so nothing painted-out is ever uncovered. Reduce Motion / background: the static first frame.

struct SplashAnimated: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var start = Date()

    // Pixel geometry of the 1320×2868 (@3x) launch image.
    private static let ballOrigin = CGPoint(x: 467.0 / 3, y: 1040.0 / 3)
    private static let i24Origin = CGPoint(x: 380.0 / 3, y: 1660.0 / 3)
    private static let dotCentre = CGPoint(x: (399.0 - 380) / 3, y: (1677.0 - 1660) / 3)   // the "i" dot, in the i24 piece
    private static let dotSize: CGFloat = 20.0 / 3
    private static let gold = Color(red: 0.96, green: 0.80, blue: 0.42)

    var body: some View {
        let paused = reduceMotion || phase != .active
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: paused)) { ctx in
            let e = paused ? 0 : max(0, ctx.date.timeIntervalSince(start))
            Image("SplashBG")
                .overlay(alignment: .topLeading) { pieces(e) }
        }
        // Build 27 (CI splash recording): the view is built while the system launch screen is still up, so a clock
        // started at init had already rolled the ball by the time the system cross-faded to it (ghosted ball).
        // Restart it when the view appears, plus a short static hold that covers the system's hand-off fade.
        .onAppear { start = Date().addingTimeInterval(0.35) }
    }

    @ViewBuilder
    private func pieces(_ e: Double) -> some View {
        let ramp = min(1, e / 0.4)
        // Roll: eases in from rest, then ~100°/s. Bounce: a small hop in scale (never below 1 → no gap shows).
        let angle = 100 * (e - 0.25 * (1 - exp(-e / 0.25)))
        let hop = 1 + 0.03 * ramp * abs(sin(.pi * e / 0.85))
        let float = 1 + 0.04 * (1 - cos(2 * .pi * e / 3.4)) / 2
        let breath = (1 - cos(2 * .pi * e / 2.6)) / 2
        let dotIn = min(1, max(0, (e - 0.15) / 0.45))
        let cycle = e - 0.3
        let sweep: Double? = cycle > 0 && cycle.truncatingRemainder(dividingBy: 2.8) < 1.1
            ? cycle.truncatingRemainder(dividingBy: 2.8) / 1.1 : nil
        ZStack(alignment: .topLeading) {
            Image("SplashBall")
                .rotationEffect(.degrees(angle))
                .scaleEffect(hop)
                .offset(x: Self.ballOrigin.x, y: Self.ballOrigin.y)
            Image("SplashI24")
                .overlay {
                    if let sweep {
                        GeometryReader { g in
                            LinearGradient(colors: [.clear, Self.gold.opacity(0.95), Color.white.opacity(0.5), Self.gold.opacity(0.6), .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: g.size.width * 0.5)
                                .rotationEffect(.degrees(14))
                                .offset(x: (sweep * 1.9 - 0.6) * g.size.width)
                        }
                        .mask(Image("SplashI24"))
                    }
                }
                .overlay(alignment: .topLeading) {
                    Circle().fill(DS.coral)
                        .frame(width: Self.dotSize, height: Self.dotSize)
                        .scaleEffect(1.02 + 0.14 * breath)
                        .shadow(color: DS.coral.opacity(0.35 + 0.4 * breath), radius: 2 + 3 * breath)
                        .opacity(dotIn)
                        .offset(x: Self.dotCentre.x - Self.dotSize / 2, y: Self.dotCentre.y - Self.dotSize / 2)
                }
                .scaleEffect(float)
                .offset(x: Self.i24Origin.x, y: Self.i24Origin.y)
        }
    }
}
