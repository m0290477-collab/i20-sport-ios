import SwiftUI

// MARK: - Build 25 (owner IMG_9068): the main header's "i24 Sports" wordmark, ~17 % bigger and always gently alive.
// A spring pop-in on app open (0.85 → 1), then one continuous loop: a soft gold/white shimmer sweeps across the
// letters every ~2.8 s, the coral dot on the "i" breathes (faster and brighter while any game is live) and the mark
// floats 1.0 ↔ 1.04. One TimelineView at ≤ 30 fps draws it, paused in the background, while the header is off
// screen and under Reduce Motion (static then). Scale/offset only — no layout change, so the list never re-lays out.

struct HeaderWordmark: View {
    var size: CGFloat = 27.5
    @Environment(DataStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onScreen = false
    @State private var popped = HeaderWordmark.didPop
    @State private var live = false
    /// Build 29 (hang hunt #2 item 14): the full loop (shimmer, float, breath at 30 fps) runs in short bursts — on
    /// appear, on return to the app and on pull-to-refresh — then the mark rests on its static frame. While a game is
    /// live only the coral dot keeps breathing, at 10 fps. Same look, no endless 30 fps redraw under scrolling lists.
    @State private var burst = true
    @State private var wakeTick = 0
    static let wake = Notification.Name("i24.wordmark.wake")
    @MainActor static func wakeUp() { NotificationCenter.default.post(name: wake, object: nil) }
    nonisolated(unsafe) private static var didPop = false

    private static let gold = Color(red: 0.96, green: 0.84, blue: 0.55)

    var body: some View {
        let paused = reduceMotion || phase != .active || !onScreen || (!burst && !live)
        TimelineView(.animation(minimumInterval: burst ? 1.0 / 30.0 : 1.0 / 10.0, paused: paused)) { ctx in
            frame(t: paused ? nil : ctx.date.timeIntervalSinceReferenceDate, full: burst)
        }
        .scaleEffect(popped || reduceMotion ? 1 : 0.85, anchor: .leading)
        .opacity(popped || reduceMotion ? 1 : 0)
        .fixedSize()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("i24 Sports")
        .onAppear {
            onScreen = true
            if !popped {
                HeaderWordmark.didPop = true
                withAnimation(.spring(response: 0.55, dampingFraction: 0.55).delay(0.15)) { popped = true }
            }
        }
        .onDisappear { onScreen = false }
        .onReceive(NotificationCenter.default.publisher(for: Self.wake)) { _ in wakeTick &+= 1 }
        .task(id: "\(onScreen)\(phase == .active)\(wakeTick)") {
            guard onScreen, phase == .active, !reduceMotion else { return }
            burst = true
            try? await Task.sleep(for: .seconds(5.6))   // two shimmer sweeps
            if !Task.isCancelled { burst = false }
        }
        .task(id: phase == .active && onScreen) {
            // Cheap live check off the render path (no observation of every score tick).
            guard phase == .active, onScreen else { return }
            while !Task.isCancelled {
                let any = store.scoreboards.values.contains { $0.games.contains(where: \.isLive) }
                if any != live { live = any }
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    /// One frame of the loop; `t == nil` is the static mark.
    @ViewBuilder
    private func frame(t: Double?, full: Bool = true) -> some View {
        let breath: Double = t.map { (1 - cos($0 * 2 * .pi / (live ? 1.3 : 2.6))) / 2 } ?? 0.5
        let float: Double = full ? (t.map { (1 - cos($0 * 2 * .pi / 3.4)) / 2 } ?? 0) : 0
        // Shimmer: a 1.1 s sweep at the start of every 2.8 s cycle, then rest (bursts only).
        let sweep: Double? = (full ? t : nil).flatMap { v -> Double? in
            let p = v.truncatingRemainder(dividingBy: 2.8)
            return p < 1.1 ? p / 1.1 : nil
        }
        mark(breath: breath)
            .overlay {
                if let sweep {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, Color.white.opacity(0.75), Self.gold.opacity(0.85), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.42)
                            .rotationEffect(.degrees(14))
                            .offset(x: (sweep * 1.7 - 0.5) * g.size.width)
                    }
                    .mask(mark(breath: breath, plain: true))
                    .allowsHitTesting(false)
                }
            }
            .scaleEffect(1 + 0.04 * float, anchor: .leading)
    }

    private func mark(breath: Double, plain: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.2) {
            Text("\u{0131}24")
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(DS.pearl)
                .overlay(alignment: .topLeading) {
                    if !plain {
                        let s = live ? 1 + 0.28 * breath : 0.9 + 0.16 * breath
                        Circle().fill(DS.coral)
                            .frame(width: size * 0.2, height: size * 0.2)
                            .scaleEffect(s)
                            .opacity(live ? 0.8 + 0.2 * breath : 0.7 + 0.3 * breath)
                            .shadow(color: DS.coral.opacity(live ? 0.55 + 0.45 * breath : 0.35 + 0.3 * breath),
                                    radius: size * (live ? 0.1 + 0.16 * breath : 0.07 + 0.07 * breath))
                            .offset(x: size * 0.035, y: size * 0.1)
                    }
                }
            Text("Sports").font(.system(size: size * 0.92, weight: .medium)).foregroundStyle(DS.mist)
        }
        .lineLimit(1)
    }
}
