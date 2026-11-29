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
        let keys = LeagueCatalog.all.map(\.key).joined(separator: ",")
        guard let j = await RelayClient.shared.get("leagues/status", ["keys": keys]) else { return }
        var out: [String: Info] = [:]
        for (k, v) in j["leagues"].dict { out[k] = Info(live: v["live"].int ?? 0, offseason: v["offseason"].bool ?? false) }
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
