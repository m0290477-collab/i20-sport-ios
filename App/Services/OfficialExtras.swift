import Foundation

// Rest-gaps (Category B): the two official league feeds the app may read for free, fetched the
// same way the app's other free-data readers do (through the relay's upstream proxy, direct as a safety
// net). NHL: gamecenter landing (three stars, goal replays), boxscore (goalie decisions, strength
// splits) and the shift chart. MLB: the live feed (pitching decisions, weather, Statcast on the
// latest pitches and batted balls, the defensive alignment, the official box notes). Everything
// is nil-tolerant and matched by team, never by an id the two feeds do not share; when a feed
// does not answer, the game page simply shows what it already had. No feed is ever named in the UI.

struct NHLStarLine: Identifiable { let id: Int; let name: String; let meta: String; let headshot: URL? }
struct NHLGoalClip: Identifiable { let id: String; let label: String; let url: URL }
struct NHLGoalieLine: Identifiable { let id: String; let name: String; let decision: String; let line: String; let splits: String }
struct NHLShiftLine: Identifiable { let id: Int; let name: String; let team: String; var shifts: Int; var toi: Int; var segments: [(Double, Double)] }
struct NHLExtras {
    var stars: [NHLStarLine] = []
    var clips: [NHLGoalClip] = []
    var goalies: [NHLGoalieLine] = []
    var shifts: [NHLShiftLine] = []
    var recapURL: URL? = nil
    var isEmpty: Bool { stars.isEmpty && clips.isEmpty && goalies.isEmpty && shifts.isEmpty && recapURL == nil }
}

struct MLBExtras {
    var decisions: [String] = []
    var weather: String? = nil
    var statcast: [String] = []
    var defense: [(String, String)] = []
    var notes: [(String, String)] = []
    var isEmpty: Bool { decisions.isEmpty && weather == nil && statcast.isEmpty && defense.isEmpty && notes.isEmpty }
}

enum OfficialExtras {
    private static let nhlAbbr = ["LA": "LAK", "NJ": "NJD", "SJ": "SJS", "TB": "TBL", "UTAH": "UTA", "WSH": "WSH", "MON": "MTL", "NAS": "NSH"]
    private static func nhl(_ espnAbbr: String?) -> String { let a = (espnAbbr ?? "").uppercased(); return nhlAbbr[a] ?? a }
    private static func etDay(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "America/New_York"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
    private static func fetchJSON(_ s: String) async -> J? {
        guard let u = URL(string: s), let (d, r) = try? await Upstream.data(from: u),
              (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? J(data: d)
    }
    private static func mmss(_ s: String?) -> Int {
        let p = (s ?? "").split(separator: ":"); guard p.count == 2, let m = Int(p[0]), let sec = Int(p[1]) else { return 0 }
        return m * 60 + sec
    }

    // MARK: NHL

    static func nhlGame(_ game: Game) async -> NHLExtras? {
        guard let home = game.home, let away = game.away else { return nil }
        let hAb = nhl(home.abbreviation), aAb = nhl(away.abbreviation)
        var nhlId: Int? = nil
        var recap: URL? = nil
        for delta in [0, 1, -1] {
            let day = etDay(game.date.addingTimeInterval(TimeInterval(delta * 86400)))
            guard let j = await fetchJSON("https://api-web.nhle.com/v1/score/\(day)") else { continue }
            if let g = j["games"].array.first(where: { $0["homeTeam"]["abbrev"].string == hAb && $0["awayTeam"]["abbrev"].string == aAb }) {
                nhlId = g["id"].int
                if let path = g["threeMinRecap"].string { recap = URL(string: "https://www.nhl.com" + path) }
                break
            }
        }
        guard let id = nhlId else { return nil }
        var out = NHLExtras()
        out.recapURL = recap
        if let land = await fetchJSON("https://api-web.nhle.com/v1/gamecenter/\(id)/landing") {
            out.stars = land["summary"]["threeStars"].array.map { s in
                NHLStarLine(id: s["playerId"].int ?? 0, name: s["name"]["default"].string ?? "",
                            meta: [s["position"].string, "\(s["goals"].int ?? 0) G", "\(s["assists"].int ?? 0) A"].compactMap { $0 }.joined(separator: " · "),
                            headshot: s["headshot"].url)
            }.filter { !$0.name.isEmpty }
            var clips: [NHLGoalClip] = []
            for period in land["summary"]["scoring"].array {
                for g in period["goals"].array {
                    guard let u = g["highlightClipSharingUrl"].url else { continue }
                    let who = g["name"]["default"].string ?? ""
                    let label = [who, g["timeInPeriod"].string, (g["strength"].string ?? "").uppercased() == "EV" ? nil : (g["strength"].string ?? "").uppercased()]
                        .compactMap { $0 }.joined(separator: " · ")
                    clips.append(NHLGoalClip(id: "\(g["eventId"].int ?? clips.count)", label: label, url: u))
                }
            }
            out.clips = clips
        }
        if let box = await fetchJSON("https://api-web.nhle.com/v1/gamecenter/\(id)/boxscore") {
            var lines: [NHLGoalieLine] = []
            for side in ["awayTeam", "homeTeam"] {
                for g in box["playerByGameStats"][side]["goalies"].array where g["starter"].bool == true || g["decision"].string != nil {
                    let dec = g["decision"].string ?? ""
                    let line = [dec.isEmpty ? nil : dec, "\(g["saves"].int ?? 0)/\(g["shotsAgainst"].int ?? 0) saves", g["toi"].string].compactMap { $0 }.joined(separator: " · ")
                    let splits = ["EV \(g["evenStrengthShotsAgainst"].string ?? "–")", "PP \(g["powerPlayShotsAgainst"].string ?? "–")", "SH \(g["shorthandedShotsAgainst"].string ?? "–")"].joined(separator: "  ")
                    lines.append(NHLGoalieLine(id: "\(g["playerId"].int ?? 0)", name: g["name"]["default"].string ?? "", decision: dec, line: line, splits: splits))
                }
            }
            out.goalies = lines
        }
        if let sh = await fetchJSON("https://api.nhle.com/stats/rest/en/shiftcharts?cayenneExp=gameId%3D\(id)") {
            var byPlayer: [Int: NHLShiftLine] = [:]
            for s in sh["data"].array {
                guard let pid = s["playerId"].int else { continue }
                let period = s["period"].int ?? 1
                let start = Double((period - 1) * 1200 + mmss(s["startTime"].string))
                let end = Double((period - 1) * 1200 + mmss(s["endTime"].string))
                var line = byPlayer[pid] ?? NHLShiftLine(id: pid, name: [s["firstName"].string, s["lastName"].string].compactMap { $0 }.joined(separator: " "),
                                                         team: s["teamAbbrev"].string ?? "", shifts: 0, toi: 0, segments: [])
                line.shifts += 1
                line.toi += mmss(s["duration"].string)
                line.segments.append((start, max(end, start + 5)))
                byPlayer[pid] = line
            }
            out.shifts = byPlayer.values.sorted { $0.toi > $1.toi }
        }
        return out.isEmpty ? nil : out
    }

    // MARK: MLB

    private static func norm(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }.split(separator: " ").joined(separator: " ")
    }
    private static func sameTeam(_ a: String, _ b: String) -> Bool {
        let x = norm(a), y = norm(b)
        if x == y { return true }
        // City + mascot spellings differ slightly between feeds ("Athletics" vs "Oakland Athletics"):
        // the mascot (last word) plus any shared city word is a match; ids are never shared.
        let xw = x.split(separator: " "), yw = y.split(separator: " ")
        guard let xm = xw.last, let ym = yw.last, xm == ym else { return false }
        return xw.dropLast().contains { yw.dropLast().contains($0) } || xw.count == 1 || yw.count == 1
    }

    static func mlbGame(_ game: Game) async -> MLBExtras? {
        guard let home = game.home, let away = game.away else { return nil }
        var pk: Int? = nil
        for delta in [0, 1, -1] {
            let day = etDay(game.date.addingTimeInterval(TimeInterval(delta * 86400)))
            guard let j = await fetchJSON("https://statsapi.mlb.com/api/v1/schedule?sportId=1&date=\(day)") else { continue }
            for d in j["dates"].array {
                if let g = d["games"].array.first(where: {
                    sameTeam($0["teams"]["home"]["team"]["name"].string ?? "", home.name)
                        && sameTeam($0["teams"]["away"]["team"]["name"].string ?? "", away.name)
                }) { pk = g["gamePk"].int; break }
            }
            if pk != nil { break }
        }
        guard let id = pk, let j = await fetchJSON("https://statsapi.mlb.com/api/v1.1/game/\(id)/feed/live") else { return nil }
        var out = MLBExtras()
        let dec = j["liveData"]["decisions"]
        var dLines: [String] = []
        if let w = dec["winner"]["fullName"].string { dLines.append("W · \(w)") }
        if let l = dec["loser"]["fullName"].string { dLines.append("L · \(l)") }
        if let s = dec["save"]["fullName"].string { dLines.append("SV · \(s)") }
        out.decisions = dLines
        let w = j["gameData"]["weather"]
        if w["condition"].string != nil || w["temp"].string != nil {
            out.weather = [w["condition"].string, w["temp"].string.map { "\($0)°" }, w["wind"].string.map { "Wind \($0)" }].compactMap { $0 }.joined(separator: " · ")
        }
        // Statcast on the most recent measured pitch and batted ball.
        let plays = j["liveData"]["plays"]["allPlays"].array
        var pitchLine: String? = nil, hitLine: String? = nil
        for p in plays.reversed() where pitchLine == nil || hitLine == nil {
            for ev in (p["playEvents"].array).reversed() {
                let pd = ev["pitchData"]
                if pitchLine == nil, pd["startSpeed"].double != nil {
                    var parts = ["Last pitch \(String(format: "%.1f", pd["startSpeed"].double ?? 0)) mph"]
                    if let spin = pd["breaks"]["spinRate"].double { parts.append("spin \(Int(spin))") }
                    if let br = pd["breaks"]["breakLength"].double { parts.append("break \(String(format: "%.1f", br)) in") }
                    pitchLine = parts.joined(separator: " · ")
                }
                let hd = ev["hitData"]
                if hitLine == nil, hd["launchSpeed"].double != nil {
                    var parts = ["Off the bat \(String(format: "%.1f", hd["launchSpeed"].double ?? 0)) mph"]
                    if let la = hd["launchAngle"].double { parts.append("\(Int(la))°") }
                    if let dist = hd["totalDistance"].double, dist > 0 { parts.append("\(Int(dist)) ft") }
                    if let tr = hd["trajectory"].string { parts.append(tr.replacingOccurrences(of: "_", with: " ")) }
                    hitLine = parts.joined(separator: " · ")
                }
            }
        }
        out.statcast = [pitchLine, hitLine].compactMap { $0 }
        let def = j["liveData"]["linescore"]["defense"]
        let order: [(String, String)] = [("pitcher", "P"), ("catcher", "C"), ("first", "1B"), ("second", "2B"), ("third", "3B"), ("shortstop", "SS"), ("left", "LF"), ("center", "CF"), ("right", "RF")]
        out.defense = order.compactMap { k, label in def[k]["fullName"].string.map { (label, $0) } }
        out.notes = j["liveData"]["boxscore"]["info"].array.compactMap { n in
            guard let label = n["label"].string, let value = n["value"].string, !value.isEmpty else { return nil }
            if label == "Weather" || label == "Wind" { return nil }
            return (label, value)
        }
        return out.isEmpty ? nil : out
    }
}
