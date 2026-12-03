import SwiftUI

/// Opens a player page from anywhere (lineup, box score, roster, search).
struct PlayerRef: Identifiable, Hashable { var id: String { leagueKey + "#" + athleteId }; let leagueKey: String; let athleteId: String; let name: String
    /// Build 10: the free-data player id when known (soccer), so the profile needs no name lookup.
    var fmId: String? = nil
    /// Build 14: the photo the tapped row already showed, drawn in the page's first frame.
    var photo: URL? = nil
    /// Build 29 (item 8): what the tapped row already knows about his team and role, so the page's first frame is
    /// its final header (team colour, crest + club line, shirt number, position); data arriving later only fills in.
    var tint: Color? = nil
    var team: String? = nil
    var teamLogo: URL? = nil
    var shirt: String? = nil
    var position: String? = nil
    /// b35 (owner: "outside one photo, inside another"): the page keeps the tapped row's photo as its header picture
    /// (other sources only behind it, if that one fails to load).
    var keepPhoto: Bool = false }

struct StatTable: Hashable { var labels: [String]; var rows: [(String, [String])]
    static func == (a: Self, b: Self) -> Bool { a.labels == b.labels && a.rows.map(\.0) == b.rows.map(\.0) }
    func hash(into h: inout Hasher) { h.combine(labels) }
}

struct PlayerProfile {
    var name: String; var jersey: String?; var position: String?; var team: String?; var teamLogo: URL?
    var nationality: String?; var flag: URL?; var age: Int?; var dob: String?; var birthPlace: String?
    var height: String?; var weight: String?; var hand: String?; var experience: String?; var draft: String?; var debut: String?
    var headshot: URL?; var teamColor: String?; var status: String?; var injury: String?; var injuryReturn: String?
    var seasons: StatTable?; var gamelog: StatTable?; var splits: StatTable?; var awards: [(String, String)] = []
    /// b43: each award's seasons (same order as `awards`), for the shared Trophy cabinet.
    var awardSeasons: [[String]] = []
}

enum PlayerService {
    static let web = "https://site.web.api.espn.com/apis/common/v3/sports"

    static func load(_ ref: PlayerRef) async -> PlayerProfile? {
        guard let p = await loadCore(ref) else { return nil }
        return await loadDetails(ref, p)
    }

    /// Profile split, stage 1: the bio answer alone. Every hero fact lives in it (name, shirt, position,
    /// team + logo + colour, nationality, age, height, hand, experience, draft, headshot, injury), so the
    /// page's first paint waits for this one answer instead of all four (≈510 KB in total).
    static func loadCore(_ ref: PlayerRef) async -> PlayerProfile? {
        guard let bio = await fetch(bioURL(ref)) else { return nil }
        return core(ref, bio)
    }

    static func bioURL(_ ref: PlayerRef) -> String { "\(web)/\(ref.leagueKey)/athletes/\(ref.athleteId)" }

    /// b40 (owner: non-football player pages slow to open): the saved bio answer, parsed in the first frame
    /// (synchronous disk read of one small file; the details still load from their own saved copies).
    static func peekCore(_ ref: PlayerRef) -> PlayerProfile? {
        guard !ref.athleteId.isEmpty, let u = URL(string: bioURL(ref)), let d = ProfileDiskCache.peek(u),
              let bio = try? J(data: d), bio["athlete"].exists else { return nil }
        return core(ref, bio)
    }

    /// One fresh bio read from the network (written to disk), for the silent refresh of a page drawn from disk.
    static func refreshCore(_ ref: PlayerRef) async -> PlayerProfile? {
        guard let u = URL(string: bioURL(ref)), (ProfileDiskCache.age(u) ?? .infinity) > 30 * 60,
              let (d, r) = try? await Upstream.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200,
              let bio = try? J(data: d), bio["athlete"].exists else { return nil }
        await ProfileDiskCache.shared.write(d, for: u)
        return core(ref, bio)
    }

    private static func core(_ ref: PlayerRef, _ bio: J) -> PlayerProfile {
        let a = bio["athlete"]
        var p = PlayerProfile(name: a["displayName"].string ?? ref.name)
        p.jersey = a["jersey"].string; p.position = a["position"]["displayName"].string
        p.team = a["team"]["displayName"].string; p.teamLogo = a["team"]["logos"][0]["href"].url ?? a["team"]["logo"].url
        p.nationality = a["citizenship"].string ?? a["flag"]["alt"].string; p.flag = a["flag"]["href"].url
        p.age = a["age"].int
        // Date-only field: parsed AND formatted in UTC (formatting in the phone's zone showed it a day early).
        p.dob = Self.birthDate(a["dateOfBirth"].string, display: a["displayDOB"].string).map { PP.dayText($0) } ?? a["displayDOB"].string
        p.birthPlace = a["displayBirthPlace"].string
        p.teamColor = a["team"]["color"].string
        p.height = a["displayHeight"].string; p.weight = a["displayWeight"].string
        p.hand = a["hand"]["displayValue"].string ?? a["foot"]["displayValue"].string ?? a["bats"]["displayValue"].string
        p.experience = a["displayExperience"].string; p.draft = a["displayDraft"].string; p.debut = a["debutYear"].string
        p.headshot = a["headshot"]["href"].url
        p.status = a["status"]["name"].string
        let inj = a["injuries"][0]
        if inj.exists {
            // ESPN sends e.g. status "Out" + type "Back" (the body part): show "Out · Back injury".
            let part = L.isArabic ? nil : inj["details"]["type"].string.map { $0 + " " + L.s("injury") }
            p.injury = [inj["status"].string.map { L.s($0) }, part].compactMap { $0 }.joined(separator: " · ")
            p.injuryReturn = ESPNDate.parse(inj["details"]["returnDate"].string).map(GameText.shortDate)
        }
        return p
    }

    /// Profile split, stage 2: the three detail answers (overview → season line + awards, gamelog,
    /// splits) filled into the stage-1 profile. Each stays optional, exactly as in the one-step load:
    /// a missing answer simply leaves its sections out.
    static func loadDetails(_ ref: PlayerRef, _ core: PlayerProfile) async -> PlayerProfile {
        let base = "\(web)/\(ref.leagueKey)/athletes/\(ref.athleteId)"
        async let ovJ = fetch(base + "/overview")
        async let glJ = fetch(base + "/gamelog")
        async let spJ = fetch(base + "/splits")
        var p = core
        if let ov = await ovJ {
            let s = ov["statistics"]
            p.seasons = StatTable(labels: s["labels"].array.compactMap(\.string),
                                  rows: s["splits"].array.map { ($0["displayName"].string ?? "", $0["stats"].array.compactMap(\.string)) })
            p.awards = ov["awards"].array.map { ($0["name"].string ?? "", $0["displayCount"].string ?? "") }
            p.awardSeasons = ov["awards"].array.map { $0["seasons"].array.compactMap { $0.string ?? $0.int.map(String.init) } }
        }
        if let gl = await glJ {
            let labels = gl["labels"].array.compactMap(\.string)
            let meta = gl["events"].dict
            let evs = gl["seasonTypes"][0]["categories"].array.flatMap { $0["events"].array }.prefix(10)
            p.gamelog = StatTable(labels: labels, rows: evs.map { e in
                let id = e["eventId"].string ?? ""
                let m = meta[id]
                let opp = (m?["atVs"].string ?? "") + " " + (m?["opponent"]["abbreviation"].string ?? "")
                let res = (m?["gameResult"].string ?? "") + " " + (m?["score"].string ?? "")
                return ("\(opp) \(res)", e["stats"].array.compactMap(\.string))
            })
        }
        if let sp = await spJ {
            let labels = sp["labels"].array.compactMap(\.string)
            let rows = sp["splitCategories"][0]["splits"].array.map { ($0["displayName"].string ?? "", $0["stats"].array.compactMap(\.string)) }
            if !rows.isEmpty { p.splits = StatTable(labels: labels, rows: rows) }
        }
        return p
    }

    /// "1984-12-30T08:00Z" (ISO, minutes only) or "30/12/1984".
    static func birthDate(_ iso: String?, display: String?) -> Date? {
        let utc = TimeZone(identifier: "UTC")
        if let iso, iso.count >= 10 {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = utc
            f.dateFormat = "yyyy-MM-dd"
            if let d = f.date(from: String(iso.prefix(10))) { return d }
        }
        if let display {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = utc
            for fmt in ["d/M/yyyy", "M/d/yyyy"] { f.dateFormat = fmt; if let d = f.date(from: display) { return d } }
        }
        return nil
    }

    /// Perf-rocket2: answers are served from the on-disk copy first (stale-while-revalidate, the same
    /// shape the leagues use): a copy older than 30 minutes is refreshed in the background, and only a
    /// miss or an unreadable copy pays the network. Fresh answers are written through to disk.
    static func fetch(_ s: String) async -> J? {
        guard let u = URL(string: s) else { return nil }
        if let hit = await ProfileDiskCache.shared.read(u), let j = try? J(data: hit.data) {
            if Date().timeIntervalSince(hit.savedAt) > 30 * 60 { revalidate(u) }
            return j
        }
        guard let (d, r) = try? await Upstream.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        await ProfileDiskCache.shared.write(d, for: u)
        return try? J(data: d)
    }

    /// Background refresh of one cached answer; a failed refresh leaves the cached copy serving.
    private static func revalidate(_ u: URL) {
        Task.detached(priority: .background) {
            guard let (d, r) = try? await Upstream.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return }
            await ProfileDiskCache.shared.write(d, for: u)
        }
    }
}

/// Perf-rocket2: on-disk store for the athlete-feed answers behind `PlayerService` — the four ESPN web
/// calls of one non-soccer profile are ≈510 KB of JSON, and the in-memory profile cache holds only 80
/// players, so every eviction (and every new session) used to pay the full network cost again. The raw
/// answers are stored, not the parsed profile: `load` bakes localized, formatted strings into
/// `PlayerProfile` at parse time, so a stored profile would freeze the language of its first load, while
/// re-parsing raw JSON stays correct. Bounded like ImageCache's store: a byte cap with an oldest-first
/// trim — never a wipe-all.
actor ProfileDiskCache {
    static let shared = ProfileDiskCache()

    private static let folder: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("i20-profiles", isDirectory: true)
    private let dir: URL
    private var writes = 0

    init() {
        dir = Self.folder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// Same name hash ImageCache uses for its files.
    private nonisolated static func fileURL(_ url: URL) -> URL {
        let h = url.absoluteString.unicodeScalars.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1.value) }
        return folder.appendingPathComponent(String(h))
    }
    private func file(_ url: URL) -> URL { Self.fileURL(url) }

    /// b40: the saved answer for `url`, read synchronously (first-frame paint of a page opened before).
    nonisolated static func peek(_ url: URL) -> Data? { try? Data(contentsOf: fileURL(url)) }
    /// b40: how old the saved answer for `url` is (nil when none is saved).
    nonisolated static func age(_ url: URL) -> TimeInterval? {
        (try? fileURL(url).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate.map { Date().timeIntervalSince($0) }
    }

    func read(_ url: URL) -> (data: Data, savedAt: Date)? {
        let f = file(url)
        guard let d = try? Data(contentsOf: f),
              let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        else { return nil }
        return (d, m)
    }

    func write(_ data: Data, for url: URL) {
        try? data.write(to: file(url), options: .atomic)
        writes += 1
        if writes % 8 == 0 { trim() }
    }

    /// Keeps the store under ~30 MB, oldest first out (checked every few writes; a profile is ≈0.5 MB).
    private func trim(limit: Int = 30 * 1024 * 1024) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
        var items = files.compactMap { u -> (URL, Date, Int)? in
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
            return (u, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
        }
        var total = items.reduce(0) { $0 + $1.2 }
        guard total > limit else { return }
        items.sort { $0.1 < $1.1 }
        for (u, _, size) in items where total > limit * 8 / 10 {
            try? FileManager.default.removeItem(at: u)
            total -= size
        }
    }
}
