import Foundation
import UIKit
import ActivityKit

/// Client for the self-hosted i20 relay (server/ in this repo, deployed at https://srv.irqus.com/i20/).
/// The relay polls the feed centrally every ~1–2 s for live games and tells open apps over SSE the
/// moment something changes; the app then refreshes just that league/game. If the relay is down,
/// nothing breaks: DataStore keeps polling directly (see `pollDelay`).
@MainActor
final class RelayClient {
    static let shared = RelayClient()

    /// Configurable: Settings could override with `UserDefaults "i20.relayURL"`.
    var base: URL {
        if let s = AppGroup.defaults.string(forKey: "i20.relayURL"), let u = URL(string: s) { return u }
        return URL(string: RelayHost.base)!
    }

    private(set) var isConnected = false
    private var task: Task<Void, Never>?
    private weak var store: DataStore?
    /// Leagues of a game page opened outside the user's follows (so its events still stream).
    var extraLeagues: Set<String> = []

    /// Anonymous per-install id (no account, no tracking; used for one reaction per device).
    var deviceId: String {
        if let id = AppGroup.defaults.string(forKey: "i20.deviceId") { return id }
        let id = UUID().uuidString
        AppGroup.defaults.set(id, forKey: "i20.deviceId")
        return id
    }

    func connect(store: DataStore) {
        self.store = store
        guard task == nil else { return }
        Task {
            await RelayHost.probe()   // build 20: i24i.com/srv first when it answers, else the old host
            if let h = await get("health") { AppGroup.defaults.set(h["apns"].bool ?? false, forKey: "i20.relay.apns") }
            LiveActivityManager.shared.observePushToStart()
            // Activities started by an earlier launch keep their push tokens registered.
            LiveActivityManager.shared.reattachRunning()
        }
        task = Task { [weak self] in
            var backoff: Double = 2
            while !Task.isCancelled {
                await self?.listen()
                self?.isConnected = false
                try? await Task.sleep(for: .seconds(backoff))
                backoff = min(backoff * 2, 60)
            }
        }
    }

    func disconnect() { task?.cancel(); task = nil; isConnected = false }

    private var subscribedLeagues: [String] {
        guard let p = store?.prefs else { return [] }
        return Array(Set(p.followedLeagues + p.followedTeams.map(\.leagueKey)).union(extraLeagues))
    }

    /// Server-Sent Events: lines "data: {json}". Event kinds: changed (league, eventIds), event.
    private func listen() async {
        var c = URLComponents(url: base.appendingPathComponent("events"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "leagues", value: subscribedLeagues.joined(separator: ",")),
                        URLQueryItem(name: "device", value: deviceId)]
        // Build 46: legal-data apps get live changes only from the relay's legal poller (same game ids as the boards).
        if LegalData.on { c.queryItems?.append(URLQueryItem(name: "src", value: "legal")) }
        guard let url = c.url else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3600
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        do {
            let (bytes, resp) = try await URLSession.shared.bytes(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
            isConnected = true
            for try await line in bytes.lines {
                guard line.hasPrefix("data:"), let d = line.dropFirst(5).trimmingCharacters(in: .whitespaces).data(using: .utf8),
                      let j = try? J(data: d) else { continue }
                await handle(j)
            }
        } catch {}
    }

    private var lastRefresh: [String: Date] = [:]
    private var trailing: Set<String> = []

    private func handle(_ j: J) async {
        guard let store else { return }
        switch j["type"].string {
        case "changed":
            guard let league = j["league"].string else { return }
            let ids = Set(j["eventIds"].array.compactMap(\.string))
            // The open game refreshes at once (at most every 2 s); lists at most every 5 s, coalesced.
            if let open = LiveEventBus.shared.openEventId, ids.contains(open),
               let g = DayTab.allCases.lazy.flatMap({ store.games(league, $0) }).first(where: { $0.eventId == open }) {
                if Date().timeIntervalSince(lastRefresh["g|" + open] ?? .distantPast) > 2 {
                    lastRefresh["g|" + open] = Date()
                    await store.loadDetail(g, force: true)
                }
            }
            // Build 15: the relay sends the change itself (score / clock / status); lists patch in memory and only
            // refetch when the patch cannot carry it (a soccer scorer line, a game starting or ending).
            let diffs = j["diffs"].array
            if !diffs.isEmpty, !store.applyDiffs(league, diffs) { return }
            await refreshLeague(league)
        case "event":
            guard let eid = j["eventId"].string, let league = j["league"].string else { return }
            let sport = String(league.split(separator: "/").first ?? "")
            let key = j["key"].string ?? (sport + "." + (j["kind"].string ?? ""))
            let g = DayTab.allCases.lazy.flatMap({ store.games(league, $0) }).first(where: { $0.eventId == eid })
            LiveEventBus.shared.post(LiveEventBus.effect(for: key), eventId: eid, gameId: g?.id ?? eid, key: key)
        case "signings":
            // Build 18: the relay found new signings (polled every 15 min): NEW badges and open team pages refresh.
            await Signings.shared.load(force: true)
        default: break
        }
    }

    private func refreshLeague(_ league: String) async {
        guard let store else { return }
        // Build 14 (audit: every followed league refetched on every change, on screen or not): only leagues on screen.
        guard store.visibleLeagues[league] != nil
            || Activity<GameActivityAttributes>.activities.contains(where: { $0.attributes.leagueKey == league }) else { return }
        let key = "l|" + league
        let since = Date().timeIntervalSince(lastRefresh[key] ?? .distantPast)
        let gap = 5 * Heat.factor
        if since > gap {
            lastRefresh[key] = Date()
            await store.loadScoreboard(league, .today, force: true)
        } else if !trailing.contains(key) {
            trailing.insert(key)
            try? await Task.sleep(for: .seconds(gap - since))
            trailing.remove(key)
            lastRefresh[key] = Date()
            await store.loadScoreboard(league, .today, force: true)
        }
    }

    // MARK: REST helpers

    func post(_ path: String, _ body: [String: Any]) async -> J? {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 6
        let t0 = PerfHooks.now()
        let res = try? await URLSession.shared.data(for: req)
        PerfHooks.net(req.url, via: "relay", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
        guard let (d, r) = res, (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? J(data: d)
    }

    /// `timeout` < 8 s (pickers): one attempt bounded by it, no 503 retries, so a spinner never outlives it.
    func get(_ path: String, _ query: [String: String] = [:], timeout: TimeInterval = 8) async -> J? {
        if LegalData.relayBlocked(path) { return nil }   // build 45: answers built from feeds we no longer use
        var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = c.url else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = timeout
        let tries = timeout < 8 ? 1 : 4
        // The relay answers 503 "busy" when a game page fires many match-centre lookups at once (it rate-limits
        // its upstream). Those are retried a few times with a short, jittered back-off instead of leaving a card empty.
        for attempt in 0..<tries {
            let t0 = PerfHooks.now()
            var res = try? await URLSession.shared.data(for: req)
            PerfHooks.net(url, via: "relay", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
            // Build 20: the primary host failed (error / timeout / 5xx other than busy) → once more on the fallback.
            let st = (res?.1 as? HTTPURLResponse)?.statusCode ?? -1
            if (res == nil || (st >= 500 && st != 503)), let fb = RelayHost.onFallback(req.url ?? url) {
                RelayHost.failed(url)
                req.url = fb
                res = try? await URLSession.shared.data(for: req)
            }
            guard let (d, r) = res, let http = r as? HTTPURLResponse else { return nil }
            if http.statusCode == 200 { return await Self.parseOffMain(d) }
            guard http.statusCode == 503, attempt < tries - 1, !Task.isCancelled else { return nil }
            try? await Task.sleep(for: .milliseconds(Int.random(in: 600...1100) * (attempt + 1)))
        }
        return nil
    }

    /// Build 15 (audit #4): relay answers (match centre, player pages) are parsed off the main thread.
    nonisolated static func parseOffMain(_ d: Data) async -> J? {
        await Task.detached(priority: .userInitiated) { try? J(data: d) }.value
    }

    /// Live Activity push-to-update token (used once APNs is enabled on the relay).
    func registerActivity(token: String, game: Game) async {
        _ = await post("register/activity", ["token": token, "league": game.leagueKey, "eventId": game.eventId, "device": deviceId,
                                             "data": LegalData.on ? "legal" : "old"])
    }

    /// Goal-alert subscriptions for "Fastest alerts" (relay sends APNs when enabled).
    func registerDevice(token: String, teams: [String]) async {
        _ = await post("register/device", ["token": token, "teams": teams, "device": deviceId, "data": LegalData.on ? "legal" : "old"])
    }
}

/// Build 10: refreshes the Arabic club-name table (daily; the file lives in the App Group for widgets too).
enum TeamNamesLoader {
    static func refresh() async {
        let f = TeamNames.fileURL
        if let a = try? FileManager.default.attributesOfItem(atPath: f.path)[.modificationDate] as? Date, Date().timeIntervalSince(a) < 86_400 { return }
        let url = await MainActor.run { RelayClient.shared.base }.appendingPathComponent("names/ar")
        var req = URLRequest(url: url); req.timeoutInterval = 15
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 else { return }
        TeamNames.install(d)
    }
}
