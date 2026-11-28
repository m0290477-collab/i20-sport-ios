import Foundation

/// Advanced soccer match data (ratings, xG, shot map, momentum, unavailable players, event list)
/// fetched through our relay (cached + rate-limited centrally). The game page falls back to the
/// basic data when this is unavailable. Never labelled with a provider name in the UI.
struct MCPlayer: Hashable, Identifiable { let id: String; let name: String; let number: String; let rating: Double?; let x: Double?; let y: Double?; let events: [String]; let subIn: Int?; let subOut: Int? }
struct MCUnavailable: Hashable, Identifiable { let id: String; let name: String; let number: String?; let type: String; let expectedReturn: String? }
struct MCSide: Hashable { let id: String; let name: String; let formation: String?; let lineupType: String?; let starters: [MCPlayer]; let subs: [MCPlayer]; let unavailable: [MCUnavailable] }
struct MCShot: Hashable, Identifiable { let id = UUID(); let teamId: String; let player: String; let x: Double; let y: Double; let minute: Int; let xg: Double; let type: String; let onTarget: Bool }
struct MCStat: Hashable, Identifiable { var id: String { key }; let key: String; let title: String; let home: String; let away: String }
struct MCEvent: Hashable, Identifiable { let id = UUID(); let type: String; let minute: Int; let isHome: Bool; let player: String?; let card: String?; let assist: String?; let homeScore: Int?; let awayScore: Int? }

struct MatchCenterData: Hashable {
    var potmName: String?; var potmRating: String?
    var momentum: [(Int, Double)]
    var shots: [MCShot]
    var topStats: [MCStat]
    var events: [MCEvent]
    var home: MCSide?; var away: MCSide?
    var h2h: [Int]?
    static func == (a: Self, b: Self) -> Bool { a.potmName == b.potmName && a.shots == b.shots && a.topStats == b.topStats && a.events == b.events }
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
    private(set) var data: [String: MatchCenterData] = [:]      // game id
    @ObservationIgnored private var ids: [String: String] = [:]  // game id -> match id ("" = none)
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]

    func load(_ g: Game) async {
        guard g.sport == .soccer, let home = g.home, let away = g.away else { return }
        let maxAge: TimeInterval = g.isLive ? 15 : 600
        if let at = fetchedAt[g.id], Date().timeIntervalSince(at) < maxAge { return }
        fetchedAt[g.id] = Date()
        if ids[g.id] == nil {
            // Match dates are UTC on the other side.
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            let day = ESPNDate.dayKey(g.date, calendar: cal)
            let j = await RelayClient.shared.get("mc/find", ["date": day, "home": home.name, "away": away.name])
            ids[g.id] = j?["matchId"].string ?? ""
        }
        guard let mid = ids[g.id], !mid.isEmpty,
              let j = await RelayClient.shared.get("mc/match", ["id": mid, "live": g.isLive ? "1" : "0"]) else { return }
        data[g.id] = Self.parse(j)
    }

    static func parse(_ j: J) -> MatchCenterData {
        func side(_ s: J) -> MCSide? {
            guard s.exists else { return nil }
            func pl(_ p: J) -> MCPlayer {
                let subs = p["subs"].array
                return MCPlayer(id: p["id"].string ?? UUID().uuidString, name: p["name"].string ?? "", number: p["number"].string ?? "",
                                rating: p["rating"].double, x: p["x"].double, y: p["y"].double,
                                events: p["events"].array.compactMap(\.string),
                                subIn: subs.first { $0["type"].string == "subIn" }?["time"].int,
                                subOut: subs.first { $0["type"].string == "subOut" }?["time"].int)
            }
            return MCSide(id: s["id"].string ?? "", name: s["name"].string ?? "", formation: s["formation"].string, lineupType: s["lineupType"].string,
                          starters: s["starters"].array.map(pl), subs: s["subs"].array.map(pl),
                          unavailable: s["unavailable"].array.map { u in
                              MCUnavailable(id: u["id"].string ?? UUID().uuidString, name: u["name"].string ?? "", number: u["number"].string,
                                            type: u["type"].string ?? "injury", expectedReturn: u["expectedReturn"].string)
                          })
        }
        return MatchCenterData(
            potmName: j["potm"]["name"].string, potmRating: j["potm"]["rating"].string,
            momentum: j["momentum"].array.compactMap { p in p[0].int.flatMap { m in p[1].double.map { (m, $0) } } },
            shots: j["shots"].array.compactMap { s in
                guard let x = s["x"].double, let y = s["y"].double else { return nil }
                return MCShot(teamId: s["teamId"].string ?? "", player: s["player"].string ?? "", x: x, y: y, minute: s["min"].int ?? 0,
                              xg: s["xg"].double ?? 0, type: s["type"].string ?? "", onTarget: s["onTarget"].bool ?? false)
            },
            topStats: j["topStats"].array.map { MCStat(key: $0["key"].string ?? "", title: $0["title"].string ?? "", home: $0["home"].string ?? "", away: $0["away"].string ?? "") },
            events: j["events"].array.map { e in
                MCEvent(type: e["type"].string ?? "", minute: e["time"].int ?? 0, isHome: e["isHome"].bool ?? false, player: e["player"].string,
                        card: e["card"].string, assist: e["assist"].string, homeScore: e["homeScore"].int, awayScore: e["awayScore"].int)
            },
            home: side(j["home"]), away: side(j["away"]), h2h: j["h2h"].array.compactMap(\.int))
    }
}
