import Foundation
import SwiftUI

// MARK: - Build 34 (owner): Awards — football's individual awards by year, and each player's own awards
//
// One small relay answer per screen (server/b34awards.js): the year list + award list once, then the year on show,
// or one player's awards. Answers are kept in memory and on disk (Caches/awards), so a year opened before shows at
// once, offline too. Only what the sources state is shown; a player or club without a source id is plain text.

/// A name in the five app languages (falls back to English, never to another language).
struct AwardName: Hashable, Sendable {
    let m: [String: String]
    init(_ j: J) { var d: [String: String] = [:]; for (k, v) in j.dict { if let s = v.string, !s.isEmpty { d[k] = s } }; m = d }
    var text: String { m[L.code] ?? m["en"] ?? m.values.first ?? "" }
}

struct AwardMeta: Identifiable, Hashable, Sendable {
    let id: String
    let name: String      // English; shown through L.s (Shared/StringsB34.swift)
    let group: String     // global · nations · league
    let league: String?
    let women: Bool
    let trophy: URL?      // a real photo of the trophy (Wikimedia Commons), nil = neutral placeholder
    var title: String { L.s(name) }
}

struct AwardPlayer: Hashable, Sendable {
    let key: String
    let espn: String?
    let name: AwardName
    let photo: URL?
    /// ESPN's own headshot first (the cut-out the app shows everywhere), the free photo after it.
    var photos: [URL] {
        var u: [URL] = []
        if let e = espn, let h = URL(string: "https://a.espncdn.com/i/headshots/soccer/players/full/\(e).png") { u.append(h) }
        if let p = photo { u.append(p) }
        return u
    }
    /// The player's page by source id (ESPN), or nil: no id, no link. b35: the photo and club the row showed go with
    /// it, so the page's header is drawn in its first frame with the same picture.
    func link(photo shown: URL?, club: String?) -> PlayerRef? {
        guard let e = espn, !e.isEmpty else { return nil }
        return PlayerRef(leagueKey: "soccer/all", athleteId: e, name: name.m["en"] ?? name.text, photo: shown ?? photo,
                         team: club, keepPhoto: shown != nil)
    }
    var ref: PlayerRef? { link(photo: nil, club: nil) }
    /// b35 (owner: one photo per player): ESPN's headshot URL for this id (what the player page resolves from).
    var espnHeadshot: URL? { espn.flatMap { URL(string: "https://a.espncdn.com/i/headshots/soccer/players/full/\($0).png") } }
}

struct AwardClub: Hashable, Sendable {
    let name: AwardName
    let espn: String?
    let league: String?
    var ref: TeamRef? {
        guard let e = espn, let l = league, !e.isEmpty, l.hasPrefix("soccer/") else { return nil }
        return TeamRef(leagueKey: l, teamId: e)
    }
}

struct AwardNation: Hashable, Sendable { let code: String; let name: AwardName; let flag: URL? }

struct AwardWin: Identifiable, Hashable, Sendable {
    let award: AwardMeta
    let year: Int
    let season: String?
    let player: AwardPlayer
    let clubs: [AwardClub]
    let nation: AwardNation?
    var id: String { award.id + "#\(year)#" + player.key }
    /// "2025–26" for a season award, else the year.
    var when: String { season ?? String(year) }
}

@MainActor
@Observable
final class AwardsStore {
    static let shared = AwardsStore()

    private(set) var years: [Int] = []
    private(set) var awards: [String: AwardMeta] = [:]
    private(set) var order: [String] = []
    private(set) var byYear: [Int: [AwardWin]] = [:]
    private(set) var failed = false
    @ObservationIgnored private var byPlayer: [String: [AwardWin]] = [:]
    @ObservationIgnored private var indexAt: Date?

    /// b35 (owner: a wrong year flashed first): the cache folder is versioned ("awards2"); answers saved by older
    /// builds are never shown, and the old folder is removed.
    private let dir: URL? = {
        if let old = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("awards", isDirectory: true) {
            try? FileManager.default.removeItem(at: old)
        }
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("awards2", isDirectory: true)
        if let d { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        return d
    }()

    /// Prestige rank (0 = strongest): the relay sends the awards in the owner's order; an unknown id goes last.
    func rank(_ id: String) -> Int { order.firstIndex(of: id) ?? 999 }

    // MARK: index

    /// The saved index, read synchronously (the page picks its year chip in its first frame).
    func indexFromDisk() { if years.isEmpty, let j = disk("index") { applyIndex(j) } }

    /// The year the page opens on: this calendar year when it has awards, else the newest year listed.
    var preferredYear: Int? {
        let now = Calendar.current.component(.year, from: Date())
        return years.contains(now) ? now : years.first
    }

    func loadIndex() async {
        indexFromDisk()
        if let at = indexAt, Date().timeIntervalSince(at) < 6 * 3600, !years.isEmpty { return }
        if let j = await RelayClient.shared.get("awards/index", [:], timeout: 12), j["years"].exists {
            applyIndex(j); save("index", j); indexAt = Date(); failed = false
        } else if years.isEmpty { failed = true }
    }

    private func applyIndex(_ j: J) {
        var a: [String: AwardMeta] = [:], o: [String] = []
        for x in j["awards"].array {
            guard let id = x["id"].string, let n = x["name"].string else { continue }
            a[id] = AwardMeta(id: id, name: n, group: x["group"].string ?? "global", league: x["league"].string,
                              women: x["women"].bool ?? false, trophy: x["img"].url)
            o.append(id)
        }
        awards = a; order = o
        years = j["years"].array.compactMap(\.int)
    }

    // MARK: a year

    @ObservationIgnored private var yearAt: [Int: Date] = [:]
    @ObservationIgnored private var yearInFlight: Set<Int> = []

    /// A year's rows: the saved answer at once, the relay's behind it (at most every 6 h per year). Only rows that
    /// belong to that year are kept (b35: a year never shows another year's winners).
    func load(year: Int) async {
        if byYear[year] == nil, let j = disk("y\(year)"), j["year"].int == year { setYear(year, wins(j["rows"].array, year: year)) }
        if let at = yearAt[year], Date().timeIntervalSince(at) < 6 * 3600 { return }
        guard !yearInFlight.contains(year) else { return }
        yearInFlight.insert(year); defer { yearInFlight.remove(year) }
        if let j = await RelayClient.shared.get("awards/year", ["y": String(year)], timeout: 12), j["rows"].exists, (j["year"].int ?? year) == year {
            setYear(year, wins(j["rows"].array, year: year)); save("y\(year)", j); yearAt[year] = Date()
        }
    }

    /// Writes only a changed list (an unchanged refetch re-renders nothing).
    private func setYear(_ y: Int, _ w: [AwardWin]) { if byYear[y] != w { byYear[y] = w } }

    /// The years either side of `year`, read in the background (a chip tap then shows its list at once).
    func prefetch(around year: Int) async {
        guard let i = years.firstIndex(of: year) else { return }
        for j in [i + 1, i - 1] where years.indices.contains(j) {
            if Task.isCancelled { return }
            if byYear[years[j]] == nil { await load(year: years[j]) }
        }
    }

    /// A row's season ("2015–16") must start in the year or the one before it.
    private static func seasonFits(_ s: String?, _ y: Int) -> Bool {
        guard let s, s.count >= 4, let start = Int(s.prefix(4)) else { return true }
        return start == y || start == y - 1
    }

    private func wins(_ rows: [J], year: Int?) -> [AwardWin] {
        rows.compactMap { r in
            guard let aid = r["a"].string, let meta = awards[aid], let p = Self.player(r["player"]) else { return nil }
            if let y = year, let ry = r["year"].int, ry != y { return nil }
            if let y = year, !Self.seasonFits(r["season"].string, y) { return nil }
            let y = year ?? r["year"].int ?? 0
            return AwardWin(award: meta, year: y, season: r["season"].string, player: p,
                            clubs: r["clubs"].array.compactMap(Self.club), nation: Self.nation(r["nation"]))
        }
        .sorted { rank($0.award.id) < rank($1.award.id) }
    }

    // MARK: a player

    /// A player's individual awards, newest first: by ESPN id, else by name (the relay answers a name only when it
    /// is one player). Nil while unknown.
    func awards(espn: String?, name: String) async -> [AwardWin] {
        let key = (espn ?? "") + "|" + name
        if let hit = byPlayer[key] { return hit }
        await loadIndex()
        var q: [String: String] = ["name": name]
        if let espn, !espn.isEmpty, espn.allSatisfy(\.isNumber) { q["espn"] = espn }
        guard let j = await RelayClient.shared.get("awards/player", q, timeout: 12), j["rows"].exists else { return [] }
        let p = Self.player(j["player"])
        let out: [AwardWin] = p.map { pl in
            j["rows"].array.compactMap { r in
                guard let aid = r["a"].string, let meta = awards[aid], let y = r["year"].int else { return nil }
                return AwardWin(award: meta, year: y, season: r["season"].string, player: pl,
                                clubs: r["clubs"].array.compactMap(Self.club), nation: Self.nation(r["nation"]))
            }
        } ?? []
        byPlayer[key] = out
        return out
    }

    // MARK: parsing

    private static func player(_ j: J) -> AwardPlayer? {
        guard let k = j["key"].string else { return nil }
        return AwardPlayer(key: k, espn: j["espn"].string, name: AwardName(j["name"]), photo: j["img"].url)
    }
    private static func club(_ j: J) -> AwardClub? {
        guard j["name"].exists else { return nil }
        return AwardClub(name: AwardName(j["name"]), espn: j["espn"].string, league: j["league"].string)
    }
    private static func nation(_ j: J) -> AwardNation? {
        guard let c = j["code"].string else { return nil }
        return AwardNation(code: c, name: AwardName(j["name"]), flag: j["flag"].url)
    }

    // MARK: disk

    private func save(_ name: String, _ j: J) {
        guard let u = dir?.appendingPathComponent(name + ".json"), let raw = j.raw,
              let d = try? JSONSerialization.data(withJSONObject: raw) else { return }
        Task.detached(priority: .utility) { try? d.write(to: u, options: .atomic) }
    }
    private func disk(_ name: String) -> J? {
        guard let u = dir?.appendingPathComponent(name + ".json"), let d = try? Data(contentsOf: u) else { return nil }
        return try? J(data: d)
    }
}
