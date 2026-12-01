import SwiftUI
import UIKit
import Darwin

/// Build 11: `-legacy11 YES` (debug only) runs the build-10 paths for before/after numbers: full pages for every
/// game while paging, cross-faded section swap, animated day lists.
enum B11Legacy {
    @MainActor static var on: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "legacy11")
        #else
        false
        #endif
    }
}

/// Build 13: `-legacy13 YES` (debug only) runs the build-12 league-page paths (eager extras, 480 px crests,
/// non-equatable rows) for before/after scroll numbers on the same simulator.
enum B13Legacy {
    @MainActor static var on: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "legacy13")
        #else
        false
        #endif
    }
}

/// Build 14: `-legacy14 YES` (debug only) keeps build 13's neighbour warm-up on the game card (700 ms after rest, one
/// after the other) for a before/after on paging in the same app.
/// Build 14 (heat): `-legacyheat YES` (debug only) brings back the breathing live dot for a before/after.
enum B14Heat {
    @MainActor static var legacy: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "legacyheat")
        #else
        false
        #endif
    }
}

/// Build 15: `-legacy15 YES` (debug only) runs build 14's section switch (screens torn down and rebuilt) for an A/B.
/// Build 24 before/after switch: `-legacy24 YES` restores the build-22/23 pill glass morph, the single kept league
/// page and the full-strength section colour, so one binary measures both.
enum B24Legacy {
    @MainActor static var on: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "legacy24")
        #else
        false
        #endif
    }
}

enum B15Keep {
    @MainActor static var on: Bool {
        #if DEBUG
        !UserDefaults.standard.bool(forKey: "legacy15")
        #else
        true
        #endif
    }
}

/// Build 15: game-card neighbours as the light peek (`-peekpager YES|NO` overrides the default for A/B runs).
enum PeekPager {
    @MainActor static var on: Bool {
        if let v = UserDefaults.standard.object(forKey: "peekpager") as? String { return v == "YES" || v == "1" }
        if let v = UserDefaults.standard.object(forKey: "peekpager") as? Bool { return v }
        return defaultOn
    }
    static let defaultOn = true   // build 16: on by default (lighter neighbours); `-peekpager NO` for the old pager
}

enum B13PagingLegacy {
    @MainActor static var on: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "legacy14")
        #else
        false
        #endif
    }
}

/// Build 14 diagnosis (debug only): `-rowexp N` turns one piece of the league-page game row off to measure what each
/// costs while a long list scrolls in: 1 crest long-press menus, 2 the row's context menu, 3 the first-show rise,
/// 5 crests (empty circles), 6 all of these. 0 / absent = the real row.
enum RowExp {
    static let value: Int = {
        #if DEBUG
        UserDefaults.standard.integer(forKey: "rowexp")
        #else
        0
        #endif
    }()
    static var noCrestMenu: Bool { value == 1 || value == 6 }
    static var noRowMenu: Bool { value == 2 || value == 6 }
    static var noStagger: Bool { value == 3 || value == 6 }
    static var noCrests: Bool { value == 5 || value == 6 }
}

#if DEBUG
/// Build 9 simulator performance probe (debug builds only). Launch with `-perf YES` (and `-legacy YES` for the
/// build-8 code paths: no launch gate, launch work not deferred, blur bars). It drives the app by itself and prints
/// one `PERF key=value` line per measurement to stdout (the screens workflow saves stdout per launch):
///   launch_first_frame_ms  process start → first frame of the root view
///   launch_home_ready_ms   process start → Home showing games (data or snapshot)
///   home_to_game_ms        open a game → its page's first frame
///   tab_switch_ms          Home → a league page → that page's first frame
///   scroll_hitches / scroll_frames  dropped frames (> 1.5 × frame time) during a 2 s programmatic scroll
@MainActor
enum PerfProbe {
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "perf") }
    static var legacy: Bool { UserDefaults.standard.bool(forKey: "legacy") }
    private static var marks: [String: CFTimeInterval] = [:]
    private static var reported: Set<String> = []

    static func processStartMs() -> Double {
        var kinfo = kinfo_proc(); var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&mib, u_int(mib.count), &kinfo, &size, nil, 0)
        let tv = kinfo.kp_proc.p_un.__p_starttime
        let start = Double(tv.tv_sec) * 1000 + Double(tv.tv_usec) / 1000
        return Date().timeIntervalSince1970 * 1000 - start
    }

    static func report(_ key: String, _ value: Double) {
        guard enabled, !reported.contains(key) else { return }
        reported.insert(key)
        print("PERF \(key)=\(Int(value.rounded()))\(legacy ? " legacy" : "")\(B11Legacy.on ? " legacy11" : "")")
        fflush(stdout)
    }
    static func mark(_ key: String) { marks[key] = CACurrentMediaTime() }
    /// Reports the time since `mark(key)` once the next frame has been committed.
    static func endAfterFrame(_ key: String) {
        guard enabled, let t0 = marks[key] else { return }
        marks[key] = nil
        Task { @MainActor in
            CATransaction.begin()
            CATransaction.setCompletionBlock { MainActor.assumeIsolated { report(key, (CACurrentMediaTime() - t0) * 1000) } }
            CATransaction.commit()
        }
    }
    /// Build 24 harness (owner: switching is heavy): `-perf YES -switchcycle N` opens the menu and picks
    /// Home → PL → LaLiga → UCL → NBA → Search → Home, N rounds. Prints, per switch, the time to the next committed
    /// frame (`PERF sw_<to>_r<r>_ms`) and the hitches in the 700 ms after it (`PERF swh_<to>_r<r>`); totals at the end.
    static func switchCycle(store: DataStore, router: Router) async {
        let rounds = UserDefaults.standard.integer(forKey: "switchcycle")
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 15 {
            if store.prefs.homeLeagues.contains(where: { !store.games($0, .today).isEmpty || !store.games($0, .yesterday).isEmpty }) && !LaunchGate.shared.visible { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .seconds(3))
        let steps: [(String, MainSection)] = [("pl", .league("soccer/eng.1")), ("laliga", .league("soccer/esp.1")), ("ucl", .league("soccer/uefa.champions")),
                                              ("nba", .league("basketball/nba")), ("search", .search), ("home", .home)]
        var total = 0.0, totalH = 0, n = 0
        for r in 0..<rounds {
            for (name, sec) in steps {
                withAnimation(MenuMotion.open) { router.showMenu = true }
                try? await Task.sleep(for: .milliseconds(600))
                let mon = FrameMonitor(); mon.start()
                let a = CACurrentMediaTime()
                router.go(sec)
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    DispatchQueue.main.async { CATransaction.begin(); CATransaction.setCompletionBlock { c.resume() }; CATransaction.commit() }
                }
                let ms = (CACurrentMediaTime() - a) * 1000
                try? await Task.sleep(for: .milliseconds(700))
                let (_, h) = mon.stop()
                print("PERF sw_\(name)_r\(r)_ms=\(Int(ms.rounded())) swh_\(name)_r\(r)=\(h) pill=\(SectionPillLabel.title(router.main))\(B24Legacy.on ? " legacy24" : "")"); fflush(stdout)
                total += ms; totalH += h; n += 1
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        print("PERF sw_avg_ms=\(Int((total / Double(max(n, 1))).rounded())) sw_hitches=\(totalH) sw_n=\(n)\(B24Legacy.on ? " legacy24" : "")"); fflush(stdout)
    }

    static func firstFrame() {
        guard enabled else { return }
        Task { @MainActor in report("launch_first_frame_ms", processStartMs()) }
    }

    /// Drives the measurements once Home is up.
    static func run(store: DataStore, router: Router) async {
        guard enabled else { return }
        if UserDefaults.standard.bool(forKey: "perfnhl") { await nhlOnly(store: store, router: router); return }
        if UserDefaults.standard.integer(forKey: "switchcycle") > 0 { await switchCycle(store: store, router: router); return }
        // Home ready: the first followed league shows games (snapshot or network) and the gate is gone.
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 15 {
            let ready = store.prefs.homeLeagues.contains { !store.games($0, .today).isEmpty || !store.games($0, .yesterday).isEmpty } && !LaunchGate.shared.visible
            if ready { report("launch_home_ready_ms", processStartMs()); break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        try? await Task.sleep(for: .seconds(2))
        // Scroll Home.
        await scroll()
        try? await Task.sleep(for: .seconds(1))
        // Home → game.
        let pool = store.prefs.homeLeagues.flatMap { store.games($0, .today) + store.games($0, .yesterday) }.filter { $0.sport.isTeamSport }
        if let g = pool.first {
            mark("home_to_game_ms")
            router.open(pool, at: g)
            try? await Task.sleep(for: .seconds(3))
            // Build 11: paging between games (three swipes) — dropped frames.
            if pool.count > 3 {
                let mon = FrameMonitor(); mon.start()
                for _ in 0..<3 {
                    NotificationCenter.default.post(name: .perfPage, object: nil)
                    try? await Task.sleep(for: .milliseconds(700))
                }
                try? await Task.sleep(for: .milliseconds(600))
                let (f, h) = mon.stop()
                report("page_frames", Double(f)); report("page_hitches", Double(h))
                // Build 14 (owner crash in the pager): rapid swipes across up to 10 games and back while the lists
                // and the open game refresh underneath. A crash ends the run (the harness logs NOT RUNNING).
                let n = min(10, pool.filter { $0.leagueKey == g.leagueKey }.count, pool.count)
                if n > 2 {
                    let mon2 = FrameMonitor(); mon2.start()
                    let refresh = Task { @MainActor in
                        for _ in 0..<6 {
                            await store.loadViews(leagues: store.prefs.homeLeagues, day: .today, force: true)
                            try? await Task.sleep(for: .milliseconds(250))
                        }
                    }
                    for round in 0..<2 {
                        for k in Array(0..<n) + Array((0..<n).reversed()) {
                            NotificationCenter.default.post(name: .perfPageTo, object: [k, round == 0 ? "anim" : "fast"] as [Any])
                            try? await Task.sleep(for: .milliseconds(round == 0 ? 140 : 60))
                        }
                    }
                    refresh.cancel()
                    try? await Task.sleep(for: .milliseconds(800))
                    let (f2, h2) = mon2.stop()
                    report("stress_frames", Double(f2)); report("stress_hitches", Double(h2)); report("stress_ok", 1)
                }
            }
            router.gameSheet = nil
            try? await Task.sleep(for: .seconds(1.5))
            // Build 14 (first-frame rule): tap → first frame of a team page and a player page.
            if let t = g.leftSide, !t.isAthlete {
                mark("team_first_ms")
                router.push(TeamRef(leagueKey: g.leagueKey, teamId: t.id))
                try? await Task.sleep(for: .seconds(2.5))
                router.path = NavigationPath()
                try? await Task.sleep(for: .seconds(1))
            }
            if let r = store.details[g.id]?.boxScore.first?.rows.first {
                mark("player_first_ms")
                router.push(PlayerRef(leagueKey: g.leagueKey, athleteId: r.id, name: r.name, photo: r.headshotURL))
                try? await Task.sleep(for: .seconds(2.5))
                router.path = NavigationPath()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        // Build 11: Yesterday / Today / Upcoming switches on Home — first frame and dropped frames.
        do {
            let mon = FrameMonitor(); mon.start()
            mark("day_switch_ms")
            NotificationCenter.default.post(name: .perfDay, object: DayTab.yesterday)
            try? await Task.sleep(for: .milliseconds(900))
            NotificationCenter.default.post(name: .perfDay, object: DayTab.upcoming)
            try? await Task.sleep(for: .milliseconds(900))
            NotificationCenter.default.post(name: .perfDay, object: DayTab.today)
            try? await Task.sleep(for: .milliseconds(900))
            let (f, h) = mon.stop()
            report("day_frames", Double(f)); report("day_hitches", Double(h))
        }
        // Build 11: section switch through the menu path (Home → league) — dropped frames during the swap.
        if store.prefs.homeLeagues.count > 1 {
            let mon = FrameMonitor(); mon.start()
            mark("section_switch_ms")
            withAnimation(MenuMotion.close) { router.go(.league(store.prefs.homeLeagues[1])) }
            try? await Task.sleep(for: .milliseconds(1200))
            let (f, h) = mon.stop()
            report("switch_frames", Double(f)); report("switch_hitches", Double(h))
            router.go(.home)
            try? await Task.sleep(for: .seconds(1))
        }
        // Build 13 (owner): league pages of every sport — Today and Upcoming lists, then on down through the
        // table / leaders / bracket to the bottom and back up. Dropped frames per page and list.
        for (k, name) in [("soccer/eng.1", "soccer"), ("basketball/nba", "nba"), ("football/nfl", "nfl"), ("hockey/nhl", "nhl")] {
            router.go(.league(k))
            await store.loadViews(leagues: [k], day: .today)
            await store.loadViews(leagues: [k], day: .upcoming)
            await store.loadStandings(k)
            try? await Task.sleep(for: .seconds(2.5))
            for day in [DayTab.today, DayTab.upcoming] {
                NotificationCenter.default.post(name: .perfLeagueDay, object: day)
                try? await Task.sleep(for: .seconds(1.2))
                let mon = FrameMonitor(); mon.start()
                NotificationCenter.default.post(name: .perfScrollLeague, object: "down")
                try? await Task.sleep(for: .seconds(2.4))
                NotificationCenter.default.post(name: .perfScrollLeague, object: "up")
                try? await Task.sleep(for: .seconds(2.4))
                let (f, h) = mon.stop()
                report("\(name)_\(day.rawValue)_scroll_frames", Double(f)); report("\(name)_\(day.rawValue)_scroll_hitches", Double(h))
            }
        }
        router.go(.home)
        try? await Task.sleep(for: .seconds(1))
        // Tab switch: Home → first followed league page.
        if let k = store.prefs.homeLeagues.first {
            mark("tab_switch_ms")
            router.page = .league(k)
        }
    }

    /// Build 14: NHL league page Upcoming only, three passes (down and back), for the row experiments.
    private static func nhlOnly(store: DataStore, router: Router) async {
        try? await Task.sleep(for: .seconds(3))
        let k = "hockey/nhl"
        router.go(.league(k))
        await store.loadViews(leagues: [k], day: .upcoming)
        await store.loadStandings(k)
        try? await Task.sleep(for: .seconds(2.5))
        NotificationCenter.default.post(name: .perfLeagueDay, object: DayTab.upcoming)
        try? await Task.sleep(for: .seconds(2))
        for pass in 1...3 {
            let mon = FrameMonitor(); mon.start()
            NotificationCenter.default.post(name: .perfScrollLeague, object: "down")
            try? await Task.sleep(for: .seconds(2.4))
            NotificationCenter.default.post(name: .perfScrollLeague, object: "up")
            try? await Task.sleep(for: .seconds(2.4))
            let (f, h) = mon.stop()
            report("nhlx\(pass)_frames", Double(f)); report("nhlx\(pass)_hitches", Double(h))
            try? await Task.sleep(for: .seconds(0.8))
        }
        report("nhlx_rows", Double(store.games(k, .upcoming).count))
    }

    static var scrollRequest = 0
    private static func scroll() async {
        scrollRequest += 1
        let mon = FrameMonitor()
        mon.start()
        NotificationCenter.default.post(name: .perfScroll, object: nil)
        try? await Task.sleep(for: .seconds(2.4))
        let (frames, hitches) = mon.stop()
        report("scroll_frames", Double(frames))
        report("scroll_hitches", Double(hitches))
    }
}

extension Notification.Name {
    static let perfScroll = Notification.Name("i20.perfScroll")
    static let perfPage = Notification.Name("i20.perfPage")
    static let perfPageTo = Notification.Name("i20.perfPageTo")
    static let perfDay = Notification.Name("i20.perfDay")
    static let perfScrollLeague = Notification.Name("i20.perfScrollLeague")
    static let perfLeagueDay = Notification.Name("i20.perfLeagueDay")
}

@MainActor
final class FrameMonitor: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var frames = 0, hitches = 0
    func start() {
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
    }
    @objc private func tick(_ l: CADisplayLink) {
        if last > 0 {
            let dt = l.timestamp - last
            let expected = l.targetTimestamp - l.timestamp > 0 ? (l.targetTimestamp - l.timestamp) : (1.0 / 60)
            if dt > expected * 1.5 { hitches += 1 }
        }
        last = l.timestamp; frames += 1
    }
    func stop() -> (Int, Int) { link?.invalidate(); link = nil; return (frames, hitches) }
}
#endif

/// Build 25: `-legacy25 YES` (debug only) keeps build 24's image paths (exact-size memory lookup only, news thumbnails
/// fetched full size from the publisher, decoded after the first layout) for before/after first-paint numbers.
enum B25Legacy {
    nonisolated static var on: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "legacy25")
        #else
        false
        #endif
    }
    /// `-imgperf YES`: print `PERF img_<kind>_ms=` from a picture's first appearance to its first drawn frame.
    nonisolated static var perf: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "imgperf")
        #else
        false
        #endif
    }
}

/// Build 27: `-legacy27 YES` (debug only) keeps build 26's photo sizes (relay s 500 / l 1280 copies, no server resize,
/// no rail look-ahead) for before/after image numbers.
enum B27Legacy {
    nonisolated static var on: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "legacy27")
        #else
        false
        #endif
    }
}
