import SwiftUI
import UIKit

// MARK: - Build 9 "soul": event-driven effects. Nothing here loops; every effect respects Reduce Motion.

/// One-shot confetti-like burst (~1.2 s) in the team's colour. Drawn by a Canvas inside a TimelineView that exists
/// only while the burst runs, so it costs nothing before or after.
struct ParticleBurst: View {
    let color: Color
    let seq: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var start: Date?
    private static let duration: Double = 1.2

    private struct P { let angle: Double; let speed: Double; let size: Double; let white: Bool; let spin: Double }
    @State private var parts: [P] = []

    var body: some View {
        ZStack {
            if let start, !reduce {
                TimelineView(.animation) { tl in
                    let t = Self.debugT ?? tl.date.timeIntervalSince(start)
                    Canvas { ctx, size in
                        let origin = CGPoint(x: size.width / 2, y: size.height * 0.42)
                        let k = min(max(t / Self.duration, 0), 1)
                        let fade = 1 - k * k
                        for p in parts {
                            let d = p.speed * t * 260
                            let x = origin.x + cos(p.angle) * d
                            let y = origin.y + sin(p.angle) * d + 380 * t * t   // gravity
                            let r = CGRect(x: x - p.size / 2, y: y - p.size / 2, width: p.size, height: p.size * 0.6)
                            var c = ctx
                            c.translateBy(x: r.midX, y: r.midY); c.rotate(by: .radians(p.spin * t * 6)); c.translateBy(x: -r.midX, y: -r.midY)
                            c.opacity = fade
                            c.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(p.white ? .white : color))
                        }
                    }
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .onChange(of: seq) { _, _ in fire() }
        .accessibilityHidden(true)
    }

    private static var debugT: Double? {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "fxfreeze") { return 0.38 }
        #endif
        return nil
    }

    private func fire() {
        guard !reduce else { return }
        parts = (0..<34).map { i in
            P(angle: Double(i) / 34 * 2 * .pi + Double.random(in: -0.2...0.2), speed: Double.random(in: 0.55...1.25),
              size: Double.random(in: 5...9), white: i % 4 == 0, spin: Double.random(in: -1...1))
        }
        start = Date()
        if Self.debugT != nil { return }   // screenshot harness keeps the frame
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.duration + 0.1))
            start = nil
        }
    }
}

/// Rows / cards appear with a short rise + fade the first time a list shows in this session (never again).
enum StaggerSession {
    @MainActor static var done: Set<String> = []
}

private struct StaggerIn: ViewModifier {
    let list: String
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var shown: Bool
    init(list: String, index: Int) {
        self.list = list; self.index = index
        _shown = State(initialValue: list.isEmpty || MainActor.assumeIsolated { StaggerSession.done.contains(list) })
    }
    func body(content: Content) -> some View {
        content
            .opacity(shown || reduce ? 1 : 0)
            .offset(y: shown || reduce ? 0 : 10)
            .onAppear {
                guard !shown else { return }
                if reduce { shown = true; StaggerSession.done.insert(list); return }
                withAnimation(.easeOut(duration: 0.32).delay(Double(min(index, 10)) * 0.035)) { shown = true }
                // The list counts as "seen" once its first rows have started; later rows (scrolling) appear plain.
                Task { @MainActor in try? await Task.sleep(for: .milliseconds(600)); StaggerSession.done.insert(list) }
            }
    }
}

extension View {
    /// b39 (owner: "remove appear effects everywhere"): rows draw in place in their first frame — no staggered rise.
    func staggerIn(_ list: String, index: Int) -> some View { self }
}

/// Goal on a row: a team-colour flash across the row and a small "GOAL" chip for a few seconds.
/// Fires on a real score change of a live soccer / hockey game (not on first load).
private struct GoalFlash: ViewModifier {
    let game: Game
    let leftColor: Color
    let rightColor: Color
    @Environment(DataStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var flash: Double = 0
    @State private var chipLeft: Bool?
    @State private var last: [String] = []
    /// Build 13 (owner addition 1): a followed team's goal — glow in its colour around the row + a small bump.
    @State private var glow: Double = 0
    @State private var bump = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(bump ? 1.025 : 1)
            .overlay {
                if glow > 0 {
                    let c = (chipLeft ?? true) ? leftColor : rightColor
                    RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                        .strokeBorder(c.opacity(0.9 * glow), lineWidth: 2)
                        .shadow(color: c.opacity(0.8 * glow), radius: 9)
                        .allowsHitTesting(false)
                }
            }
            .background {
                if flash > 0 {
                    let fromLeft: Bool = chipLeft ?? true
                    let a: Color = fromLeft ? leftColor.opacity(0.45) : Color.clear
                    let b: Color = fromLeft ? Color.clear : rightColor.opacity(0.45)
                    LinearGradient(colors: [a, b], startPoint: .leading, endPoint: .trailing)
                        .opacity(flash)
                        .clipShape(RoundedRectangle(cornerRadius: 10.5, style: .continuous))
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if let l = chipLeft {
                    Text(L.s("GOAL"))
                        .font(.system(size: TypeScale.snap(12), weight: .heavy, design: .rounded)).tracking(L.isArabic ? 0 : 1)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 6.0).padding(.vertical, 2.0)
                        .background(Capsule().fill(l ? leftColor : rightColor).overlay(Capsule().fill(.white.opacity(0.25))))
                        .offset(y: -5.5)
                        .transition(reduce ? AnyTransition.opacity : AnyTransition.scale(scale: 0.6).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .onAppear {
                last = game.competitors.map { $0.score ?? "" }
                #if DEBUG
                // Screenshot harness: `-rowgoal YES` shows the goal state (flash + chip) on finished/live soccer rows.
                if UserDefaults.standard.bool(forKey: "rowgoal"), game.sport == .soccer, game.state != .pre {
                    chipLeft = true; flash = 0.8
                    if let l = game.leftSide, store.prefs.isFollowing(teamId: l.id, leagueKey: game.leagueKey) { glow = 1 }
                }
                #endif
            }
            .onChange(of: game.competitors.map { $0.score ?? "" }) { old, new in
                defer { last = new }
                guard game.isLive, game.sport == .soccer || game.sport == .hockey, !store.scoreHidden(game), old == last, old.count == new.count else { return }
                let leftScore = Int(game.leftSide?.score ?? "") ?? 0
                let oldLeftIdx = game.competitors.firstIndex { $0.id == game.leftSide?.id } ?? 0
                let prevLeft = Int(old[safe: oldLeftIdx] ?? "") ?? 0
                let scoredLeft = leftScore > prevLeft
                guard new != old, !Heat.hot else { return }   // build 14 (heat): no glows when the phone is hot
                withAnimation(reduce ? nil : .spring(response: 0.35, dampingFraction: 0.7)) { chipLeft = scoredLeft }
                withAnimation(.easeOut(duration: 0.15)) { flash = 1 }
                withAnimation(.easeIn(duration: 1.1).delay(0.25)) { flash = 0 }
                let scorer = scoredLeft ? game.leftSide : game.rightSide
                if let scorer, store.prefs.isFollowing(teamId: scorer.id, leagueKey: game.leagueKey) {
                    Haptics.tap()
                    withAnimation(.easeOut(duration: 0.2)) { glow = 1 }
                    withAnimation(.easeInOut(duration: 1.6).delay(1.2)) { glow = 0 }
                    if !reduce {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.55)) { bump = true }
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8).delay(0.25)) { bump = false }
                    }
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation(.easeOut(duration: 0.3)) { chipLeft = nil }
                }
            }
    }
}

extension View {
    func goalFlash(_ game: Game, left: Color, right: Color) -> some View { modifier(GoalFlash(game: game, leftColor: left, rightColor: right)) }
}

/// Live chip: one soft pulse each time the game it belongs to changes (score, minute), never a loop.
private struct PulseOnChange<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var up = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(up ? 1.07 : 1)
            .shadow(color: DS.coral.opacity(up ? 0.55 : 0), radius: up ? 8 : 0)
            .onChange(of: value) { _, _ in
                guard !reduce else { return }
                withAnimation(.easeOut(duration: 0.18)) { up = true }
                withAnimation(.easeInOut(duration: 0.5).delay(0.2)) { up = false }
            }
    }
}

extension View {
    func pulseOnChange<V: Equatable>(_ v: V) -> some View { modifier(PulseOnChange(value: v)) }
}

/// One gold shimmer sweep across the view, once, when it first appears.
struct GoldShimmerOnce: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var x: CGFloat = -1.2
    @State private var done = false
    func body(content: Content) -> some View {
        content.overlay {
            if !done && !reduce {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, Color(hex: "E9CF95").opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.45)
                        .rotationEffect(.degrees(18))
                        .offset(x: x * g.size.width)
                        .blendMode(.plusLighter)
                }
                .allowsHitTesting(false)
                .clipped()
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.1).delay(0.35)) { x = 1.4 }
                    Task { @MainActor in try? await Task.sleep(for: .seconds(1.6)); done = true }
                }
            }
        }
    }
}

/// Slow Ken Burns drift on a portrait, only while it is on screen (stops when scrolled away / page closed).
struct KenBurns: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var visible = false
    @State private var drift = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(drift ? 1.08 : 1.0, anchor: .top)
            .offset(y: drift ? -6 : 0)
            .onScrollVisibilityChange(threshold: 0.3) { v in visible = v; update() }
            .onAppear { visible = true; update() }
            .onDisappear { visible = false; update() }
    }
    private func update() {
        guard !reduce else { return }
        // One 9 s drift in, then it rests (no repeat). Leaving the screen resets it.
        if visible { withAnimation(.easeInOut(duration: 9)) { drift = true } }
        else { withAnimation(nil) { drift = false } }
    }
}

extension View {
    func goldShimmerOnce() -> some View { modifier(GoldShimmerOnce()) }
    func kenBurns() -> some View { modifier(KenBurns()) }
}

/// Custom pull-to-refresh: a football that rolls in as you pull and spins while refreshing.
/// Used with `.refreshable` (whose own spinner is hidden by `RefreshBall.hideSystemSpinner()`).
struct RefreshBall: View {
    let pull: CGFloat           // points pulled past the top (0…)
    let refreshing: Bool
    /// b35 (owner: a football on NBA pages): the page's own sport ball, or a neutral arrows mark on mixed pages.
    var symbol: String = RefreshBall.neutral
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var spin = 0.0
    static let neutral = "arrow.triangle.2.circlepath"
    static func symbol(league: String?) -> String {
        guard let l = league, let sport = Sport(rawValue: String(l.split(separator: "/").first ?? "")) else { return neutral }
        switch sport {
        case .soccer: return "soccerball"
        case .basketball: return "basketball.fill"
        case .football: return "football.fill"
        case .hockey: return "hockey.puck.fill"
        case .baseball: return "baseball.fill"
        case .tennis: return "tennisball.fill"
        case .volleyball: return "volleyball.fill"
        default: return neutral
        }
    }
    var body: some View {
        let k = min(pull / 80, 1)
        Image(systemName: symbol)
            .font(.system(size: 19.5, weight: .semibold))
            .foregroundStyle(DS.pearl)
            .rotationEffect(.degrees(reduce ? 0 : Double(pull) * 3 + spin))
            .scaleEffect(0.5 + 0.5 * (refreshing ? 1 : k))
            .opacity(refreshing ? 1 : Double(k))
            .frame(height: 27)
            .onChange(of: refreshing) { _, r in
                guard r, !reduce else { spin = 0; return }
                withAnimation(.linear(duration: 0.9)) { spin += 360 }
            }
            .accessibilityHidden(true)
    }

    @MainActor static func hideSystemSpinner() {
        UIRefreshControl.appearance().tintColor = .clear
    }
}

/// Hero entrance for the game page header: crests and score settle from the row's scale (event-driven, once per open).
struct HeroEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var inPlace = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(inPlace || reduce ? 1 : 0.86, anchor: .top)
            .offset(y: inPlace || reduce ? 0 : 14)
            .opacity(inPlace || reduce ? 1 : 0.4)
            .onAppear { withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { inPlace = true } }
    }
}

extension View {
    /// b39: no entrance (draws in place at full strength).
    func heroEntrance() -> some View { self }
}

/// `.refreshable` with the rolling-ball indicator (apply to a ScrollView).
private struct BallRefreshable: ViewModifier {
    let action: @MainActor () async -> Void
    var symbol: String = RefreshBall.neutral
    @State private var pullY: CGFloat = 0
    @State private var refreshing = false
    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { g in max(0, -(g.contentOffset.y + g.contentInsets.top)).rounded() } action: { _, v in pullY = v }
            .overlay(alignment: .top) {
                if pullY > 4 || refreshing { RefreshBall(pull: pullY, refreshing: refreshing, symbol: symbol).padding(.top, 2).allowsHitTesting(false) }
            }
            .refreshable { refreshing = true; await action(); refreshing = false }
    }
}

extension View {
    func ballRefreshable(symbol: String = RefreshBall.neutral, _ action: @escaping @MainActor () async -> Void) -> some View {
        modifier(BallRefreshable(action: action, symbol: symbol))
    }
}
