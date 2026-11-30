import SwiftUI
import UIKit

// MARK: - Build 9: launch gate (build 18: 1 s, up to 1.5 s only while data loads)
//
// Cold launch (and a return after 10+ minutes in the background) opens on a short gate while Home's scoreboards,
// the followed teams' boards and their crests are fetched. It is personal: with a followed team it shows that
// team's crest glowing in its colour and the team's most relevant game sliding in under it (live > next > last);
// with nothing followed, the animated i20 Halo logo. The app enters after 1 s when the data is ready, otherwise as
// soon as it is, never later than 1.5 s (the disk snapshot is shown when the network is slow). Reduce Motion: fade.

@MainActor
@Observable
final class LaunchGate {
    static let shared = LaunchGate()
    private(set) var visible = false
    /// Minimum on-screen time so the gate never flickers (the logo/score needs a beat to read).
    /// Build 10: the G3 "Ball drop" gate played for 3 s. Build 18 (owner): 1 s; it stays longer only while the
    /// data is not ready yet, and never past 1.5 s (the disk snapshot is shown when the network is slow).
    static let minShow: Double = 1.0
    static let maxShow: Double = 1.5
    @ObservationIgnored private var backgroundAt: Date?
    @ObservationIgnored private var started = false
    @ObservationIgnored private(set) var shownAt = Date()
    /// Did this gate finish with fresh data (→ "Updated just now")?
    @ObservationIgnored private var fresh = false

    /// Cold launch: called once from RootView.
    func coldLaunch(store: DataStore) {
        guard !started else { return }
        started = true
        AppUpdate.check()
        #if DEBUG
        if ScreenRouter.requested == "perf" { return }   // the perf probe starts it after the debug setup
        if let s = ScreenRouter.requested {
            // Screenshot harness: only the gate screens show it, and hold it still for the shot.
            if s == "gate" || s == "gateteam" { visible = true; shownAt = Date() }
            return
        }
        #endif
        guard store.prefs.onboarded else { return }      // first launch goes straight to onboarding
        run(store: store)
    }

    func didEnterBackground() { backgroundAt = Date() }

    /// Warm resume: no gate under 10 minutes in the background; after that the gate refreshes once more.
    func didBecomeActive(store: DataStore) {
        defer { backgroundAt = nil }
        guard let at = backgroundAt, Date().timeIntervalSince(at) >= 600, store.prefs.onboarded, !visible else { return }
        #if DEBUG
        if ScreenRouter.requested != nil { return }
        #endif
        run(store: store)
    }

    #if DEBUG
    func debugStart(store: DataStore) { started = true; run(store: store) }
    #endif

    private func run(store: DataStore) {
        visible = true; shownAt = Date(); fresh = false
        Task { @MainActor in
            // Whichever comes first: data ready, or the 1.5 s cap (the network is never waited on longer).
            self.fresh = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                let once = Once()
                Task { @MainActor in await Self.prefetch(store: store); if once.fire() { cont.resume(returning: true) } }
                Task { @MainActor in try? await Task.sleep(for: .seconds(Self.maxShow)); if once.fire() { cont.resume(returning: false) } }
            }
            let shown = Date().timeIntervalSince(shownAt)
            if shown < Self.minShow { try? await Task.sleep(for: .seconds(Self.minShow - shown)) }
            finish()
        }
    }

    private func finish() {
        let reduce = UIAccessibility.isReduceMotionEnabled
        withAnimation(reduce ? .easeOut(duration: 0.25) : .easeInOut(duration: 0.38)) { visible = false }
        if fresh {
            Task { try? await Task.sleep(for: .milliseconds(450)); ToastCenter.shared.show(L.s("Updated just now"), symbol: "checkmark.circle.fill", anchor: .center) }
        }
        // Non-critical work waits until the gate is gone (defer launch work off the first frame).
        Task(priority: .utility) { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            SearchIndex.shared.warm()
        }
    }

    /// Home's boards (today) + followed teams' boards (yesterday / today / upcoming) + their crests, in parallel.
    static func prefetch(store: DataStore) async {
        let home = Array(store.prefs.homeLeagues.prefix(10))
        let mine = store.myTeamLeagues
        let crests = store.prefs.followedTeams.prefix(8).compactMap(\.logoURL)
        await withTaskGroup(of: Void.self) { g in
            for k in home { g.addTask { await store.loadScoreboard(k, .today) } }
            for k in mine {
                if !home.contains(k) { g.addTask { await store.loadScoreboard(k, .today) } }
                g.addTask { await store.loadScoreboard(k, .upcoming) }
                g.addTask { await store.loadScoreboard(k, .yesterday) }
            }
            for u in crests { g.addTask { _ = await ImageCache.shared.image(u) } }
        }
    }

    // MARK: Personal pick

    struct Pick: Equatable {
        let team: FollowedTeam
        let game: Game?
    }

    /// The followed team to feature: the one that is live, else the one playing soonest, else the latest result.
    static func pick(store: DataStore) -> Pick? {
        let teams = store.prefs.followedTeams
        guard !teams.isEmpty else { return nil }
        var live: (FollowedTeam, Game)?, next: (FollowedTeam, Game)?, last: (FollowedTeam, Game)?
        for t in teams {
            let games = DayTab.allCases.flatMap { store.games(t.leagueKey, $0) }.filter { g in g.competitors.contains { $0.id == t.teamId } }
            for g in games {
                if g.isLive { if live == nil { live = (t, g) } }
                else if g.state == .pre { if next == nil || g.date < next!.1.date { next = (t, g) } }
                else if g.state == .post { if last == nil || g.date > last!.1.date { last = (t, g) } }
            }
        }
        if let x = live ?? next ?? last { return Pick(team: x.0, game: x.1) }
        return Pick(team: teams[0], game: nil)
    }
}

private final class Once: @unchecked Sendable {   // both racers run on the main actor
    private var done = false
    func fire() -> Bool { if done { return false }; done = true; return true }
}

/// When the app version changes: forget "not found" answers cached by older builds (player photos, match lookups).
enum AppUpdate {
    @MainActor static func check() {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let key = "i20.lastBuild"
        guard UserDefaults.standard.string(forKey: key) != build else { return }
        UserDefaults.standard.set(build, forKey: key)
        Task { await PlayerPhotos.shared.dropMisses() }
        // Image cache files for misses never exist; stale HTML error bodies are rejected on decode. Nothing else to drop.
    }
}

/// G3 "Ball drop" (approved 2026-11-29, i20-gate/G3): a ball falls onto the dotless ı20, bounces once on the stem
/// with an emerald ripple, then shrinks into the coral dot of the i; SPORT and the user's game fade in. 3 s in all
/// (the gate holds the last frame while Home's data arrives). Reduce Motion: the final frame with a fade.
struct LaunchGateView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var dropY: CGFloat = -460
    @State private var spin: Double = -200
    @State private var ripple = false
    @State private var lit = false
    @State private var dot = false
    @State private var sportIn = false
    private let size: CGFloat = 112

    var body: some View {
        let pick = LaunchGate.pick(store: store)
        ZStack {
            // Build 13: the glow is drawn behind, so the gate's width is the screen's (a 520-pt child widened the
            // stack and pushed the match card past both edges).
            DS.night.ignoresSafeArea()
                .overlay {
                    RadialGradient(colors: [DS.emerald.opacity(0.26), DS.emerald.opacity(0.05), .clear], center: .center, startRadius: 0, endRadius: 260)
                        .frame(width: 520, height: 520)
                        .opacity(lit ? 1 : 0)
                        .allowsHitTesting(false)
                }
            VStack(spacing: 20) {
                ZStack {
                    ForEach(0..<2, id: \.self) { i in
                        Ellipse().stroke(DS.emerald.opacity(0.7), lineWidth: 1.4)
                            .frame(width: 300, height: 96)
                            .scaleEffect(ripple ? 1.5 + Double(i) * 0.5 : 0.15)
                            .opacity(ripple ? 0 : (lit ? 0.8 : 0))
                            .offset(y: -size * 0.12)
                    }
                    Text("\u{0131}20")
                        .font(.system(size: size, weight: .heavy, design: .rounded))
                        .foregroundStyle(DS.pearl.opacity(lit ? 1 : 0.5))
                        .overlay(alignment: .topLeading) {
                            ZStack {
                                Image(systemName: "soccerball.inverse").resizable().scaledToFit().foregroundStyle(.white)
                                    .rotationEffect(.degrees(spin))
                                    .opacity(dot ? 0 : 1)
                                Circle().fill(DS.coral)
                                    .shadow(color: DS.coral.opacity(0.8), radius: dot ? 12 : 0)
                                    .opacity(dot ? 1 : 0)
                            }
                            .frame(width: size * 0.2, height: size * 0.2)
                            .scaleEffect(dot ? 1 : 2.1)
                            .offset(x: size * 0.035, y: size * 0.1 + dropY)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                }
                Text("SPORT").font(.system(size: 17, weight: .semibold)).tracking(7).foregroundStyle(DS.mist)
                    .opacity(sportIn ? 1 : 0)
                // Build 13 (owner, IMG_8921): the whole match or nothing — both crests, both full names, league and
                // local kick-off (or live score/minute, or final). Never a half line while data is still loading.
                Group {
                    if let p = pick, let g = p.game, GateMatchCard.ready(g) { GateMatchCard(game: g) }
                }
                .frame(height: 132)
                .opacity(sportIn ? 1 : 0)
                .offset(y: sportIn || reduce ? 0 : 12)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("i20 Sport")
        .onAppear { play() }
    }

    private func play() {
        if reduce {
            dropY = 0; spin = 0; lit = true; dot = true
            withAnimation(.easeOut(duration: 0.3)) { sportIn = true }
            return
        }
        Task { @MainActor in
            // Build 18: the whole drop fits the 1 s gate.
            // 0.0–0.25 s: the ball falls onto the stem of the ı.
            withAnimation(.easeIn(duration: 0.25)) { dropY = 0; spin = 0 }
            try? await Task.sleep(for: .milliseconds(250))
            // 0.25–0.55 s: one bounce, the emerald ripple spreads, the wordmark lights up.
            Haptics.tap()
            withAnimation(.easeOut(duration: 0.14)) { dropY = -size * 0.42; lit = true; spin = 40 }
            withAnimation(.easeOut(duration: 0.6)) { ripple = true }
            try? await Task.sleep(for: .milliseconds(140))
            withAnimation(.easeIn(duration: 0.16)) { dropY = 0; spin = 70 }
            try? await Task.sleep(for: .milliseconds(160))
            // 0.55–0.85 s: the ball becomes the coral dot; SPORT and the game fade in.
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { dot = true }
            withAnimation(.easeOut(duration: 0.3)) { sportIn = true }
        }
    }
}

/// i20 Halo logotype: dotless ı with the coral live dot (breathes once when `breathe` flips).
struct HaloMark: View {
    var size: CGFloat
    var breathe: Bool
    var body: some View {
        Text("\u{0131}20")
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(DS.pearl)
            .overlay(alignment: .topLeading) {
                Circle().fill(DS.coral)
                    .frame(width: size * 0.2, height: size * 0.2)
                    .shadow(color: DS.coral.opacity(breathe ? 0.9 : 0.5), radius: size * (breathe ? 0.22 : 0.1))
                    .scaleEffect(breathe ? 1.3 : 1)
                    .offset(x: size * 0.055, y: size * 0.02)
            }
            .shadow(color: DS.emerald.opacity(0.35), radius: size * 0.25)
            .environment(\.layoutDirection, .leftToRight)
    }
}

/// Build 13: the featured game as a small card — league, crest + full name on both sides, centre = kick-off
/// (day + local time), live score + minute, or final score (winner bright, loser dimmed).
struct GateMatchCard: View {
    let game: Game
    static func ready(_ g: Game) -> Bool {
        guard g.competitors.count == 2, let l = g.leftSide, let r = g.rightSide else { return false }
        return !l.displayName.isEmpty && !r.displayName.isEmpty
    }
    var body: some View {
        let league = LeagueCatalog.league(game.leagueKey)?.name(L.language)
        VStack(spacing: 10) {
            if let league, !league.isEmpty {
                Text(league).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
            }
            HStack(alignment: .top, spacing: 8) {
                side(game.leftSide)
                centre.frame(width: 104).padding(.top, 6)
                side(game.rightSide)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(DS.s2))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
        .padding(.horizontal, 22)
    }
    private func side(_ c: Competitor?) -> some View {
        let tone = GameText.tone(c, in: game)
        return VStack(spacing: 6) {
            TeamLogo(url: c?.logoURL, size: 38, fallbackText: c?.abbreviation ?? "")
            Text(c?.displayName ?? "").font(.system(size: 14, weight: tone.weight(.semibold))).foregroundStyle(DS.pearl)
                .opacity(tone.opacity)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
    @ViewBuilder private var centre: some View {
        VStack(spacing: 4) {
            if game.state == .pre {
                Text(game.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L.language.locale)))
                    .font(.num(22, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.6)
                Text(GateLine.day(game.date)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.7)
            } else if game.state == .live || game.state == .post {
                GameText.toneScore(game, hidden: false, sep: " – ", base: DS.pearl, sepColor: DS.slate)
                    .font(.num(26, .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                if game.isLive {
                    HStack(spacing: 5) {
                        Circle().fill(DS.coral).frame(width: 7, height: 7)
                        Text(GameText.status(game)).font(.num(13, .bold)).foregroundStyle(DS.coral).lineLimit(1).minimumScaleFactor(0.7)
                    }
                } else {
                    Text(GameText.status(game)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
                }
            } else {
                Text(GameText.status(game)).font(.num(15, .bold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }
}

/// "Real Madrid 1–0 Barça · 63'" (live dot) · "vs Barça · Today 12:00" · "1–2 Final vs Alavés".
struct GateLine: View {
    let team: FollowedTeam
    let game: Game
    var breathe: Bool = false

    var body: some View {
        let mine = game.competitors.first { $0.id == team.teamId }
        let other = game.competitors.first { $0.id != team.teamId }
        let oppName = other?.displayShort ?? ""
        HStack(spacing: 10) {
            if game.isLive {
                Circle().fill(DS.coral).frame(width: 9, height: 9)
                    .scaleEffect(breathe ? 1.35 : 1)
                    .shadow(color: DS.coral.opacity(0.7), radius: 4)
                Text("\(mine?.displayShort ?? team.displayName) \(mine?.score ?? "0")–\(other?.score ?? "0") \(oppName)")
                    .font(.num(22, .heavy))
                Text("· " + GameText.status(game)).font(.num(18, .bold)).foregroundStyle(DS.coral)
            } else if game.state == .pre {
                Text(L.f("vs %@", oppName)).font(.rounded(22, .heavy))
                Text("· " + Self.when(game.date)).font(.rounded(18, .semibold)).foregroundStyle(DS.mist)
            } else {
                Text("\(mine?.score ?? "0")–\(other?.score ?? "0")").font(.num(22, .heavy))
                Text(L.s("Final")).font(.rounded(16, .bold)).foregroundStyle(DS.mist)
                Text(L.f("vs %@", oppName)).font(.rounded(20, .heavy))
            }
        }
        .foregroundStyle(DS.pearl)
        .lineLimit(1).minimumScaleFactor(0.7)
        .monospacedDigit()
        .padding(.horizontal, 18).frame(height: 46)
        .background(Capsule().fill(DS.s2))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
        .padding(.horizontal, 24)
    }

    /// "Today" · "Tomorrow" · "Tue 2 Dec"
    static func day(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return L.s("Today") }
        if cal.isDateInTomorrow(d) { return L.s("Tomorrow") }
        return d.formatted(Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).locale(L.language.locale))
    }

    static func when(_ d: Date) -> String {
        let cal = Calendar.current
        let time = d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L.language.locale))
        if cal.isDateInToday(d) { return L.s("Today") + " " + time }
        if cal.isDateInTomorrow(d) { return L.s("Tomorrow") + " " + time }
        return d.formatted(Date.FormatStyle().weekday(.abbreviated).locale(L.language.locale)) + " " + time
    }
}
