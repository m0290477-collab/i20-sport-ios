import SwiftUI
import UIKit

// MARK: - Build 9: launch gate (≤ 2 s)
//
// Cold launch (and a return after 10+ minutes in the background) opens on a short gate while Home's scoreboards,
// the followed teams' boards and their crests are fetched. It is personal: with a followed team it shows that
// team's crest glowing in its colour and the team's most relevant game sliding in under it (live > next > last);
// with nothing followed, the animated i20 Halo logo. The app enters as soon as the data is ready, never later than
// 2 s (the disk snapshot is shown when the network is slow, so it is never blank). Reduce Motion: plain fade.

@MainActor
@Observable
final class LaunchGate {
    static let shared = LaunchGate()
    private(set) var visible = false
    /// Minimum on-screen time so the gate never flickers (the logo/score needs a beat to read).
    static let minShow: Double = 0.7
    static let maxShow: Double = 2.0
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
            // Whichever comes first: data ready, or the 2 s cap (the network is never waited on longer).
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

struct LaunchGateView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var appeared = false
    @State private var lineIn = false
    @State private var breathe = false

    var body: some View {
        let pick = LaunchGate.pick(store: store)
        ZStack {
            DS.night.ignoresSafeArea()
            if let p = pick {
                teamGate(p)
            } else {
                haloGate
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("i20 Sport")
        .onAppear {
            if reduce { appeared = true; lineIn = true; return }
            withAnimation(.easeOut(duration: 0.45)) { appeared = true }
            // The live dot breathes once (in, out), never loops.
            withAnimation(.easeInOut(duration: 0.55).delay(0.35)) { breathe = true }
            Task { try? await Task.sleep(for: .milliseconds(900)); withAnimation(.easeInOut(duration: 0.5)) { breathe = false } }
        }
    }

    // Nothing followed: the Halo logo with a soft emerald glow.
    private var haloGate: some View {
        ZStack {
            RadialGradient(colors: [DS.emerald.opacity(0.32), DS.emerald.opacity(0.06), .clear], center: .center, startRadius: 0, endRadius: 220)
                .frame(width: 440, height: 440)
                .opacity(appeared ? 1 : 0)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                HaloMark(size: 74, breathe: breathe)
                Text("Sport").font(.system(size: 60, weight: .medium)).foregroundStyle(DS.mist)
            }
            .environment(\.layoutDirection, .leftToRight)
            .scaleEffect(reduce ? 1 : (appeared ? 1 : 0.94))
            .opacity(appeared ? 1 : 0)
        }
    }

    // A followed team: its crest glowing in its colour, and its most relevant game sliding in under it.
    private func teamGate(_ p: LaunchGate.Pick) -> some View {
        let tint = Color(hex: TeamColor.usable(p.team.colorHex, nil))
        return VStack(spacing: 26) {
            ZStack {
                RadialGradient(colors: [tint.opacity(0.42), tint.opacity(0.10), .clear], center: .center, startRadius: 0, endRadius: 190)
                    .frame(width: 380, height: 380)
                    .opacity(appeared ? 1 : 0)
                TeamLogo(url: p.team.logoURL, size: 128, fallbackText: p.team.abbreviation)
                    .shadow(color: tint.opacity(0.55), radius: 22)
                    .scaleEffect(reduce ? 1 : (appeared ? 1 : 0.9))
                    .opacity(appeared ? 1 : 0)
            }
            .frame(height: 220)
            Group {
                if let g = p.game { GateLine(team: p.team, game: g, breathe: breathe) }
                else { Text(p.team.name).font(.rounded(22, .heavy)).foregroundStyle(DS.pearl) }
            }
            .frame(height: 48)
            .offset(y: reduce ? 0 : (lineIn ? 0 : 18))
            .opacity(lineIn ? 1 : 0)
            .onChange(of: p.game?.id, initial: true) { _, id in
                guard id != nil || p.game == nil, !lineIn else { return }
                if reduce { lineIn = true; return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85).delay(0.25)) { lineIn = true }
            }
            HaloMark(size: 22, breathe: false).opacity(appeared ? 0.7 : 0)
        }
        .padding(.bottom, 40)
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

/// "Real Madrid 1–0 Barça · 63'" (live dot) · "vs Barça · Today 12:00" · "1–2 Final vs Alavés".
struct GateLine: View {
    let team: FollowedTeam
    let game: Game
    var breathe: Bool = false

    var body: some View {
        let mine = game.competitors.first { $0.id == team.teamId }
        let other = game.competitors.first { $0.id != team.teamId }
        let oppName = other?.shortName ?? other?.name ?? ""
        HStack(spacing: 10) {
            if game.isLive {
                Circle().fill(DS.coral).frame(width: 9, height: 9)
                    .scaleEffect(breathe ? 1.35 : 1)
                    .shadow(color: DS.coral.opacity(0.7), radius: 4)
                Text("\(mine?.shortName ?? team.name) \(mine?.score ?? "0")–\(other?.score ?? "0") \(oppName)")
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

    static func when(_ d: Date) -> String {
        let cal = Calendar.current
        let time = d.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L.language.locale))
        if cal.isDateInToday(d) { return L.s("Today") + " " + time }
        if cal.isDateInTomorrow(d) { return L.s("Tomorrow") + " " + time }
        return d.formatted(Date.FormatStyle().weekday(.abbreviated).locale(L.language.locale)) + " " + time
    }
}
