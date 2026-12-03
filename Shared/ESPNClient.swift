import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// ESPN public site API client. No key, no account. All endpoints verified against live
/// responses on 2026-11-28 (see README "Data sources").
public struct ESPNClient: Sendable {
    public static let shared = ESPNClient()
    /// nba-gaps: play `wallclock` stamps ("2026-12-01T00:49:59Z").
    static let isoWall: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()

    private let site = "https://site.api.espn.com/apis/site/v2/sports"
    private let siteV2 = "https://site.api.espn.com/apis/v2/sports"
    /// Build 8: leagues the public feed does not carry ("soccer/fm.<id>": Iraqi, Egyptian, Qatari, UAE, Moroccan …)
    /// are answered by the i20 relay in the very same JSON shape, so every parser below stays unchanged.
    private static var relaySite: String { RelayHost.base + "sb/site" }
    private static var relaySiteV2: String { RelayHost.base + "sb/v2" }
    public static func isRelayLeague(_ key: String) -> Bool { key.hasPrefix("soccer/fm.") }
    private func siteFor(_ key: String) -> String { Self.isRelayLeague(key) ? Self.relaySite : site }
    private func siteV2For(_ key: String) -> String { Self.isRelayLeague(key) ? Self.relaySiteV2 : siteV2 }
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session { self.session = session; return }
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData   // our own DiskCache does caching
        cfg.httpMaximumConnectionsPerHost = 6
        #if !os(Linux)
        cfg.waitsForConnectivity = false
        #endif
        self.session = URLSession(configuration: cfg)
    }

    public enum ClientError: Error, Equatable { case badURL, http(Int), notModified }

    /// Remembers a hash of the last body per URL. ESPN sends no ETag (only Cache-Control max-age 5–8 s),
    /// so "conditional" polling is done client-side: identical bodies are not decoded or re-rendered.
    actor ResponseMemo {
        private var hashes: [String: Int] = [:]
        func same(_ url: String, _ data: Data) -> Bool {
            var h = Hasher(); h.combine(data); let v = h.finalize()
            defer { hashes[url] = v }
            return hashes[url] == v
        }
    }
    static let memo = ResponseMemo()

    /// GET with one retry after a short back-off (flaky cellular, 5xx).
    func get(_ s: String, onlyIfChanged: Bool = false) async throws -> J {
        do { return try await getOnce(s, onlyIfChanged: onlyIfChanged) } catch {
            if (error as? ClientError).map({ if case .http(let c) = $0 { return c < 500 } else { return true } }) == true { throw error }
            try await Task.sleep(nanoseconds: 700_000_000)
            // A timed-out request usually means a stalled connection; retry on a fresh connection pool.
            let timedOut = (error as? URLError).map { [.timedOut, .networkConnectionLost].contains($0.code) } ?? false
            return try await getOnce(s, onlyIfChanged: onlyIfChanged, via: timedOut ? Self.fallback : nil)
        }
    }

    /// Separate connection pool used only for retries after a timeout.
    static let fallback: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private func getOnce(_ s: String, onlyIfChanged: Bool, via other: URLSession? = nil) async throws -> J {
        guard let url = URL(string: s) else { throw ClientError.badURL }
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await Upstream.data(for: req, session: other ?? session)
        if let h = resp as? HTTPURLResponse, h.statusCode == 304 { throw ClientError.notModified }
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { throw ClientError.http(h.statusCode) }
        if onlyIfChanged, await Self.memo.same(s, data) { throw ClientError.notModified }
        return try J(data: data)
    }

    // MARK: - Build 15: compact answers from the i20 relay (same JSON shape, pruned, gzip + ETag)

    /// The relay mirrors `<league>/scoreboard` and `<league>/summary` pruned to the fields the parsers below read, with
    /// 160 px crests, gzip and an ETag (304 when nothing changed). Any failure goes straight to the original source and
    /// the relay is skipped for a minute.
    static var fastSite: String { RelayHost.base + "x/site" }
    static var fastV2: String { RelayHost.base + "x/v2" }
    /// Debug / perf A/B: `-norelayfast YES` uses the original source only.
    public static var fastEnabled: Bool = !UserDefaults.standard.bool(forKey: "norelayfast")
    actor FastGate {
        private var downUntil = Date.distantPast
        private var etags: [String: String] = [:]
        func usable() -> Bool { Date() >= downUntil }
        func etag(_ u: String) -> String? { etags[u] }
        func ok(_ u: String, etag: String?) { if let etag { etags[u] = etag }; if etags.count > 400 { etags.removeAll() } }
        func fail() { downUntil = Date().addingTimeInterval(300) }   // build 29: 5 min (was 1)
    }
    static let gate = FastGate()

    /// `tail` is "scoreboard?dates=…" or "summary?event=…".
    func getFast(_ leagueKey: String, _ tail: String, onlyIfChanged: Bool = false, v2: Bool = false) async throws -> J {
        if LegalData.on { return try await getLegal(leagueKey, tail, onlyIfChanged: onlyIfChanged, v2: v2) }
        let direct = "\(v2 ? siteV2For(leagueKey) : siteFor(leagueKey))/\(leagueKey)/\(tail)"
        guard !Self.isRelayLeague(leagueKey), Self.fastEnabled, await Self.gate.usable(),
              let url = URL(string: "\(v2 ? Self.fastV2 : Self.fastSite)/\(leagueKey)/\(tail)") else { return try await get(direct, onlyIfChanged: onlyIfChanged) }
        let key = url.absoluteString
        var req = URLRequest(url: url)
        req.timeoutInterval = 3   // build 29: was 6 s (owner: everything slow); the direct source answers next
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if onlyIfChanged, let e = await Self.gate.etag(key) { req.setValue(e, forHTTPHeaderField: "If-None-Match") }
        let t0 = PerfHooks.now()
        let res = try? await session.data(for: req)
        if res == nil || ((res?.1 as? HTTPURLResponse)?.statusCode ?? 0) >= 500 { RelayHost.failed(url) }   // build 20: primary → fallback
        PerfHooks.net(url, via: "fast", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
        if let (data, resp) = res, let h = resp as? HTTPURLResponse {
            if h.statusCode == 304 { throw ClientError.notModified }
            if h.statusCode == 200, let j = try? J(data: data) {
                await Self.gate.ok(key, etag: h.value(forHTTPHeaderField: "ETag"))
                return j
            }
            // Build 29 (relay audit): only 200 / 304 is an answer. The original source's own refusal (X-Up 4xx: bad
            // date, unknown event) is re-asked from the source directly without tripping the gate; any other status
            // (5xx / 502 / 504, the relay's own 404) trips it.
            if Upstream.upstreamRefusal(h) || h.statusCode == 429 { return try await get(direct, onlyIfChanged: onlyIfChanged) }
        }
        await Self.gate.fail()
        await Upstream.gate.fail()   // the same server: the plain pass-through is skipped too (5 min)
        return try await get(direct, onlyIfChanged: onlyIfChanged)
    }

    // MARK: - Build 45: legal data layer (relay /x/legal/*, same JSON shapes; no other source, no direct fallback)

    /// One relay answer from the legal layer. The relay may be slow on a cold cache (the free sources allow 5-10 calls a
    /// minute for everybody), so this waits up to 30 s; the screen shows its saved copy meanwhile.
    func legalJSON(_ path: String, onlyIfChanged: Bool) async throws -> J {
        guard let url = URL(string: RelayHost.base + path) else { throw ClientError.badURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let t0 = PerfHooks.now()
        var res = try? await session.data(for: req)
        if res == nil || ((res?.1 as? HTTPURLResponse)?.statusCode ?? 0) >= 502, let fb = RelayHost.onFallback(url) {
            RelayHost.failed(url)
            var r2 = req; r2.url = fb
            res = try? await session.data(for: r2)
        }
        PerfHooks.net(url, via: "legal", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
        guard let (data, resp) = res, let h = resp as? HTTPURLResponse else { throw ClientError.http(0) }
        guard h.statusCode == 200 else { throw ClientError.http(h.statusCode) }
        if onlyIfChanged, await Self.memo.same(path, data) { throw ClientError.notModified }
        return try J(data: data)
    }

    /// Day keys "YYYYMMDD" for a dates parameter ("YYYYMMDD", "YYYYMM", "YYYYMMDD-YYYYMMDD").
    static func legalDays(_ dates: String) -> (String, String)? {
        let p = dates.split(separator: "-").map(String.init)
        if p.count == 2, p[0].count == 8, p[1].count == 8 { return (p[0], p[1]) }
        if p.count == 1, p[0].count == 8 { return (p[0], p[0]) }
        if p.count == 1, p[0].count == 6, let y = Int(p[0].prefix(4)), let m = Int(p[0].suffix(2)) {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            guard let d = cal.date(from: DateComponents(year: y, month: m, day: 1)), let n = cal.range(of: .day, in: .month, for: d)?.count else { return nil }
            return (p[0] + "01", p[0] + String(format: "%02d", n))
        }
        return nil
    }

    /// The legal layer's answer for `<league>/<tail>`; leagues / parts it does not cover throw http(501) (the screen
    /// then shows "Not available yet"). Long scoreboard windows are asked in pieces and joined.
    func getLegal(_ leagueKey: String, _ tail: String, onlyIfChanged: Bool, v2: Bool) async throws -> J {
        let kind = String(tail.split(separator: "?", maxSplits: 1).first ?? "")
        let query = tail.contains("?") ? String(tail.split(separator: "?", maxSplits: 1)[1]) : ""
        func param(_ k: String) -> String? {
            query.split(separator: "&").first { $0.hasPrefix(k + "=") }.map { String($0.dropFirst(k.count + 1)) }
        }
        switch kind {
        case "scoreboard":
            guard LegalData.covered(leagueKey), let (from, to) = Self.legalDays(param("dates") ?? ESPNDate.dayKey(Date())) else { throw ClientError.http(501) }
            var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
            let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd"
            guard var a = f.date(from: from), var end = f.date(from: to) else { throw ClientError.http(400) }
            // Football kick-offs are UTC dates at the source; the app's days are local. Ask one day either side and keep
            // the games whose local day is in the window (US leagues already list by their local game day).
            let soccer = LegalData.soccer.contains(leagueKey)
            if soccer { a = cal.date(byAdding: .day, value: -1, to: a) ?? a; end = cal.date(byAdding: .day, value: 1, to: end) ?? end }
            func keep(_ j: J) -> J {
                guard soccer, var root = j.raw as? [String: Any] else { return j }
                root["events"] = j["events"].array.filter { e in
                    guard let d = ESPNDate.parse(e["date"].string) else { return true }
                    let k = ESPNDate.dayKey(d); return k >= from && k <= to
                }.compactMap { $0.raw }
                return J(root)
            }
            var chunks: [String] = []
            let step = LegalData.maxDays(leagueKey)
            while a <= end && chunks.count < 12 {
                let b = min(cal.date(byAdding: .day, value: step - 1, to: a) ?? end, end)
                chunks.append(f.string(from: a) + "-" + f.string(from: b))
                a = cal.date(byAdding: .day, value: 1, to: b) ?? end.addingTimeInterval(86_400)
            }
            if chunks.count == 1 {
                return keep(try await legalJSON(LegalData.path(leagueKey, "scoreboard?dates=" + chunks[0], v2: false), onlyIfChanged: onlyIfChanged))
            }
            var parts: [J] = []
            for c in chunks { parts.append(try await legalJSON(LegalData.path(leagueKey, "scoreboard?dates=" + c, v2: false), onlyIfChanged: false)) }
            guard var root = parts.first?.raw as? [String: Any] else { throw ClientError.http(0) }
            root["events"] = parts.flatMap { ($0["events"].raw as? [Any]) ?? [] }
            return keep(J(root))
        case "summary":
            guard LegalData.covered(leagueKey), let ev = param("event") else { throw ClientError.http(501) }
            return try await legalJSON(LegalData.path(leagueKey, "summary?event=" + ev, v2: false), onlyIfChanged: onlyIfChanged)
        case "standings":
            guard LegalData.covered(leagueKey) else { throw ClientError.http(501) }
            return try await legalJSON(LegalData.path(leagueKey, "standings", v2: true), onlyIfChanged: onlyIfChanged)
        case "teams":
            guard LegalData.teamsCovered(leagueKey) else { throw ClientError.http(501) }
            return try await legalJSON(LegalData.path(leagueKey, "teams", v2: false), onlyIfChanged: onlyIfChanged)
        default:
            // "teams/<id>/roster": current squad (football) / roster (NHL); every other team path has no legal source.
            let parts = kind.split(separator: "/")
            if parts.count == 3, parts[0] == "teams", parts[2] == "roster", LegalData.teamsCovered(leagueKey), LegalData.isLegalId(String(parts[1])) {
                return try await legalJSON(LegalData.path(leagueKey, kind, v2: false), onlyIfChanged: onlyIfChanged)
            }
            throw ClientError.http(501)
        }
    }

    /// Build 45: a team's current squad from the legal layer (football squads, NHL rosters; empty where the free
    /// source has none). Ids are the layer's own ("fd:…", "bdl:…").
    public func legalRoster(_ leagueKey: String, teamId: String) async -> [(id: String, name: String, position: String?)] {
        guard LegalData.teamsCovered(leagueKey), LegalData.isLegalId(teamId),
              let r = try? await getLegal(leagueKey, "teams/\(teamId)/roster", onlyIfChanged: false, v2: false) else { return [] }
        return r["athletes"].array.compactMap { a in
            guard let id = a["id"].string, let n = a["displayName"].string ?? a["fullName"].string, !n.isEmpty else { return nil }
            return (id, n, a["position"]["abbreviation"].string ?? a["position"].string)
        }
    }

    /// Build 45: a team's page from the legal layer — its entry in the league's team list, its games in that league
    /// (results and fixtures around today), and the current squad where the free source has one.
    func teamPageLegal(_ leagueKey: String, teamId: String) async throws -> TeamPage {
        guard LegalData.teamsCovered(leagueKey) else { throw ClientError.http(501) }
        let list = try await getLegal(leagueKey, "teams", onlyIfChanged: false, v2: false)
        guard let tj = list["sports"][0]["leagues"][0]["teams"].array.map({ $0["team"] }).first(where: { $0["id"].string == teamId }) else { throw ClientError.http(404) }
        let info = Self.team(tj, leagueKey: leagueKey)
        var sched: [Game] = []
        if LegalData.covered(leagueKey) {
            let back = LegalData.soccer.contains(leagueKey) ? 30 : 13, ahead = LegalData.soccer.contains(leagueKey) ? 30 : 13
            let from = ESPNDate.dayKey(Date().addingTimeInterval(Double(-back) * 86_400)), to = ESPNDate.dayKey(Date().addingTimeInterval(Double(ahead) * 86_400))
            if let j = try? await getLegal(leagueKey, "scoreboard?dates=\(from)-\(to)", onlyIfChanged: false, v2: false) {
                sched = j["events"].array.flatMap { Self.games(fromEvent: $0, leagueKey: leagueKey) }.filter { g in g.competitors.contains { $0.id == teamId } }
            }
        }
        var roster: [RosterPlayer] = []
        if let r = try? await getLegal(leagueKey, "teams/\(teamId)/roster", onlyIfChanged: false, v2: false) {
            let cal = Calendar(identifier: .gregorian)
            roster = r["athletes"].array.map { a in
                let dob = a["dateOfBirth"].string.flatMap { s -> Date? in
                    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.date(from: String(s.prefix(10)))
                }
                return RosterPlayer(id: a["id"].string ?? UUID().uuidString,
                                    name: a["displayName"].string ?? a["fullName"].string ?? "",
                                    jersey: a["jersey"].string,
                                    position: (a["position"]["abbreviation"].string ?? a["position"].string).map { ["Offence": "Forward", "Defence": "Defender", "Midfield": "Midfielder"][$0] ?? $0 },
                                    age: dob.flatMap { cal.dateComponents([.year], from: $0, to: Date()).year },
                                    headshotURL: nil,
                                    nationality: a["nationality"].string ?? a["birthPlace"].string.flatMap { $0.split(separator: ",").last.map { $0.trimmingCharacters(in: .whitespaces) } })
            }
        }
        return TeamPage(team: info, schedule: sched.sorted { $0.date < $1.date }, roster: roster)
    }

    /// "45'+2'" → 4502, "90'" → 9000; nil when there is no minute.
    static func minuteKey(_ clock: String) -> Int? {
        let parts = clock.replacingOccurrences(of: "'", with: "").split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let m = parts.first.flatMap({ Int($0) }) else { return nil }
        return m * 100 + (parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
    }

    // MARK: - Scoreboard

    public struct Scoreboard: Codable, Sendable, Equatable {
        public var games: [Game]
        public var seasonEnd: Date?
        public var seasonStart: Date?
        public var logo: URL?
    }

    /// `dates` is "YYYYMMDD" or a range "YYYYMMDD-YYYYMMDD".
    public func scoreboard(_ leagueKey: String, dates: String, onlyIfChanged: Bool = false) async throws -> Scoreboard {
        if LegalData.on { return try await scoreboardOne(leagueKey, dates: dates, onlyIfChanged: onlyIfChanged) }
        let parts = dates.split(separator: "-").map(String.init)
        guard parts.count == 2, parts[0].count == 8, parts[1].count == 8,
              let fy = Int(parts[0].prefix(4)), let fm = Int(parts[0].dropFirst(4).prefix(2)),
              let ty = Int(parts[1].prefix(4)), let tm = Int(parts[1].dropFirst(4).prefix(2)) else {
            return try await scoreboardOne(leagueKey, dates: dates, onlyIfChanged: onlyIfChanged)
        }
        // The feed no longer answers day ranges ("YYYYMMDD-YYYYMMDD" → HTTP 400) but still answers whole
        // months ("YYYYMM"). Fetch every month the range touches and keep only the days asked for.
        let from = parts[0], to = parts[1]
        var months: [String] = []
        var y = fy, m = fm
        while (y * 100 + m) <= (ty * 100 + tm) && months.count < 8 {
            months.append(String(format: "%04d%02d", y, m))
            m += 1; if m > 12 { m = 1; y += 1 }
        }
        let results: [(Int, Scoreboard?)] = await withTaskGroup(of: (Int, Scoreboard?).self) { group in
            for (i, mk) in months.enumerated() {
                group.addTask { (i, try? await self.scoreboardOne(leagueKey, dates: mk, onlyIfChanged: false, limit: 500)) }
            }
            var out: [(Int, Scoreboard?)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }
        }
        var boards = results.compactMap(\.1)
        guard !boards.isEmpty else { throw ClientError.http(0) }
        // A month that hit the page cap (busy college sports) may be cut short: fetch its days one by one.
        if boards.contains(where: { $0.games.count >= 500 }) {
            let cal = Calendar.current
            var days: [String] = []
            var d = cal.date(from: DateComponents(year: fy, month: fm, day: Int(from.suffix(2)) ?? 1)) ?? Date()
            while ESPNDate.dayKey(d) <= to && days.count < 62 { days.append(ESPNDate.dayKey(d)); d = cal.date(byAdding: .day, value: 1, to: d) ?? d.addingTimeInterval(86_400) }
            let perDay: [Scoreboard] = await withTaskGroup(of: Scoreboard?.self) { group in
                for dk in days { group.addTask { try? await self.scoreboardOne(leagueKey, dates: dk, onlyIfChanged: false) } }
                var out: [Scoreboard] = []
                for await r in group { if let r { out.append(r) } }
                return out
            }
            if !perDay.isEmpty { boards = perDay + [boards[0]] }
        }
        var seen = Set<String>()
        let games = boards.flatMap(\.games).filter { g in
            let k = ESPNDate.dayKey(g.date)
            return k >= from && k <= to && seen.insert(g.id).inserted
        }
        let first = boards[0]
        return Scoreboard(games: Self.inOrder(games), seasonEnd: first.seasonEnd, seasonStart: first.seasonStart, logo: first.logo)
    }

    /// Build 15: the relay sends day lists already in kick-off order; sorting only when they are not.
    static func inOrder(_ g: [Game]) -> [Game] {
        zip(g, g.dropFirst()).allSatisfy { $0.date <= $1.date } ? g : g.sorted { $0.date < $1.date }
    }

    /// One request: a single day "YYYYMMDD" or a month "YYYYMM".
    func scoreboardOne(_ leagueKey: String, dates: String, onlyIfChanged: Bool = false, limit n: Int = 300) async throws -> Scoreboard {
        let limit = leagueKey.hasPrefix("football/college") || leagueKey.contains("college-basketball") ? "&groups=50&limit=\(n)" : "&limit=\(n)"
        let j = try await getFast(leagueKey, "scoreboard?dates=\(dates)\(limit)", onlyIfChanged: onlyIfChanged)
        let league = j["leagues"][0]
        var games: [Game] = []
        for e in j["events"].array { games += Self.games(fromEvent: e, leagueKey: leagueKey) }
        return Scoreboard(games: Self.inOrder(games),
                          seasonEnd: ESPNDate.parse(league["season"]["endDate"].string),
                          seasonStart: ESPNDate.parse(league["season"]["startDate"].string),
                          logo: league["logos"][0]["href"].url)
    }

    // MARK: - Event → Game mapping

    static func games(fromEvent e: J, leagueKey: String) -> [Game] {
        var comps = e["competitions"].array
        // Tennis nests matches under groupings (men's singles, women's singles...).
        for g in e["groupings"].array { comps += g["competitions"].array }
        let multi = comps.count > 1
        let games = comps.compactMap { c in game(c, event: e, leagueKey: leagueKey, multi: multi) }
        // Rest-gaps (golf): an event with no competitions at all (LIV Match Play ships exactly that)
        // used to vanish from the board silently. Keep an honest placeholder instead: the event
        // exists; its field simply is not in this feed.
        if games.isEmpty, leagueKey.hasPrefix("golf"), let eid = e["id"].string {
            let type = e["status"]["type"]
            var state = GameState(rawValue: type["state"].string ?? "pre") ?? .unknown
            if (type["name"].string ?? "").contains("POSTPONED") { state = .postponed }
            var g = Game(id: eid, eventId: eid, leagueKey: leagueKey,
                         date: ESPNDate.parse(e["date"].string) ?? Date(),
                         name: e["name"].string ?? "",
                         eventName: nil,
                         note: (e["name"].string ?? "").lowercased().contains("match play") ? "Match play" : "Field not published",
                         state: state,
                         statusDetail: type["detail"].string ?? "", shortDetail: type["shortDetail"].string ?? "",
                         clock: nil, period: nil, competitors: [], broadcast: nil,
                         venue: e["venue"]["displayName"].string, situation: nil, clockSeconds: nil, fetchedAt: Date())
            g.statusName = type["name"].string
            return [g]
        }
        return games
    }

    static func game(_ c: J, event e: J, leagueKey: String, multi: Bool) -> Game? {
        guard let id = c["id"].string ?? e["id"].string else { return nil }
        let status = c["status"].exists ? c["status"] : e["status"]
        let type = status["type"]
        let stateRaw = type["state"].string ?? "pre"
        var state = GameState(rawValue: stateRaw) ?? .unknown
        if (type["name"].string ?? "").contains("POSTPONED") || (type["name"].string ?? "").contains("CANCELED") { state = .postponed }

        var possessionFlag: String? = nil   // nba-gaps: competitor id flagged `possession` in the header
        let competitors: [Competitor] = c["competitors"].array.map { x in
            let t = x["team"].exists ? x["team"] : x["athlete"]
            let isAthlete = !x["team"].exists
            let logo = t["logo"].url ?? t["logos"][0]["href"].url ?? t["flag"]["href"].url
                ?? Self.badgeFallback(name: t["displayName"].string, leagueKey: leagueKey)
            let headshot = t["headshot"]["href"].url ?? t["headshot"].url
            let record = x["records"][0]["summary"].string ?? x["record"][0]["displayValue"].string ?? x["record"].string
            let seed = x["curatedRank"]["current"].int.flatMap { $0 < 99 ? String($0) : nil } ?? x["seed"].string
            // cricket-gaps: a cricket linescore's displayValue is the PERIOD NUMBER (1, 2) — the old line
            // rendered "1 2" as the score. The innings score is runs/wickets from the entry itself; a
            // side that fielded that innings keeps an empty cell so the strip stays column-aligned.
            let lines: [String] = leagueKey.hasPrefix("cricket/")
                ? x["linescores"].array.map { l in
                    (l["isBatting"].bool == true || (l["runs"].int ?? 0) > 0 || (l["wickets"].int ?? 0) > 0)
                        ? "\(l["runs"].int ?? 0)/\(l["wickets"].int ?? 0)" : ""
                  }
                : x["linescores"].array.compactMap { $0["displayValue"].string ?? $0["value"].string }
            let tbs = x["linescores"].array.map { l -> String in l["tiebreak"].int.map(String.init) ?? "" }
            // Doubles: no team/athlete, a roster of two players with their own flags.
            let roster = x["roster"]
            if !x["team"].exists, !x["athlete"].exists, roster.exists {
                let players = roster["athletes"].array
                let flags = players.compactMap { $0["flag"]["href"].url }
                let lastNames = players.map { p -> String in
                    let full = p["displayName"].string ?? p["shortName"].string ?? ""
                    let short = p["shortName"].string ?? full
                    // "A. Herrero Linana" -> "Herrero Linana"
                    if let dot = short.firstIndex(of: "."), short.distance(from: short.startIndex, to: dot) <= 2 {
                        return String(short[short.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
                    }
                    return full.split(separator: " ").last.map(String.init) ?? full
                }
                let pair = lastNames.filter { !$0.isEmpty }.joined(separator: " / ")
                var comp = Competitor(
                    id: x["id"].string ?? UUID().uuidString,
                    name: roster["displayName"].string ?? pair,
                    shortName: pair.isEmpty ? (roster["shortDisplayName"].string ?? "") : pair,
                    abbreviation: lastNames.map { String($0.prefix(3)).uppercased() }.joined(separator: "/"),
                    logoURL: flags.first, homeAway: x["homeAway"].string, score: x["score"].displayValue,
                    isWinner: x["winner"].bool,
                    seed: x["curatedRank"]["current"].int.flatMap { $0 < 99 ? String($0) : nil } ?? x["seed"].string,
                    order: x["order"].int,
                    linescores: lines, isAthlete: true)
                comp.tiebreaks = tbs
                comp.flags = flags
                comp.pairName = pair
                return comp
            }
            var comp = Competitor(
                id: x["id"].string ?? t["id"].string ?? UUID().uuidString,
                name: t["displayName"].string ?? t["fullName"].string ?? t["name"].string ?? "",
                shortName: Self.shortTeamName(t),
                abbreviation: t["abbreviation"].string ?? Self.athleteAbbrev(t["displayName"].string ?? t["shortName"].string ?? ""),
                logoURL: logo, headshotURL: headshot,
                colorHex: t["color"].string, altColorHex: t["alternateColor"].string,
                homeAway: x["homeAway"].string,
                score: x["score"].displayValue,
                isWinner: x["winner"].bool,
                record: record, seed: seed, order: x["order"].int,
                linescores: lines, isAthlete: isAthlete)
            if tbs.contains(where: { !$0.isEmpty }) { comp.tiebreaks = tbs }
            // Build 25: timeouts left — the summary header's own count, else the scoreboard situation (NFL).
            let side = x["homeAway"].string == "home" ? "homeTimeouts" : "awayTimeouts"
            comp.timeoutsLeft = x["timeoutsRemaining"].int ?? c["situation"][side].int
            // nba-gaps: the header flags the team on the ball per competitor (the summary often has no
            // `situation` at all); remembered here, applied to the situation below.
            if x["possession"].bool == true { possessionFlag = comp.id }
            // Rest-gaps: record splits (total first, then the home / road lines) where the feed lists them.
            let recs = x["records"].array.compactMap { $0["summary"].string }
            if recs.count > 1 { comp.recordLines = recs }
            // Rest-gaps (baseball): the competition's own hit / error counters.
            comp.hits = x["hits"].int
            comp.errors = x["errors"].int
            if leagueKey.hasPrefix("baseball") {
                let lh = x["linescores"].array.map { $0["hits"].int }
                if lh.contains(where: { $0 != nil }) { comp.lineHits = lh.map { $0 ?? 0 } }
                let le = x["linescores"].array.map { $0["errors"].int }
                if le.contains(where: { $0 != nil }) { comp.lineErrors = le.map { $0 ?? 0 } }
            }
            // Rest-gaps (tennis): who serves the current game.
            if x["possession"].bool == true { comp.serving = true }
            // Rest-gaps (golf): rounds 1-4 only — playoff holes arrive as extra periods (5, 402…) and are
            // not rounds. Hole cards ride inside each round's own linescores where the tour's feed has them.
            if leagueKey.hasPrefix("golf/") {
                let rounds: [GolfRound] = x["linescores"].array.compactMap { r in
                    guard let p = r["period"].int, (1...4).contains(p) else { return nil }
                    let holes: [GolfHole] = r["linescores"].array.compactMap { h in
                        guard let hn = h["period"].int else { return nil }
                        return GolfHole(hole: hn, strokes: h["value"].int,
                                        scoreType: h["scoreType"]["displayValue"].string ?? h["displayValue"].string ?? "")
                    }
                    return GolfRound(number: p, strokes: r["value"].int,
                                     toPar: r["displayValue"].string ?? "", holes: holes)
                }
                if !rounds.isEmpty { comp.rounds = rounds.sorted { $0.number < $1.number } }
            }
            // Rest-gaps (MMA): a linescore whose own linescores nest inside it is a judge's card (its
            // displayValue is the judge's total, "89.0" — meaningless bare). Lift the rounds out and
            // clear the flat lines so nothing renders the bare totals.
            if leagueKey.hasPrefix("mma/") {
                let nested = x["linescores"].array.filter { !$0["linescores"].array.isEmpty }
                if !nested.isEmpty {
                    comp.judgeCards = nested.map { j in j["linescores"].array.compactMap { $0["value"].int } }
                    comp.judgeTotals = nested.compactMap { $0["value"].int }
                    comp.linescores = []
                }
            }
            return comp
        }
        .sorted { ($0.homeAway == "away" ? 0 : 1, $0.order ?? 0) < ($1.homeAway == "away" ? 0 : 1, $1.order ?? 0) }

        var note = c["notes"][0]["headline"].string ?? c["altGameNote"].string
        if note == nil, multi { note = c["type"]["abbreviation"].string ?? c["type"]["text"].string }

        let s = c["situation"]
        var situation: Situation? = s.exists ? Situation(
            downDistance: s["downDistanceText"].string ?? s["shortDownDistanceText"].string,
            possessionTeamId: s["possession"].string,
            balls: s["balls"].int, strikes: s["strikes"].int, outs: s["outs"].int,
            onFirst: s["onFirst"].bool, onSecond: s["onSecond"].bool, onThird: s["onThird"].bool,
            lastPlay: s["lastPlay"]["text"].string) : nil
        // nba-gaps: fall back to the per-competitor possession flag (basketball headers carry no situation).
        if situation?.possessionTeamId == nil, let pf = possessionFlag {
            if situation == nil {
                situation = Situation(downDistance: nil, possessionTeamId: pf, balls: nil, strikes: nil,
                                      outs: nil, onFirst: nil, onSecond: nil, onThird: nil, lastPlay: nil)
            } else { situation?.possessionTeamId = pf }
        }

        let broadcast = c["broadcast"].string ?? c["broadcasts"][0]["names"][0].string
            ?? c["geoBroadcasts"][0]["media"]["shortName"].string

        var game = Game(
            id: id, eventId: e["id"].string ?? id, leagueKey: leagueKey,
            date: ESPNDate.parse(c["date"].string ?? c["startDate"].string ?? e["date"].string) ?? Date(),
            name: e["name"].string ?? "",
            eventName: multi ? e["name"].string : nil,
            note: note,
            state: state,
            statusDetail: type["detail"].string ?? type["description"].string ?? "",
            shortDetail: type["shortDetail"].string ?? type["detail"].string ?? "",
            clock: status["displayClock"].string,
            period: status["period"].int,
            competitors: competitors, broadcast: broadcast,
            venue: c["venue"]["fullName"].string ?? e["venue"]["displayName"].string,
            situation: situation,
            clockSeconds: status["clock"].double ?? Self.clockSeconds(status["displayClock"].string, soccer: leagueKey.hasPrefix("soccer/")),
            fetchedAt: Date())
        game.statusName = type["name"].string
        // volleyball-gaps: set-winner flags from the set scores (the feed carries none) — every set of
        // a finished match, and all but the in-progress set of a live one.
        if leagueKey.hasPrefix("volleyball/"), game.competitors.count == 2 {
            let a = game.competitors[0].linescores, b = game.competitors[1].linescores
            let n = min(a.count, b.count)
            if n > 0 {
                var wa: [Bool] = [], wb: [Bool] = []
                for i in 0..<n {
                    let decided = game.state == .post || i < n - 1
                    let x = Int(a[i]) ?? -1, y = Int(b[i]) ?? -1
                    wa.append(decided && x > y); wb.append(decided && y > x)
                }
                game.competitors[0].setWins = wa; game.competitors[1].setWins = wb
            }
        }
        // Rest-gaps (tennis): the round and the court ride on the competition, not the event.
        if leagueKey.hasPrefix("tennis/") {
            game.roundName = c["round"]["displayName"].string
            game.venueCourt = c["venue"]["court"].string
        }
        // Rest-gaps (MMA): the finish, from the bout's own event log — the winner entry names the method
        // ("Unofficial Winner Kotko" / "… Submission" / "… Decision"); the rest of the log worth showing
        // is the action (knockdowns, takedowns, submission attempts, reversals), in feed order. A belt on
        // either athlete's accolades makes it a title fight; the format says how many rounds were set.
        if leagueKey.hasPrefix("mma/") {
            let log = c["details"].array.compactMap { $0["type"]["text"].string }
            for t in log where t.hasPrefix("Unofficial Winner") {
                let m = t.replacingOccurrences(of: "Unofficial Winner ", with: "")
                game.finishMethod = m == "Kotko" ? "KO/TKO" : m
            }
            let notable = log.filter { ["Knockdown", "Takedown", "Submission Attempt", "Reversal"].contains($0) }
            if !notable.isEmpty { game.fightLog = notable }
            let belts = c["competitors"].array.contains { x in
                (x["athlete"]["accolades"].array + x["accolades"].array).contains {
                    ($0["type"].string ?? "").lowercased().contains("belt") || ($0["name"].string ?? "").lowercased().contains("title")
                }
            }
            if belts { game.titleFight = true }
            game.scheduledRounds = c["format"]["regulation"]["periods"].int
        }
        // Build 10: goals listed on the scoreboard (soccer), for the scorer lines on Home rows.
        if leagueKey.hasPrefix("soccer/") {
            let goals: [RowGoal] = c["details"].array.compactMap { d in
                guard d["scoringPlay"].bool == true, let tid = d["team"]["id"].string else { return nil }
                let who = d["athletesInvolved"][0]
                let name = who["shortName"].string ?? who["displayName"].string ?? ""
                guard !name.isEmpty else { return nil }
                return RowGoal(teamId: tid, name: name, minute: d["clock"]["displayValue"].string ?? "",
                               ownGoal: d["ownGoal"].bool ?? false, penalty: d["penaltyKick"].bool ?? false)
            }
            if !goals.isEmpty { game.goals = goals }
            // Build 20 (owner 11:32): red cards per team for the small red-card mark by the score.
            var reds: [String: Int] = [:]
            for d in c["details"].array where d["redCard"].bool == true { if let t = d["team"]["id"].string { reds[t, default: 0] += 1 } }
            if !reds.isEmpty { game.redCards = reds }
        }
        return game
    }

    /// "Kimi Antonelli" -> "ANT" (F1 / tennis style three-letter code).
    /// Short team name for headers: college names ("Loyola Marymount Lions") use the school ("Loyola Marymount")
    /// when the short name is long; pro names ("Lakers", "Man United") stay as they are.
    static func shortTeamName(_ t: J) -> String {
        let short = t["shortDisplayName"].string ?? t["shortName"].string ?? t["displayName"].string ?? ""
        if short.count > 15, let loc = t["location"].string, !loc.isEmpty, loc.count < short.count, short.hasPrefix(loc) { return loc }
        return short
    }

    static func athleteAbbrev(_ name: String) -> String {
        let last = name.split(separator: " ").last.map(String.init) ?? name
        return String(last.folding(options: .diacriticInsensitive, locale: nil).prefix(3)).uppercased()
    }

    // MARK: - Summary (game page)

    /// Build 10: the game summary's header has no raw `clock`, only "67'", "45'+4'" (football) or "4:12" (others):
    /// seconds from that text, so the game page's clock ticks like the Home rows.
    static func clockSeconds(_ display: String?, soccer: Bool) -> Double? {
        guard let d = display?.trimmingCharacters(in: .whitespaces), !d.isEmpty else { return nil }
        if soccer {
            let parts = d.replacingOccurrences(of: "'", with: "").split(separator: "+").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard let base = parts.first, base > 0 else { return nil }
            // "67'" is the 67th minute: it starts at 66:00 (the feed shows it as soon as the minute begins).
            let extra = parts.count > 1 ? max(0, parts[1] - 1) * 60 : 0
            return parts.count > 1 ? base * 60 + extra : (base - 1) * 60 + extra
        }
        let mmss = d.split(separator: ":").compactMap { Double($0) }
        if mmss.count == 2 { return mmss[0] * 60 + mmss[1] }
        if mmss.count == 1 { return mmss[0] }
        return nil
    }

    /// Ball spot from yards-to-endzone and the possessing team: "BAL 15" on their side, "PIT 23" on the other, "50" midfield.
    static func spotText(yte: Int?, teamId: String?, game: Game) -> String? {
        guard let yte, let tid = teamId, game.competitors.count == 2 else { return nil }
        if yte > 50 { return game.competitors.first { $0.id == tid }.map { "\($0.abbreviation) \(100 - yte)" } }
        if yte == 50 { return "50" }
        return game.competitors.first { $0.id != tid }.map { "\($0.abbreviation) \(yte)" }
    }

    /// Build 25 (owner IMG_9061/62): timeouts and the break line, from the summary only (real data, never guessed).
    ///  • timeouts left per team: header `timeoutsRemaining`, else the summary `situation` (NFL);
    ///  • `timeoutBy`: the latest play (basketball/hockey `plays`, NFL current drive) is a timeout — its team, "" for official/TV;
    ///  • `breakLeaders`: at a break (halftime / end of a period), each team's top scorer from the box score.
    static func applyBreakInfo(_ game: inout Game, _ j: J) {
        let sit = j["situation"]
        for i in game.competitors.indices where game.competitors[i].timeoutsLeft == nil {
            let key = game.competitors[i].homeAway == "home" ? "homeTimeouts" : "awayTimeouts"
            if let n = sit[key].int { game.competitors[i].timeoutsLeft = n }
        }
        game.timeoutBy = nil
        if game.isLive {
            let plays = j["plays"].array
            let last: J? = plays.last ?? j["drives"]["current"]["plays"].array.last
            if let p = last {
                let kind = ((p["type"]["text"].string ?? "") + " " + (p["shortDescription"].string ?? "")).lowercased()
                if kind.contains("timeout") && !kind.contains("end") {
                    let low = kind + " " + (p["text"].string ?? "").lowercased()
                    let official = low.contains("official") || low.contains("tv timeout") || low.contains("media")
                    game.timeoutBy = official ? "" : (p["team"]["id"].string ?? "")
                }
            }
        }
        game.breakLeaders = nil
        guard GameText.breakState(game) != nil else { return }
        var out: [String: String] = [:]
        for t in j["boxscore"]["players"].array {
            guard let tid = t["team"]["id"].string else { continue }
            let block = t["statistics"][0]
            let labels = block["labels"].array.compactMap(\.string)
            guard let pi = labels.firstIndex(of: "PTS") ?? labels.firstIndex(of: "G") else { continue }
            var best: (String, Int)? = nil
            for a in block["athletes"].array {
                let st = a["stats"].array.compactMap(\.string)
                guard pi < st.count, let v = Int(st[pi]), v > 0 else { continue }
                if best == nil || v > best!.1 { best = (a["athlete"]["shortName"].string ?? a["athlete"]["displayName"].string ?? "", v) }
            }
            if let b = best, !b.0.isEmpty { out[tid] = "\(b.0) \(b.1)" }
        }
        if !out.isEmpty { game.breakLeaders = out }
    }

    /// Rest-gaps: the summary endpoint does not exist for the individual sports (tennis answers 400,
    /// golf / MMA / racing 404 "Summary not supported") — their pages render from the scoreboard, so
    /// callers gate on this instead of spending the doomed request on every open and prefetch.
    public static func summarySupported(_ leagueKey: String) -> Bool {
        !(leagueKey.hasPrefix("tennis/") || leagueKey.hasPrefix("golf/") || leagueKey.hasPrefix("mma/") || leagueKey.hasPrefix("racing/"))
    }

    public func summary(_ leagueKey: String, eventId: String, base: Game?, onlyIfChanged: Bool = false) async throws -> GameDetail {
        let j = try await getFast(leagueKey, "summary?event=\(eventId)", onlyIfChanged: onlyIfChanged)
        let header = j["header"]
        guard var game = Self.games(fromEvent: header, leagueKey: leagueKey).first ?? base else { throw ClientError.http(0) }
        if let base {
            // Header lacks some fields the scoreboard has (broadcast, note); keep them.
            if game.broadcast == nil { game.broadcast = base.broadcast }
            if game.note == nil { game.note = base.note }
            if game.situation == nil { game.situation = base.situation }
        }
        Self.applyBreakInfo(&game, j)
        if let pn = j["format"]["regulation"]["displayName"].string, !pn.isEmpty { game.periodName = pn }
        let homeId = game.home?.id, awayId = game.away?.id

        // Team stats (paired bars)
        var teamStats: [TeamStat] = []
        let bt = j["boxscore"]["teams"].array
        let homeT = bt.first { $0["homeAway"].string == "home" || $0["team"]["id"].string == homeId }
        let awayT = bt.first { $0["homeAway"].string == "away" || $0["team"]["id"].string == awayId }
        if let homeT, let awayT {
            // rugby-gaps: union + league nest the WHOLE stat set inside one "general" entry (35 / 26
            // stats) — paired flat, that is a single phantom bar. Expand nested stats into entries of
            // their own for the rugby leagues only; every other sport's flat statistics are untouched.
            func flat(_ t: J) -> [J] {
                guard leagueKey.hasPrefix("rugby") else { return t["statistics"].array }
                return t["statistics"].array.flatMap { e in
                    e["stats"].array.isEmpty ? [e] : e["stats"].array.map { st in
                        J(["name": st["name"].string ?? "", "displayValue": st["displayValue"].string ?? "",
                           "value": st["value"].double ?? 0, "label": st["displayName"].string ?? "",
                           "abbreviation": st["abbreviation"].string ?? ""] as [String: Any])
                    }
                }
            }
            let a = Dictionary(flat(awayT).map { ($0["name"].string ?? "", $0) }, uniquingKeysWith: { x, _ in x })
            for h in flat(homeT) {
                guard let key = h["name"].string, let av = a[key] else { continue }
                var hd = h["displayValue"].string ?? "", ad = av["displayValue"].string ?? ""
                var hv = Double(hd.split(separator: "-").first ?? "") ?? h["value"].double ?? 0
                var avv = Double(ad.split(separator: "-").first ?? "") ?? av["value"].double ?? 0
                if key == "possession" || key == "territory" {
                    // The feed's fractions are real for union (0.550 = 55%) but arrive degraded as
                    // 0.000 for BOTH NRL sides — never print the fake zeros; omit the pair instead.
                    if leagueKey.hasPrefix("rugby-league"), hv == 0, avv == 0 { continue }
                    if hv > 0, hv <= 1 { hd = "\(Int((hv * 100).rounded()))%"; hv *= 100 }
                    if avv > 0, avv <= 1 { ad = "\(Int((avv * 100).rounded()))%"; avv *= 100 }
                }
                teamStats.append(TeamStat(key: key, label: h["label"].string ?? h["abbreviation"].string ?? key,
                                          away: ad, home: hd, awayValue: avv, homeValue: hv))
            }
        }

        // Plays
        var plays: [Play] = []
        func play(_ p: J, key: Bool) -> Play {
            var x = Play(id: p["id"].string ?? UUID().uuidString,
                 text: p["text"].string ?? p["shortText"].string ?? "",
                 clock: p["clock"]["displayValue"].string ?? p["time"]["displayValue"].string ?? "",
                 period: p["period"]["number"].int,
                 teamId: p["team"]["id"].string,
                 isScoring: p["scoringPlay"].bool ?? false,
                 isKey: key || (p["scoringPlay"].bool ?? false) || (p["priority"].bool ?? false),
                 awayScore: p["awayScore"].int, homeScore: p["homeScore"].int,
                 kind: p["type"]["text"].string)
            // nba-gaps: the fields the audit found in the payload but unparsed — play type id (timeout /
            // challenge / review badges + Key Plays), shot location (sentinel-filtered), participants
            // (tap-through) and the real-world clock.
            x.typeId = p["type"]["id"].string
            if let cx = p["coordinate"]["x"].double, let cy = p["coordinate"]["y"].double, abs(cx) < 1000, abs(cy) < 1000 {
                x.shotX = cx; x.shotY = cy
            }
            x.shootingPlay = p["shootingPlay"].bool
            x.scoreValue = p["scoreValue"].int
            let parts = p["participants"].array.compactMap { $0["athlete"]["id"].string }
            if !parts.isEmpty { x.participantIds = parts }
            if let w = p["wallclock"].string { x.wallclock = Self.isoWall.date(from: w) }
            if x.isBreakEvent { x.isKey = true }
            // nfl-gaps: down & distance + ball spot from the play's start situation, the yards it gained,
            // its structured penalty and turnover flag (football feeds; nil elsewhere). Period boundaries
            // and the two-minute warning anchor Key Plays, like half/full time do for soccer.
            if let kt = x.kind, ["Two-minute warning", "End of Half", "End Period", "End of Game"].contains(kt) { x.isKey = true }
            let st = p["start"]
            if let down = st["down"].int, down > 0, let dist = st["distance"].int {
                let ord = [1: "1st", 2: "2nd", 3: "3rd", 4: "4th"][down] ?? "\(down)th"
                let yte = st["yardsToEndzone"].int
                x.downText = "\(ord) & \(yte.map { dist >= $0 ? "Goal" : "\(dist)" } ?? "\(dist)")"
                x.spotText = Self.spotText(yte: yte, teamId: x.teamId, game: game)
            }
            x.yards = p["statYardage"].int
            if p["penalty"].exists {
                x.penaltyName = p["penalty"]["type"]["text"].string
                x.penaltyYards = p["penalty"]["yards"].int
                x.penaltyStatus = p["penalty"]["status"]["text"].string
            } else if p["isPenalty"].bool == true {
                // College feeds flag the penalty but carry no structured object — the flag line still
                // renders, with the detail left in the play text where the feed puts it.
                x.penaltyName = x.kind ?? "Penalty"
            }
            if p["isTurnover"].bool == true { x.isTurnover = true }
            // Rest-gaps: the play's own extras, where the feed carries them (nil everywhere else).
            x.isShot = p["shootingPlay"].bool ?? false
            let coord = p["coordinate"].exists ? p["coordinate"] : p["pitchCoordinate"]
            x.x = coord["x"].double; x.y = coord["y"].double
            if let st = p["strength"]["abbreviation"].string ?? p["strength"]["text"].string {
                x.strength = st == "power-play" ? "PP" : st == "short-handed" ? "SH" : st == "even-strength" ? "EV" : st
            }
            let partsRG: [PlayPart] = p["participants"].array.compactMap { q in
                guard let n = q["athlete"]["shortName"].string ?? q["athlete"]["displayName"].string else { return nil }
                return PlayPart(name: n, role: q["type"].string ?? "")
            }
            if !partsRG.isEmpty { x.parts = partsRG }
            if let pt = p["type"]["penaltyType"].string {
                x.penalty = [pt, p["type"]["penaltyMinutes"].string.map { "\($0) min" }, p["type"]["text"].string]
                    .compactMap { $0 }.joined(separator: " · ")
            }
            if leagueKey.hasPrefix("baseball") {
                if let pt = p["pitchType"]["text"].string {
                    x.pitch = [pt, p["pitchVelocity"].int.map { "\($0) mph" }].compactMap { $0 }.joined(separator: " · ")
                }
                let rc = p["resultCount"]
                if rc.exists {
                    x.count = "\(rc["balls"].int ?? 0)-\(rc["strikes"].int ?? 0)"
                }
            }
            return x
        }
        if j["plays"].exists {
            plays = j["plays"].array.map { play($0, key: false) }
        } else if j["drives"]["previous"].exists {
            for d in j["drives"]["previous"].array {
                let teamId = d["team"]["id"].string
                for p in d["plays"].array {
                    var x = play(p, key: false)
                    if x.teamId == nil { x.teamId = teamId; x.spotText = x.spotText ?? Self.spotText(yte: p["start"]["yardsToEndzone"].int, teamId: teamId, game: game) }
                    plays.append(x)
                }
            }
        } else if j["keyEvents"].exists || j["commentary"].exists {
            // Soccer: commentary is the full feed, keyEvents the highlights.
            let names: [String: String] = Dictionary(game.competitors.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
            let keyIds = Set(j["keyEvents"].array.compactMap { $0["id"].string })
            let commentary = j["commentary"].array
            if commentary.isEmpty {
                plays = j["keyEvents"].array.map { play($0, key: true) }
            } else {
                plays = commentary.map { c in
                    let p = c["play"]
                    let teamName = p["team"]["displayName"].string
                    return Play(id: p["id"].string ?? "c\(c["sequence"].int ?? 0)",
                                text: c["text"].string ?? p["text"].string ?? "",
                                clock: c["time"]["displayValue"].string ?? "",
                                period: p["period"]["number"].int,
                                teamId: p["team"]["id"].string ?? teamName.flatMap { names[$0] },
                                isScoring: p["scoringPlay"].bool ?? false,
                                isKey: keyIds.contains(p["id"].string ?? "-"),
                                awayScore: nil, homeScore: nil,
                                kind: p["type"]["text"].string)
                }
                // Keep key events that commentary missed, slotted in by match minute so the feed
                // stays chronological (appending them put old, often blank, events on top).
                let have = Set(plays.map(\.id))
                var keys: [Int] = []
                var last = 0
                for p in plays { last = Self.minuteKey(p.clock) ?? last; keys.append(last) }
                for k in j["keyEvents"].array where !have.contains(k["id"].string ?? "") {
                    let x = play(k, key: true)
                    let mk = Self.minuteKey(x.clock) ?? last
                    let at = (keys.lastIndex(where: { $0 <= mk }).map { $0 + 1 }) ?? 0
                    plays.insert(x, at: at); keys.insert(mk, at: at)
                }
            }
        }
        if let s = j["scoringPlays"].array.first, s.exists {
            let ids = Set(j["scoringPlays"].array.compactMap { $0["id"].string })
            plays = plays.map { var p = $0; if ids.contains(p.id) { p.isKey = true; p.isScoring = true }; return p }
        }
        plays.reverse() // newest first

        // Scorers (soccer header line)
        var scorers: [String: [String]] = [:]
        for k in j["keyEvents"].array where k["scoringPlay"].bool == true {
            guard let tid = k["team"]["id"].string else { continue }
            let who = k["participants"][0]["athlete"]["displayName"].string ?? ""
            let short = who.split(separator: " ").count > 1 ? "\(who.prefix(1)). \(who.split(separator: " ").dropFirst().joined(separator: " "))" : who
            scorers[tid, default: []].append("\(short) \(k["clock"]["displayValue"].string ?? "")")
        }

        // Goals list (soccer): scorer, assist, running score. Works for every competition the summary covers (cups too).
        var goals: [GoalEvent] = []
        if true {
            let homeId = j["header"]["competitions"][0]["competitors"].array.first { $0["homeAway"].string == "home" }?["id"].string
            var h = 0, a = 0
            for k in j["keyEvents"].array where k["scoringPlay"].bool == true {
                guard let tid = k["team"]["id"].string else { continue }
                let type = (k["type"]["text"].string ?? "").lowercased()
                let own = type.contains("own goal")
                if tid == homeId { h += 1 } else { a += 1 }
                let parts = k["participants"].array
                let who = parts.first?["athlete"]["displayName"].string ?? ""
                let assist = parts.count > 1 && !own && !type.contains("penalty") ? parts[1]["athlete"]["displayName"].string : nil
                goals.append(GoalEvent(id: k["id"].string ?? "g\(goals.count)", teamId: tid, clock: k["clock"]["displayValue"].string ?? "",
                                       scorer: who, scorerId: parts.first?["athlete"]["id"].string, assist: assist,
                                       ownGoal: own, penalty: type.contains("penalty"), homeScore: h, awayScore: a))
            }
        }

        // Lineups (soccer)
        let lineups: [Lineup] = j["rosters"].array.map { r in
            let players: [LineupPlayer] = r["roster"].array.map { p in
                let a = p["athlete"]
                let events = p["plays"].array
                let sub = events.first { $0["substitution"].bool == true }
                let replaced = (p["subbedInFor"]["athlete"]["displayName"].string)
                return LineupPlayer(
                    id: a["id"].string ?? UUID().uuidString,
                    name: a["displayName"].string ?? "",
                    shortName: a["shortName"].string ?? a["displayName"].string ?? "",
                    jersey: p["jersey"].string ?? "",
                    position: p["position"]["abbreviation"].string ?? "",
                    formationPlace: p["formationPlace"].int ?? 0,
                    starter: p["starter"].bool ?? false,
                    subbedIn: p["subbedIn"].bool ?? false,
                    subbedOut: p["subbedOut"].bool ?? false,
                    subMinute: sub?["clock"]["displayValue"].string,
                    replacedName: replaced,
                    yellowCard: events.contains { $0["yellowCard"].bool == true },
                    redCard: events.contains { $0["redCard"].bool == true },
                    goals: LineupGoalCount.goals(events),
                    headshotURL: a["headshot"]["href"].url,
                    assists: LineupGoalCount.assists(events),
                    ownGoals: LineupGoalCount.ownGoals(events))
            }
            return Lineup(teamId: r["team"]["id"].string ?? "", formation: r["formation"].string, players: players)
        }

        // Box score (US sports)
        var box: [BoxScoreTable] = []
        let liveNow = j["header"]["competitions"][0]["status"]["type"]["state"].string == "in"
        for team in j["boxscore"]["players"].array {
            let tid = team["team"]["id"].string ?? ""
            // Build 25 (owner IMG_9050): who is on the court now — only for a live basketball game, only when it
            // adds up to exactly 5, never guessed (see OnCourt).
            let court: Set<String>? = (liveNow && leagueKey.hasPrefix("basketball"))
                ? OnCourt.basketball(teamId: tid, athletes: team["statistics"][0]["athletes"].array, plays: j["plays"].array,
                                     relay: j["i24"]["onCourt"][tid].array.compactMap(\.string))
                : nil
            for group in team["statistics"].array {
                let labels = group["labels"].array.compactMap(\.string)
                let athletes = group["athletes"].array
                func row(_ a: J) -> BoxScoreRow {
                    var r = BoxScoreRow(id: a["athlete"]["id"].string ?? UUID().uuidString,
                                    name: a["athlete"]["shortName"].string ?? a["athlete"]["displayName"].string ?? "",
                                    values: a["stats"].array.compactMap(\.string),
                                    headshotURL: a["athlete"]["headshot"]["href"].url,
                                    jersey: a["athlete"]["jersey"].string ?? a["jersey"].string,
                                    onCourt: court.map { $0.contains(a["athlete"]["id"].string ?? "-") })
                    // nba-gaps: position + ejection ride along; a did-not-play athlete keeps his reason
                    // instead of vanishing with the empty-stats filter.
                    r.position = a["athlete"]["position"]["abbreviation"].string
                    if a["ejected"].bool == true { r.ejected = true }
                    // Only `didNotPlay` discriminates: `reason` ("COACH'S DECISION") rides on every
                    // athlete in the feed, played or not — it is only the DNP row's display text.
                    if a["didNotPlay"].bool == true { r.dnpReason = a["reason"].string ?? "Did not play" }
                    return r
                }
                func rows(_ list: [J]) -> [BoxScoreRow] { list.map(row).filter { !$0.values.isEmpty } }
                // nba-gaps: the feed's own totals line for the group, aligned with the labels.
                let totals = group["totals"].array.compactMap(\.string)
                let title = group["name"].string?.capitalized ?? ""
                if leagueKey.hasPrefix("basketball") {
                    // b42 (owner 16:30, official NBA app layout — replaces the 16:19 spec): STARTERS = the five
                    // starters; BENCH = every other player on the game roster, played or not (00:00 and zeros), with
                    // no "Did Not Play" split during the game (after the final a DNP player keeps his reason on his
                    // row); the team line is its own TOTALS table at the bottom.
                    let post = j["header"]["competitions"][0]["status"]["type"]["state"].string == "post"
                    let st = athletes.filter { $0["starter"].bool == true }
                    let bn = athletes.filter { $0["starter"].bool != true }
                    box.append(BoxScoreTable(teamId: tid, title: "Starters", labels: labels, rows: rows(st)))
                    box.append(BoxScoreTable(teamId: tid, title: "Bench", labels: labels, rows: bn.map { a -> BoxScoreRow in
                        var r = row(a)
                        if !(post && a["didNotPlay"].bool == true && r.values.isEmpty) { r.dnpReason = nil }
                        return r
                    }))
                    if !totals.isEmpty {
                        var t = BoxScoreTable(teamId: tid, title: "Totals", labels: labels, rows: [])
                        t.totals = totals
                        box.append(t)
                    }
                } else {
                    var t = BoxScoreTable(teamId: tid, title: title, labels: labels, rows: rows(athletes))
                    if !totals.isEmpty { t.totals = totals }
                    box.append(t)
                }
            }
        }
        box = box.map { BoxOrder.keyFirst($0, leagueKey: leagueKey) }

        // Rest-gaps (baseball): the feed groups team stats (Batting / Pitching / Fielding, each with its
        // own `stats` list). The flat pairing above reads the four group names as stats and produces
        // phantom rows; grouped feeds are paired per group instead, and StatsTab renders the groups.
        var statGroups: [TeamStatGroup] = []
        if let homeT, let awayT, homeT["statistics"].array.first?["stats"].exists == true {
            for hg in homeT["statistics"].array {
                guard let gname = hg["name"].string,
                      let ag = awayT["statistics"].array.first(where: { $0["name"].string == gname }) else { continue }
                let amap = Dictionary(ag["stats"].array.map { ($0["name"].string ?? "", $0) }, uniquingKeysWith: { x, _ in x })
                var rows: [TeamStat] = []
                for h in hg["stats"].array {
                    guard let key = h["name"].string, let av = amap[key] else { continue }
                    let hd = h["displayValue"].string ?? "", ad = av["displayValue"].string ?? ""
                    if hd.isEmpty && ad.isEmpty { continue }
                    rows.append(TeamStat(key: key, label: h["shortDisplayName"].string ?? h["displayName"].string ?? key,
                                         away: ad, home: hd,
                                         awayValue: Double(ad) ?? av["value"].double ?? 0,
                                         homeValue: Double(hd) ?? h["value"].double ?? 0))
                }
                if !rows.isEmpty { statGroups.append(TeamStatGroup(title: hg["displayName"].string ?? gname.capitalized, stats: rows)) }
            }
        }

        // Rest-gaps: win probability linked to its plays — the feed keys each point by playId.
        let wpByPlay: [String: Double] = Dictionary(j["winprobability"].array.compactMap { w in
            guard let pid = w["playId"].string, let v = w["homeWinPercentage"].double else { return nil }
            return (pid, v)
        }, uniquingKeysWith: { a, _ in a })
        if !wpByPlay.isEmpty { plays = plays.map { var p = $0; p.winPct = wpByPlay[p.id]; return p } }

        // Standings embedded in summary
        let standings = Self.standingsTables(fromGroups: j["standings"]["groups"].array, leagueKey: leagueKey, embedded: true)

        // Previous meetings / series
        var previous: [Game] = []
        for ev in j["seasonseries"][0]["events"].array {
            if var g = Self.game(ev, event: ev, leagueKey: leagueKey, multi: false), g.id != game.id {
                if g.state == .unknown { g.state = ev["statusType"]["state"].string.flatMap(GameState.init(rawValue:)) ?? .post }
                previous.append(g)
            }
        }
        // Build 19 (owner): NFL / NHL / MLB head-to-head from earlier seasons when this season has no meeting yet.
        // Not while live (no extra calls per poll); cached per pair for the session.
        if previous.isEmpty, game.state != .live, Self.pastMeetingLeagues.contains(leagueKey), let h = homeId, let a = awayId {
            previous = await pastMeetings(leagueKey, home: h, away: a, before: game.date, exclude: game.id)
        }
        var detail = GameDetail(game: game, teamStats: teamStats, plays: plays, lineups: lineups, boxScore: box,
                          standings: standings, previousMeetings: previous,
                          seriesSummary: j["seasonseries"][0]["summary"].string, scorers: scorers,
                          winProbability: {
                              let w = j["winprobability"].array.compactMap { $0["homeWinPercentage"].double }
                              return w.isEmpty ? nil : w
                          }(),
                          oddsProbs: {
                              // Soccer gaps #9: the first complete 1X2 line in the summary's odds array.
                              for o in j["odds"].array {
                                  guard let h = o["homeTeamOdds"]["odds"]["value"].double, let d = o["drawOdds"]["value"].double,
                                        let a = o["awayTeamOdds"]["odds"]["value"].double, h > 1, d > 1, a > 1 else { continue }
                                  let ih = 1 / h, idr = 1 / d, ia = 1 / a, t = ih + idr + ia
                                  return [ih / t, idr / t, ia / t]
                              }
                              return nil
                          }(),
                          videos: {
                              let v: [VideoClip] = j["videos"].array.compactMap { x in
                                  // b41 (owner: the game's clips never showed): every clip, any length (the full highlight runs > 150 s).
                                  guard let id = x["id"].string else { return nil }
                                  return VideoClip(id: id, title: x["headline"].string ?? "", duration: x["duration"].int ?? 0,
                                                   thumbnail: x["thumbnail"].url,
                                                   mp4: x["links"]["mobile"]["source"]["href"].url ?? x["links"]["source"]["HD"]["href"].url ?? x["links"]["source"]["href"].url,
                                                   web: x["links"]["web"]["href"].url, hls: x["links"]["source"]["HLS"]["href"].url)
                              }
                              return v.isEmpty ? nil : v
                          }(),
                          form: {
                              var f: [String: String] = [:]
                              for t in j["lastFiveGames"].array {
                                  guard let id = t["team"]["id"].string else { continue }
                                  f[id] = t["events"].array.compactMap { $0["gameResult"].string }.joined()
                              }
                              return f.isEmpty ? nil : f
                          }(),
                          formGames: {
                              // b38: the games behind the form letters (opponent, home / away, own score first, date).
                              var f: [String: [FormResult]] = [:]
                              for t in j["lastFiveGames"].array {
                                  guard let id = t["team"]["id"].string else { continue }
                                  let rows: [FormResult] = t["events"].array.compactMap { e in
                                      guard let r = e["gameResult"].string, !r.isEmpty, let o = e["opponent"]["displayName"].string else { return nil }
                                      let home = e["homeTeamId"].string.map { $0 == id } ?? (e["atVs"].string != "@")
                                      let hs = e["homeTeamScore"].string, aS = e["awayTeamScore"].string
                                      return FormResult(result: r.uppercased(), opponent: o, opponentAbbr: e["opponent"]["abbreviation"].string,
                                                        home: home, own: home ? hs : aS, opp: home ? aS : hs, date: ESPNDate.parse(e["gameDate"].string))
                                  }
                                  if !rows.isEmpty { f[id] = rows }
                              }
                              return f.isEmpty ? nil : f
                          }(),
                          goals: goals.isEmpty ? nil : goals,
                          leaders: {
                              var out: [String: [KeyLeader]] = [:]
                              for t in j["leaders"].array {
                                  guard let id = t["team"]["id"].string else { continue }
                                  var ls: [KeyLeader] = []
                                  // nfl-gaps: every category the feed lists, every athlete in it — the old
                                  // prefix(4) + .first cut the fifth category and the runners-up.
                                  for cat in t["leaders"].array {
                                      for a in cat["leaders"].array {
                                          guard let n = a["athlete"]["displayName"].string else { continue }
                                          ls.append(KeyLeader(title: cat["displayName"].string ?? cat["name"].string ?? "", name: n,
                                                              value: a["displayValue"].string ?? "", athleteId: a["athlete"]["id"].string,
                                                              headshot: a["athlete"]["headshot"]["href"].url))
                                      }
                                  }
                                  if !ls.isEmpty { out[id] = ls }
                              }
                              return out.isEmpty ? nil : out
                          }())
        // nba-gaps: the rest of the summary the audit found unparsed — injuries, game info, the recap
        // and the pickcenter line. All nil-tolerant: thinner leagues (FIBA / NBL) simply omit them.
        detail.injuries = {
            let list: [TeamInjuries] = j["injuries"].array.compactMap { t in
                guard let tid = t["team"]["id"].string else { return nil }
                let entries: [InjuryEntry] = t["injuries"].array.compactMap { e in
                    let a = e["athlete"]
                    guard let name = a["displayName"].string else { return nil }
                    let d = e["details"]
                    // b42 (owner IMG_9191): "Hamstring · Not Specified · Leg" → part, then a real detail / side; the broad
                    // region only when no part is named; "Not Specified" never shown.
                    let ns: (String?) -> String? = { v in
                        guard let v = v?.trimmingCharacters(in: .whitespaces), !v.isEmpty, v.lowercased() != "not specified" else { return nil }
                        return v
                    }
                    let part = ns(d["type"].string)
                    var parts = [part, ns(d["detail"].string), ns(d["side"].string)].compactMap { $0 }
                    if part == nil, let loc = ns(d["location"].string) { parts.insert(loc, at: 0) }
                    var seenPart = Set<String>()
                    parts = parts.filter { seenPart.insert($0.lowercased()).inserted }
                    return InjuryEntry(id: a["id"].string ?? name, name: name,
                                       status: e["status"].string ?? e["type"]["description"].string ?? "",
                                       detail: parts.isEmpty ? nil : parts.joined(separator: " · "),
                                       returnDate: d["returnDate"].string,
                                       headshot: a["headshot"]["href"].url)
                }
                return entries.isEmpty ? nil : TeamInjuries(teamId: tid, entries: entries)
            }
            return list.isEmpty ? nil : list
        }()
        let gi = j["gameInfo"]
        if gi.exists {
            let offs: [GameOfficial] = gi["officials"].array.compactMap { o in
                guard let n = o["displayName"].string ?? o["fullName"].string else { return nil }
                return GameOfficial(name: n, role: o["position"]["displayName"].string ?? o["position"]["name"].string)
            }
            if !offs.isEmpty { detail.officials = offs }
            detail.attendance = gi["attendance"].int
            detail.venueImage = gi["venue"]["images"][0]["href"].url
            detail.venueName = gi["venue"]["fullName"].string.flatMap { $0.isEmpty ? nil : $0 }
            let city = gi["venue"]["address"]["city"].string, st = gi["venue"]["address"]["state"].string
            let joined = [city, st].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
            detail.venueCity = joined.isEmpty ? nil : joined
        }
        if let h = j["article"]["headline"].string {
            let body = j["article"]["description"].string ?? ""
            detail.recap = GameRecap(headline: h, text: body)
        }
        if let pc = j["pickcenter"].array.first, pc.exists {
            var o = GameOdds()
            o.provider = pc["provider"]["name"].string
            o.details = pc["details"].string
            o.overUnder = pc["overUnder"].double
            o.awayMoneyLine = pc["awayTeamOdds"]["moneyLine"].int
            o.homeMoneyLine = pc["homeTeamOdds"]["moneyLine"].int
            if o.details != nil || o.overUnder != nil || o.awayMoneyLine != nil || o.homeMoneyLine != nil { detail.odds = o }
        }
        detail.athleteNames = {
            var m: [String: String] = [:]
            for t in j["boxscore"]["players"].array {
                for g in t["statistics"].array {
                    for a in g["athletes"].array {
                        if let id = a["athlete"]["id"].string, let n = a["athlete"]["displayName"].string { m[id] = n }
                    }
                }
            }
            for t in j["leaders"].array {
                for cat in t["leaders"].array {
                    for l in cat["leaders"].array {
                        if let id = l["athlete"]["id"].string, let n = l["athlete"]["displayName"].string { m[id] = n }
                    }
                }
            }
            for t in j["injuries"].array {
                for e in t["injuries"].array {
                    if let id = e["athlete"]["id"].string, let n = e["athlete"]["displayName"].string { m[id] = n }
                }
            }
            return m.isEmpty ? nil : m
        }()
        // cricket-gaps: commentary, scorecards, notes, player of the match, the chase.
        if leagueKey.hasPrefix("cricket/") { Self.applyCricket(&detail, j) }
        // nfl-gaps: drives (football) — the chart the plays were grouped in, plus the drive in progress.
        func driveInfo(_ d: J) -> DriveInfo {
            var v = DriveInfo(id: d["id"].string ?? UUID().uuidString,
                              teamId: d["team"]["id"].string,
                              description: d["description"].string ?? "",
                              startText: d["start"]["text"].string,
                              endText: d["end"]["text"].string,
                              result: d["result"].string,
                              displayResult: d["displayResult"].string ?? d["shortDisplayResult"].string,
                              yards: d["yards"].int,
                              playsCount: d["offensivePlays"].int ?? (d["plays"].exists ? d["plays"].array.count : nil),
                              timeElapsed: d["timeElapsed"]["displayValue"].string,
                              isScore: d["isScore"].bool ?? false)
            v.startYardLine = d["start"]["yardLine"].int
            v.startPeriod = d["start"]["period"]["number"].int
            v.startClock = d["start"]["clock"]["displayValue"].string
            v.lastPlayText = d["plays"].array.last?["text"].string
            return v
        }
        let driveList = j["drives"]["previous"].array.map(driveInfo)
        if !driveList.isEmpty { detail.drives = driveList }
        if j["drives"]["current"].exists { detail.currentDrive = driveInfo(j["drives"]["current"]) }
        // nfl-gaps: the feed's own scoring summary, in the order the scores happened.
        let scoringList: [ScoringPlayInfo] = j["scoringPlays"].array.map { s in
            ScoringPlayInfo(id: s["id"].string ?? UUID().uuidString,
                            teamId: s["team"]["id"].string,
                            text: s["text"].string ?? "",
                            typeText: s["type"]["text"].string,
                            clock: s["clock"]["displayValue"].string ?? "",
                            period: s["period"]["number"].int,
                            awayScore: s["awayScore"].int, homeScore: s["homeScore"].int)
        }
        if !scoringList.isEmpty { detail.scoringSummary = scoringList }
        // nfl-gaps: venue surface for the game-info card (the basketball round's card covers the rest).
        detail.venueGrass = j["gameInfo"]["venue"]["grass"].bool
        // nfl-gaps: win probability with the tie share and the play each sample followed (the [Double]
        // series the chart already uses stays as it is).
        let wpPts: [WinProbPoint] = j["winprobability"].array.compactMap { w in
            guard let h = w["homeWinPercentage"].double else { return nil }
            return WinProbPoint(home: h, tie: w["tiePercentage"].double ?? 0, playId: w["playId"].string)
        }
        if !wpPts.isEmpty { detail.winProbPoints = wpPts }
        // nfl-gaps: every broadcast outlet the summary lists (name + station), not just the first.
        let bcasts: [String] = j["broadcasts"].array.compactMap { b in
            let names = b["names"].array.compactMap { $0.string }
            let base = names.first ?? b["media"]["shortName"].string ?? b["name"].string
            guard let base, !base.isEmpty else { return nil }
            if let st = b["station"].string, !st.isEmpty, !base.contains(st) { return "\(base) · \(st)" }
            return base
        }
        if !bcasts.isEmpty { detail.broadcastNames = bcasts }
        // rugby-gaps: header-detail events, the honest period strip, player stats, lineups, H2H.
        if leagueKey.hasPrefix("rugby") { Self.applyRugby(&detail, j, leagueKey: leagueKey) }
        // afl-gaps: goals.behinds scores, key plays, full box names + totals, momentum.
        if leagueKey.hasPrefix("australian-football") { Self.applyAFL(&detail, j) }
        // Rest-gaps: grouped baseball stats assignment (built above), hockey on-ice, baseball
        // probables / batting orders / named live situation / runner names. (Injuries, officials,
        // attendance and broadcasts ride the basketball round's models, parsed above.)
        if !statGroups.isEmpty { detail.statGroups = statGroups }
        if leagueKey.hasPrefix("hockey"), j["onIce"].exists {
            var nameOf: [String: (String, String)] = [:]
            for t in j["boxscore"]["players"].array {
                let tid = t["team"]["id"].string ?? ""
                for g in t["statistics"].array { for a in g["athletes"].array {
                    if let aid = a["athlete"]["id"].string { nameOf[aid] = (a["athlete"]["shortName"].string ?? a["athlete"]["displayName"].string ?? "", tid) }
                } }
            }
            var ice: [String: [String]] = [:]
            for grp in j["onIce"].array {
                let ids = grp["entries"].array.compactMap { $0["athleteid"].string }
                let named = ids.compactMap { nameOf[$0] }
                guard let tid = named.first?.1 else { continue }
                let names = named.filter { $0.1 == tid }.map(\.0)
                if !names.isEmpty { ice[tid] = names }
            }
            if !ice.isEmpty { detail.onIce = ice }
        }
        if leagueKey.hasPrefix("baseball") {
            let probs: [ProbablePitcher] = j["header"]["competitions"][0]["probables"].array.compactMap { p in
                guard let n = p["athlete"]["displayName"].string else { return nil }
                let line = p["statistics"].array.compactMap { st -> String? in
                    guard let v = st["displayValue"].string, !v.isEmpty else { return nil }
                    let lab = st["abbreviation"].string ?? st["shortDisplayName"].string ?? ""
                    return lab.isEmpty ? v : "\(v) \(lab)"
                }.joined(separator: " · ")
                return ProbablePitcher(teamId: p["team"]["id"].string ?? "", name: n,
                                       line: line.isEmpty ? nil : line, headshotURL: p["athlete"]["headshot"]["href"].url)
            }
            if !probs.isEmpty { detail.probables = probs }
            let orders: [BattingOrder] = j["rosters"].array.compactMap { r in
                let tid = r["team"]["id"].string ?? ""
                let all: [(Int, BattingSpot, Bool)] = r["roster"].array.compactMap { p in
                    guard let n = p["athlete"]["displayName"].string, let bo = p["batOrder"].int else { return nil }
                    return (bo, BattingSpot(name: n, position: p["position"]["abbreviation"].string ?? "",
                                            jersey: p["jersey"].string, headshotURL: p["athlete"]["headshot"]["href"].url),
                            p["starter"].bool ?? false)
                }
                guard !all.isEmpty else { return nil }
                return BattingOrder(teamId: tid,
                                    starters: all.filter { $0.2 }.sorted { $0.0 < $1.0 }.map(\.1),
                                    bench: all.filter { !$0.2 }.sorted { $0.0 < $1.0 }.map(\.1))
            }
            if !orders.isEmpty { detail.battingOrders = orders }
            var nameById: [String: String] = [:]
            for t in j["boxscore"]["players"].array { for g in t["statistics"].array { for a in g["athletes"].array {
                if let aid = a["athlete"]["id"].string { nameById[aid] = a["athlete"]["shortName"].string ?? a["athlete"]["displayName"].string ?? "" }
            } } }
            let sit = j["header"]["competitions"][0]["situation"]
            func nm(_ x: J) -> String? { x["athlete"]["displayName"].string ?? x["athlete"]["id"].string.flatMap { nameById[$0] } }
            var batter = nm(sit["batter"]), pitcher = nm(sit["pitcher"])
            if batter == nil || pitcher == nil {
                for p in j["plays"].array.reversed() {
                    for x in p["participants"].array {
                        if x["type"].string == "batter", batter == nil { batter = nm(x) }
                        if x["type"].string == "pitcher", pitcher == nil { pitcher = nm(x) }
                    }
                    if batter != nil && pitcher != nil { break }
                }
            }
            if batter != nil || pitcher != nil {
                detail.liveSituation = LiveSituation(batter: batter, pitcher: pitcher,
                                                     onDeck: nm(sit["onDeck"]), inHole: nm(sit["inHole"]))
            }
            var runnerByPlay: [String: String] = [:]
            for raw in j["plays"].array {
                guard let pid = raw["id"].string else { continue }
                let spots: [(String, J)] = [("1B", raw["onFirst"]), ("2B", raw["onSecond"]), ("3B", raw["onThird"])]
                let named = spots.compactMap { (lab, x) -> String? in
                    guard x.exists, let n = nm(x) else { return nil }
                    return lab + ": " + n
                }
                if !named.isEmpty { runnerByPlay[pid] = named.joined(separator: " · ") }
            }
            if !runnerByPlay.isEmpty {
                detail.plays = detail.plays.map { var p = $0; p.runners = runnerByPlay[p.id]; return p }
            }
        }
        return detail
    }

    // MARK: - F1 detail (racing-gaps)

    /// ESPN's F1 payload carries no times, gaps, laps or points at all — the relay joins OpenF1's
    /// classification and Jolpica's qualifying to the event by date (server/b25racing.js). The
    /// classification lands in each driver's `record` line ("Grid 5 · +12.594 · 18 pts", parts omitted
    /// when a source lacks them); qualifying becomes a box table. Nil when neither source answers.
    public func racingDetail(_ game: Game) async -> GameDetail? {
        if LegalData.on { return nil }   // build 45: both F1 sources are non-commercial
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian); df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "UTC"); df.dateFormat = "yyyy-MM-dd"
        let day = df.string(from: game.date)
        func get(_ path: String) async -> J? {
            guard let url = URL(string: RelayHost.base + path),
                  let (data, resp) = try? await URLSession.shared.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return try? J(data: data)
        }
        let result = await get("x/f1/result?date=\(day)")
        let quali = await get("x/f1/quali?date=\(day)")
        guard result != nil || quali != nil else { return nil }
        var g = game
        if let rows = result?["rows"].array, !rows.isEmpty {
            for i in g.competitors.indices {
                let c = g.competitors[i]
                let surname = c.name.lowercased().split(separator: " ").last.map(String.init) ?? ""
                let row = rows.first { ($0["code"].string ?? "") == c.abbreviation }
                    ?? rows.first { !surname.isEmpty && ($0["name"].string ?? "").lowercased().hasSuffix(surname) }
                guard let row else { continue }
                var parts: [String] = []
                if let grid = row["grid"].int { parts.append("Grid \(grid)") }
                if let gap = row["gap"].string, !gap.isEmpty { parts.append(gap) }
                if let pts = row["points"].double, pts > 0 { parts.append("\(pts == pts.rounded() ? String(Int(pts)) : String(pts)) pts") }
                if !parts.isEmpty { g.competitors[i].record = parts.joined(separator: " · ") }
            }
        }
        var box: [BoxScoreTable] = []
        if let qrows = quali?["rows"].array, !qrows.isEmpty {
            box.append(BoxScoreTable(teamId: game.eventId, title: "Qualifying", labels: ["Q1", "Q2", "Q3"],
                                     rows: qrows.map { r in BoxScoreRow(id: r["code"].string ?? (r["name"].string ?? ""), name: r["name"].string ?? "",
                                                                        values: [r["q1"].string ?? "", r["q2"].string ?? "", r["q3"].string ?? ""]) }))
        }
        return GameDetail(game: g, teamStats: [], plays: [], lineups: [], boxScore: box,
                          standings: [], previousMeetings: [], seriesSummary: nil, scorers: [:])
    }


    // MARK: - PLL detail (lacrosse-gaps)

    /// ESPN's PLL summary is an empty shell; the league's own stats API (via the relay's
    /// /x/pll/box join — start time + team code) carries the real box score and team stats.
    /// Starts from the ordinary summary and fills what it lacks; any failure keeps the summary.
    public func lacrosseDetail(_ game: Game) async -> GameDetail? {
        if LegalData.on { return nil }
        guard var detail = try? await summary(game.leagueKey, eventId: game.eventId, base: game) else { return nil }
        let iso = ISO8601DateFormatter()
        let q = "x/pll/box?date=\(iso.string(from: game.date))&home=\(game.home?.abbreviation ?? "")&away=\(game.away?.abbreviation ?? "")"
        guard let url = URL(string: RelayHost.base + q),
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200, let j = try? J(data: data) else { return detail }
        func teamId(_ code: String) -> String? { game.competitors.first { $0.abbreviation == code }?.id }
        if detail.boxScore.isEmpty {
            var tables: [BoxScoreTable] = []
            for (code, rows) in j["players"].dictionary {
                guard let tid = teamId(code) else { continue }
                let rs: [BoxScoreRow] = rows.array.map { r in
                    let fo = (r["foW"].int ?? 0) + (r["foL"].int ?? 0)
                    return BoxScoreRow(id: r["name"].string ?? "", name: r["name"].string ?? "",
                                       values: [String(r["points"].int ?? 0), String(r["g1"].int ?? 0), String(r["g2"].int ?? 0),
                                                String(r["assists"].int ?? 0), String(r["shots"].int ?? 0), String(r["gb"].int ?? 0),
                                                fo > 0 ? "\(r["foW"].int ?? 0)-\(r["foL"].int ?? 0)" : "–",
                                                (r["saves"].int ?? 0) > 0 ? String(r["saves"].int ?? 0) : "–"])
                }
                if !rs.isEmpty { tables.append(BoxScoreTable(teamId: tid, title: "Box score", labels: ["PTS", "G", "2PT", "A", "SH", "GB", "FO", "SV"], rows: rs)) }
            }
            if !tables.isEmpty { detail.boxScore = tables }
        }
        if detail.teamStats.isEmpty, let home = game.home, let away = game.away {
            func tv(_ code: String, _ key: String) -> (String, Double)? {
                let t = j["teams"][code]
                if let d = t[key].double { return (key == "faceoffPct" ? "\(Int((d * 100).rounded()))%" : "\(Int(d))", key == "faceoffPct" ? d * 100 : d) }
                if let i = t[key].int { return ("\(i)", Double(i)) }
                return nil
            }
            let defs: [(String, String)] = [("goals", "Goals"), ("assists", "Assists"), ("groundBalls", "Ground balls"),
                                            ("faceoffPct", "Faceoff %"), ("clears", "Clears"), ("powerPlayGoals", "Power-play goals"),
                                            ("causedTurnovers", "Caused turnovers"), ("turnovers", "Turnovers")]
            var pairs: [TeamStat] = []
            for (key, label) in defs {
                guard let h = tv(home.abbreviation, key), let a = tv(away.abbreviation, key) else { continue }
                pairs.append(TeamStat(key: key, label: label, away: a.0, home: h.0, awayValue: a.1, homeValue: h.1))
            }
            if !pairs.isEmpty { detail.teamStats = pairs }
        }
        return detail
    }


    // MARK: - Cricket (rest-gaps)

    /// Everything the cricket summary carries that the generic parser never looks at: ball-by-ball
    /// commentary (a dictionary under the header competition), the scorecards (matchcards carry the
    /// last innings incl. dismissals + partnerships; the rosters carry every innings), the toss and
    /// match notes, player of the match and the live chase equation. Nil-tolerant throughout; every
    /// number shown comes from the payload.
    static func applyCricket(_ detail: inout GameDetail, _ j: J) {
        let comp = j["header"]["competitions"][0]
        func ns(_ v: J) -> String { v.string ?? v.int.map(String.init) ?? v.displayValue ?? "" }
        func sr(_ runs: String, _ balls: String) -> String {
            guard let r = Double(runs), let b = Double(balls), b > 0 else { return "–" }
            return String(format: "%.1f", r / b * 100)
        }
        // The game-page strip: innings as "runs/wkts (overs ov)".
        for i in detail.game.competitors.indices {
            guard let rc = comp["competitors"].array.first(where: { $0["id"].string == detail.game.competitors[i].id }) else { continue }
            detail.game.competitors[i].linescores = rc["linescores"].array.map { l in
                let batted = l["isBatting"].bool == true || (l["runs"].int ?? 0) > 0 || (l["wickets"].int ?? 0) > 0
                guard batted else { return "" }
                let ov = l["overs"].double ?? 0
                return "\(l["runs"].int ?? 0)/\(l["wickets"].int ?? 0) (\(ov == ov.rounded() ? String(Int(ov)) : String(ov)) ov)"
            }
        }
        func battingTeam(_ n: Int) -> String? {
            comp["competitors"].array.first { c in c["linescores"].array.contains { $0["period"].int == n && $0["isBatting"].bool == true } }?["id"].string
        }
        // Ball-by-ball commentary → plays (newest first, like every other sport's list).
        if detail.plays.isEmpty {
            var plays: [Play] = []
            for (_, e) in comp["commentaries"].dictionary {
                let txt = e["shortText"].string ?? e["text"].string?.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression) ?? ""
                guard !txt.isEmpty else { continue }
                let wicket = e["dismissal"]["dismissal"].bool == true || !(e["dismissal"]["text"].string ?? "").isEmpty
                let ov = e["over"]
                plays.append(Play(id: "cb\(e["id"].string ?? UUID().uuidString)", text: txt,
                                  clock: ov.exists ? "\(ov["number"].int ?? 0).\(ov["ball"].int ?? 0)" : "",
                                  period: e["period"].int, teamId: e["team"]["id"].string,
                                  isScoring: (e["scoreValue"].int ?? 0) > 0,
                                  isKey: wicket || e["boundary"].bool == true,
                                  kind: wicket ? "Wicket" : (e["boundary"].bool == true ? "Boundary" : nil)))
            }
            plays.sort { (Int($0.id.dropFirst(2)) ?? 0) > (Int($1.id.dropFirst(2)) ?? 0) }   // commentary ids ascend with time; newest first
            detail.plays = plays
        }
        // Scorecards. Matchcards first (dismissals + partnerships live only there).
        var tables: [BoxScoreTable] = []
        var coveredBat: Set<Int> = [], coveredBowl: Set<Int> = []
        for card in j["matchcards"].array {
            let n = card["inningsNumber"].int ?? 1
            guard let bat = battingTeam(n) else { continue }
            let other = detail.game.competitors.first { $0.id != bat }?.id ?? bat
            switch card["typeID"].int {
            case 11:
                coveredBat.insert(n)
                var rows: [BoxScoreRow] = card["playerDetails"].array.map { pd in
                    BoxScoreRow(id: pd["playerID"].string ?? ns(pd["playerName"]), name: pd["playerName"].string ?? "",
                                values: [pd["dismissal"].string ?? "", ns(pd["runs"]), ns(pd["ballsFaced"]), ns(pd["fours"]), ns(pd["sixes"]), sr(ns(pd["runs"]), ns(pd["ballsFaced"]))])
                }
                if let ex = card["extras"].string { rows.append(BoxScoreRow(id: "cex\(n)", name: "Extras", values: [ex, "", "", "", "", ""])) }
                if card["runs"].int != nil { rows.append(BoxScoreRow(id: "ctot\(n)", name: "Total", values: ["", ns(card["runs"]), "", "", "", ""])) }
                tables.append(BoxScoreTable(teamId: bat, title: "Batting · Innings \(n)", labels: ["Out", "R", "B", "4s", "6s", "SR"], rows: rows))
            case 12:
                coveredBowl.insert(n)
                let rows: [BoxScoreRow] = card["playerDetails"].array.map { pd in
                    BoxScoreRow(id: pd["playerID"].string ?? ns(pd["playerName"]), name: pd["playerName"].string ?? "",
                                values: [ns(pd["overs"]), ns(pd["maidens"]), ns(pd["conceded"]), ns(pd["wickets"]), ns(pd["economyRate"])])
                }
                tables.append(BoxScoreTable(teamId: other, title: "Bowling · Innings \(n)", labels: ["O", "M", "R", "W", "Econ"], rows: rows))
            case 13:
                let rows: [BoxScoreRow] = card["playerDetails"].array.map { pd in
                    BoxScoreRow(id: "cp\(n)-\(pd["partnershipWicketName"].string ?? "")",
                                name: "\(pd["partnershipWicketName"].string ?? "") wicket",
                                values: ["\(pd["player1Name"].string ?? "") \(ns(pd["player1Runs"])) · \(pd["player2Name"].string ?? "") \(ns(pd["player2Runs"]))", ns(pd["partnershipRuns"]), ns(pd["partnershipOvers"])])
                }
                if !rows.isEmpty { tables.append(BoxScoreTable(teamId: bat, title: "Partnerships · Innings \(n)", labels: ["Pair", "Runs", "Ov"], rows: rows)) }
            default: break
            }
        }
        // Rosters carry the innings the matchcards omit (they hold the last one only). Control % rides
        // the batting rows when the roster reports it.
        for t in j["rosters"].array {
            guard let tid = t["team"]["id"].string else { continue }
            var batRows: [Int: [BoxScoreRow]] = [:], bowlRows: [Int: [BoxScoreRow]] = [:], ctrl: [String: String] = [:]
            for p in t["roster"].array {
                guard let pid = p["athlete"]["id"].string, let pname = p["athlete"]["displayName"].string else { continue }
                for per in p["linescores"].array {
                    let n = per["period"].int ?? 0
                    let inner = per["linescores"][0]
                    if let cp = inner["statistics"]["batting"]["controlPercentage"].double { ctrl[pid] = String(format: "%.0f", cp) }
                    for cat in inner["statistics"]["categories"].array {
                        var st: [String: String] = [:]
                        for x in cat["stats"].array { if let k = x["name"].string { st[k] = x["displayValue"].string ?? "" } }
                        // The roster lists all XI per innings: the feed's own `batted` flag separates the
                        // card from the did-not-bats, and a bowler must have actually sent a ball down.
                        if st["ballsFaced"] != nil, (st["batted"] ?? "1") == "1" {
                            batRows[n, default: []].append(BoxScoreRow(id: pid, name: pname, values: [st["runs"] ?? "0", st["ballsFaced"] ?? "0", st["fours"] ?? "0", st["sixes"] ?? "0", sr(st["runs"] ?? "0", st["ballsFaced"] ?? "0")]))
                        } else if (Double(st["overs"] ?? "") ?? 0) > 0 || (Int(st["wickets"] ?? "") ?? 0) > 0 || (Int(st["conceded"] ?? "") ?? 0) > 0 {
                            bowlRows[n, default: []].append(BoxScoreRow(id: pid, name: pname, values: [st["overs"] ?? "0", st["maidens"] ?? "0", st["conceded"] ?? "0", st["wickets"] ?? "0", st["economyRate"] ?? "–"]))
                        }
                    }
                }
            }
            for (n, rows) in batRows where !coveredBat.contains(n) {
                let hasCtrl = rows.contains { ctrl[$0.id] != nil }
                let rows2 = rows.map { r in BoxScoreRow(id: r.id, name: r.name, values: hasCtrl ? r.values + [ctrl[r.id] ?? "–"] : r.values, headshotURL: r.headshotURL) }
                tables.append(BoxScoreTable(teamId: tid, title: "Batting · Innings \(n)",
                                            labels: ["R", "B", "4s", "6s", "SR"] + (hasCtrl ? ["Ctrl %"] : []), rows: rows2))
            }
            for (n, rows) in bowlRows where !coveredBowl.contains(n) {
                tables.append(BoxScoreTable(teamId: tid, title: "Bowling · Innings \(n)", labels: ["O", "M", "R", "W", "Econ"], rows: rows))
            }
        }
        if !tables.isEmpty { detail.boxScore = tables }
        // Player of the match.
        detail.potm = comp["status"]["featuredAthletes"][0]["athlete"]["displayName"].string
        // Toss + match notes (powerplay, DRS, milestones live here).
        var notes: [String] = []
        for note in j["notes"].array {
            guard let txt = note["text"].string, !txt.isEmpty, !txt.contains("http") else { continue }
            if note["type"].string == "toss" { notes.insert(txt, at: 0) } else { notes.append(txt) }
        }
        detail.infoNotes = notes.isEmpty ? nil : Array(notes.prefix(14))
        // The chase, while it is live: the payload's own required rate / balls remaining when the
        // latest commentary carries them, else computed from the innings linescore + ball limit.
        if detail.game.state == .live, let bat = comp["competitors"].array.first(where: { c in c["linescores"].array.contains { $0["isBatting"].bool == true && $0["isCurrent"].int == 1 } }),
           let cur = bat["linescores"].array.first(where: { $0["isCurrent"].int == 1 }), let target = cur["target"].int, target > 0 {
            let runs = cur["runs"].int ?? 0
            if runs < target {
                var line: String? = nil
                let latest = comp["commentaries"].dictionary.values.max { ($0["sequence"].int ?? 0) < ($1["sequence"].int ?? 0) }
                if let inn = latest?["innings"], inn["target"].int == target, let rem = inn["remainingBalls"].int, let rrr = inn["requiredRunRate"].double {
                    line = "Need \(target - runs) off \(rem) balls · req \(String(format: "%.2f", rrr))"
                } else if let limit = cur["statistics"]["categories"].array.flatMap({ $0["stats"].array }).first(where: { $0["name"].string == "ballLimit" })?["displayValue"].string.flatMap(Int.init) {
                    let ov = cur["overs"].double ?? 0
                    let bowled = Int(ov) * 6 + Int((ov - Double(Int(ov))) * 10 + 0.5)
                    let left = limit - bowled
                    if left > 0 { line = "Need \(target - runs) off \(left) balls · req \(String(format: "%.2f", Double(target - runs) / (Double(left) / 6)))" }
                }
                detail.chaseLine = line
            }
        }
    }


    // MARK: - Rugby union + league (rest-gaps)

    /// The header details ARE the match events (tries, conversions, cards, subs — 42–55 with minute +
    /// running score) while the plays tab sat empty; the payload period strip lies (a false 0 in
    /// period 1, junk quarter columns) so the strip is re-derived from those same details; player
    /// stats live one level deeper than the generic box parser looks; lineups carry jerseys but a
    /// starter flag that is false for all 23/19 — starters are the jerseys 1–15 (union) / 1–13 (league).
    static func applyRugby(_ detail: inout GameDetail, _ j: J, leagueKey: String) {
        let comp = j["header"]["competitions"][0]
        let details = comp["details"].array
        if detail.plays.isEmpty, !details.isEmpty {
            let scoring: Set<String> = ["try", "conversion", "penalty goal", "drop goal"]
            let plays: [Play] = details.enumerated().map { (i, d) in
                let type = d["type"]["text"].string ?? ""
                let who = d["participants"][0]["athlete"]["displayName"].string
                let text = d["text"].string ?? [type.prefix(1).uppercased() + String(type.dropFirst()), who].compactMap { $0 }.joined(separator: " · ")
                return Play(id: "rd\(i)", text: text, clock: d["clock"]["displayValue"].string ?? "",
                            period: d["period"]["number"].int, teamId: d["team"]["id"].string,
                            isScoring: scoring.contains(type.lowercased()),
                            isKey: scoring.contains(type.lowercased()) || type.lowercased().contains("card"),
                            awayScore: d["awayScore"].int, homeScore: d["homeScore"].int, kind: type)
            }
            detail.plays = Array(plays.reversed())
        }
        // The honest strip: per-period points = the side's running total at that period's end minus
        // the previous period's end, periods spanning the details plus the game's own period count.
        if !details.isEmpty {
            var pmax = details.compactMap { $0["period"]["number"].int }.max() ?? 0
            if detail.game.state != .pre, let gp = detail.game.period { pmax = max(pmax, gp) }
            if pmax > 0 {
                func endScore(_ p: Int, home: Bool) -> Int {
                    var v = 0
                    for d in details where (d["period"]["number"].int ?? 0) <= p { v = (home ? d["homeScore"].int : d["awayScore"].int) ?? v }
                    return v
                }
                for i in detail.game.competitors.indices {
                    let isHome = detail.game.competitors[i].homeAway == "home"
                    var prev = 0
                    var cells: [String] = []
                    for p in 1...pmax { let e = endScore(p, home: isHome); cells.append(String(e - prev)); prev = e }
                    // The details can end before the scoring does (the Prem fixture's last converted
                    // try is missing from them: details top out 33, the score is 40) — reconcile the
                    // LAST period against the header total so the strip always sums to the real score.
                    if let total = detail.game.competitors[i].score.flatMap({ Int($0.filter { $0.isNumber || $0 == "-" }) }),
                       let last = cells.indices.last {
                        let drift = total - cells.compactMap(Int.init).reduce(0, +)
                        if drift != 0, let v = Int(cells[last]) { cells[last] = String(v + drift) }
                    }
                    detail.game.competitors[i].linescores = cells
                }
            }
        }
        // Player stats from boxscore.players (nested one level deeper than the generic parser reads).
        if detail.boxScore.isEmpty {
            let wanted = ["points", "tries", "tryAssists", "conversionGoals", "penaltyGoals", "dropGoalsConverted",
                          "metres", "runs", "cleanBreaks", "defendersBeaten", "tackles", "missedTackles", "passes", "offload", "kicks"]
            for t in j["boxscore"]["players"].array {
                guard let tid = t["team"]["id"].string else { continue }
                let athletes = t["statistics"][0]["athletes"].array
                guard let first = athletes.first else { continue }
                let cols: [(key: String, label: String)] = first["statistics"][0]["stats"].array.compactMap { st in
                    guard let k = st["name"].string, wanted.contains(k) else { return nil }
                    return (k, st["abbreviation"].string ?? st["shortDisplayName"].string ?? k)
                }
                guard !cols.isEmpty else { continue }
                let rows: [BoxScoreRow] = athletes.compactMap { a in
                    var st: [String: String] = [:]
                    for x in a["statistics"][0]["stats"].array { if let k = x["name"].string { st[k] = x["displayValue"].string ?? "" } }
                    let vals = cols.map { st[$0.key] ?? "–" }
                    guard vals.contains(where: { $0 != "–" && $0 != "0" && !$0.isEmpty }) else { return nil }
                    guard let name = a["athlete"]["displayName"].string else { return nil }
                    return BoxScoreRow(id: a["athlete"]["id"].string ?? name, name: name, values: vals)
                }
                if !rows.isEmpty {
                    detail.boxScore.append(BoxScoreTable(teamId: tid, title: "Player stats", labels: cols.map(\.label), rows: rows))
                }
            }
        }
        // Starters from the jersey numbers when the feed marks nobody (its usual state).
        let maxStart = leagueKey.hasPrefix("rugby-league") ? 13 : 15
        for li in detail.lineups.indices where detail.lineups[li].players.allSatisfy({ !$0.starter }) {
            for pi in detail.lineups[li].players.indices {
                let place = Int(detail.lineups[li].players[pi].jersey) ?? 0
                if place > 0 {
                    detail.lineups[li].players[pi].formationPlace = place
                    detail.lineups[li].players[pi].starter = place <= maxStart
                }
            }
        }
        // Head-to-head history sits in the summary under its own key.
        if detail.previousMeetings.isEmpty {
            detail.previousMeetings = j["headToHeadGames"].array.compactMap { Self.game($0, event: $0, leagueKey: leagueKey, multi: false) }
        }
    }


    // MARK: - AFL (rest-gaps)

    /// AFL's real score format lives only in the summary header linescores (goals/behinds per
    /// quarter + cumulative) — the board carries points alone. Plays carry no scoringPlay flag, so
    /// key-ness is derived from the play type; the box score's full column names sit in descriptions[]
    /// beside the abbreviation labels the generic parser uses, with the team totals row in totals[].
    static func applyAFL(_ detail: inout GameDetail, _ j: J) {
        let comp = j["header"]["competitions"][0]
        for i in detail.game.competitors.indices {
            guard let rc = comp["competitors"].array.first(where: { $0["id"].string == detail.game.competitors[i].id }) else { continue }
            let lines = rc["linescores"].array
            guard !lines.isEmpty else { continue }
            detail.game.competitors[i].linescores = lines.map { "\($0["goals"].int ?? 0).\($0["behinds"].int ?? 0)" }
            if let last = lines.last, let cg = last["cumulativeGoalsDisplayValue"].string,
               let cb = last["cumulativeBehindsDisplayValue"].string, let pts = detail.game.competitors[i].score, !pts.contains("(") {
                detail.game.competitors[i].score = "\(cg).\(cb) (\(pts))"
            }
        }
        for i in detail.plays.indices {
            if detail.plays[i].kind == "Goal" { detail.plays[i].isScoring = true; detail.plays[i].isKey = true }
            else if detail.plays[i].kind == "Behind" { detail.plays[i].isScoring = true }
        }
        for t in j["boxscore"]["players"].array {
            guard let tid = t["team"]["id"].string, let ti = detail.boxScore.firstIndex(where: { $0.teamId == tid }) else { continue }
            let g = t["statistics"][0]
            let desc = g["descriptions"].array.compactMap { $0.string }
            if desc.count == detail.boxScore[ti].labels.count { detail.boxScore[ti].labels = desc }
            let totals = g["totals"].array.compactMap { $0.string }
            if totals.count == detail.boxScore[ti].labels.count, !detail.boxScore[ti].rows.contains(where: { $0.name == "Total" }) {
                detail.boxScore[ti].rows.append(BoxScoreRow(id: "aftot\(tid)", name: "Total", values: totals))
            }
        }
        let tl = j["lastTen"]["scores"]["timeline"].array.compactMap { $0.string }
        detail.momentum = tl.isEmpty ? nil : tl
    }


    // MARK: - Standings

    public func standings(_ leagueKey: String) async throws -> [StandingsTable] {
        // Build 15: tables parsed and sorted on the relay, decoded straight into the model.
        if !LegalData.on, Self.fastEnabled, await Self.gate.usable(), let t = await relayTables(leagueKey) { return t }
        let j = try await getFast(leagueKey, "standings", v2: true)
        var groups: [J] = []
        func collect(_ n: J) {
            if n["standings"]["entries"].exists { groups.append(n) }
            for c in n["children"].array { collect(c) }
        }
        collect(j)
        return Self.standingsTables(fromGroups: groups, leagueKey: leagueKey, embedded: false)
    }

    private struct RelayTables: Decodable { let tables: [StandingsTable] }
    private func relayTables(_ leagueKey: String) async -> [StandingsTable]? {
        let k = leagueKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? leagueKey
        guard let url = URL(string: RelayHost.base + "x/table?base=1&league=" + k) else { return nil }
        var req = URLRequest(url: url)
        // Build 18 (review): short wait. The table on screen comes from the disk copy meanwhile (DataStore.loadStandings).
        req.timeoutInterval = 2.5
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let t0 = PerfHooks.now()
        let res = try? await session.data(for: req)
        PerfHooks.net(url, via: "relay", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
        guard let (d, r) = res, (r as? HTTPURLResponse)?.statusCode == 200 else {
            // No answer at all (timeout / down): skip the relay for a minute instead of waiting on it for every table.
            if res == nil { await Self.gate.fail() }
            return nil
        }
        guard let a = PerfHooks.span("json.codable", { try? JSONDecoder().decode(RelayTables.self, from: d) }), !a.tables.isEmpty else { return nil }
        return a.tables
    }

    /// Column choice per sport, matching the reference layout (spec §11).
    /// Rest-gaps: the tail sports stop getting a bare W/L — each league's table shows the columns its
    /// own payload carries (cricket PT + NRR, rugby bonus points + form, the AFL ladder's TP + PER,
    /// lacrosse PF/PA/DIFF, racing's championship PTS). Keys are payload abbreviations; the header
    /// rename at the end of standingsTables turns PL/PER/TP into the displayed P/%/PTS.
    static func columns(for leagueKey: String) -> [String] {
        switch leagueKey.split(separator: "/").first {
        case "soccer": return leagueKey == "soccer/usa.1" ? ["GP", "W", "L", "T", "GD", "PTS"] : ["GP", "W", "D", "L", "GD", "P"]
        case "basketball": return ["W", "L", "PCT", "GB"]
        case "hockey": return ["GP", "W", "L", "OTL", "PTS"]
        case "football": return ["W", "L", "T", "PCT"]
        case "baseball": return ["W", "L", "PCT", "GB"]
        case "cricket": return ["M", "W", "L", "T", "N/R", "NRR", "PT"]
        case "rugby", "rugby-league": return ["GP", "W", "D", "L", "F", "A", "PD", "BP", "PTS", "FORM"]
        case "australian-football": return ["PL", "W", "L", "D", "F", "A", "PER", "TP"]
        case "lacrosse": return ["W", "L", "PCT", "PF", "PA", "DIFF"]
        case "volleyball": return ["W", "L", "PCT", "GB"]
        case "racing": return ["PTS"]
        default: return ["W", "L"]
        }
    }

    static func standingsTables(fromGroups groups: [J], leagueKey: String, embedded: Bool) -> [StandingsTable] {
        let wanted = columns(for: leagueKey)
        return groups.enumerated().compactMap { idx, g in
            let entries = g["standings"]["entries"].array
            guard !entries.isEmpty else { return nil }
            var zones: [String: StandingsZone] = [:]
            var rows: [StandingsRow] = entries.enumerated().map { i, e in
                var stats: [String: String] = [:]
                for s in e["stats"].array {
                    let ab = s["abbreviation"].string ?? s["shortDisplayName"].string ?? s["name"].string ?? ""
                    // Soccer "T" (ties) is reported as "D" by ESPN; MLS shows it as T.
                    stats[ab] = s["displayValue"].string ?? s["value"].string
                    if ab == "D" { stats["T"] = stats["T"] ?? stats["D"] }
                    // AFL is the exception: its "P" is games played and its points are "TP" — aliasing
                    // P to PTS there would print the played count as points (the ladder bug).
                    if ab == "P" && !leagueKey.hasPrefix("australian-football") { stats["PTS"] = stats["PTS"] ?? stats["P"] }
                    if s["name"].string == "gamesPlayed" && leagueKey.hasPrefix("australian-football") { stats["PL"] = s["displayValue"].string }
                    if ab == "OTL" || s["name"].string == "otLosses" { stats["OTL"] = s["displayValue"].string }
                    // Form: a dedicated FORM stat (AFL carries a whole season — keep the last five) or
                    // the W/L/D string hiding in the "overall" stat (rugby union + league).
                    if ab == "FORM", let v = stats[ab] { stats["FORM"] = String(v.suffix(5)) }
                    if s["name"].string == "overall", let v = s["displayValue"].string, !v.isEmpty, v.allSatisfy({ "WLD".contains($0) }) { stats["FORM"] = String(v.suffix(5)) }
                }
                // Racing standings entries are athletes, not teams.
                let team = e["team"].exists ? e["team"] : e["athlete"]
                let name = team["shortDisplayName"].string ?? team["displayName"].string ?? team.string ?? ""
                let rank = Int(stats["R"] ?? stats["RK"] ?? "") ?? e["note"]["rank"].int ?? (i + 1)
                let noteColor = e["note"]["color"].string?.replacingOccurrences(of: "##", with: "#")
                let noteName = e["note"]["description"].string
                if let c = noteColor, let n = noteName {
                    zones[n, default: StandingsZone(name: n, colorHex: c, ranks: [])].ranks.append(rank)
                }
                return StandingsRow(
                    teamId: team["id"].string ?? e["id"].string ?? "\(i)",
                    rank: rank, name: name,
                    abbreviation: team["abbreviation"].string ?? String(name.prefix(3)).uppercased(),
                    logoURL: team["logos"][0]["href"].url ?? team["flag"]["href"].url ?? e["logo"][0]["href"].url ?? Self.badgeFallback(name: name, leagueKey: leagueKey),
                    values: wanted.map { stats[$0] ?? "–" },
                    zoneColorHex: noteColor, zoneName: noteName,
                    clincher: stats["CLINCH"].flatMap { $0.isEmpty || $0 == "-" ? nil : $0 })
            }
            if leagueKey.hasPrefix("soccer") {
                rows.sort { $0.rank < $1.rank }
            } else {
                // US leagues: ESPN lists entries in no useful order; sort by seed, then points, then win%.
                let seeds = entries.map { e in e["stats"].array.first { $0["abbreviation"].string == "SEED" }?["value"].double }
                let keyed = zip(rows, seeds).map { ($0, $1) }
                // Points hide under different keys per sport: PTS, TP (AFL), PT (cricket).
                let ptsIdx = wanted.firstIndex(of: "PTS") ?? wanted.firstIndex(of: "TP") ?? wanted.firstIndex(of: "PT")
                let pctIdx = wanted.firstIndex(of: "PCT")
                func num(_ r: StandingsRow, _ i: Int?) -> Double { i.flatMap { Double(r.values[$0]) } ?? 0 }
                rows = keyed.sorted { a, b in
                    if let sa = a.1, let sb = b.1, sa != sb { return sa < sb }
                    if ptsIdx != nil, num(a.0, ptsIdx) != num(b.0, ptsIdx) { return num(a.0, ptsIdx) > num(b.0, ptsIdx) }
                    return num(a.0, pctIdx) > num(b.0, pctIdx)
                }.map(\.0)
                for i in rows.indices { rows[i].rank = i + 1 }
            }
            let name = g["name"].string ?? g["header"].string ?? (embedded ? "Standings" : "Table \(idx + 1)")
            return StandingsTable(id: "\(leagueKey)#\(idx)#\(name)", name: name,
                                  columns: wanted.map { $0 == "P" ? "PTS" : $0 == "PL" ? "P" : $0 == "PER" ? "%" : $0 == "TP" ? "PTS" : $0 }, rows: rows,
                                  zones: zones.values.sorted { ($0.ranks.min() ?? 0) < ($1.ranks.min() ?? 0) })
        }
    }

    // MARK: - Teams

    public func teams(_ leagueKey: String) async throws -> [TeamInfo] {
        let j = try await getFast(leagueKey, "teams?limit=500")
        // pop-order (2026-12-01): global club popularity first (ClubPopularity), the rest alphabetical.
        return ClubPopularity.sort(j["sports"][0]["leagues"][0]["teams"].array.map { Self.team($0["team"], leagueKey: leagueKey) },
                                   leagueKey: leagueKey)
    }

    /// Build 9: clubs the scoreboard publishes without a crest (rugby, cricket, …) get one through the relay,
    /// which looks the badge up in a free team directory and redirects to the image (404 when there is none).
    static func badgeFallback(name: String?, leagueKey: String) -> URL? {
        guard !LegalData.on else { return nil }
        guard let name, !name.isEmpty else { return nil }
        let sport = String(leagueKey.split(separator: "/").first ?? "")
        guard ["rugby", "rugby-league", "cricket", "australian-football", "lacrosse", "volleyball"].contains(sport) else { return nil }
        var c = URLComponents(string: RelayHost.base + "teams/badge.png")!
        c.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "sport", value: sport)]
        return c.url
    }

    static func team(_ t: J, leagueKey: String) -> TeamInfo {
        TeamInfo(id: t["id"].string ?? "", leagueKey: leagueKey,
                 name: t["displayName"].string ?? "", shortName: t["shortDisplayName"].string ?? t["displayName"].string ?? "",
                 abbreviation: t["abbreviation"].string ?? "",
                 logoURL: t["logos"][0]["href"].url ?? t["logo"].url ?? Self.badgeFallback(name: t["displayName"].string, leagueKey: leagueKey),
                 colorHex: t["color"].string, altColorHex: t["alternateColor"].string,
                 standingSummary: t["standingSummary"].string,
                 record: t["record"]["items"][0]["summary"].string)
    }

    static let pastMeetingLeagues: Set<String> = ["football/nfl", "hockey/nhl", "baseball/mlb"]
    private final class MeetingCache: @unchecked Sendable {
        let lock = NSLock(); var map: [String: [Game]] = [:]
        func get(_ k: String) -> [Game]? { lock.lock(); defer { lock.unlock() }; return map[k] }
        func set(_ k: String, _ v: [Game]) { lock.lock(); map[k] = v; lock.unlock() }
    }
    private static let meetingCache = MeetingCache()

    /// The two teams' last meetings (up to 5, newest first) from the home side's schedules of this and the two
    /// seasons before. Free public schedule data; empty when nothing is found.
    func pastMeetings(_ leagueKey: String, home: String, away: String, before: Date, exclude: String) async -> [Game] {
        // Bughunt6: the cached answer is specific to `before`/`exclude` (meetings before THIS game, without it).
        // The old key was pair-only, so opening a later meeting first poisoned an earlier meeting of the same
        // pair: it was handed back its own game (and meetings played after it) as "previous meetings".
        if LegalData.on { return [] }   // build 45: no free source for team schedules by season
        let key = leagueKey + "|" + [home, away].sorted().joined(separator: "-") + "|" + ESPNDate.dayKey(before)
        if let hit = Self.meetingCache.get(key) { return hit }
        // b43: the feed's season id for the season this game is in (NBA/NHL name it by the end year), never the
        // calendar year — a December NBA game is in season 2027, not 2026.
        let y = LeagueSeason.feedYear(leagueKey, at: before)
        var out: [Game] = []
        await withTaskGroup(of: [Game].self) { group in
            for season in [y, y - 1, y - 2] {
                group.addTask {
                    guard let j = try? await getFast(leagueKey, "teams/\(home)/schedule?season=\(season)") else { return [] }
                    return j["events"].array.flatMap { Self.games(fromEvent: $0, leagueKey: leagueKey) }
                        .filter { g in g.id != exclude && g.state == .post && g.competitors.contains { $0.id == away } && g.date < before }
                }
            }
            for await list in group { out += list }
        }
        var seen = Set<String>()
        let result = Array(out.filter { seen.insert($0.id).inserted }.sorted { $0.date > $1.date }.prefix(5))
        Self.meetingCache.set(key, result)
        return result
    }

    public func teamPage(_ leagueKey: String, teamId: String) async throws -> TeamPage {
        if LegalData.on { return try await teamPageLegal(leagueKey, teamId: teamId) }
        async let infoJ = getFast(leagueKey, "teams/\(teamId)")
        async let schedJ = getFast(leagueKey, "teams/\(teamId)/schedule")
        async let rosterJ = getFast(leagueKey, "teams/\(teamId)/roster")
        // Soccer schedule returns results only; fixtures need ?fixture=true.
        async let fixturesJ: J? = leagueKey.hasPrefix("soccer") ? try? getFast(leagueKey, "teams/\(teamId)/schedule?fixture=true") : nil
        let info = Self.team((try await infoJ)["team"], leagueKey: leagueKey)
        var sched = (try? await schedJ)?["events"].array.flatMap { Self.games(fromEvent: $0, leagueKey: leagueKey) } ?? []
        if let fx = await fixturesJ {
            let have = Set(sched.map(\.id))
            sched += fx["events"].array.flatMap { Self.games(fromEvent: $0, leagueKey: leagueKey) }.filter { !have.contains($0.id) }
        }
        // Build 20 (owner: which competition was it?): a club's games in every competition (cups, Europe), each
        // tagged with its own league key and name. Free public schedule; skipped silently when unavailable.
        // b35b: not for our relay's own leagues (Algerian Ligue 1 …) — their team ids are not ESPN's, so ESPN's
        // all-competitions schedule either fails slowly or returns another club's games.
        if leagueKey.hasPrefix("soccer"), !Self.isRelayLeague(leagueKey) {
            async let allR: J? = try? getFast("soccer/all", "teams/\(teamId)/schedule")
            async let allF: J? = try? getFast("soccer/all", "teams/\(teamId)/schedule?fixture=true")
            var have = Set(sched.map(\.id))
            for j in [await allR, await allF].compactMap({ $0 }) {
                for e in j["events"].array {
                    let slug = e["league"]["slug"].string ?? ""
                    let key = slug.isEmpty ? leagueKey : "soccer/" + slug
                    let name = e["league"]["shortName"].string ?? e["league"]["abbreviation"].string ?? e["league"]["name"].string
                    for var g in Self.games(fromEvent: e, leagueKey: key) {
                        if have.contains(g.id) {
                            if let i = sched.firstIndex(where: { $0.id == g.id }) { sched[i].competition = name }
                            continue
                        }
                        g.competition = name
                        have.insert(g.id); sched.append(g)
                    }
                }
            }
        }
        var roster: [RosterPlayer] = []
        if let r = try? await rosterJ {
            var athletes = r["athletes"].array
            // NFL/MLB/NHL group athletes by position: [{position, items:[...]}]
            if athletes.first?["items"].exists == true { athletes = athletes.flatMap { $0["items"].array } }
            roster = athletes.map { a in
                RosterPlayer(id: a["id"].string ?? UUID().uuidString,
                             name: a["displayName"].string ?? a["fullName"].string ?? "",
                             jersey: a["jersey"].string,
                             position: a["position"]["abbreviation"].string ?? a["position"]["displayName"].string,
                             age: a["age"].int,
                             headshotURL: a["headshot"]["href"].url,
                             nationality: a["citizenship"].string ?? a["flag"]["alt"].string)
            }
        }
        return TeamPage(team: info, schedule: sched.sorted { $0.date < $1.date }, roster: roster)
    }
}


/// Build 25 (owner IMG_9050): the players on the court right now, from free ESPN data only. Order of trust:
/// the relay's answer (worked out once on our server), ESPN's own per-athlete `active` flag, then the starters walked
/// through the substitution plays ("X enters the game for Y"). Each source counts only when it gives exactly 5 —
/// anything else means the data doesn't add up and no dots are drawn (never faked).
public enum OnCourt {
    public static let size = 5
    public static func basketball(teamId: String, athletes: [J], plays: [J], relay: [String] = []) -> Set<String>? {
        if relay.count == size { return Set(relay) }
        let ids = athletes.compactMap { $0["athlete"]["id"].string }
        let active = Set(athletes.filter { $0["active"].bool == true }.compactMap { $0["athlete"]["id"].string })
        if active.count == size { return active }
        // b42 (owner IMG_9207: dots on all starters by default): only the source's own on-court flag counts — no
        // guess from the starters and substitutions. No flag (or not exactly five) = no dots.
        _ = ids; _ = plays
        return nil
    }
}


/// Build 41: a roster player's scoring plays are every goal he took part in — scorer AND assister (ESPN lists the
/// play on both). `didScore` / `didAssist` say which; an entry with neither flag (older payloads) counts as a goal
/// only when it is not an assist and not an own goal.
enum LineupGoalCount {
    static func goals(_ plays: [J]) -> Int {
        plays.filter { $0["scoringPlay"].bool == true && $0["ownGoal"].bool != true
            && ($0["didScore"].bool == true || ($0["didScore"].bool == nil && $0["didAssist"].bool != true)) }.count
    }
    static func assists(_ plays: [J]) -> Int {
        plays.filter { $0["scoringPlay"].bool == true && $0["didAssist"].bool == true && $0["ownGoal"].bool != true }.count
    }
    static func ownGoals(_ plays: [J]) -> Int {
        plays.filter { $0["scoringPlay"].bool == true && $0["ownGoal"].bool == true && $0["didAssist"].bool != true }.count
    }
}
