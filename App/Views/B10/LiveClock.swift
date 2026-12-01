import SwiftUI

// MARK: - Build 10 live clock: mm:ss ticking every second in front of you
//
// Football counts UP from the feed's clock (seconds since kick-off, read at `fetchedAt`), a period never shows
// earlier than its start (2nd half from 45:00), stoppage shows as 45+1:12 / 90+2:14, and the clock freezes at
// half time and full time. Basketball, American football and hockey count DOWN from the feed's clock, but only
// while it runs: the clock is treated as running when it moved between the last two polls (the scoreboard has no
// running flag), otherwise it shows the frozen value. Every poll re-syncs. Only visible live rows tick (one
// TimelineView per row on screen); the Live Activity uses the system timer text (no pushes per second).

enum LiveClock {
    private struct Sample { var clock: Double; var fetchedAt: Date; var running: Bool }
    @MainActor private static var samples: [String: Sample] = [:]

    /// Longest the clock runs on by itself without a fresh reading (a stalled feed never runs away).
    private static let maxDrift: TimeInterval = 150

    static func isCountdown(_ s: Sport) -> Bool { s == .basketball || s == .football || s == .hockey }

    /// Whether this game shows a ticking clock.
    @MainActor static func ticks(_ g: Game) -> Bool {
        guard g.isLive, g.clockSeconds != nil, g.fetchedAt != nil else { return false }
        if GameText.breakState(g) != nil { return false }   // b25: a break never ticks
        if g.sport == .soccer { return !isBreak(g) }
        if isCountdown(g.sport) { return running(g) }
        return false
    }

    static func isBreak(_ g: Game) -> Bool {
        let d = (g.shortDetail + " " + g.statusDetail).lowercased()
        if GameText.breakState(g) != nil { return true }
        return d.contains("half") && !d.contains("1st half") && !d.contains("2nd half") || d.contains("ht") && d.count < 8
            || d.contains("end of") || d.contains("delay") || d.contains("intermission")
    }

    /// Countdown clocks: remember the last reading per game and call it running when it moved since the one before.
    @MainActor private static func running(_ g: Game) -> Bool {
        guard let c = g.clockSeconds, let at = g.fetchedAt else { return false }
        if var s = samples[g.id] {
            if s.fetchedAt != at {
                s.running = c != s.clock && c > 0
                s.clock = c; s.fetchedAt = at
                samples[g.id] = s
            }
            return s.running && !isBreak(g)
        }
        samples[g.id] = Sample(clock: c, fetchedAt: at, running: false)
        return false
    }

    /// Clock text at `now`: "67:12", "45+1:05", "Q3 4:12". Nil when the game has no usable clock.
    @MainActor static func text(_ g: Game, at now: Date) -> String? {
        guard g.isLive, let c = g.clockSeconds, let at = g.fetchedAt else { return nil }
        // Build 25 (owner IMG_9061/62): a break shows its name ("Halftime", "End of Q3"), never "Q2 0:00".
        if GameText.breakState(g) != nil { return nil }
        let drift = min(max(0, now.timeIntervalSince(at)), maxDrift)
        if g.sport == .soccer {
            if isBreak(g) { return nil }
            var t = c + drift
            let p = g.period ?? 1
            let starts: [Int: Double] = [1: 0, 2: 2700, 3: 5400, 4: 6300]
            let ends: [Int: Double] = [1: 2700, 2: 5400, 3: 6300, 4: 7200]
            if let st = starts[p] { t = max(t, st) }
            if let end = ends[p], t >= end {
                return "\(Int(end) / 60)+" + mmss(t - end)
            }
            return mmss(t)
        }
        if isCountdown(g.sport) {
            let left = ticks(g) ? max(0, c - drift) : c
            return period(g).map { $0 + " " + mmss(left) } ?? mmss(left)
        }
        return nil
    }

    private static func period(_ g: Game) -> String? {
        guard let p = g.period, p > 0 else { return nil }
        switch g.sport {
        case .hockey: return p > 3 ? L.s("OT") : "P\(p)"
        case .basketball, .football: return p > 4 ? L.s("OT") : "Q\(p)"
        default: return nil
        }
    }

    static func mmss(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The live clock as text: ticks once a second while the game clock runs, otherwise the feed's status.
struct LiveClockText: View {
    let game: Game
    var font: Font = .num(13, .bold)
    var color: Color = DS.coralText
    var body: some View {
        let color = GameText.breakState(game) != nil ? GameText.breakAmber : self.color
        if LiveClock.ticks(game) {
            Ticking(every: 1) { tickDate in
                Text(LiveClock.text(game, at: tickDate) ?? GameText.status(game))
                    .font(font).foregroundStyle(color).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        } else {
            Text(LiveClock.text(game, at: Date()) ?? GameText.status(game))
                .font(font).foregroundStyle(color).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Red live dot + ticking clock ("● 67:12"), the live line under a score.
struct LiveClockPill: View {
    let game: Game
    var size: CGFloat = 12.0
    var body: some View {
        HStack(spacing: size * 0.38) {
            LiveDot(size: size * 0.5, paused: GameText.breakState(game) != nil)
            LiveClockText(game: game, font: .num(size / DS.k, .bold), color: DS.coralText)
        }
    }
}
