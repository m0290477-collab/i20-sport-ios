import Foundation
import UIKit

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
        return URL(string: "https://srv.irqus.com/i20/")!
    }

    private(set) var isConnected = false
    private var task: Task<Void, Never>?
    private weak var store: DataStore?
    /// Watch-party reactions arrive here (emoji, party code).
    var onReaction: ((String, String) -> Void)?

    /// Anonymous per-install id (no account, no tracking; used for one-vote-per-device and party presence).
    var deviceId: String {
        if let id = AppGroup.defaults.string(forKey: "i20.deviceId") { return id }
        let id = UUID().uuidString
        AppGroup.defaults.set(id, forKey: "i20.deviceId")
        return id
    }

    func connect(store: DataStore) {
        self.store = store
        guard task == nil else { return }
        Task { if let h = await get("health") { AppGroup.defaults.set(h["apns"].bool ?? false, forKey: "i20.relay.apns") } }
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
        return Array(Set(p.followedLeagues + p.followedTeams.map(\.leagueKey)))
    }

    /// Server-Sent Events: lines "data: {json}". Event kinds: changed (league, eventIds), goal, reaction, votes.
    private func listen() async {
        var c = URLComponents(url: base.appendingPathComponent("events"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "leagues", value: subscribedLeagues.joined(separator: ",")),
                        URLQueryItem(name: "party", value: WatchParty.shared.code ?? "")]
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

    private func handle(_ j: J) async {
        guard let store else { return }
        switch j["type"].string {
        case "changed":
            if let league = j["league"].string {
                await store.loadScoreboard(league, .today, force: true)
                for id in j["eventIds"].array.compactMap(\.string) {
                    if let g = store.games(league, .today).first(where: { $0.eventId == id }), store.details[g.id] != nil {
                        await store.loadDetail(g, force: true)
                    }
                }
            }
        case "reaction":
            if let e = j["emoji"].string, let code = j["party"].string { onReaction?(e, code) }
        default: break
        }
    }

    // MARK: REST helpers

    func post(_ path: String, _ body: [String: Any]) async -> J? {
        var req = URLRequest(url: base.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        req.timeoutInterval = 6
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? J(data: d)
    }

    func get(_ path: String, _ query: [String: String] = [:]) async -> J? {
        var c = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = c.url else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 8
        guard let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? J(data: d)
    }

    /// Live Activity push-to-update token (used once APNs is enabled on the relay).
    func registerActivity(token: String, game: Game) async {
        _ = await post("register/activity", ["token": token, "league": game.leagueKey, "eventId": game.eventId, "device": deviceId])
    }

    /// Goal-alert subscriptions for "Fastest alerts" (relay sends APNs when enabled).
    func registerDevice(token: String, teams: [String]) async {
        _ = await post("register/device", ["token": token, "teams": teams, "device": deviceId])
    }
}

// MARK: - Community vote ("Who will win?")

struct VoteTally: Equatable { var away = 0, draw = 0, home = 0; var mine: String?
    var total: Int { away + draw + home }
    func pct(_ n: Int) -> Int { total == 0 ? 0 : Int((Double(n) / Double(total) * 100).rounded()) }
}

enum Votes {
    @MainActor static func load(_ g: Game) async -> VoteTally? {
        guard let j = await RelayClient.shared.get("vote", ["game": g.leagueKey + ":" + g.eventId, "device": RelayClient.shared.deviceId]) else { return nil }
        return VoteTally(away: j["away"].int ?? 0, draw: j["draw"].int ?? 0, home: j["home"].int ?? 0, mine: j["mine"].string)
    }
    @MainActor static func cast(_ g: Game, _ pick: String) async -> VoteTally? {
        guard let j = await RelayClient.shared.post("vote", ["game": g.leagueKey + ":" + g.eventId, "device": RelayClient.shared.deviceId, "pick": pick]) else { return nil }
        return VoteTally(away: j["away"].int ?? 0, draw: j["draw"].int ?? 0, home: j["home"].int ?? 0, mine: j["mine"].string)
    }
}

// MARK: - Watch Party (emoji reactions only; no text, no accounts)

@MainActor
@Observable
final class WatchParty {
    static let shared = WatchParty()
    var code: String?
    var bursts: [Burst] = []
    struct Burst: Identifiable, Equatable { let id = UUID(); let emoji: String; let x: Double }

    init() {
        RelayClient.shared.onReaction = { [weak self] e, c in
            guard let self, c == self.code else { return }
            self.burst(e)
        }
    }

    func create() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let c = String((0..<6).map { _ in alphabet.randomElement()! })
        join(c); return c
    }
    func join(_ c: String) {
        code = c.uppercased()
        RelayClient.shared.disconnect()
        RelayClient.shared.connect(store: DataStore.shared)   // reconnect with the party code
    }
    func leave() { code = nil }

    func send(_ emoji: String) {
        guard let code else { return }
        burst(emoji)
        Task { _ = await RelayClient.shared.post("react", ["party": code, "emoji": emoji, "device": RelayClient.shared.deviceId]) }
    }

    private func burst(_ e: String) {
        let b = Burst(emoji: e, x: Double.random(in: 0.15...0.85))
        bursts.append(b)
        Task { try? await Task.sleep(for: .seconds(2.2)); bursts.removeAll { $0 == b } }
    }
}
