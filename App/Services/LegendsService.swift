import Foundation

// MARK: - Bundled legends data (App/Resources/legends.json, built by Scripts/gen_legends.py)

struct LegendsFile: Codable {
    var version: Int
    var researchedOn: String
    var sports: [LegendSport]
    var legends: [Legend]
    var matchups: [Matchup]
    /// Region chips (Europe, South America, Africa, Arab world, Asia, …). "World" = no filter. Optional: v1 files lack it.
    var regions: [LegendCategory]? = nil
    /// Build 25 (owner): the published top 10s — one per sport and gender, plus one per league — exactly as the opened
    /// magazine / outlet article gives them (LEGENDS_SOURCES.md).
    var lists: [LegendList]? = nil
}

/// Build 25: one published list ("Ranking: FourFourTwo, 2026 · Stats: RSSSF").
struct LegendList: Codable, Hashable, Identifiable {
    struct Entry: Codable, Hashable { var id: String; var rank: Int?; var detailEn: String? = nil }
    var id: String
    var sport: String
    var gender: String                    // men | women
    var leagues: [String]                 // LeagueCatalog keys this list is the league list of; [] = sport level
    var titleEn: String; var titleAr: String
    var publication: String; var publicationAr: String? = nil
    var year: Int
    var date: String
    var article: String
    var url: String
    var ranked: Bool
    var noteEn: String? = nil
    var fallbackEn: String? = nil
    var statsSite: String? = nil
    var entries: [Entry]
    /// Build 30: the title in tr / fr / es (en / ar above).
    var titleT: [String: String]? = nil
    var title: String { L.tx(titleEn, titleAr, titleT) }
    var genderName: String { gender == "women" ? L.s("Women") : L.s("Men") }
    /// "Ranking: FourFourTwo, 2026 · Stats: NHL Stats" (unranked lists say "Selected, no order").
    var sourceLine: String {
        let pub = (L.isArabic ? (publicationAr ?? publication) : publication) + ", \(year)"
        let head = ranked ? L.f("Ranking: %@", pub) : L.f("Selected, no order: %@", pub)
        return statsSite.map { head + " · " + L.f("Stats: %@", $0) } ?? head
    }
    var sourceURL: URL? { URL(string: url) }
}

struct LegendSport: Codable, Hashable, Identifiable {
    var id: String; var en: String; var ar: String
    /// Real categories inside the sport (positions, weight classes, series, men/women). Optional: v1 files lack it.
    var categories: [LegendCategory]? = nil
    /// Build 24 (owner): the published list each sport's legends come from (top 5 in its order, or "selected by").
    var sourceEn: String? = nil; var sourceAr: String? = nil; var sourceUrl: String? = nil; var ranked: Bool? = nil
    var source: String? { L.isArabic ? (sourceAr ?? sourceEn) : sourceEn }
    /// Build 30: the sport name in tr / fr / es.
    var t: [String: String]? = nil
    /// "Ranking: FIFA Player of the Century (2000)" / "Selected by Wisden …".
    var sourceLine: String? { source.map { ranked == false ? L.f("Selected by %@", $0) : L.f("Ranking: %@", $0) } }
    var name: String { L.tx(en, ar, t) }
}

/// A category chip (or region chip). `basis` says which honours order the legends inside it.
struct LegendCategory: Codable, Hashable, Identifiable {
    var id: String; var en: String; var ar: String
    var basisEn: String? = nil; var basisAr: String? = nil
    /// Build 30: tr / fr / es.
    var t: [String: String]? = nil; var basisT: [String: String]? = nil
    var name: String { L.tx(en, ar, t) }
    var basis: String? { basisEn.map { L.tx($0, basisAr ?? $0, basisT) } }
}

/// One honour count that justifies a legend's rank inside its category (e.g. World Cups 3).
struct RankStat: Codable, Hashable { var key: String; var labelEn: String; var labelAr: String; var value: Double
    var label: String { L.isArabic ? labelAr : labelEn } }

/// A dated signature moment carried in the JSON (year + one line).
struct SignatureMoment: Codable, Hashable { var year: Int; var en: String; var ar: String; var t: [String: String]? = nil }

struct SourceRef: Codable, Hashable { var name: String; var url: String }

struct LegendPhoto: Codable, Hashable {
    var url: String; var author: String; var license: String; var licenseUrl: String?; var page: String
    /// Build 25: the original's width (Wikimedia), so a smaller standard thumbnail can be asked for.
    var w: Int? = nil

    /// Build 25 (owner: light images): the Wikimedia thumbnail at the smallest standard width that covers `px`
    /// (120 … 1280), never wider than the original; non-thumb URLs come back unchanged.
    func url(forPixel px: Int) -> URL? {
        guard !url.isEmpty else { return nil }
        let steps = [120, 250, 330, 500, 960, 1280]
        let want = steps.first { $0 >= px } ?? 1280
        guard url.contains("/thumb/"), let r = url.range(of: #"/\d+px-"#, options: .regularExpression) else { return URL(string: url) }
        if let w, want >= w { return URL(string: url) }
        var u = url; u.replaceSubrange(r, with: "/\(want)px-")
        if let q = u.firstIndex(of: "?") { u = String(u[..<q]) }
        return URL(string: u)
    }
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

    /// Build 30: the label in tr / fr / es.
    var labelT: [String: String]? = nil
    var label: String { L.tx(labelEn, labelAr, labelT) }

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

struct TitleItem: Codable, Hashable { var nameEn: String; var nameAr: String; var count: Int; var years: String
    var t: [String: String]? = nil
    var name: String { L.tx(nameEn, nameAr, t) } }
struct TitleGroup: Codable, Hashable { var groupEn: String; var groupAr: String; var items: [TitleItem]; var t: [String: String]? = nil }
struct CareerStep: Codable, Hashable { var years: String; var team: String }
struct RecordLine: Codable, Hashable { var en: String; var ar: String; var t: [String: String]? = nil
    var text: String { L.tx(en, ar, t) } }
struct Milestone: Codable, Hashable { var date: String; var en: String; var ar: String; var t: [String: String]? = nil; var text: String { L.tx(en, ar, t) } }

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
    /// Build 10: a zero count ("0 World Cups won") is not a career number; tiles show only what the legend has.
    var shownStats: [LegendStat] { stats.filter { $0.value != 0 } }
    var records: [RecordLine]
    var live: LiveConfig?
    var espnAthleteId: String?
    var milestones: [Milestone]? = nil
    // v2 (all optional so v1 entries still decode)
    var category: String? = nil          // id in LegendSport.categories
    var region: String? = nil            // primary region id in LegendsFile.regions
    var regionTags: [String]? = nil      // every region chip this legend appears under (e.g. ["arab","africa"])
    var rank: Int? = nil                 // 1-based order inside (sport, category) by real honours; ties share a rank
    var rankBasis: [RankStat]? = nil     // the honours counts behind `rank`, in comparison order
    var nicknameEn: String? = nil; var nicknameAr: String? = nil
    var positionEn: String? = nil; var positionAr: String? = nil
    var signatureMoments: [SignatureMoment]? = nil
    var flagCode: String? = nil          // ESPN country code for the flag when the country is not in LegendExtras.flagCode
    /// Build 25: the name in all 5 app languages (Wikidata labels; en/ar as curated).
    var names: [String: String]? = nil
    /// Build 30 (cricket / rugby): bio, country, epithet and position in tr / fr / es (en / ar in the fields above).
    var bioT: [String: String]? = nil; var countryT: [String: String]? = nil
    var nicknameT: [String: String]? = nil; var positionT: [String: String]? = nil

    var name: String { names?[L.code] ?? (L.isArabic ? nameAr : nameEn) }
    var bio: String { L.tx(bioEn, bioAr, bioT) }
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

    /// Build 25: the file is ~750 KB (342 legends, 37 lists), so it is read and decoded off the main thread at launch.
    private func load() {
        Task.detached(priority: .utility) {
            guard let url = Bundle.main.url(forResource: "legends", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let f = try? JSONDecoder().decode(LegendsFile.self, from: data) else { return }
            let map = Dictionary(f.legends.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            await MainActor.run {
                self.file = f
                self.legends = map
            }
            await self.restoreCachedLive()
        }
    }

    var matchups: [Matchup] {
        (file?.matchups ?? []).sorted { ($0.pinned == true ? 0 : 1) < ($1.pinned == true ? 0 : 1) }
    }
    var all: [Legend] { (file?.legends ?? []).compactMap { legends[$0.id] } }
    func sport(_ id: String) -> LegendSport? { file?.sports.first { $0.id == id } }

    /// Build 12: hero portraits (large) for the featured legends and each sport's top 3, small faces for all,
    /// fetched from our photo mirror into the disk cache (once a launch, background priority).
    @ObservationIgnored private var prefetched = false
    @ObservationIgnored private var prefetchedHeroes = false
    /// `heroesOnly`: the Hall of Fame's featured carousel (launch); otherwise everything (when Legends opens).
    func prefetchPhotos(heroesOnly: Bool = false) {
        let all = self.all
        let picks = ["pele", "jordan", "gretzky", "ali", "federer"].compactMap { legends[$0] }
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        var heroes: [Legend] = all.isEmpty ? [] : [all[day % all.count]]
        heroes += picks
        if heroesOnly {
            guard !prefetchedHeroes else { return }
            prefetchedHeroes = true
            ImageCache.warm(heroes.compactMap { $0.photo.url(forPixel: 960) }, maxPixel: 960)
            return
        }
        guard !prefetched else { return }
        prefetched = true
        // b25c: only the carousel's heroes at 960 px (each sport's top 3 show as 330 px list faces, prefetched below).
        var seen = Set<String>()
        // Build 25 (owner: light images): heroes at 960 px, list faces at 330 px (a 70 pt card × 3), never the originals,
        // and only the first legends of each list (the rest load as they scroll in).
        let big = heroes.filter { seen.insert($0.id).inserted }.compactMap { $0.photo.url(forPixel: 960) }
        ImageCache.warm(big, maxPixel: 960)
        var seenURL = Set<URL>()
        // Build 26: the hub's cover rails draw at the 500 px size class (146 × 212 pt covers), so that is what is warmed.
        let firsts = (file?.lists ?? []).filter { isSportLevel($0) }.prefix(4).flatMap { $0.entries.prefix(4) }   // b25c: the lists on the first screens only
            .compactMap { legends[$0.id]?.photo.url(forPixel: 500) }.filter { seenURL.insert($0).inserted }
        ImageCache.warm(firsts, maxPixel: 500)
    }

    // MARK: categories & regions (v2)

    var regions: [LegendCategory] { file?.regions ?? [] }

    // MARK: Build 25 lists
    var lists: [LegendList] { file?.lists ?? [] }
    /// The sport-level lists of a sport (men first, then women).
    func sportLists(_ sport: String) -> [LegendList] {
        lists.filter { $0.sport == sport && isSportLevel($0) }.sorted { ($0.gender == "men" ? 0 : 1) < ($1.gender == "men" ? 0 : 1) }
    }
    /// Lists that are the sport's own (shown on the Legends home); the rest belong to league pages.
    func isSportLevel(_ l: LegendList) -> Bool { l.leagues.isEmpty || Self.sportLevelIds.contains(l.id) }
    static let sportLevelIds: Set<String> = ["soccer-men", "soccer-women", "nba", "wnba", "nfl", "nhl", "mlb", "tennis-men", "tennis-women", "f1", "mma", "golf-men", "golf-women", "cricket-men", "rugby-men"]   // b30: + cricket, rugby
    /// A league page's list: its own list, else the sport-level list of the same gender (women's leagues → women's list).
    func list(forLeague key: String) -> LegendList? {
        if let own = lists.first(where: { $0.leagues.contains(key) }) { return own }
        let sport = String(key.split(separator: "/").first ?? "")
        let women = key.contains("women") || key.contains(".w.") || key.hasSuffix("wnba") || key.hasSuffix("/lpga") || key.hasSuffix("/wta") || key.contains("nwsl") || key.contains("wchampions") || key.contains(".wwc")
        let s = sportLists(sport)
        return s.first { $0.gender == (women ? "women" : "men") } ?? (women ? nil : s.first)
    }
    func members(_ l: LegendList) -> [(Legend, LegendList.Entry)] { l.entries.compactMap { e in legends[e.id].map { ($0, e) } } }

    /// The sport's real categories that have at least one legend.
    func categories(for sport: String) -> [LegendCategory] {
        let cats = file?.sports.first { $0.id == sport }?.categories ?? []
        return cats.filter { c in all.contains { $0.sport == sport && $0.category == c.id } }
    }

    /// Legends of a sport, optionally narrowed to a category and a region tag, ordered by real honours
    /// (`rank`, ties share a rank, then name). `region == nil` means World.
    func ranked(sport: String, category: String? = nil, region: String? = nil) -> [Legend] {
        all.filter { l in
            l.sport == sport && (category == nil || l.category == category) &&
            (region == nil || (l.regionTags ?? [l.region].compactMap { $0 }).contains(region!))
        }
        .sorted { ($0.rank ?? .max, $0.nameEn) < ($1.rank ?? .max, $1.nameEn) }
    }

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
        guard let u = URL(string: s), let (d, r) = try? await Upstream.data(from: u),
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
        case "espnNFL":
            guard let id = c.athleteId,
                  let j = await fetchJSON("https://site.web.api.espn.com/apis/common/v3/sports/football/nfl/athletes/\(id)/stats") else { return nil }
            let cat = j["categories"][0]
            let labels = cat["labels"].array.compactMap(\.string), totals = cat["totals"].array.compactMap(\.string)
            for (src, dst) in c.map ?? [:] {
                if let i = labels.firstIndex(of: src), i < totals.count, let v = Double(totals[i].replacingOccurrences(of: ",", with: "")) { out[dst] = v }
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
                // Owner decision (F2): the whole qualifying window, not the first 20 events — summaries are
                // fetched in bounded batches of 8 so a long window never stampedes ESPN.
                let ids = events.compactMap { $0["id"].string }
                for batch in stride(from: 0, to: ids.count, by: 8) {
                    let slice = Array(ids[batch..<min(batch + 8, ids.count)])
                    await withTaskGroup(of: J?.self) { group in
                        for id in slice {
                            group.addTask { await Self.fetchJSON("https://site.api.espn.com/apis/site/v2/sports/soccer/\(t.league)/summary?event=\(id)") }
                        }
                        for await s in group {
                            guard let s else { continue }
                            var played = false
                            let rosters: [J] = s["rosters"].array
                            for team in rosters {
                                let players: [J] = team["roster"].array
                                for p in players {
                                    let pid: String? = p["athlete"]["id"].string
                                    let starter: Bool = p["starter"].bool == true
                                    let subbedIn: Bool = p["subbedIn"].bool == true
                                    if pid == athlete && (starter || subbedIn) { played = true; break }
                                }
                                if played { break }
                            }
                            if played { apps += 1 }
                            let keyEvents: [J] = s["keyEvents"].array
                            for k in keyEvents {
                                let scoring: Bool = k["scoringPlay"].bool == true
                                let scorer: String? = k["participants"][0]["athlete"]["id"].string
                                // Own goals are marked in type.text ("Own Goal") — the same field ESPNClient's
                                // goals parser reads; type.type is a slug that never carries it.
                                let kind: String = (k["type"]["text"].string ?? "").lowercased()
                                if scoring && scorer == athlete && !kind.contains("own goal") { goals += 1 }
                            }
                        }
                    }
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

    // MARK: legend extras

    /// Year-by-year timeline: career moves and title years parsed from the data.
    struct YearEntry: Identifiable, Hashable { var id: Int { year }; let year: Int; var lines: [String]; var titlesSoFar: Int }

    func timeline(for l: Legend) -> [YearEntry] {
        var byYear: [Int: [String]] = [:]
        func years(_ s: String) -> [Int] {
            let r = try? NSRegularExpression(pattern: "(18|19|20)\\d{2}")
            return (r?.matches(in: s, range: NSRange(s.startIndex..., in: s)) ?? []).compactMap { Range($0.range, in: s).flatMap { Int(s[$0]) } }
        }
        for c in l.career { if let y = years(c.years).first { byYear[y, default: []].append("→ \(c.team)") } }
        var titleYears: [Int: Int] = [:]
        for g in l.titles { for t in g.items {
            let ys = years(t.years)
            for y in Set(ys) where y > 1850 { titleYears[y, default: 0] += 1; byYear[y, default: []].append("🏆 " + t.name) }
        } }
        for m in l.milestones ?? [] { if let y = Int(m.date.prefix(4)) { byYear[y, default: []].append("★ " + m.text) } }
        if let y = Int(l.born.prefix(4)) { byYear[y, default: []].insert(L.s("Born"), at: 0) }
        if let d = l.died, let y = Int(d.prefix(4)) { byYear[y, default: []].append(L.s("Died")) }
        var running = 0
        return byYear.keys.sorted().map { y in running += titleYears[y] ?? 0; return YearEntry(year: y, lines: byYear[y] ?? [], titlesSoFar: running) }
    }

    /// Fun, no-money quiz generated only from the bundled figures: "Who has more X?".
    struct QuizQuestion: Identifiable { let id = UUID(); let prompt: String; let options: [Legend]; let answerId: String; let detail: String }

    func quiz(count: Int = 10) -> [QuizQuestion] {
        var out: [QuizQuestion] = []
        let pool = (file?.matchups ?? []).shuffled()
        for m in pool {
            guard let a = legends[m.a], let b = legends[m.b] else { continue }
            for r in m.rows.shuffled() {
                guard let w = winner(r, m), let sa = a.stat(r.aKey), let sb = b.stat(r.bKey) else { continue }
                let label = L.isArabic ? r.labelAr : r.labelEn
                out.append(QuizQuestion(prompt: L.f(r.higherWins ? "Who has more: %@?" : "Who has fewer: %@?", label),
                                        options: [a, b].shuffled(), answerId: w ? a.id : b.id,
                                        detail: "\(a.name) \(sa.display) · \(b.name) \(sb.display)"))
                break
            }
            if out.count >= count { break }
        }
        return out
    }
}
