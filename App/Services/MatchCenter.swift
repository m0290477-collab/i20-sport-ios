import Foundation

/// Advanced soccer match data (ratings, xG, shot map, momentum, unavailable players, event list)
/// fetched through our relay (cached + rate-limited centrally). The game page falls back to the
/// basic data when this is unavailable. Never labelled with a provider name in the UI.
struct MCPlayer: Hashable, Identifiable { let id: String; let name: String; let number: String; let rating: Double?; let x: Double?; let y: Double?; let events: [String]; let subIn: Int?; let subOut: Int?
    var age: Int? = nil; var flag: String? = nil; var country: String? = nil; var value: Double? = nil; var pos: String? = nil; var captain: Bool = false
    /// Soccer gaps #15: per-player physicals (metres / km/h / fantasy points) and the league ranks for distance and speed.
    var dist: Double? = nil; var speed: Double? = nil; var fantasy: Double? = nil
    var rankDist: Int? = nil; var rankDistOf: Int? = nil; var rankSpeed: Int? = nil; var rankSpeedOf: Int? = nil }
struct MCUnavailable: Hashable, Identifiable { let id: String; let name: String; let number: String?; let type: String; let expectedReturn: String?; var flag: String? = nil }
struct MCSide: Hashable { let id: String; let name: String; let formation: String?; let lineupType: String?; let starters: [MCPlayer]; let subs: [MCPlayer]; let unavailable: [MCUnavailable] }
struct MCShot: Hashable, Identifiable {
    /// Build 14 (audit): content-derived id, so an unchanged shot list compares equal and never republishes.
    var id: String { "\(teamId)|\(minute)|\(added ?? 0)|\(player)|\(x)|\(y)" }
    let teamId: String; let player: String; let x: Double; let y: Double; let minute: Int; let xg: Double; let type: String; let onTarget: Bool
    var added: Int? = nil; var situation: String? = nil; var shotType: String? = nil; var goalY: Double? = nil; var goalZ: Double? = nil; var ownGoal = false; var playerId: String? = nil
    /// Soccer gaps #6: xG on target, the block point for blocked shots, saved-off-line, the keeper, the half.
    var xgot: Double? = nil; var blocked = false; var blockX: Double? = nil; var blockY: Double? = nil; var savedOffLine = false; var keeperId: String? = nil; var period: String? = nil
    var isGoal: Bool { type == "Goal" }
}
struct MCCoach: Hashable { let id: String?; let name: String; let age: Int?; let country: String?; var flag: String? = nil }
struct MCSquadInfo: Hashable { let avgAge: Double?; let value: Double? }
struct MCStat: Hashable, Identifiable { var id: String { key }; let key: String; let title: String; let home: String; let away: String }
struct MCEvent: Hashable, Identifiable {
    let id: String; let type: String; let minute: Int; let isHome: Bool; let player: String?; let card: String?; let assist: String?; let homeScore: Int?; let awayScore: Int?
    var added: Int? = nil; var subIn: String? = nil; var subOut: String? = nil; var varText: String? = nil; var half: String? = nil
    var injured: Bool = false; var ownGoal: Bool = false; var penalty: Bool = false; var addedMinutes: Int? = nil
    /// Soccer gaps #12/#16/#18/#19/#10: why the card was shown, why the sub was made, the goal's description
    /// string, the provider-side player ids (event rows open the player), the added-time announcement text.
    var cardReason: String? = nil; var subReason: String? = nil; var goalDesc: String? = nil
    var playerId: String? = nil; var subInId: String? = nil; var subOutId: String? = nil; var addedStr: String? = nil
    var clock: String { added.map { "\(minute)+\($0)'" } ?? "\(minute)'" }
    var isRed: Bool { card == "Red" || card == "YellowRed" }
}
struct MCStatGroup: Hashable, Identifiable { var id: String { key }; let key: String; let title: String; let rows: [MCStat] }
/// Soccer gaps #1: one player's match stat sheet (the relay formats the values: "20/30", "11.18 km", "30.1 km/h").
struct MCPlayerStat: Hashable, Identifiable { var id: String { key }; let key: String; let label: String; let value: String }
struct MCPlayerStatGroup: Hashable, Identifiable { var id: String { key }; let key: String; let title: String; let rows: [MCPlayerStat] }
/// Soccer gaps #2/#4: one period's team stats, and one side's attacking thirds (left/centre/right %).
struct MCPeriodStats: Hashable { let topStats: [MCStat]; let statGroups: [MCStatGroup] }
struct MCZoneLine: Hashable { let all: [Int]; let fh: [Int]; let sh: [Int] }
struct MCAttackZones: Hashable { let home: MCZoneLine?; let away: MCZoneLine? }
/// Soccer gaps #20: a top-rated player of this match, and a club's season top scorer line.
struct MCTopPlayer: Hashable, Identifiable { let id: String; let name: String; let rating: Double?; let pos: String? }
struct MCTopScorer: Hashable { let id: String?; let name: String; let goals: Int; let assists: Int; let apps: Int }
/// Soccer gaps #11: one ready-made stat fact; `home` says which side it belongs to (nil = neutral).
struct MCInsight: Hashable { let text: String; let home: Bool?; let playerId: String? }
/// Soccer gaps #13: one penalty-shootout kick (running shootout score when the feed carries it).
struct MCShootoutKick: Hashable, Identifiable { let id: Int; let player: String?; let isHome: Bool; let scored: Bool; let penHome: Int?; let penAway: Int? }
/// Soccer gaps #7: one official in the full crew (Premier League matches only — the relay never invents one).
struct MCOfficial: Hashable, Identifiable { var id: String { role + name }; let role: String; let name: String }
struct MCMeeting: Hashable, Identifiable { var id: String { (date?.description ?? "") + home + away }; let date: Date?; let home: String; let away: String; let score: String; let league: String? }
/// Soccer gaps #14: one match behind a form letter (opponent, score, date, home or away).
struct MCFormEntry: Hashable { let result: String; let opp: String; let score: String; let date: Date?; let home: Bool }
struct MCReferee: Hashable { let name: String; let country: String?; let matches: Int?; let yellows: Double?; let yellowsAvg: Double?; let yellowsFill: Double?
    let fouls: Double?; let foulsAvg: Double?; let foulsFill: Double?; let reds: Int?; let penalties: Int? }
struct MCInfo: Hashable { let venue: String?; let city: String?; let capacity: Int?; let attendance: Int?; let kickoff: Date?; let referee: MCReferee?
    var country: String? = nil; var surface: String? = nil; var lat: Double? = nil; var lon: Double? = nil
    /// Soccer gaps #22: the round / matchweek (the relay has always sent it; the model never read it).
    var round: String? = nil }
struct MCWeather: Hashable { let temp: Double; let desc: String?; let humidity: Int?; let wind: Double?
    /// Soccer gaps #23: wind direction, precipitation, cloud cover.
    var windDir: String? = nil; var precip: Double? = nil; var cloud: Int? = nil }

struct MatchCenterData: Hashable {
    var potmName: String?; var potmRating: String?
    var momentum: [(Int, Double)]
    var shots: [MCShot]
    var topStats: [MCStat]
    var events: [MCEvent]
    var home: MCSide?; var away: MCSide?
    var h2h: [Int]?
    var statGroups: [MCStatGroup] = []
    var h2hMatches: [MCMeeting] = []
    var form: [[MCFormEntry]] = []     // [home last 5, away last 5]
    var nextMeeting: MCMeeting? = nil
    var info: MCInfo? = nil
    var weather: MCWeather? = nil
    var homeCoach: String? = nil
    var awayCoach: String? = nil
    var homeCoachInfo: MCCoach? = nil
    var awayCoachInfo: MCCoach? = nil
    var homeSquad: MCSquadInfo? = nil
    var awaySquad: MCSquadInfo? = nil
    var playerStats: [String: [MCPlayerStatGroup]] = [:]
    var periodStats: [String: MCPeriodStats] = [:]
    var attackZones: MCAttackZones? = nil
    var insights: [MCInsight] = []
    var topPlayersHome: [MCTopPlayer] = []
    var topPlayersAway: [MCTopPlayer] = []
    var topScorerHome: MCTopScorer? = nil
    var topScorerAway: MCTopScorer? = nil
    var pendingVAR = false
    var shootout: [MCShootoutKick] = []
    var officials: [MCOfficial] = []
    var matchId: String? = nil
    static func == (a: Self, b: Self) -> Bool { a.potmName == b.potmName && a.shots == b.shots && a.topStats == b.topStats && a.events == b.events && a.statGroups == b.statGroups && a.momentum.count == b.momentum.count && a.playerStats == b.playerStats && a.periodStats == b.periodStats && a.attackZones == b.attackZones && a.pendingVAR == b.pendingVAR && a.shootout == b.shootout && a.officials == b.officials
        // b41 (owner: live tabs): lineup ratings / cards / subs and the info card change during play too.
        && a.home == b.home && a.away == b.away && a.topPlayersHome == b.topPlayersHome && a.topPlayersAway == b.topPlayersAway && a.insights == b.insights }
    func hash(into h: inout Hasher) { h.combine(potmName); h.combine(shots.count); h.combine(events.count) }

    func xg(isHome: Bool) -> Double {
        guard let side = isHome ? home : away else { return 0 }
        return shots.filter { $0.teamId == side.id }.reduce(0) { $0 + $1.xg }
    }
}

@MainActor
@Observable
final class MatchCenterStore {
    static let shared = MatchCenterStore()
    /// Build 15 (perf): one observable slice per game (a 15 s reload of one game re-renders only that game's page).
    let data = Slices<MatchCenterData>()      // game id
    @ObservationIgnored private var ids: [String: String] = [:]  // game id -> match id ("" = none)
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]
    /// Games the relay could not match (yet). Pages use this to stop waiting and show the basic version.
    private(set) var missing: Set<String> = []

    /// b41: the next load asks the relay again at once (the final reload when a game ends).
    func forget(_ id: String) { fetchedAt[id] = nil }

    func load(_ g: Game) async {
        guard g.sport == .soccer, let home = g.home, let away = g.away else { return }
        let maxAge: TimeInterval = g.isLive ? 8 : 600   // b41: live ~10 s (relay live cache 8 s)
        if let at = fetchedAt[g.id], Date().timeIntervalSince(at) < maxAge { return }
        fetchedAt[g.id] = Date()
        // Relay-served leagues ("soccer/fm.<id>") already use the match-centre id as their event id.
        if ids[g.id] == nil, ESPNClient.isRelayLeague(g.leagueKey) { ids[g.id] = g.eventId }
        if ids[g.id] == nil {
            // Match dates are UTC on the other side.
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            let day = ESPNDate.dayKey(g.date, calendar: cal)
            // Kick-off lets the relay pick the right match across neighbouring days and renamed clubs.
            let ko = ISO8601DateFormatter().string(from: g.date)
            let j = await RelayClient.shared.get("mc/find", ["date": day, "home": home.name, "away": away.name, "kickoff": ko])
            // Not found (or relay busy) is not remembered for ever: the next load after maxAge asks again.
            if let mid = j?["matchId"].string { ids[g.id] = mid } else { if !missing.contains(g.id) { missing.insert(g.id) }; return }
        }
        guard let mid = ids[g.id], !mid.isEmpty else { return }
        guard let j = await RelayClient.shared.get("mc/match", ["id": mid, "live": g.isLive ? "1" : "0"]) else {
            if data[g.id] == nil, !missing.contains(g.id) { missing.insert(g.id) }
            return
        }
        if missing.contains(g.id) { missing.remove(g.id) }
        // Build 15: parsed off the main thread.
        var parsed = await Task.detached(priority: .userInitiated) { MatchCenterStore.parse(j) }.value
        parsed.matchId = mid
        if data[g.id] != parsed { data[g.id] = parsed }   // unchanged data never re-renders the page
    }

    nonisolated static func coach(_ c: J) -> MCCoach? {
        guard let n = c["name"].string else { return nil }
        return MCCoach(id: c["id"].string, name: n, age: c["age"].int, country: c["country"].string, flag: c["flag"].string)
    }
    nonisolated static func squad(_ c: J) -> MCSquadInfo? {
        guard c.exists, c["avgAge"].double != nil || c["value"].double != nil else { return nil }
        return MCSquadInfo(avgAge: c["avgAge"].double, value: c["value"].double)
    }

    nonisolated static func parse(_ j: J) -> MatchCenterData {
        func side(_ s: J) -> MCSide? {
            guard s.exists else { return nil }
            func pl(_ p: J) -> MCPlayer {
                let subs = p["subs"].array
                return MCPlayer(id: p["id"].string ?? ("n|" + (p["name"].string ?? "") + "|" + (p["number"].string ?? "")), name: p["name"].string ?? "", number: p["number"].string ?? "",
                                rating: p["rating"].double, x: p["x"].double, y: p["y"].double,
                                events: p["events"].array.compactMap(\.string),
                                subIn: subs.first { $0["type"].string == "subIn" }?["time"].int,
                                subOut: subs.first { $0["type"].string == "subOut" }?["time"].int,
                                age: p["age"].int, flag: p["flag"].string, country: p["country"].string,
                                value: p["value"].double.flatMap { $0 > 0 ? $0 : nil }, pos: p["pos"].string, captain: p["captain"].bool ?? false,
                                dist: p["dist"].double, speed: p["speed"].double, fantasy: p["fantasy"].double,
                                rankDist: p["rankDist"].int, rankDistOf: p["rankDistOf"].int, rankSpeed: p["rankSpeed"].int, rankSpeedOf: p["rankSpeedOf"].int)
            }
            return MCSide(id: s["id"].string ?? "", name: s["name"].string ?? "", formation: s["formation"].string, lineupType: s["lineupType"].string,
                          starters: s["starters"].array.map(pl), subs: s["subs"].array.map(pl),
                          unavailable: s["unavailable"].array.map { u in
                              MCUnavailable(id: u["id"].string ?? ("u|" + (u["name"].string ?? "")), name: u["name"].string ?? "", number: u["number"].string,
                                            type: u["type"].string ?? "injury", expectedReturn: u["expectedReturn"].string, flag: u["flag"].string)
                          })
        }
        let statGroups: [MCStatGroup] = j["statGroups"].array.map { (g: J) -> MCStatGroup in
            let rows: [MCStat] = g["rows"].array.map { (r: J) -> MCStat in
                MCStat(key: r["key"].string ?? "", title: r["title"].string ?? "", home: r["home"].string ?? "", away: r["away"].string ?? "")
            }
            return MCStatGroup(key: g["key"].string ?? "", title: g["title"].string ?? "", rows: rows)
        }
        let meetings: [MCMeeting] = j["h2hMatches"].array.map { (m: J) -> MCMeeting in
            let d: Date? = m["utc"].string.flatMap { MCDate.parse($0) }
            return MCMeeting(date: d, home: m["home"].string ?? "", away: m["away"].string ?? "", score: m["score"].string ?? "", league: m["league"].string)
        }
        let form: [[MCFormEntry]] = j["form"].array.map { (f: J) -> [MCFormEntry] in
            f.array.map { (e: J) -> MCFormEntry in
                MCFormEntry(result: e["r"].string ?? "", opp: e["opp"].string ?? "", score: e["score"].string ?? "",
                            date: e["date"].string.flatMap { MCDate.parse($0) }, home: e["home"].bool ?? false)
            }
        }
        let nextMeeting: MCMeeting? = j["nextMeeting"].exists ? MCMeeting(date: j["nextMeeting"]["utc"].string.flatMap { MCDate.parse($0) },
                                                                          home: j["nextMeeting"]["home"].string ?? "", away: j["nextMeeting"]["away"].string ?? "",
                                                                          score: "", league: j["nextMeeting"]["league"].string) : nil
        func period(_ p: J) -> MCPeriodStats {
            MCPeriodStats(topStats: p["topStats"].array.map { MCStat(key: $0["key"].string ?? "", title: $0["title"].string ?? "", home: $0["home"].string ?? "", away: $0["away"].string ?? "") },
                          statGroups: p["statGroups"].array.map { (g: J) -> MCStatGroup in
                              MCStatGroup(key: g["key"].string ?? "", title: g["title"].string ?? "", rows: g["rows"].array.map { (r: J) -> MCStat in
                                  MCStat(key: r["key"].string ?? "", title: r["title"].string ?? "", home: r["home"].string ?? "", away: r["away"].string ?? "")
                              })
                          })
        }
        var periodStats: [String: MCPeriodStats] = [:]
        if j["periods"]["fh"].exists { periodStats["fh"] = period(j["periods"]["fh"]) }
        if j["periods"]["sh"].exists { periodStats["sh"] = period(j["periods"]["sh"]) }
        func zoneLine(_ z: J) -> MCZoneLine? {
            guard z.exists else { return nil }
            return MCZoneLine(all: z["all"].array.compactMap(\.int), fh: z["fh"].array.compactMap(\.int), sh: z["sh"].array.compactMap(\.int))
        }
        let attackZones: MCAttackZones? = j["zones"].exists ? MCAttackZones(home: zoneLine(j["zones"]["home"]), away: zoneLine(j["zones"]["away"])) : nil
        func topPlayers(_ a: J) -> [MCTopPlayer] {
            a.array.compactMap { (p: J) -> MCTopPlayer? in
                guard let id = p["id"].string, let n = p["name"].string, !n.isEmpty else { return nil }
                return MCTopPlayer(id: id, name: n, rating: p["rating"].double, pos: p["pos"].string)
            }
        }
        func topScorer(_ p: J) -> MCTopScorer? {
            guard p.exists, let n = p["name"].string, !n.isEmpty else { return nil }
            return MCTopScorer(id: p["id"].string, name: n, goals: p["goals"].int ?? 0, assists: p["assists"].int ?? 0, apps: p["apps"].int ?? 0)
        }
        let playerStats: [String: [MCPlayerStatGroup]] = j["playerStats"].dict.mapValues { (p: J) -> [MCPlayerStatGroup] in
            p.array.map { (g: J) -> MCPlayerStatGroup in
                MCPlayerStatGroup(key: g["key"].string ?? "", title: g["title"].string ?? "", rows: g["rows"].array.map { (r: J) -> MCPlayerStat in
                    MCPlayerStat(key: r["key"].string ?? "", label: r["label"].string ?? "", value: r["value"].string ?? "")
                })
            }
        }
        let ri = j["info"]["referee"]
        var referee: MCReferee? = nil
        if let n = ri["name"].string {
            referee = MCReferee(name: n, country: ri["country"].string, matches: ri["matches"].int, yellows: ri["yellows"].double,
                                yellowsAvg: ri["yellowsAvg"].double, yellowsFill: ri["yellowsFill"].double, fouls: ri["fouls"].double,
                                foulsAvg: ri["foulsAvg"].double, foulsFill: ri["foulsFill"].double, reds: ri["reds"].int, penalties: ri["penalties"].int)
        }
        let ji = j["info"]
        var info: MCInfo? = nil
        if ji.exists {
            let ko: Date? = ji["kickoff"].string.flatMap { MCDate.parse($0) }
            info = MCInfo(venue: ji["venue"].string, city: ji["city"].string, capacity: ji["capacity"].int, attendance: ji["attendance"].int, kickoff: ko, referee: referee,
                          country: ji["country"].string, surface: ji["surface"].string, lat: ji["lat"].double, lon: ji["lon"].double, round: ji["round"].string)
        }
        var weather: MCWeather? = nil
        if let t = j["weather"]["temp"].double {
            weather = MCWeather(temp: t, desc: j["weather"]["desc"].string, humidity: j["weather"]["humidity"].int, wind: j["weather"]["wind"].double,
                                windDir: j["weather"]["windDir"].string, precip: j["weather"]["precip"].double, cloud: j["weather"]["cloud"].int)
        }
        let events: [MCEvent] = j["events"].array.enumerated().map { (pair: (offset: Int, element: J)) -> MCEvent in
            let i = pair.offset, e = pair.element
            let added: Int? = e["added"].int.flatMap { $0 > 0 ? $0 : nil }
            return MCEvent(id: "\(i)-\(e["type"].string ?? "")-\(e["time"].int ?? 0)", type: e["type"].string ?? "", minute: e["time"].int ?? 0,
                           isHome: e["isHome"].bool ?? false, player: e["player"].string,
                           card: e["card"].string, assist: MatchCenterParse.cleanAssist(e["assist"].string), homeScore: e["homeScore"].int, awayScore: e["awayScore"].int,
                           added: added, subIn: e["subIn"].string, subOut: e["subOut"].string, varText: e["var"].string,
                           half: e["half"].string, injured: e["injured"].bool ?? false, ownGoal: e["ownGoal"].bool ?? false, penalty: e["penalty"].bool ?? false,
                           addedMinutes: e["addedMin"].int, cardReason: e["cardReason"].string, subReason: e["subReason"].string, goalDesc: e["goalDesc"].string,
                           playerId: e["playerId"].string, subInId: e["subInId"].string, subOutId: e["subOutId"].string, addedStr: e["addedStr"].string)
        }
        return MatchCenterData(
            potmName: j["potm"]["name"].string, potmRating: j["potm"]["rating"].string,
            momentum: j["momentum"].array.compactMap { p in p[0].int.flatMap { m in p[1].double.map { (m, $0) } } },
            shots: j["shots"].array.compactMap { s in
                guard let x = s["x"].double, let y = s["y"].double else { return nil }
                return MCShot(teamId: s["teamId"].string ?? "", player: s["player"].string ?? "", x: x, y: y, minute: s["min"].int ?? 0,
                              xg: s["xg"].double ?? 0, type: s["type"].string ?? "", onTarget: s["onTarget"].bool ?? false,
                              added: s["added"].int, situation: s["situation"].string, shotType: s["shotType"].string,
                              goalY: s["gy"].double, goalZ: s["gz"].double, ownGoal: s["own"].bool ?? false, playerId: s["playerId"].string,
                              xgot: s["xgot"].double, blocked: s["blocked"].bool ?? false, blockX: s["bx"].double, blockY: s["by"].double,
                              savedOffLine: s["offLine"].bool ?? false, keeperId: s["keeperId"].string, period: s["period"].string)
            },
            topStats: j["topStats"].array.map { MCStat(key: $0["key"].string ?? "", title: $0["title"].string ?? "", home: $0["home"].string ?? "", away: $0["away"].string ?? "") },
            events: events,
            home: side(j["home"]), away: side(j["away"]), h2h: j["h2h"].array.compactMap(\.int),
            statGroups: statGroups, h2hMatches: meetings, form: form, nextMeeting: nextMeeting, info: info, weather: weather,
            homeCoach: j["coaches"]["home"].string, awayCoach: j["coaches"]["away"].string,
            homeCoachInfo: coach(j["coachInfo"]["home"]), awayCoachInfo: coach(j["coachInfo"]["away"]),
            homeSquad: squad(j["squadInfo"]["home"]), awaySquad: squad(j["squadInfo"]["away"]),
            playerStats: playerStats, periodStats: periodStats, attackZones: attackZones,
            insights: j["insights"].array.compactMap { (x: J) -> MCInsight? in
                guard let t = x["text"].string, !t.isEmpty else { return nil }
                return MCInsight(text: t, home: x["home"].bool, playerId: x["playerId"].string)
            },
            topPlayersHome: topPlayers(j["topPlayers"]["home"]), topPlayersAway: topPlayers(j["topPlayers"]["away"]),
            topScorerHome: topScorer(j["topScorers"]["home"]), topScorerAway: topScorer(j["topScorers"]["away"]),
            pendingVAR: j["pendingVAR"].bool ?? false,
            shootout: j["shootout"].array.enumerated().map { (pair: (offset: Int, element: J)) -> MCShootoutKick in
                let e = pair.element
                return MCShootoutKick(id: pair.offset, player: e["player"].string, isHome: e["isHome"].bool ?? false,
                                      scored: e["scored"].bool ?? false, penHome: e["penScore"][0].int, penAway: e["penScore"][1].int)
            },
            officials: j["officials"].array.compactMap { (o: J) -> MCOfficial? in
                guard let n = o["name"].string, !n.isEmpty else { return nil }
                return MCOfficial(role: o["role"].string ?? "", name: n)
            })
    }
}

enum MCDate {
    nonisolated(unsafe) private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    nonisolated(unsafe) private static let isoPlain = ISO8601DateFormatter()
    static func parse(_ s: String) -> Date? { iso.date(from: s) ?? isoPlain.date(from: s) }
}

enum MatchCenterParse {
    /// The feed sends "assist by Isco" (sometimes "Assist by"/"assisted by"); the UI adds its own localized label.
    static func cleanAssist(_ raw: String?) -> String? {
        guard var t = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        for p in ["assisted by ", "assist by ", "assist: ", "assist "] where t.lowercased().hasPrefix(p) {
            t = String(t.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        return t.isEmpty ? nil : t
    }
}
