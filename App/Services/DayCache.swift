import Foundation

// MARK: - b34 (owner: "Jump to a date" froze 1–2 s on skeletons every pick)
//
// Every day the calendar opened is kept here, keyed by the day + the leagues asked for, in memory and on disk
// (Caches/days, one small JSON per day). A finished past day (every game final / postponed) never changes and is
// never fetched again; today and later days are shown from the cache at once and refreshed behind. Neighbouring
// days are read ahead in the background when the calendar opens and when a day is picked.

struct DaySection: Codable, Sendable { let league: String; let games: [Game] }
struct DayEntry: Codable, Sendable { let at: Date; let sections: [DaySection] }

@MainActor
final class DayCache {
    static let shared = DayCache()
    private var mem: [String: DayEntry] = [:]
    private var inflight: [String: Task<[(String, [Game])], Never>] = [:]
    private let dir: URL? = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("days", isDirectory: true)
        if let d { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        return d
    }()

    static func key(_ day: Date, _ leagues: [String]) -> String {
        ESPNDate.dayKey(day) + "-" + String(stableHash(leagues.sorted().joined(separator: ",")), radix: 36)
    }

    /// djb2 (String.hashValue changes every launch; the disk name must not).
    private static func stableHash(_ s: String) -> UInt32 { s.utf8.reduce(5381 as UInt32) { ($0 &<< 5) &+ $0 &+ UInt32($1) } }

    /// The cached day (memory, then disk), or nil.
    func cached(_ day: Date, leagues: [String]) -> [(String, [Game])]? {
        let k = Self.key(day, leagues)
        if let e = mem[k] { return e.sections.map { ($0.league, $0.games) } }
        guard let u = dir?.appendingPathComponent(k + ".json"), let d = try? Data(contentsOf: u),
              let e = try? JSONDecoder().decode(DayEntry.self, from: d) else { return nil }
        mem[k] = e
        return e.sections.map { ($0.league, $0.games) }
    }

    /// True when the cached copy can be shown without a refetch (a past day whose games are all settled).
    func settled(_ day: Date, leagues: [String]) -> Bool {
        guard Calendar.current.startOfDay(for: day) < Calendar.current.startOfDay(for: Date()),
              let e = mem[Self.key(day, leagues)] else { return false }
        return e.sections.allSatisfy { $0.games.allSatisfy { $0.state == .post || $0.state == .postponed } }
    }

    /// Reads the day (one shared request per day), stores it, returns it.
    func load(_ day: Date, leagues: [String], store: DataStore) async -> [(String, [Game])] {
        let k = Self.key(day, leagues)
        if let t = inflight[k] { return await t.value }
        let t = Task { @MainActor in await store.gamesOn(day, leagues: leagues) }
        inflight[k] = t
        let r = await t.value
        inflight[k] = nil
        put(k, r)
        return r
    }

    /// Background read-ahead of the days around `day` (±2), skipping days already settled.
    func prefetch(around day: Date, leagues: [String], store: DataStore) {
        let cal = Calendar.current
        let days = [-1, 1, -2, 2].compactMap { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: day)) }
        Task(priority: .utility) { @MainActor in
            for d in days {
                if cal.isDateInToday(d) { continue }   // today is Home's own live list
                if cached(d, leagues: leagues) != nil, settled(d, leagues: leagues) { continue }
                _ = await load(d, leagues: leagues, store: store)
            }
        }
    }

    private func put(_ k: String, _ r: [(String, [Game])]) {
        let e = DayEntry(at: Date(), sections: r.map { DaySection(league: $0.0, games: $0.1) })
        mem[k] = e
        if mem.count > 60, let old = mem.min(by: { $0.value.at < $1.value.at })?.key { mem[old] = nil }
        guard let u = dir?.appendingPathComponent(k + ".json") else { return }
        Task.detached(priority: .utility) { if let d = try? JSONEncoder().encode(e) { try? d.write(to: u, options: .atomic) } }
    }
}
