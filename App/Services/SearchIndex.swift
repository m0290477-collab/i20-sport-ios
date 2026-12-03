import Foundation
import SwiftUI

// MARK: - Build 9: on-device player + team index (search on every keystroke)

/// One player of the relay's compact index (`GET /players/index`): id, name, club id, club, position, shirt, flag, rank.
struct IndexPlayer: Hashable, Sendable, Identifiable {
    let id: String, name: String, teamId: String?, team: String?, pos: String?, number: String?, flag: String?, rank: Int
    let fn: String, tok: [String]
    /// Build 46: the league of the legal index row ("soccer/eng.1", "basketball/nba" …); nil in the old index.
    var league: String? = nil
    var posName: String? { pos.map { ["k": "keeper", "d": "defender", "m": "midfielder", "f": "forward"][$0] ?? $0 } }
    var photoURL: URL? { LegalData.on ? nil : URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") }
}

struct IndexTeam: Hashable, Sendable, Identifiable {
    let id: String, name: String, short: String, league: String?, rank: Int
    let tok: [String]
}

/// Downloaded once (ETag, refreshed at most every 6 h), kept on disk so the next launch searches at once without the
/// network. Parsing happens off the main thread; searching ~12k names is a few milliseconds, so it runs per keystroke.
@MainActor
@Observable
final class SearchIndex {
    static let shared = SearchIndex()
    private(set) var players: [IndexPlayer] = []
    private(set) var teams: [IndexTeam] = []
    @ObservationIgnored private var byId: [String: IndexPlayer] = [:]
    @ObservationIgnored private var byName: [String: [IndexPlayer]] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    var isReady: Bool { !players.isEmpty }

    /// Build 46: the legal index (football-data squads, balldontlie rosters) has its own file and keys, so a saved copy
    /// of the old index (old feed ids and photos) is never read in legal mode.
    nonisolated private static var file: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(LegalData.on ? "players-index-legal.json" : "players-index.json")
    }
    private let etagKey = LegalData.on ? "b46.pindex.etag" : "i20.pindex.etag", fetchedKey = LegalData.on ? "b46.pindex.at" : "i20.pindex.at"

    /// Loads the disk copy (instant) and refreshes from the relay in the background. Safe to call many times.
    func warm() {
        guard task == nil else { return }
        task = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            if self.players.isEmpty, let parsed = await Task.detached(priority: .utility, operation: { () -> ([IndexPlayer], [IndexTeam])? in
                guard let d = try? Data(contentsOf: SearchIndex.file) else { return nil }
                return SearchIndex.parse(d)
            }).value { self.install(parsed) }
            let age = Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: self.fetchedKey)
            if self.players.isEmpty || age > 6 * 3600 { await self.refresh() }
            self.task = nil
        }
    }

    private func refresh() async {
        // Build 46: legal mode reads the relay's legal index (same compact format + league).
        guard var req = URL(string: RelayHost.base + (LegalData.on ? "x/legal/players/index" : "players/index")).map({ URLRequest(url: $0) }) else { return }
        req.timeoutInterval = 20
        if !players.isEmpty, let e = UserDefaults.standard.string(forKey: etagKey) { req.setValue(e, forHTTPHeaderField: "If-None-Match") }
        guard let (d, r) = try? await URLSession.shared.data(for: req), let http = r as? HTTPURLResponse else { return }
        if http.statusCode == 304 { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: fetchedKey); return }
        guard http.statusCode == 200 else { return }
        let parsed = await Task.detached(priority: .utility) { () -> ([IndexPlayer], [IndexTeam])? in
            guard let p = SearchIndex.parse(d) else { return nil }
            try? d.write(to: SearchIndex.file, options: .atomic)
            return p
        }.value
        guard let parsed else { return }
        install(parsed)
        if let e = http.value(forHTTPHeaderField: "ETag") { UserDefaults.standard.set(e, forKey: etagKey) }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: fetchedKey)
    }

    private func install(_ p: ([IndexPlayer], [IndexTeam])) {
        players = p.0; teams = p.1
        byId = Dictionary(p.0.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        byName = Dictionary(grouping: p.0, by: \.fn)
    }

    nonisolated static func parse(_ d: Data) -> ([IndexPlayer], [IndexTeam])? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let ps = o["players"] as? [[Any]] else { return nil }
        func str(_ a: [Any], _ i: Int) -> String? { i < a.count ? (a[i] as? String) ?? (a[i] as? NSNumber)?.stringValue : nil }
        let players: [IndexPlayer] = ps.compactMap { a in
            guard let id = str(a, 0), let n = str(a, 1) else { return nil }
            let fn = fold(n)
            return IndexPlayer(id: id, name: n, teamId: str(a, 2), team: str(a, 3), pos: str(a, 4), number: str(a, 5), flag: str(a, 6),
                               rank: (a.count > 7 ? (a[7] as? NSNumber)?.intValue : nil) ?? 9999, fn: fn, tok: fn.split(separator: " ").map(String.init),
                               league: str(a, 8))
        }
        let teams: [IndexTeam] = ((o["teams"] as? [[Any]]) ?? []).compactMap { a in
            guard let id = str(a, 0), let n = str(a, 1) else { return nil }
            let s = str(a, 2) ?? n
            return IndexTeam(id: id, name: n, short: s, league: str(a, 3), rank: (a.count > 4 ? (a[4] as? NSNumber)?.intValue : nil) ?? 9999,
                             tok: fold(n + " " + s).split(separator: " ").map(String.init))
        }
        return players.isEmpty ? nil : (players, teams)
    }

    /// Same folding as the relay (diacritics, ø/æ/ß/ł, punctuation → space).
    nonisolated static func fold(_ s: String) -> String {
        var t = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en")).lowercased()
        for (a, b) in [("ø", "o"), ("æ", "ae"), ("ß", "ss"), ("ł", "l"), ("đ", "d"), ("ı", "i")] { t = t.replacingOccurrences(of: a, with: b) }
        let mapped = t.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(mapped).split(separator: " ").joined(separator: " ")
    }

    /// Build 13: shared ranking (PlayerRank) — exact / whole-word surname first, then prefixes, then fuzzy;
    /// stars, followed teams' players and the club rank order each tier. No early cut-off before ranking.
    func searchPlayers(_ q: String, limit: Int = 20, followedTeams: Set<String> = []) -> [IndexPlayer] {
        let qf = Self.fold(q); guard qf.count >= 2 else { return [] }
        let qt = qf.split(separator: " ").map(String.init)
        let squash = qf.replacingOccurrences(of: " ", with: "")
        var out: [((Int, Int, Int, Int, Int), IndexPlayer)] = []
        for (i, p) in players.enumerated() {
            // Cheap pre-filter, then the exact tier.
            let pre = qt.allSatisfy({ w in p.tok.contains { $0.hasPrefix(w) } })
                || (qf.count >= 3 && p.fn.replacingOccurrences(of: " ", with: "").contains(squash))
            guard pre, let k = PlayerRank.key(name: p.name, query: qf, followed: p.teamId.map(followedTeams.contains) ?? false,
                                               rank: p.rank, order: i) else { continue }
            out.append((k, p))
        }
        return out.sorted { $0.0 < $1.0 }.prefix(limit).map(\.1)
    }

    func searchTeams(_ q: String, limit: Int = 12) -> [IndexTeam] {
        let qf = Self.fold(q); guard qf.count >= 2 else { return [] }
        let qt = qf.split(separator: " ").map(String.init)
        return teams.filter { t in qt.allSatisfy { w in t.tok.contains { $0.hasPrefix(w) } } }.sorted { $0.rank < $1.rank }.prefix(limit).map { $0 }
    }

    func player(id: String) -> IndexPlayer? { byId[id] }

    /// Best index entry for a name as another source spells it ("K. Mbappé", "Vinícius Júnior"), preferring the club.
    func player(named name: String, team: String?) -> IndexPlayer? {
        let f = Self.fold(name); guard f.count >= 3 else { return nil }
        let club = team.map(Self.fold) ?? ""
        func clubOK(_ p: IndexPlayer) -> Bool {
            guard !club.isEmpty, let t = p.team.map(Self.fold) else { return false }
            return t.contains(club) || club.contains(t) || Set(t.split(separator: " ")).intersection(club.split(separator: " ")).contains { $0.count >= 4 }
        }
        if let exact = byName[f] { return exact.first(where: clubOK) ?? (exact.count == 1 ? exact[0] : nil) }
        // "K. Mbappé" / surname only: last word must match, initial (if any) must match the first name.
        let words = f.split(separator: " ").map(String.init)
        guard let last = words.last, last.count >= 3 else { return nil }
        let initial = words.count > 1 ? words[0].first : nil
        let c = players.filter { p in p.tok.last == last && (initial == nil || p.tok.first?.first == initial) }
        return c.first(where: clubOK) ?? (c.count == 1 && !club.isEmpty ? nil : (club.isEmpty && c.count == 1 ? c[0] : nil))
    }
}

/// Live player search used by every player picker: local index at once, relay after 250 ms (stale requests cancelled),
/// one follow-up ask when the relay says `partial`, inline `pending` flag, and never an empty list while it works.
@MainActor
@Observable
final class PlayerQuery {
    struct Hit: Identifiable, Hashable {
        let id: String, name: String, teamId: String?, team: String?, pos: String?, number: String?, flag: String?
        /// Build 46: legal index rows carry their league (the player page and alerts need it).
        var league: String? = nil
        var photoURL: URL? { LegalData.on ? nil : URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") }
        var followed: FollowedPlayer {
            if LegalData.isLegalId(id) {
                return FollowedPlayer(playerId: id, source: "legal", name: name, team: team, teamId: teamId, leagueKey: league, photoURL: nil, flag: flag, position: pos)
            }
            return FollowedPlayer(playerId: id, source: "fm", name: name, team: team, teamId: teamId, leagueKey: nil, photoURL: photoURL, flag: flag, position: pos)
        }
    }
    private(set) var hits: [Hit] = []
    private(set) var pending = false
    /// The query the current `hits` answer completely (local + relay); "" while working.
    private(set) var settled = ""

    static func hit(_ p: IndexPlayer) -> Hit { Hit(id: p.id, name: p.name, teamId: p.teamId, team: p.team, pos: p.posName, number: p.number, flag: p.flag, league: p.league) }

    /// Call from `.task(id: query)`; SwiftUI cancels the previous run on every keystroke.
    func run(_ raw: String, timeout: TimeInterval = 3) async {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { hits = []; pending = false; settled = ""; return }
        SearchIndex.shared.warm()
        let followedIds = Set(DataStore.shared.prefs.followedTeams.map(\.teamId))
        let local = SearchIndex.shared.searchPlayers(q, followedTeams: followedIds).map(Self.hit)
        // Never blank: keep what is on screen (filtered to what still matches) until better results land.
        if !local.isEmpty { hits = local }   // never blank: an empty local answer keeps what is on screen until the relay replies
        pending = true; settled = ""
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        var merged = local
        for attempt in 0..<2 {
            guard let j = await RelayClient.shared.get(LegalData.on ? "x/legal/players/search" : "players/search", ["q": q], timeout: timeout) else { break }
            guard !Task.isCancelled else { return }
            let seen = Set(merged.map(\.id))
            merged += j["players"].array.compactMap { x -> Hit? in
                guard let id = x["id"].string, let n = x["name"].string, !seen.contains(id) else { return nil }
                return Hit(id: id, name: n, teamId: x["teamId"].string, team: x["team"].string, pos: x["pos"].string, number: x["number"].string, flag: x["flag"].string,
                           league: x["league"].string)
            }
            merged = PlayerRank.sort(merged, query: q, name: \.name, followed: { h in h.teamId.map(followedIds.contains) ?? false },
                                     rank: { h in SearchIndex.shared.player(id: h.id)?.rank ?? 9999 })
            hits = merged
            guard j["partial"].bool == true, attempt == 0 else { break }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
        }
        hits = merged
        pending = false; settled = q
    }
}
