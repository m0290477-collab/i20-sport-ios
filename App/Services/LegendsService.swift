import Foundation

// MARK: - Bundled legends data (App/Resources/legends.json, built by Scripts/gen_legends.py)

struct LegendsFile: Codable {
    var version: Int
    var researchedOn: String
    var sports: [LegendSport]
    var legends: [Legend]
    var matchups: [Matchup]
}

struct LegendSport: Codable, Hashable, Identifiable { var id: String; var en: String; var ar: String }

struct SourceRef: Codable, Hashable { var name: String; var url: String }

struct LegendPhoto: Codable, Hashable {
    var url: String; var author: String; var license: String; var licenseUrl: String?; var page: String
}

struct LegendStat: Codable, Hashable, Identifiable {
    var id: String { key }
    var key: String
    var labelEn: String
    var labelAr: String
    var value: Double
    var asOf: String
    var sources: [SourceRef]
    var note: String?
    var disputed: Bool?
    var snapshot: Bool?
    var unit: String?
    /// Set at runtime when a live source replaced the documented base.
    var liveFrom: String?

    var label: String { L.isArabic ? labelAr : labelEn }

    /// Exact display: integers with grouping, rates with their natural precision. Never "900+".
    var display: String {
        let f = NumberFormatter()
        f.locale = L.language.locale
        f.numberStyle = .decimal
        if value == value.rounded() && abs(value) >= 1 || value == 0 {
            f.maximumFractionDigits = 0
            return f.string(from: NSNumber(value: value)) ?? "\(Int(value))"
        }
        if value < 1 { // batting average style .342
            return String(format: "%.3f", value).replacingOccurrences(of: "0.", with: ".")
        }
        f.minimumFractionDigits = key == "era" ? 2 : 1
        f.maximumFractionDigits = key == "era" ? 2 : 1
        return f.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

struct TitleItem: Codable, Hashable { var nameEn: String; var nameAr: String; var count: Int; var years: String }
struct TitleGroup: Codable, Hashable { var groupEn: String; var groupAr: String; var items: [TitleItem] }
struct CareerStep: Codable, Hashable { var years: String; var team: String }
struct RecordLine: Codable, Hashable { var en: String; var ar: String }

struct LiveConfig: Codable, Hashable {
    var provider: String                  // nhl | mlb | espnNBA | espnSoccer
    var playerId: String?
    var athleteId: String?
    var map: [String: String]?
    var hitting: [String: String]?
    var pitching: [String: String]?
    var gamesKey: String?
    var playoffPointsKey: String?
    var baseKeys: [String]?
    var since: String?
    var teams: [LiveTeam]?
    struct LiveTeam: Codable, Hashable { var league: String; var teamId: String }
}

struct Legend: Codable, Hashable, Identifiable {
    var id: String
    var sport: String
    var nameEn: String
    var nameAr: String
    var country: String
    var countryAr: String
    var born: String
    var died: String?
    var status: String
    var photo: LegendPhoto
    var wiki: String
    var bioEn: String
    var bioAr: String
    var career: [CareerStep]
    var titles: [TitleGroup]
    var stats: [LegendStat]
    var records: [RecordLine]
    var live: LiveConfig?
    var espnAthleteId: String?

    var name: String { L.isArabic ? nameAr : nameEn }
    var bio: String { L.isArabic ? bioAr : bioEn }
    var isLiving: Bool { died == nil }

    func stat(_ key: String) -> LegendStat? { stats.first { $0.key == key } }

    /// Live age (or age at death), computed from the birth date every time it is shown.
    var age: Int? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        guard let b = f.date(from: born) else { return nil }
        let end = died.flatMap(f.date(from:)) ?? Date()
        return Calendar(identifier: .gregorian).dateComponents([.year], from: b, to: end).year
    }
}

struct MatchupRow: Codable, Hashable { var labelEn: String; var labelAr: String; var aKey: String; var bKey: String; var higherWins: Bool }

struct Matchup: Codable, Hashable, Identifiable {
    var id: String
    var a: String
    var b: String
    var pinned: Bool?
    var live: Bool?
    var snapshot: Bool?
    var titleEn: String
    var titleAr: String
    var rows: [MatchupRow]
    var title: String { L.isArabic ? titleAr : titleEn }
}

// MARK: - Service

/// Loads the bundled file instantly, then upgrades living legends with live production:
///  • Ovechkin: NHL API careerTotals (exact, live)
///  • Ohtani: MLB Stats API career hitting + pitching (exact, live)
///  • LeBron: ESPN career totals (exact, live)
///  • Messi / Ronaldo: documented base (Wikipedia, dated) + goals/apps ESPN records for their club
///    in matches played after the base date (counted from match summaries).
/// Boxing and retired legends never change: they are dated, documented snapshots.
@MainActor
@Observable
final class LegendsStore {
    static let shared = LegendsStore()

    private(set) var file: LegendsFile?
    private(set) var legends: [String: Legend] = [:]
    private(set) var liveUpdatedAt: Date?

    init() { load() }

    private func load() {
        guard let url = Bundle.main.url(forResource: "legends", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let f = try? JSONDecoder().decode(LegendsFile.self, from: data) else { return }
        file = f
        legends = Dictionary(uniqueKeysWithValues: f.legends.map { ($0.id, $0) })
        Task { await restoreCachedLive() }
    }

    var matchups: [Matchup] {
        (file?.matchups ?? []).sorted { ($0.pinned == true ? 0 : 1) < ($1.pinned == true ? 0 : 1) }
    }
    var all: [Legend] { (file?.legends ?? []).compactMap { legends[$0.id] } }

    /// Winner of one row: true = a, false = b, nil = tie or missing.
    func winner(_ row: MatchupRow, _ m: Matchup) -> Bool? {
        guard let a = legends[m.a]?.stat(row.aKey)?.value, let b = legends[m.b]?.stat(row.bKey)?.value, a != b else { return nil }
        return row.higherWins ? a > b : a < b
    }

    /// Overall edge = who wins more rows.
    func edge(_ m: Matchup) -> Bool? {
        let r = m.rows.compactMap { winner($0, m) }
        let a = r.filter { $0 }.count, b = r.count - a
        return a == b ? nil : a > b
    }

    // MARK: live

    private struct LiveCache: Codable { var values: [String: [String: Double]]; var at: Date }

    private func restoreCachedLive() async {
        if let c = await DiskCache.shared.read(LiveCache.self, key: "legends.live") { apply(c.value.values, at: c.value.at, source: "cache") }
    }

    private func apply(_ values: [String: [String: Double]], at: Date, source: String) {
        for (id, kv) in values {
            guard var l = legends[id] else { continue }
            for (k, v) in kv {
                if let i = l.stats.firstIndex(where: { $0.key == k }) {
                    l.stats[i].value = v
                    l.stats[i].liveFrom = l.live?.provider
                    l.stats[i].asOf = ISO8601DateFormatter().string(from: at).prefix(10).description
                }
            }
            legends[id] = l
        }
        liveUpdatedAt = at
    }

    func refreshLive() async {
        if let at = liveUpdatedAt, Date().timeIntervalSince(at) < 3600 { return }
        let configs = (file?.legends ?? []).compactMap { l in l.live.map { (l, $0) } }
        var results: [String: [String: Double]] = [:]
        await withTaskGroup(of: (String, [String: Double]?).self) { group in
            for (l, c) in configs {
                group.addTask { (l.id, await Self.fetchLive(l, c)) }
            }
            for await (id, v) in group { if let v, !v.isEmpty { results[id] = v } }
        }
        guard !results.isEmpty else { return }
        let now = Date()
        apply(results, at: now, source: "live")
        await DiskCache.shared.write(LiveCache(values: results, at: now), key: "legends.live")
    }

    nonisolated static func fetchJSON(_ s: String) async -> J? {
        guard let u = URL(string: s), let (d, r) = try? await URLSession.shared.data(from: u),
              (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? J(data: d)
    }

    nonisolated static func fetchLive(_ l: Legend, _ c: LiveConfig) async -> [String: Double]? {
        var out: [String: Double] = [:]
        switch c.provider {
        case "nhl":
            guard let id = c.playerId, let j = await fetchJSON("https://api-web.nhle.com/v1/player/\(id)/landing") else { return nil }
            let rs = j["careerTotals"]["regularSeason"]
            for (src, dst) in c.map ?? [:] { if let v = rs[src].double { out[dst] = v } }
            if let k = c.playoffPointsKey, let v = j["careerTotals"]["playoffs"]["points"].double { out[k] = v }
        case "mlb":
            guard let id = c.playerId,
                  let j = await fetchJSON("https://statsapi.mlb.com/api/v1/people/\(id)/stats?stats=career&group=hitting,pitching") else { return nil }
            for s in j["stats"].array {
                let stat = s["splits"][0]["stat"]
                let map = s["group"]["displayName"].string == "hitting" ? c.hitting : c.pitching
                for (src, dst) in map ?? [:] { if let v = stat[src].double { out[dst] = v } }
            }
        case "espnNBA":
            guard let id = c.athleteId,
                  let j = await fetchJSON("https://site.web.api.espn.com/apis/common/v3/sports/basketball/nba/athletes/\(id)/stats") else { return nil }
            for cat in j["categories"].array {
                let labels = cat["labels"].array.compactMap(\.string)
                let totals = cat["totals"].array.compactMap(\.string)
                if cat["name"].string == "totals" {
                    for (src, dst) in c.map ?? [:] {
                        if let i = labels.firstIndex(of: src), i < totals.count, let v = Double(totals[i].replacingOccurrences(of: ",", with: "")) { out[dst] = v }
                    }
                }
                if cat["name"].string == "averages", let gk = c.gamesKey, let i = labels.firstIndex(of: "GP"), i < totals.count, let v = Double(totals[i]) {
                    out[gk] = v
                    if let p = labels.firstIndex(of: "PTS"), p < totals.count, let ppg = Double(totals[p]) { out["ppg"] = ppg }
                }
            }
        case "espnSoccer":
            guard let athlete = l.espnAthleteId, let since = c.since.flatMap(ESPNDate.parse) else { return nil }
            var goals = 0, apps = 0
            for t in c.teams ?? [] {
                guard let sched = await fetchJSON("https://site.api.espn.com/apis/site/v2/sports/soccer/\(t.league)/teams/\(t.teamId)/schedule") else { continue }
                // Only completed matches strictly after the documented base date.
                let events = sched["events"].array.filter { e in
                    let d = ESPNDate.parse(e["date"].string) ?? .distantPast
                    return d > since.addingTimeInterval(86_400 - 1) && e["competitions"][0]["status"]["type"]["completed"].bool == true
                }
                for e in events.prefix(20) {
                    guard let id = e["id"].string,
                          let s = await fetchJSON("https://site.api.espn.com/apis/site/v2/sports/soccer/\(t.league)/summary?event=\(id)") else { continue }
                    let played = s["rosters"].array.flatMap { $0["roster"].array }.contains { p in
                        p["athlete"]["id"].string == athlete && (p["starter"].bool == true || p["subbedIn"].bool == true)
                    }
                    if played { apps += 1 }
                    goals += s["keyEvents"].array.filter { k in
                        k["scoringPlay"].bool == true && k["participants"][0]["athlete"]["id"].string == athlete
                            && !(k["type"]["type"].string ?? "").contains("own")
                    }.count
                }
            }
            for k in c.baseKeys ?? [] {
                guard let base = l.stat(k)?.value else { continue }
                out[k] = base + Double(k == "apps" ? apps : goals)
            }
        default: return nil
        }
        return out
    }
}
