import Foundation

// League and team "centre" data through the relay (cached there and here). Soccer only; nothing in the
// UI names where it comes from. Every screen that uses it hides itself when the data is missing.

struct CentrePlayer: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var team: String?
    var teamId: String?
    var value: Double
    var matches: Int?
}

struct LeagueCentre: Codable, Hashable {
    var scorers: [CentrePlayer]
    var assists: [CentrePlayer]
}

struct FormGame: Codable, Hashable, Identifiable {
    var id: String { (date?.timeIntervalSince1970.description ?? "") + opponent }
    var opponent: String
    var home: Bool
    var gf: Int
    var ga: Int
    var result: String
    var date: Date?
    var league: String?
}

struct DifficultyFixture: Codable, Hashable, Identifiable {
    var id: String { (date?.timeIntervalSince1970.description ?? "") + opponent }
    var opponent: String
    var home: Bool
    var date: Date?
    var league: String?
    var opponentPos: Int?
    var difficulty: Int
}

struct TeamNewsPlayer: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var number: Int?
    var type: String
    var expectedReturn: String?
}

struct SquadPlayer: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var number: Int?
    var group: String
    var rating: Double?
    var goals: Int
    var assists: Int
    var age: Int?
}

struct TeamTrophy: Codable, Hashable, Identifiable {
    var id: String { name }
    var name: String
    var won: Int
    var runnerup: Int
    var last: String?
}

/// Build 15: one move of a club (in or out), with the other club.
struct TeamTransfer: Codable, Hashable, Identifiable {
    var id: String { (incoming ? "in|" : "out|") + playerId + "|" + clubId + "|" + (date?.timeIntervalSince1970.description ?? "") }
    var incoming: Bool
    var playerId: String
    var name: String
    var position: String?
    var date: Date?
    var clubId: String
    var club: String
    var fee: Double?
    var free: Bool
    var loan: Bool
    /// Build 18: contract (or loan) end, "yyyy-mm-dd", when the feed has it.
    var until: String? = nil
    var photo: URL? { playerId.isEmpty ? nil : URL(string: "https://images.fotmob.com/image_resources/playerimages/\(playerId).png") }
    var crest: URL? { clubId.isEmpty ? nil : URL(string: "https://images.fotmob.com/image_resources/logo/teamlogo/\(clubId).png") }
    var feeText: String {
        if loan { return L.s("Loan") }
        if free { return L.s("Free") }
        if let f = fee, f > 0 { return Money.short(f) }
        return L.s("Undisclosed")
    }
}

struct TeamCentre: Codable, Hashable {
    var last10: [FormGame]
    var upcoming: [DifficultyFixture]
    var injured: [TeamNewsPlayer]
    var topScorerName: String?
    var topScorerId: String?
    var topScorerGoals: Int?
    var topScorerAssists: Int?
    var players: [SquadPlayer]
    var tablePos: Int?
    var trophies: [TeamTrophy]? = nil
    /// Build 15: the club's moves in / out (relay, from the free data).
    var transfers: [TeamTransfer]? = nil
    /// Build 30: the club's free-data team id (same id space as coach / player / club pages), from /mc/team.
    var fmTeamId: String? = nil

    var goalsFor: Int { last10.reduce(0) { $0 + $1.gf } }
    var goalsAgainst: Int { last10.reduce(0) { $0 + $1.ga } }
    var cleanSheets: Int { last10.filter { $0.ga == 0 }.count }
}

/// Free photo for a soccer player id (same image source the lineup uses).
enum CentrePhoto {
    static func url(_ id: String?) -> URL? {
        guard let id, !id.isEmpty, id.allSatisfy(\.isNumber) else { return nil }
        return URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png")
    }
}

@MainActor
@Observable
final class CentreStore {
    static let shared = CentreStore()
    private(set) var leagues: [String: LeagueCentre] = [:]
    private(set) var teams: [String: TeamCentre] = [:]          // "league#name"
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []

    static func supports(_ leagueKey: String) -> Bool {
        ["soccer/eng.1", "soccer/esp.1", "soccer/ita.1", "soccer/ger.1", "soccer/fra.1", "soccer/uefa.champions", "soccer/uefa.europa",
         "soccer/usa.1", "soccer/ksa.1", "soccer/ned.1", "soccer/por.1", "soccer/eng.2", "soccer/mex.1"].contains(leagueKey)
    }

    /// b39 (owner IMG_9176: Top scorers heavy on open): memory, else the last saved copy — the card draws filled in its
    /// first frame and `loadLeague` refreshes it silently.
    func league(_ key: String) -> LeagueCentre? { leagues[key] ?? DiskCache.peek(LeagueCentre.self, key: "lc|" + key) }
    func team(_ key: String, _ name: String) -> TeamCentre? { teams[key + "#" + name] ?? DiskCache.peek(TeamCentre.self, key: "tc|" + key + "#" + name) }

    func loadLeague(_ key: String) async {
        guard Self.supports(key) else { return }
        let k = "lc|" + key
        if leagues[key] == nil, let disk = await DiskCache.shared.read(LeagueCentre.self, key: k) { leagues[key] = disk.value; fetchedAt[k] = disk.savedAt }
        guard Date().timeIntervalSince(fetchedAt[k] ?? .distantPast) > 1800, !inFlight.contains(k) else { return }
        inFlight.insert(k); defer { inFlight.remove(k) }
        if LegalData.on {
            // Build 45: the season's top scorers from the legal layer (goals; assists from the same rows).
            guard LegalData.soccer.contains(key), let j = await RelayClient.shared.get("x/legal/" + key + "/scorers", timeout: 25) else { return }
            let rows = j["leaders"][0]["leaders"].array.compactMap { (p: J) -> (CentrePlayer, Int)? in
                guard let n = p["athlete"]["displayName"].string, let g = p["value"].double else { return nil }
                return (CentrePlayer(id: p["athlete"]["id"].string ?? n, name: n, team: p["team"]["displayName"].string, teamId: p["team"]["id"].string,
                                     value: g, matches: p["playedMatches"].int), p["assists"].int ?? 0)
            }
            let assists = rows.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { r in var c = r.0; c.value = Double(r.1); return c }
            let c = LeagueCentre(scorers: rows.map { $0.0 }, assists: assists)
            fetchedAt[k] = Date()
            if leagues[key] != c { leagues[key] = c }
            await DiskCache.shared.write(c, key: k)
            return
        }
        guard let j = await RelayClient.shared.get("mc/league", ["key": key]) else { return }
        func list(_ a: J) -> [CentrePlayer] {
            a.array.compactMap { (p: J) -> CentrePlayer? in
                guard let n = p["name"].string, let v = p["value"].double else { return nil }
                return CentrePlayer(id: p["id"].string ?? n, name: n, team: p["team"].string, teamId: p["teamId"].string, value: v, matches: p["matches"].int)
            }
        }
        let c = LeagueCentre(scorers: list(j["scorers"]), assists: list(j["assists"]))
        fetchedAt[k] = Date()
        if leagues[key] != c { leagues[key] = c }
        await DiskCache.shared.write(c, key: k)
    }

    func loadTeam(_ key: String, name: String) async {
        guard Self.supports(key) else { return }
        let id = key + "#" + name, k = "tc|" + id
        if teams[id] == nil, let disk = await DiskCache.shared.read(TeamCentre.self, key: k) { teams[id] = disk.value; fetchedAt[k] = disk.savedAt }
        guard Date().timeIntervalSince(fetchedAt[k] ?? .distantPast) > 900, !inFlight.contains(k) else { return }
        inFlight.insert(k); defer { inFlight.remove(k) }
        guard let j = await RelayClient.shared.get("mc/team", ["key": key, "name": name]) else { return }
        let last: [FormGame] = j["last10"].array.map { (f: J) -> FormGame in
            FormGame(opponent: f["opponent"].string ?? "", home: f["home"].bool ?? false, gf: f["gf"].int ?? 0, ga: f["ga"].int ?? 0,
                     result: f["result"].string ?? "", date: f["utc"].string.flatMap { MCDate.parse($0) }, league: f["league"].string)
        }
        let up: [DifficultyFixture] = j["upcoming"].array.map { (f: J) -> DifficultyFixture in
            DifficultyFixture(opponent: f["opponent"].string ?? "", home: f["home"].bool ?? false, date: f["utc"].string.flatMap { MCDate.parse($0) },
                              league: f["league"].string, opponentPos: f["opponentPos"].int, difficulty: f["difficulty"].int ?? 3)
        }
        let inj: [TeamNewsPlayer] = j["injured"].array.map { (p: J) -> TeamNewsPlayer in
            TeamNewsPlayer(id: p["id"].string ?? "", name: p["name"].string ?? "", number: p["number"].int, type: p["type"].string ?? "injury", expectedReturn: p["expectedReturn"].string)
        }
        let pl: [SquadPlayer] = j["players"].array.map { (p: J) -> SquadPlayer in
            SquadPlayer(id: p["id"].string ?? "", name: p["name"].string ?? "", number: p["number"].int, group: p["group"].string ?? "",
                        rating: p["rating"].double, goals: p["goals"].int ?? 0, assists: p["assists"].int ?? 0, age: p["age"].int)
        }
        let ts = j["topScorer"]
        var c = TeamCentre(last10: last, upcoming: up, injured: inj, topScorerName: ts["name"].string, topScorerId: ts["id"].string,
                           topScorerGoals: ts["goals"].int, topScorerAssists: ts["assists"].int, players: pl, tablePos: j["tablePos"].int,
                           trophies: j["trophies"].array.compactMap { (t: J) -> TeamTrophy? in
                               guard let n = t["name"].string, let w = t["won"].int, w > 0 else { return nil }
                               return TeamTrophy(name: n, won: w, runnerup: t["runnerup"].int ?? 0, last: t["last"].string)
                           })
        c.transfers = j["transfers"].array.compactMap { (t: J) -> TeamTransfer? in
            guard let n = t["name"].string, !n.isEmpty else { return nil }
            return TeamTransfer(incoming: t["dir"].string == "in", playerId: t["playerId"].string ?? "", name: n, position: t["pos"].string,
                                date: t["date"].string.flatMap { MCDate.parse($0) }, clubId: t["clubId"].string ?? "", club: t["club"].string ?? "",
                                fee: t["fee"].double, free: t["free"].bool ?? false, loan: t["loan"].bool ?? false,
                                until: t["until"].string)
        }
        c.fmTeamId = j["teamId"].string.flatMap { $0.isEmpty ? nil : $0 }
        fetchedAt[k] = Date()
        if teams[id] != c { teams[id] = c }
        await DiskCache.shared.write(c, key: k)
    }
}
