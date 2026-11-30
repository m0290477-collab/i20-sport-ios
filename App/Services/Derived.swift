import Foundation
import Observation

// MARK: - Build 15 (owner: "everything heavy on my server")
//
// The derived numbers the phone used to work out itself — live table, what's at stake, streak facts, who's hot,
// face crop boxes — come ready from the relay (server/b15derive.js). The call sites stay the same: each one asks
// here first and only when the relay has no answer (yet, or at all) does the phone's own code run, as a silent
// fallback. Answers are per-key observable slices, so a landing answer redraws only the view that asked for it.

@MainActor
@Observable
final class Derived {
    static let shared = Derived()
    static let base = "https://srv.irqus.com/i20/"
    /// `-norelayfast YES` (perf A/B) works everything out on the phone, as before build 15.
    nonisolated static var enabled: Bool { Upstream.enabled }

    struct LiveTables: Decodable { let sig: String; let live: Bool; let tables: [StandingsTable] }
    struct Fact: Decodable { let id: String; let n: Int?; let gf: Int?; let ga: Int? }
    private struct FactsAnswer: Decodable { let facts: [Fact] }
    private struct StakeOut: Decodable { let result: String; let rank: Int; let zone: String?; let zoneHex: String?; let zoneChanged: Bool }
    private struct StakeAnswer: Decodable { let teamId: String; let rank: Int; let zone: String?; let outcomes: [StakeOut] }
    private struct StakesAnswer: Decodable { let teams: [String: StakeAnswer?] }

    let liveSlices = Slices<LiveTables>()
    let stakeSlices = Slices<[String: Stakes]>()
    let factSlices = Slices<[StreakFact]>()
    @ObservationIgnored private var asked: [String: Date] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []

    /// One request per key at a time, and not again within `every` seconds.
    private func ask(_ key: String, every: TimeInterval, _ work: @escaping @MainActor () async -> Void) {
        guard Self.enabled, !inFlight.contains(key), Date().timeIntervalSince(asked[key] ?? .distantPast) > every else { return }
        inFlight.insert(key); asked[key] = Date()
        Task { @MainActor in await work(); self.inFlight.remove(key) }
    }

    nonisolated static func fetch<T: Decodable>(_ path: String, _ type: T.Type, timeout: TimeInterval = 6) async -> T? {
        guard let url = URL(string: base + path) else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let t0 = PerfHooks.now()
        let res = try? await URLSession.shared.data(for: req)
        PerfHooks.net(url, via: "relay", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
        guard let (d, r) = res, (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return await Task.detached(priority: .userInitiated) { PerfHooks.span("json.codable") { try? JSONDecoder().decode(T.self, from: d) } }.value
    }

    private static func q(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? s }

    // MARK: Live table

    /// "eventId:home-away" of every live game, sorted: the relay's live table is used only when it was built
    /// from exactly the scores on screen.
    static func sig(_ live: [Game]) -> String {
        live.map { "\($0.eventId):\($0.home?.score ?? "")-\($0.away?.score ?? "")" }.sorted().joined(separator: ",")
    }

    func liveTable(_ t: StandingsTable, live games: [Game], leagueKey: String) -> StandingsTable? {
        let s = Self.sig(games)
        if let lt = liveSlices[leagueKey], lt.live, lt.sig == s, let hit = lt.tables.first(where: { $0.id == t.id }) { return hit }
        ask("lt|" + leagueKey + "|" + s, every: 3) {
            guard let a = await Self.fetch("x/table?league=" + Self.q(leagueKey), LiveTables.self) else { return }
            if a.live { self.liveSlices[leagueKey] = a }
        }
        return nil
    }

    // MARK: What's at stake

    /// `.some(answer)` once the relay answered for this game (answer nil = nothing at stake to show).
    func stakes(_ g: Game, teamId: String) -> Stakes?? {
        guard let h = g.home?.id, let a = g.away?.id else { return nil }
        let k = g.leagueKey + "|" + h + "|" + a
        if let m = stakeSlices[k] { return .some(m[teamId]) }
        ask("st|" + k, every: 60) {
            guard let ans = await Self.fetch("x/stakes?league=\(Self.q(g.leagueKey))&h=\(h)&a=\(a)", StakesAnswer.self) else { return }
            var m: [String: Stakes] = [:]
            for (id, s) in ans.teams {
                guard let s else { continue }
                m[id] = Stakes(teamId: s.teamId, rank: s.rank, zone: s.zone, outcomes: s.outcomes.compactMap { o in
                    B14Result(rawValue: o.result).map { StakeOutcome(result: $0, rank: o.rank, zone: o.zone, zoneHex: o.zoneHex, zoneChanged: o.zoneChanged) }
                })
            }
            self.stakeSlices[k] = m
        }
        return nil
    }

    // MARK: Streak facts

    func facts(_ leagueKey: String, teamId: String) -> [StreakFact]? {
        let k = leagueKey + "#" + teamId
        let have = factSlices[k]
        ask("f|" + k, every: have == nil ? 30 : 600) {
            guard let a = await Self.fetch("x/facts?league=\(Self.q(leagueKey))&team=\(Self.q(teamId))", FactsAnswer.self) else { return }
            let list = a.facts.compactMap(Self.fact)
            if self.factSlices[k] != list { self.factSlices[k] = list }
        }
        return have
    }

    /// The relay sends codes and numbers; the words are the phone's (English / Arabic).
    static func fact(_ f: Fact) -> StreakFact? {
        let n = f.n ?? 0
        switch f.id {
        case "w": return StreakFact(id: "w", text: L.f("Won %d in a row", n), tone: .good, symbol: "flame.fill")
        case "u", "u2": return StreakFact(id: f.id, text: L.f("Unbeaten in %d", n), tone: .good, symbol: "shield.fill")
        case "l": return StreakFact(id: "l", text: L.f("Lost %d in a row", n), tone: .bad, symbol: "arrow.down.right")
        case "nw": return StreakFact(id: "nw", text: L.f("Winless in %d", n), tone: .bad, symbol: "arrow.down.right")
        case "cs": return StreakFact(id: "cs", text: L.f("%d clean sheets in a row", n), tone: .good, symbol: "lock.shield.fill")
        case "sc": return StreakFact(id: "sc", text: L.f("Scored in %d straight", n), tone: .good, symbol: "soccerball")
        case "bl": return StreakFact(id: "bl", text: L.f("No goal in %d", n), tone: .bad, symbol: "xmark.circle")
        case "big":
            guard let gf = f.gf, let ga = f.ga else { return nil }
            return StreakFact(id: "big", text: L.f("Biggest win this season (%@)", "\u{2066}\(gf)–\(ga)\u{2069}"), tone: .good, symbol: "star.fill")
        case "hw": return StreakFact(id: "hw", text: L.f("Won %d straight at home", n), tone: .good, symbol: "house.fill")
        case "hu": return StreakFact(id: "hu", text: L.f("Unbeaten at home in %d", n), tone: .good, symbol: "house.fill")
        case "aw": return StreakFact(id: "aw", text: L.f("Won %d straight away", n), tone: .good, symbol: "airplane")
        default: return nil
        }
    }

    // MARK: Who's hot

    private struct HotAnswer: Decodable {
        struct P: Decodable {
            let name: String; let athleteId: String?; let leagueKey: String; let teamId: String; let teamName: String; let teamFull: String?
            let teamLogo: URL?; let headshot: URL?; let kind: String; let total: Double; let games: Int; let values: [Int]; let detail: String?; let score: Double
        }
        let players: [P]
    }

    nonisolated static func hot(_ leagues: [String]) async -> [HotPlayer]? {
        guard enabled, !leagues.isEmpty else { return nil }
        guard let a = await fetch("x/hot?leagues=" + q(leagues.joined(separator: ",")), HotAnswer.self, timeout: 12) else { return nil }
        return a.players.map { p in
            HotPlayer(name: p.name, athleteId: p.athleteId, leagueKey: p.leagueKey, teamId: p.teamId,
                      teamName: p.teamFull.flatMap { TeamNames.arabic($0, alt: p.teamName) } ?? p.teamName,
                      teamLogo: p.teamLogo, headshot: p.headshot, kind: p.kind, total: p.total, games: p.games, values: p.values,
                      detail: p.detail, score: p.score)
        }
    }
}

// MARK: - Face crop boxes from the relay

/// Head-and-shoulders crop boxes worked out on the server (normalised to the picture), asked for in small batches.
/// `.some(nil)` = the server found no face (plain top-centre crop); nil = no answer (the phone's Vision runs).
actor FaceBoxes {
    static let shared = FaceBoxes()
    private var known: [String: [Double]?] = [:]
    private var waiting: [String: [CheckedContinuation<[Double]??, Never>]] = [:]
    private var batch: [String] = []
    private var scheduled = false

    func box(_ url: URL) async -> [Double]?? {
        guard Derived.enabled else { return nil }
        let u = url.absoluteString
        if let k = known[u] { return .some(k) }
        return await withCheckedContinuation { c in
            waiting[u, default: []].append(c)
            if !batch.contains(u) { batch.append(u) }
            if !scheduled {
                scheduled = true
                Task { try? await Task.sleep(for: .milliseconds(40)); await self.flush() }
            }
        }
    }

    private func flush() async {
        let list = Array(batch.prefix(30))
        batch.removeFirst(list.count)
        scheduled = false
        if !batch.isEmpty { scheduled = true; Task { await self.flush() } }
        struct A: Decodable { let boxes: [String: [Double]?]; let pending: [String]? }
        let q = list.map { "u=" + ($0.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? $0) }.joined(separator: "&")
        let a = await Derived.fetch("x/faces?wait=0&" + q, A.self, timeout: 4)
        // Build 17 (device: /x/faces took ~1.6 s): the relay never waits now. A picture it has not framed yet comes
        // back as `pending` (it works on it behind); the photo is already on screen with the plain crop, and the box
        // is asked for once more a little later. Pending is not "no answer", so the phone never runs Vision for it.
        var retry: [String] = []
        for u in list {
            var r: [Double]?? = nil
            if let ans = a, let v = ans.boxes[u] { r = .some(v) }
            else if let ans = a, ans.pending?.contains(u) == true, (tries[u] ?? 0) < 2 { retry.append(u); tries[u, default: 0] += 1; continue }
            else if a != nil { r = .some(nil) }   // answered without a box after retries: plain crop
            if let r { known[u] = r }
            for c in waiting.removeValue(forKey: u) ?? [] { c.resume(returning: r) }
        }
        if !retry.isEmpty {
            let again = retry
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                await self.requeue(again)
            }
        }
        if known.count > 4000 { known.removeAll() }
    }
    private var tries: [String: Int] = [:]
    private func requeue(_ us: [String]) {
        for u in us where !batch.contains(u) { batch.append(u) }
        if !scheduled { scheduled = true; Task { await self.flush() } }
    }
}
