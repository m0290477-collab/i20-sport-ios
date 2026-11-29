import Foundation

/// Offseason / live per league for the menu and Customize, from the relay (it reads the free schedule for this
/// month and next, cached centrally). One request when the menu or Customize opens, at most every 10 minutes.
@MainActor
@Observable
final class LeagueStatus {
    static let shared = LeagueStatus()
    struct Info: Hashable { let live: Int; let offseason: Bool }
    private(set) var info: [String: Info] = [:]
    @ObservationIgnored private var at: Date?
    @ObservationIgnored private var loading = false

    func refresh() async {
        if let at, Date().timeIntervalSince(at) < 600 { return }
        guard !loading else { return }
        loading = true; defer { loading = false }
        // The relay answers at most 40 keys per request (build 8 has ~120 leagues): ask in chunks, in parallel.
        let all = LeagueCatalog.all.map(\.key)
        let chunks = stride(from: 0, to: all.count, by: 40).map { Array(all[$0..<min($0 + 40, all.count)]) }
        var out: [String: Info] = [:]
        await withTaskGroup(of: [String: Info].self) { group in
            for c in chunks {
                group.addTask { @MainActor in
                    guard let j = await RelayClient.shared.get("leagues/status", ["keys": c.joined(separator: ",")]) else { return [:] }
                    var part: [String: Info] = [:]
                    for (k, v) in j["leagues"].dict { part[k] = Info(live: v["live"].int ?? 0, offseason: v["offseason"].bool ?? false) }
                    return part
                }
            }
            for await p in group { out.merge(p) { a, _ in a } }
        }
        if !out.isEmpty { info = out; at = Date() }
    }

    func offseason(_ key: String, store: DataStore) -> Bool { info[key]?.offseason ?? store.isOffseason(key) }
    /// Live count: the loaded scoreboard when there is one (relay-driven), else the relay's status.
    func live(_ key: String, store: DataStore) -> Int {
        let n = store.games(key, .today).filter(\.isLive).count
        return n > 0 ? n : (info[key]?.live ?? 0)
    }
    /// Grey second line for leagues whose name alone does not say the sport.
    static func sportTag(_ l: LeagueDef) -> String? {
        switch l.key {
        case "basketball/mens-college-basketball": "NCAAM"
        case "football/college-football": "NCAAF"
        default: nil
        }
    }
}
