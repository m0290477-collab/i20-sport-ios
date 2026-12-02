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
    /// Build 25 (owner IMG_9070): the animated splash shows at least ~0.8 s and never past 2 s (data first).
    static let minShow: Double = 0.8
    /// b39 (owner: cold start slow): Home's saved boards open the gate at `minShow`; only a phone with nothing saved
    /// waits for the network, and never past 1.2 s (was 2 s).
    static let maxShow: Double = 1.2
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

    /// Build 41: a notification tap opens its page at once — the splash steps aside (and a cold launch skips it).
    func dismissForDeepLink() {
        if !started { skipNext = true }
        if visible { withAnimation(.easeOut(duration: 0.15)) { visible = false } }
    }
    @ObservationIgnored private var skipNext = false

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
        if skipNext { skipNext = false; Task { @MainActor in await Self.prefetch(store: store, firstData: {}); Self.afterFirstPaint(store: store); try? await Task.sleep(for: .seconds(1.2)); SearchIndex.shared.warm() }; return }
        visible = true; shownAt = Date(); fresh = false
        pendingStore = store
        Task { @MainActor in
            // Whichever comes first: data ready, or the 1.5 s cap (the network is never waited on longer).
            self.fresh = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                let once = Once()
                // Build 29 (owner: launch slow): the gate opens on the first board that lands (the rest keep loading
                // under Home); the extras (yesterday / upcoming) start only after the first paint.
                Task { @MainActor in await Self.prefetch(store: store, firstData: { if once.fire() { cont.resume(returning: true) } }); if once.fire() { cont.resume(returning: true) } }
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
            // Build 25 (owner IMG_9058): no "Updated just now" toast after launch — it sat on the day picker and hid "Today". Fresh data shows by itself; pull-to-refresh stays.
        }
        // Non-critical work waits until the gate is gone (defer launch work off the first frame).
        Task(priority: .utility) { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            SearchIndex.shared.warm()
        }
        if let store = pendingStore { pendingStore = nil; Self.afterFirstPaint(store: store) }
    }
    @ObservationIgnored private var pendingStore: DataStore?

    /// Build 29: the followed teams' yesterday / upcoming boards, ~1 s after the gate is gone, four at a time.
    static func afterFirstPaint(store: DataStore) {
        let mine = store.myTeamLeagues
        guard !mine.isEmpty else { return }
        Task(priority: .utility) { @MainActor in
            try? await Task.sleep(for: .seconds(1.0))
            let jobs = mine.flatMap { [($0, DayTab.upcoming), ($0, DayTab.yesterday)] }
            for chunk in stride(from: 0, to: jobs.count, by: 4).map({ Array(jobs[$0..<min($0 + 4, jobs.count)]) }) {
                await withTaskGroup(of: Void.self) { g in for (k, d) in chunk { g.addTask { await store.loadScoreboard(k, d) } } }
            }
        }
    }

    /// Build 29: only what Home's first screen draws — today's boards of the leagues Home shows (followed teams'
    /// leagues first) and the followed crests at the size Home draws them. `firstData` fires when the first board is in.
    static func prefetch(store: DataStore, firstData: @escaping @MainActor () -> Void = {}) async {
        let mine = store.myTeamLeagues
        var leagues = mine
        for k in store.prefs.homeLeagues.prefix(10) where !leagues.contains(k) { leagues.append(k) }
        let crests = store.prefs.followedTeams.prefix(8).compactMap(\.logoURL)
        ImageCache.warmCrests(crests)
        let ls = leagues
        // b39: the last saved boards count as ready — Home draws them in its first frame and refreshes behind.
        if ls.contains(where: { store.scoreboard($0, .today) != nil }) { firstData() }
        await withTaskGroup(of: Bool.self) { g in
            for k in ls { g.addTask { await store.loadScoreboard(k, .today); return true } }
            var fired = false
            while let _ = await g.next() {
                if !fired, ls.contains(where: { store.scoreboard($0, .today) != nil }) { fired = true; firstData() }
            }
        }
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

/// Build 19 (owner pick, splash D): the static launch screen (emerald → night, ring + ball, "i24 Sports") stays on
/// screen, pixel for pixel the same image, until Home's first data is in (disk snapshot first), then crossfades into
/// Home. Drawn at the image's own point size, centred — exactly how the system draws the launch screen.
struct LaunchGateView: View {
    var body: some View {
        // Build 26 QA (splash flash): the overlay this sits in is not exactly the screen (CI recordings showed the
        // animated picture ~7 pt lower than the system launch screen on both the 16e and the 17 Pro Max, so the
        // hand-off cross-faded two offset copies). Pin the picture's centre to the screen's centre in global
        // coordinates instead of trusting the container's frame.
        GeometryReader { g in
            let f = g.frame(in: .global)
            let screen = UIScreen.main.bounds
            ZStack(alignment: .topLeading) {
                Color("LaunchBG")
                // Build 25 (owner IMG_9070): the same picture, animated (first frame = the launch screen, pixel for pixel).
                SplashAnimated()
                    .fixedSize()
                    .position(x: screen.midX - f.minX, y: screen.midY - f.minY)
            }
            #if DEBUG
            .onAppear { print("SPLASHGEO frame=\(f) screen=\(screen)") }
            #endif
        }
        // Build 28 (owner IMG_9087): no clip — clipping trimmed the picture to the safe area (dark bands top and
        // bottom). The picture is drawn at full screen size and anything past the screen edge is simply off-screen.
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
