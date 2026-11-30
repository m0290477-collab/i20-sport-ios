import Foundation
import SwiftUI

// MARK: - Build 14 insights (owner approved 2026-11-29 "حلو سويها كلها")
//
// Streak facts, what's at stake, who's hot this week and the monthly team recap. Everything is worked out on the
// phone from the free data the app already reads (scoreboards, standings, team schedules, head-to-head). Network
// parsing runs off the main thread; results are cached so a screen never computes the same thing twice.

enum B14Result: String, Codable, Hashable, Sendable { case w, d, l }

enum B14 {
    /// One team's result in a finished two-team game (nil when unknown).
    static func result(_ g: Game, teamId: String) -> B14Result? {
        guard g.state == .post, g.competitors.count == 2,
              let me = g.competitors.first(where: { $0.id == teamId }),
              let opp = g.competitors.first(where: { $0.id != teamId }) else { return nil }
        if me.isWinner == true { return .w }
        if opp.isWinner == true { return .l }
        guard let a = Int(me.score ?? ""), let b = Int(opp.score ?? "") else { return nil }
        return a > b ? .w : (a < b ? .l : .d)
    }

    static func score(_ g: Game, teamId: String) -> (gf: Int, ga: Int)? {
        guard let me = g.competitors.first(where: { $0.id == teamId }),
              let opp = g.competitors.first(where: { $0.id != teamId }),
              let a = Int(me.score ?? ""), let b = Int(opp.score ?? "") else { return nil }
        return (a, b)
    }

    static func opponent(_ g: Game, teamId: String) -> Competitor? { g.competitors.first { $0.id != teamId } }

    /// Sports where a game can end level (unbeaten / winless runs mean something).
    static func hasDraws(_ s: Sport) -> Bool { s == .soccer || s == .rugby || s == .rugbyLeague || s == .aussieRules }

    static func monthKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: d)
        return String(format: "%04d%02d", c.year ?? 2026, c.month ?? 1)
    }
}

// MARK: - Streak facts

struct StreakFact: Identifiable, Hashable {
    enum Tone: Hashable { case good, bad, neutral }
    let id: String
    let text: String
    let tone: Tone
    let symbol: String
}

enum StreakFacts {
    /// Up to `max` facts for a team, best first, from its finished games (newest first). Only runs that are
    /// notable make it (3 wins, 4 unbeaten, …), so a quiet run shows nothing rather than filler.
    @MainActor static func facts(teamId: String, schedule: [Game], sport: Sport, max: Int = 4) -> [StreakFact] {
        // Build 15: the relay's facts for this team; the reckoning below is the fallback.
        if let league = schedule.first?.leagueKey, !ESPNClient.isRelayLeague(league), let f = Derived.shared.facts(league, teamId: teamId) { return Array(f.prefix(max)) }
        let done = schedule.filter { $0.state == .post && B14.result($0, teamId: teamId) != nil }.sorted { $0.date > $1.date }
        guard done.count >= 3 else { return [] }
        let rs = done.compactMap { B14.result($0, teamId: teamId) }
        func run(_ list: [B14Result], _ p: (B14Result) -> Bool) -> Int { list.prefix { p($0) }.count }
        var out: [StreakFact] = []
        let draws = B14.hasDraws(sport)

        let wins = run(rs) { $0 == .w }
        let unbeaten = run(rs) { $0 != .l }
        let losses = run(rs) { $0 == .l }
        let winless = run(rs) { $0 != .w }
        if wins >= 3 {
            out.append(StreakFact(id: "w", text: L.f("Won %d in a row", wins), tone: .good, symbol: "flame.fill"))
        } else if draws, unbeaten >= 4 {
            out.append(StreakFact(id: "u", text: L.f("Unbeaten in %d", unbeaten), tone: .good, symbol: "shield.fill"))
        }
        if losses >= 3 {
            out.append(StreakFact(id: "l", text: L.f("Lost %d in a row", losses), tone: .bad, symbol: "arrow.down.right"))
        } else if draws, winless >= 4 {
            out.append(StreakFact(id: "nw", text: L.f("Winless in %d", winless), tone: .bad, symbol: "arrow.down.right"))
        }
        if wins < 3, draws, unbeaten >= 4, out.first?.id != "u" {
            out.append(StreakFact(id: "u2", text: L.f("Unbeaten in %d", unbeaten), tone: .good, symbol: "shield.fill"))
        }

        let scores = done.compactMap { B14.score($0, teamId: teamId) }
        if scores.count == done.count {
            if sport == .soccer {
                let scored = scores.prefix { $0.gf > 0 }.count
                let clean = scores.prefix { $0.ga == 0 }.count
                let blank = scores.prefix { $0.gf == 0 }.count
                if clean >= 2 { out.append(StreakFact(id: "cs", text: L.f("%d clean sheets in a row", clean), tone: .good, symbol: "lock.shield.fill")) }
                if scored >= 5 { out.append(StreakFact(id: "sc", text: L.f("Scored in %d straight", scored), tone: .good, symbol: "soccerball")) }
                if blank >= 3 { out.append(StreakFact(id: "bl", text: L.f("No goal in %d", blank), tone: .bad, symbol: "xmark.circle")) }
            }
            // Biggest win of the season, when it was the last game.
            if let last = scores.first, rs.first == .w {
                let margin = last.gf - last.ga
                let best = scores.map { $0.gf - $0.ga }.max() ?? 0
                let threshold = sport == .soccer || sport == .hockey ? 3 : (sport == .basketball ? 25 : 21)
                if margin >= threshold, margin >= best, done.count >= 5 {
                    out.append(StreakFact(id: "big", text: L.f("Biggest win this season (%@)", "\u{2066}\(last.gf)–\(last.ga)\u{2069}"), tone: .good, symbol: "star.fill"))
                }
            }
        }

        // Home / away runs.
        let home = done.filter { $0.competitors.first(where: { $0.id == teamId })?.homeAway == "home" }.compactMap { B14.result($0, teamId: teamId) }
        let away = done.filter { $0.competitors.first(where: { $0.id == teamId })?.homeAway == "away" }.compactMap { B14.result($0, teamId: teamId) }
        let homeWins = run(home) { $0 == .w }, homeUnbeaten = run(home) { $0 != .l }, awayWins = run(away) { $0 == .w }
        if homeWins >= 4 {
            out.append(StreakFact(id: "hw", text: L.f("Won %d straight at home", homeWins), tone: .good, symbol: "house.fill"))
        } else if draws, homeUnbeaten >= 5 {
            out.append(StreakFact(id: "hu", text: L.f("Unbeaten at home in %d", homeUnbeaten), tone: .good, symbol: "house.fill"))
        }
        if awayWins >= 3 { out.append(StreakFact(id: "aw", text: L.f("Won %d straight away", awayWins), tone: .good, symbol: "airplane")) }
        return Array(out.prefix(max))
    }

    /// "First win vs Arsenal since 2019" / "First win at Anfield since 2014" / "First win vs X in 6 meetings", for a
    /// finished game the team won, from the earlier meetings on the game page.
    @MainActor static func firstWin(teamId: String, game: Game, meetings: [Game], mc: [MCMeeting]) -> StreakFact? {
        guard B14.result(game, teamId: teamId) == .w, let opp = B14.opponent(game, teamId: teamId),
              let me = game.competitors.first(where: { $0.id == teamId }) else { return nil }
        let year = Calendar.current.component(.year, from: game.date)
        let cutoff = game.date.addingTimeInterval(-6 * 3600)
        // 1) The feed's earlier meetings (same team ids).
        let prior = meetings.filter { $0.date < cutoff && $0.state == .post && $0.competitors.contains { $0.id == opp.id } }
            .sorted { $0.date > $1.date }
        // At the same ground, when the team was away.
        if me.homeAway == "away", let v = game.venue, !v.isEmpty {
            let there = prior.filter { $0.venue == v }
            if there.count >= 2 {
                if let lastWin = there.first(where: { B14.result($0, teamId: teamId) == .w }) {
                    let y = Calendar.current.component(.year, from: lastWin.date)
                    if y <= year - 3 { return StreakFact(id: "fwv", text: L.f("First win at %@ since %d", v, y), tone: .good, symbol: "trophy.fill") }
                } else if there.count >= 3 {
                    return StreakFact(id: "fwv", text: L.f("First win at %@ in %d visits", v, there.count), tone: .good, symbol: "trophy.fill")
                }
            }
        }
        if prior.count >= 3 {
            if let lastWin = prior.first(where: { B14.result($0, teamId: teamId) == .w }) {
                let y = Calendar.current.component(.year, from: lastWin.date)
                if y <= year - 3 { return StreakFact(id: "fw", text: L.f("First win vs %@ since %d", opp.displayShort, y), tone: .good, symbol: "trophy.fill") }
                return nil
            }
            return StreakFact(id: "fw", text: L.f("First win vs %@ in %d meetings", opp.displayShort, prior.count), tone: .good, symbol: "trophy.fill")
        }
        // 2) Football: the match centre's longer head-to-head list (names + "2 - 1").
        guard game.sport == .soccer, mc.count >= 3 else { return nil }
        func same(_ a: String, _ c: Competitor) -> Bool {
            let x = a.lowercased()
            return [c.name, c.shortName].map { $0.lowercased() }.contains { !$0.isEmpty && (x == $0 || x.contains($0) || $0.contains(x)) }
        }
        let rows = mc.filter { ($0.date ?? .distantFuture) < cutoff }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        var count = 0
        for m in rows {
            let parts = m.score.replacingOccurrences(of: " ", with: "").split(separator: "-").compactMap { Int($0) }
            guard parts.count == 2 else { continue }
            let meHome = same(m.home, me), meAway = same(m.away, me)
            guard meHome != meAway else { continue }
            count += 1
            let won = meHome ? parts[0] > parts[1] : parts[1] > parts[0]
            if won {
                guard let d = m.date else { return nil }
                let y = Calendar.current.component(.year, from: d)
                return y <= year - 3 ? StreakFact(id: "fw", text: L.f("First win vs %@ since %d", opp.displayShort, y), tone: .good, symbol: "trophy.fill") : nil
            }
        }
        return count >= 3 ? StreakFact(id: "fw", text: L.f("First win vs %@ in %d meetings", opp.displayShort, count), tone: .good, symbol: "trophy.fill") : nil
    }
}

// MARK: - What's at stake

struct StakeOutcome: Hashable, Identifiable {
    var id: String { result.rawValue }
    let result: B14Result
    let rank: Int
    let zone: String?
    let zoneHex: String?
    /// The zone this result lands in differs from the one the team is in now.
    let zoneChanged: Bool
}

struct Stakes: Hashable {
    let teamId: String
    let rank: Int
    let zone: String?
    let outcomes: [StakeOutcome]
    /// Every result leaves the team where it is.
    var settled: Bool { outcomes.allSatisfy { $0.rank == rank && !$0.zoneChanged } }

    /// Where the team would stand after a win / draw / loss, if every other result stayed as it is. Soccer uses
    /// points (3/1/0) then goal difference, hockey points (2 a win), the US leagues win percentage.
    @MainActor static func compute(game: Game, teamId: String, tables: [StandingsTable]) -> Stakes? {
        guard game.state == .pre else { return nil }
        // Build 15: worked out on the relay; the phone's own reckoning below only until (or unless) it answers.
        if let s = Derived.shared.stakes(game, teamId: teamId) { return s }
        guard let table = tables.first(where: { t in t.rows.contains { $0.teamId == teamId } }),
              table.rows.count >= 4 else { return nil }
        let cols = table.columns
        let ptsI = cols.firstIndex(of: "PTS"), gdI = cols.firstIndex(of: "GD"), wI = cols.firstIndex(of: "W")
        let lI = cols.firstIndex(of: "L"), tI = cols.firstIndex(of: "T") ?? cols.firstIndex(of: "D")
        let sport = game.sport
        let oppId = B14.opponent(game, teamId: teamId)?.id
        enum Mode { case points3, points2, pct }
        let mode: Mode
        if sport == .soccer, ptsI != nil { mode = .points3 }
        else if sport == .hockey, ptsI != nil, wI != nil { mode = .points2 }
        else if wI != nil, lI != nil, [.basketball, .football, .baseball].contains(sport) { mode = .pct }
        else { return nil }
        func num(_ r: StandingsRow, _ i: Int?) -> Double {
            guard let i, let s = r.values[safe: i] else { return 0 }
            return Double(s.replacingOccurrences(of: "+", with: "")) ?? 0
        }
        struct K { var a: Double; var b: Double; let rank: Int; let id: String }
        func key(_ r: StandingsRow) -> K {
            switch mode {
            case .points3: return K(a: num(r, ptsI), b: num(r, gdI), rank: r.rank, id: r.teamId)
            case .points2: return K(a: num(r, ptsI), b: num(r, wI), rank: r.rank, id: r.teamId)
            case .pct:
                let w = num(r, wI), l = num(r, lI), t = num(r, tI)
                let gp = w + l + t
                return K(a: gp > 0 ? (w + 0.5 * t) / gp : 0, b: w, rank: r.rank, id: r.teamId)
            }
        }
        // W/L counts for the percentage after one more game.
        func pct(_ r: StandingsRow, win: Bool) -> Double {
            let w = num(r, wI) + (win ? 1 : 0), l = num(r, lI) + (win ? 0 : 1), t = num(r, tI)
            let gp = w + l + t
            return gp > 0 ? (w + 0.5 * t) / gp : 0
        }
        guard let mine = table.rows.first(where: { $0.teamId == teamId }) else { return nil }
        // A table without the numbers (some embedded tables carry only ranks): say nothing rather than guess.
        func has(_ i: Int?) -> Bool { i.flatMap { mine.values[safe: $0] }.flatMap { Double($0.replacingOccurrences(of: "+", with: "")) } != nil }
        switch mode {
        case .points3, .points2: guard has(ptsI) else { return nil }
        case .pct: guard has(wI), has(lI) else { return nil }
        }
        let base = table.rows.map(key)
        func zone(_ rank: Int) -> StandingsZone? { table.zones.first { $0.ranks.contains(rank) } }
        let nowZone = zone(mine.rank)
        let results: [B14Result] = mode == .points3 ? [.w, .d, .l] : [.w, .l]
        var list: [StakeOutcome] = []
        for res in results {
            var ks = base
            for i in ks.indices {
                let r = table.rows[i]
                if r.teamId == teamId {
                    switch (mode, res) {
                    case (.points3, .w): ks[i].a += 3; ks[i].b += 1
                    case (.points3, .d): ks[i].a += 1
                    case (.points3, .l): ks[i].b -= 1
                    case (.points2, .w): ks[i].a += 2; ks[i].b += 1
                    case (.pct, .w): ks[i].a = pct(r, win: true); ks[i].b += 1
                    case (.pct, .l): ks[i].a = pct(r, win: false)
                    default: break
                    }
                } else if r.teamId == oppId {
                    switch (mode, res) {
                    case (.points3, .w): ks[i].b -= 1
                    case (.points3, .d): ks[i].a += 1
                    case (.points3, .l): ks[i].a += 3; ks[i].b += 1
                    case (.points2, .l): ks[i].a += 2; ks[i].b += 1
                    case (.pct, .w): ks[i].a = pct(r, win: false)
                    case (.pct, .l): ks[i].a = pct(r, win: true); ks[i].b += 1
                    default: break
                    }
                }
            }
            guard let me = ks.first(where: { $0.id == teamId }) else { continue }
            let ahead = ks.filter { o in
                guard o.id != teamId else { return false }
                if o.a != me.a { return o.a > me.a }
                if o.b != me.b { return o.b > me.b }
                return o.rank < me.rank
            }.count
            let newRank = ahead + 1
            let z = zone(newRank)
            list.append(StakeOutcome(result: res, rank: newRank, zone: z?.name, zoneHex: z?.colorHex, zoneChanged: z?.name != nowZone?.name))
        }
        guard !list.isEmpty else { return nil }
        return Stakes(teamId: teamId, rank: mine.rank, zone: nowZone?.name, outcomes: list)
    }

    static func label(_ r: B14Result) -> String {
        switch r { case .w: L.s("Win"); case .d: L.s("Draw"); case .l: L.s("Loss") }
    }

    /// "Win → 3rd · Draw → 5th · Loss → 7th".
    var line: String {
        outcomes.map { o in L.f("%@ → %@", Stakes.label(o.result), Ordinal.text(o.rank)) }.joined(separator: " · ")
    }
}

// MARK: - Month scoreboards with leaders (who's hot, monthly recap)

struct RawLeader: Codable, Hashable, Sendable {
    let stat: String
    let value: Double
    let display: String
    let athleteId: String
    let name: String
    let headshot: URL?
    let teamId: String
}

struct RawGoal: Codable, Hashable, Sendable {
    let athleteId: String?
    let name: String
    let teamId: String
    let minute: String
    let seconds: Double
    let ownGoal: Bool
    let penalty: Bool
}

struct BoardGame: Codable, Sendable {
    let game: Game
    let leaders: [RawLeader]
    let goals: [RawGoal]
}

/// One request per league and month ("YYYYMM"), parsed off the main thread, kept in memory for a while.
actor MonthBoards {
    static let shared = MonthBoards()
    private var cache: [String: (Date, [BoardGame])] = [:]
    private var inFlight: [String: Task<[BoardGame], Never>] = [:]

    func games(_ league: String, month: String, maxAge: TimeInterval = 1800) async -> [BoardGame] {
        let k = league + "|" + month
        if let c = cache[k], Date().timeIntervalSince(c.0) < maxAge { return c.1 }
        if let t = inFlight[k] { return await t.value }
        let t = Task.detached(priority: .utility) { () -> [BoardGame] in
            let host = ESPNClient.isRelayLeague(league) ? "https://srv.irqus.com/i20/sb/site" : "https://site.api.espn.com/apis/site/v2/sports"
            guard let j = try? await ESPNClient.shared.get("\(host)/\(league)/scoreboard?dates=\(month)&limit=500") else { return [] }
            return MonthBoards.parse(j, league: league)
        }
        inFlight[k] = t
        let v = await t.value
        inFlight[k] = nil
        if !v.isEmpty { cache[k] = (Date(), v) }
        return v
    }

    /// Build 14 (who's hot): one day of a league. Days that are over (two or more days back) never change, so they
    /// are kept on disk for good; only yesterday and today go to the network again.
    func day(_ league: String, _ date: Date) async -> [BoardGame] {
        let dk = ESPNDate.dayKey(date)
        let k = league + "|" + dk
        if let c = cache[k], Date().timeIntervalSince(c.0) < 1800 { return c.1 }
        let settled = date < Calendar.current.date(byAdding: .day, value: -1, to: Calendar.current.startOfDay(for: Date()))!
        if settled, let disk = await DiskCache.shared.read([BoardGame].self, key: "b14day|" + k) {
            cache[k] = (Date(), disk.value); return disk.value
        }
        let host = ESPNClient.isRelayLeague(league) ? "https://srv.irqus.com/i20/sb/site" : "https://site.api.espn.com/apis/site/v2/sports"
        let v: [BoardGame] = await Task.detached(priority: .utility) { () -> [BoardGame] in
            guard let j = try? await ESPNClient.shared.get("\(host)/\(league)/scoreboard?dates=\(dk)&limit=300") else { return [] }
            return MonthBoards.parse(j, league: league)
        }.value
        cache[k] = (Date(), v)
        if settled, !v.isEmpty, v.allSatisfy({ $0.game.state == .post || $0.game.state == .postponed }) {
            await DiskCache.shared.write(v, key: "b14day|" + k)
        }
        return v
    }

    nonisolated static func parse(_ j: J, league: String) -> [BoardGame] {
        var out: [BoardGame] = []
        for e in j["events"].array {
            guard let g = ESPNClient.games(fromEvent: e, leagueKey: league).first, g.competitors.count == 2 else { continue }
            let c = e["competitions"][0]
            var leaders: [RawLeader] = []
            func add(_ l: J, stat: String, teamId: String?) {
                let a = l["athlete"]
                guard let id = a["id"].string, let tid = teamId ?? l["team"]["id"].string else { return }
                leaders.append(RawLeader(stat: stat, value: l["value"].double ?? Double(l["displayValue"].string ?? "") ?? 0,
                                         display: l["displayValue"].string ?? "", athleteId: id,
                                         name: a["displayName"].string ?? a["fullName"].string ?? a["shortName"].string ?? "",
                                         headshot: a["headshot"]["href"].url ?? a["headshot"].url, teamId: tid))
            }
            for x in c["competitors"].array {
                let tid = x["id"].string ?? x["team"]["id"].string
                for cat in x["leaders"].array {
                    if let top = cat["leaders"].array.first { add(top, stat: cat["name"].string ?? "", teamId: tid) }
                }
            }
            for cat in c["leaders"].array {      // NFL: game-level leaders, each with its team
                if let top = cat["leaders"].array.first { add(top, stat: cat["name"].string ?? "", teamId: nil) }
            }
            var goals: [RawGoal] = []
            if league.hasPrefix("soccer/") {
                for d in c["details"].array where d["scoringPlay"].bool == true {
                    guard let tid = d["team"]["id"].string else { continue }
                    let who = d["athletesInvolved"][0]
                    let name = who["displayName"].string ?? who["shortName"].string ?? ""
                    guard !name.isEmpty else { continue }
                    goals.append(RawGoal(athleteId: who["id"].string, name: name, teamId: tid,
                                         minute: d["clock"]["displayValue"].string ?? "", seconds: d["clock"]["value"].double ?? 0,
                                         ownGoal: d["ownGoal"].bool ?? false, penalty: d["penaltyKick"].bool ?? false))
                }
            }
            out.append(BoardGame(game: g, leaders: leaders, goals: goals))
        }
        return out
    }
}

// MARK: - Who's hot this week

struct HotPlayer: Codable, Hashable, Identifiable, Sendable {
    var id: String { leagueKey + "#" + (athleteId ?? name) }
    let name: String
    let athleteId: String?
    let leagueKey: String
    let teamId: String
    let teamName: String
    let teamLogo: URL?
    let headshot: URL?
    /// "goals" | "points" (basketball) | "hockeyPoints" | "yards"
    let kind: String
    let total: Double
    let games: Int
    let values: [Int]
    let detail: String?
    let score: Double
}

@MainActor
@Observable
final class HotStore {
    static let shared = HotStore()
    private(set) var players: [HotPlayer] = []
    private(set) var loaded = false
    @ObservationIgnored private var key = ""
    @ObservationIgnored private var at: Date = .distantPast
    @ObservationIgnored private var running = false

    nonisolated static func supports(_ k: String) -> Bool {
        k.hasPrefix("soccer/") || ["basketball/nba", "basketball/wnba", "hockey/nhl", "football/nfl"].contains(k)
    }

    func load(leagues: [String]) async {
        let ls = Array(leagues.filter(HotStore.supports).prefix(6))
        let k = ls.joined(separator: ",")
        guard !ls.isEmpty else { players = []; loaded = true; return }
        if k == key, Date().timeIntervalSince(at) < 3 * 3600 { return }
        guard !running else { return }
        running = true; defer { running = false }
        let dk = "b14hot|" + k
        if k != key, let disk = await DiskCache.shared.read([HotPlayer].self, key: dk) {
            players = disk.value; loaded = true
            if Date().timeIntervalSince(disk.savedAt) < 3 * 3600 { key = k; at = disk.savedAt; return }
        }
        if Heat.constrained, !players.isEmpty { key = k; at = Date(); return }   // build 14 (heat): keep the cached board
        // Build 15: the relay works the week out for everybody; the phone's own download of 8 days is the fallback.
        let list: [HotPlayer]
        if let server = await Derived.hot(ls) { list = server }
        else { list = await Task.detached(priority: .utility) { await HotStore.compute(ls) }.value }
        if !list.isEmpty || players.isEmpty || k != key { if list != players { players = list } }
        key = k; at = Date(); loaded = true
        await DiskCache.shared.write(list, key: dk)
    }

    nonisolated static func compute(_ leagues: [String], now: Date = Date()) async -> [HotPlayer] {
        let from = now.addingTimeInterval(-7 * 86_400)
        let cal = Calendar.current
        let days = (0...7).compactMap { cal.date(byAdding: .day, value: -$0, to: now) }
        // One league after the other, one day at a time (small answers, cached), at low priority.
        var all: [HotPlayer] = []
        for l in leagues {
            var games: [BoardGame] = []
            for d in days { games += await MonthBoards.shared.day(l, d) }
            var seen = Set<String>()
            let week = games.filter { $0.game.state == .post && $0.game.date >= from && $0.game.date <= now && seen.insert($0.game.id).inserted }
            all += HotStore.rank(week, league: l)
        }
        // Hottest first across sports (each sport's number scaled to a big week), at most three per league.
        var out: [HotPlayer] = []
        var per: [String: Int] = [:]
        for p in all.sorted(by: { $0.score > $1.score }) where out.count < 8 && per[p.leagueKey, default: 0] < 3 {
            out.append(p); per[p.leagueKey, default: 0] += 1
        }
        return out
    }

    nonisolated static func rank(_ games: [BoardGame], league: String) -> [HotPlayer] {
        func team(_ g: Game, _ id: String) -> Competitor? { g.competitors.first { $0.id == id } }
        struct Acc { var name: String; var id: String?; var teamId: String; var team: Competitor?; var head: URL?; var total = 0.0; var games = Set<String>(); var values: [Int] = []; var detail: String? }
        var acc: [String: Acc] = [:]
        if league.hasPrefix("soccer/") {
            for bg in games {
                for gl in bg.goals where !gl.ownGoal {
                    let k = gl.athleteId ?? gl.name
                    var a = acc[k] ?? Acc(name: gl.name, id: gl.athleteId, teamId: gl.teamId, team: team(bg.game, gl.teamId))
                    a.total += 1; a.games.insert(bg.game.id)
                    acc[k] = a
                }
            }
            return acc.values.filter { $0.total >= 2 }.map { a in
                HotPlayer(name: a.name, athleteId: a.id, leagueKey: league, teamId: a.teamId, teamName: a.team?.displayShort ?? "",
                          teamLogo: a.team?.logoURL, headshot: nil, kind: "goals", total: a.total, games: a.games.count, values: [], detail: nil,
                          score: a.total / 3 + 0.02 * Double(a.games.count))
            }.sorted { $0.score > $1.score }.prefix(3).map { $0 }
        }
        let stat: String = league.hasPrefix("basketball/") ? "points" : (league == "hockey/nhl" ? "points" : "")
        if !stat.isEmpty {
            for bg in games.sorted(by: { $0.game.date < $1.game.date }) {
                for l in bg.leaders where l.stat == stat {
                    var a = acc[l.athleteId] ?? Acc(name: l.name, id: l.athleteId, teamId: l.teamId, team: team(bg.game, l.teamId), head: l.headshot)
                    if a.games.insert(bg.game.id).inserted { a.total += l.value; a.values.append(Int(l.value)) }
                    acc[l.athleteId] = a
                }
            }
            let basketball = league.hasPrefix("basketball/")
            return acc.values.filter { basketball ? ($0.games.count >= 2 && $0.total / Double($0.games.count) >= 22) : $0.total >= 4 }.map { a in
                let avg = a.total / Double(max(1, a.games.count))
                return HotPlayer(name: a.name, athleteId: a.id, leagueKey: league, teamId: a.teamId, teamName: a.team?.displayShort ?? "",
                                 teamLogo: a.team?.logoURL, headshot: a.head, kind: basketball ? "points" : "hockeyPoints", total: a.total,
                                 games: a.games.count, values: a.values, detail: nil, score: basketball ? avg / 32 + 0.03 * Double(a.games.count) : a.total / 7)
            }.sorted { $0.score > $1.score }.prefix(3).map { $0 }
        }
        if league == "football/nfl" {
            var out: [HotPlayer] = []
            for bg in games {
                for l in bg.leaders {
                    let bar: Double = l.stat == "passingYards" ? 300 : ((l.stat == "rushingYards" || l.stat == "receivingYards") ? 120 : 0)
                    guard bar > 0, l.value >= bar else { continue }
                    let t = team(bg.game, l.teamId)
                    out.append(HotPlayer(name: l.name, athleteId: l.athleteId, leagueKey: league, teamId: l.teamId, teamName: t?.displayShort ?? "",
                                         teamLogo: t?.logoURL, headshot: l.headshot, kind: "yards", total: l.value, games: 1, values: [Int(l.value)],
                                         detail: l.stat, score: l.value / bar * 0.75))
                }
            }
            var seen = Set<String>()
            return out.sorted { $0.score > $1.score }.filter { seen.insert($0.athleteId ?? $0.name).inserted }.prefix(3).map { $0 }
        }
        return []
    }
}

// MARK: - Monthly team recap

struct MonthRecap: Hashable {
    struct Row: Hashable, Identifiable {
        var id: String { gameId }
        let gameId: String
        let date: Date
        let result: B14Result
        let gf: Int
        let ga: Int
        let opponent: String
        let opponentLogo: URL?
        let home: Bool
    }
    let leagueKey: String
    let teamId: String
    let teamName: String
    let teamLogo: URL?
    let colorHex: String?
    let month: Date
    let rows: [Row]
    let topScorer: String?
    let topScorerLine: String?
    let moment: String?

    var w: Int { rows.filter { $0.result == .w }.count }
    var d: Int { rows.filter { $0.result == .d }.count }
    var l: Int { rows.filter { $0.result == .l }.count }
    var gf: Int { rows.reduce(0) { $0 + $1.gf } }
    var ga: Int { rows.reduce(0) { $0 + $1.ga } }
    var monthTitle: String {
        let f = DateFormatter(); f.locale = L.language.locale; f.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return f.string(from: month)
    }

    static func build(leagueKey: String, teamId: String, month: Date) async -> MonthRecap? {
        let mk = B14.monthKey(month)
        let isCurrent = mk == B14.monthKey(Date())
        let boards = await MonthBoards.shared.games(leagueKey, month: mk, maxAge: isCurrent ? 1800 : 86_400)
        let mine = boards.filter { $0.game.state == .post && $0.game.competitors.contains { $0.id == teamId } }.sorted { $0.game.date < $1.game.date }
        guard !mine.isEmpty, let me = mine.first?.game.competitors.first(where: { $0.id == teamId }) else { return nil }
        var rows: [Row] = []
        for bg in mine {
            guard let r = B14.result(bg.game, teamId: teamId), let s = B14.score(bg.game, teamId: teamId),
                  let opp = B14.opponent(bg.game, teamId: teamId) else { continue }
            let home = bg.game.competitors.first { $0.id == teamId }?.homeAway == "home"
            rows.append(Row(gameId: bg.game.id, date: bg.game.date, result: r, gf: s.gf, ga: s.ga, opponent: opp.displayShort, opponentLogo: opp.logoURL, home: home))
        }
        guard !rows.isEmpty else { return nil }
        let soccer = leagueKey.hasPrefix("soccer/")
        var top: String?, topLine: String?, moment: String?
        if soccer {
            var count: [String: Int] = [:]
            for bg in mine { for g in bg.goals where g.teamId == teamId && !g.ownGoal { count[g.name, default: 0] += 1 } }
            if let best = count.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) {
                top = best.key; topLine = best.value == 1 ? L.s("1 goal") : L.f("%d goals", best.value)
            }
            // Best moment: the latest goal that won (or saved) a game; else the biggest win.
            var bestLate: (Double, String)?
            for bg in mine {
                guard let res = B14.result(bg.game, teamId: teamId), res != .l else { continue }
                let oppName = B14.opponent(bg.game, teamId: teamId)?.displayShort ?? ""
                var us = 0, them = 0
                var key: RawGoal?          // win: the goal after which the lead was never lost; draw: the last equaliser
                for g in bg.goals.sorted(by: { $0.seconds < $1.seconds }) {
                    if g.teamId == teamId { us += 1 } else { them += 1 }
                    if res == .w {
                        if g.teamId == teamId, us == them + 1 { key = g }
                        if us <= them { key = nil }
                    } else {
                        key = (g.teamId == teamId && us == them) ? g : nil
                    }
                }
                guard let k = key, !k.ownGoal, k.seconds >= 80 * 60 else { continue }
                let text = res == .w ? L.f("%@ %@ winner vs %@", k.name, k.minute, oppName) : L.f("%@ %@ equaliser vs %@", k.name, k.minute, oppName)
                if bestLate == nil || k.seconds > bestLate!.0 { bestLate = (k.seconds, text) }
            }
            moment = bestLate?.1
        } else {
            let stat = leagueKey.hasPrefix("basketball/") ? "points" : (leagueKey == "hockey/nhl" ? "goals" : "passingYards")
            var total: [String: (Double, Int)] = [:]
            var bestGame: (Double, String)?
            for bg in mine {
                for l in bg.leaders where l.teamId == teamId && l.stat == stat {
                    let t = total[l.name] ?? (0, 0)
                    total[l.name] = (t.0 + l.value, t.1 + 1)
                    let opp = B14.opponent(bg.game, teamId: teamId)?.displayShort ?? ""
                    if bestGame == nil || l.value > bestGame!.0 {
                        let unit = stat == "points" ? L.f("%d pts", Int(l.value)) : (stat == "goals" ? (Int(l.value) == 1 ? L.s("1 goal") : L.f("%d goals", Int(l.value))) : L.f("%d yds", Int(l.value)))
                        bestGame = (l.value, L.f("%@ %@ vs %@", l.name, unit, opp))
                    }
                }
            }
            if let best = total.max(by: { $0.value.0 < $1.value.0 }) {
                top = best.key
                switch stat {
                case "points": topLine = L.f("Top scorer in %d games", best.value.1)
                case "goals": topLine = Int(best.value.0) == 1 ? L.s("1 goal") : L.f("%d goals", Int(best.value.0))
                default: topLine = L.f("%d yds", Int(best.value.0))
                }
            }
            moment = bestGame?.1
        }
        if moment == nil, let big = rows.filter({ $0.result == .w }).max(by: { ($0.gf - $0.ga) < ($1.gf - $1.ga) }) {
            moment = L.f("Biggest win: %@ vs %@", "\u{2066}\(big.gf)–\(big.ga)\u{2069}", big.opponent)
        }
        return MonthRecap(leagueKey: leagueKey, teamId: teamId, teamName: me.displayName, teamLogo: me.logoURL,
                          colorHex: TeamColor.usable(me.colorHex, me.altColorHex), month: month, rows: rows,
                          topScorer: top, topScorerLine: topLine, moment: moment)
    }
}

// MARK: - Match-day weather (free forecast, no key)

struct MatchWeather: Hashable {
    let indoor: Bool
    let tempC: Double?
    let code: Int?
    let rain: Int?

    var symbol: String {
        if indoor { return "building.2.fill" }
        switch code ?? -1 {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "thermometer.medium"
        }
    }
    var text: String {
        if indoor { return L.s("Indoor") }
        switch code ?? -1 {
        case 0: return L.s("Clear")
        case 1, 2: return L.s("Partly cloudy")
        case 3: return L.s("Cloudy")
        case 45, 48: return L.s("Fog")
        case 51...57: return L.s("Drizzle")
        case 61...67, 80...82: return L.s("Rain")
        case 71...77, 85, 86: return L.s("Snow")
        case 95...99: return L.s("Thunderstorms")
        default: return ""
        }
    }
    var temp: String? {
        guard let t = tempC else { return nil }
        if Locale.current.measurementSystem == .us { return "\(Int((t * 9 / 5 + 32).rounded()))°F" }
        return "\(Int(t.rounded()))°C"
    }
}

actor WeatherService {
    static let shared = WeatherService()
    private var cache: [String: (Date, MatchWeather?)] = [:]

    /// Forecast at kick-off for the game's ground. Indoor arenas say so; nil when the place is unknown.
    func forecast(_ g: Game, lat: Double?, lon: Double?, city: String?) async -> MatchWeather? {
        if let c = cache[g.id], Date().timeIntervalSince(c.0) < 1800 { return c.1 }
        let w = await fetch(g, lat: lat, lon: lon, city: city)
        cache[g.id] = (Date(), w)
        return w
    }

    private func fetch(_ g: Game, lat: Double?, lon: Double?, city: String?) async -> MatchWeather? {
        var la = lat, lo = lon, place = city
        if la == nil || lo == nil {
            // The day's scoreboard has the ground's city and whether it is indoors.
            if !ESPNClient.isRelayLeague(g.leagueKey),
               let j = try? await ESPNClient.shared.get("https://site.api.espn.com/apis/site/v2/sports/\(g.leagueKey)/scoreboard?dates=\(ESPNDate.dayKey(g.date))&limit=300") {
                for e in j["events"].array {
                    let c = e["competitions"][0]
                    guard c["id"].string == g.id || e["id"].string == g.eventId else { continue }
                    if c["venue"]["indoor"].bool == true { return MatchWeather(indoor: true, tempC: nil, code: nil, rain: nil) }
                    place = place ?? c["venue"]["address"]["city"].string
                    break
                }
            }
            guard let p = place, !p.isEmpty,
                  let q = p.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let j = try? await ESPNClient.shared.get("https://geocoding-api.open-meteo.com/v1/search?name=\(q)&count=1&language=en&format=json"),
                  let a = j["results"][0]["latitude"].double, let b = j["results"][0]["longitude"].double else { return nil }
            la = a; lo = b
        }
        guard let la, let lo, abs(g.date.timeIntervalSinceNow) < 6 * 86_400 else { return nil }
        let url = String(format: "https://api.open-meteo.com/v1/forecast?latitude=%.3f&longitude=%.3f&hourly=temperature_2m,weather_code,precipitation_probability&timezone=UTC&forecast_days=7", la, lo)
        guard let j = try? await ESPNClient.shared.get(url) else { return nil }
        let times = j["hourly"]["time"].array.compactMap(\.string)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(secondsFromGMT: 0); f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var best: (Int, Double)?
        for (i, t) in times.enumerated() {
            guard let d = f.date(from: t) else { continue }
            let diff = abs(d.timeIntervalSince(g.date))
            if best == nil || diff < best!.1 { best = (i, diff) }
        }
        guard let b = best, b.1 < 5400 else { return nil }
        let i = b.0
        return MatchWeather(indoor: false, tempC: j["hourly"]["temperature_2m"][i].double,
                            code: j["hourly"]["weather_code"][i].int, rain: j["hourly"]["precipitation_probability"][i].int)
    }
}
