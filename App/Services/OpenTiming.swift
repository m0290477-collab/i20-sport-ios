import Foundation
import os
import QuartzCore

/// Build 42 (owner 14:53: games and player / team pages "sometimes open fast, sometimes slow"): a simple, always-on
/// open-timing log, so the slow opens can be measured on the owner's phone before anything else is changed.
/// tap → first content per page kind (game, player, team, league, home), plus whether the first frame already had
/// the page's data (disk / memory cache) or waited for the network. Written to the unified log
/// (subsystem com.i20i.sport, category "open") and kept as the last 60 opens in UserDefaults ("b42.openTimings");
/// on TestFlight the speed recorder also uploads each one as a span ("open.<kind>[.cached]").
@MainActor
enum OpenTiming {
    private static let log = Logger(subsystem: "com.i20i.sport", category: "open")
    private static var pending: (kind: String, t0: Double)?
    private static var firstFrameHadData = false

    /// The page kind from a perf route ("game", "nfl/player" → "player", "league:soccer/eng.1" → "league").
    static func kind(_ route: String) -> String {
        if route.hasPrefix("league:") { return "league" }
        if let last = route.split(separator: "/").last { return String(last) }
        return route
    }

    static func start(_ route: String) {
        pending = (kind(route), CACurrentMediaTime())
        firstFrameHadData = false
    }

    /// The page reports its first content. `cached` = it came from memory / disk without waiting for the network
    /// (content within one frame budget of the open counts as cached).
    static func content(_ route: String) {
        guard let p = pending, p.kind == kind(route) else { return }
        pending = nil
        let ms = Int(((CACurrentMediaTime() - p.t0) * 1000).rounded())
        let cached = ms < 120
        log.info("open \(p.kind, privacy: .public) \(ms) ms \(cached ? "cache" : "network", privacy: .public)")
        PerfHooks.spanSink?("open." + p.kind + (cached ? ".cached" : ""), Double(ms), true)
        var list = UserDefaults.standard.array(forKey: "b42.openTimings") as? [[String: Any]] ?? []
        list.append(["k": p.kind, "ms": ms, "c": cached, "t": Int(Date().timeIntervalSince1970)])
        if list.count > 60 { list.removeFirst(list.count - 60) }
        UserDefaults.standard.set(list, forKey: "b42.openTimings")
    }
}
