import Foundation

// MARK: - App-domain models (independent of ESPN's raw JSON).
// Everything here is Codable so it can be cached on disk and shared with the widget extension.

public enum Sport: String, Codable, CaseIterable, Sendable {
    case soccer, basketball, football, hockey, baseball, mma, racing, tennis, golf
    // Build 8: more free-data sports (two teams with a score, like the team sports above).
    case cricket, rugby, rugbyLeague = "rugby-league", aussieRules = "australian-football", lacrosse, volleyball

    /// True for sports where a "game" is two teams with a score.
    public var isTeamSport: Bool {
        switch self {
        case .soccer, .basketball, .football, .hockey, .baseball: return true
        case .cricket, .rugby, .rugbyLeague, .aussieRules, .lacrosse, .volleyball: return true
        case .mma, .racing, .tennis, .golf: return false
        }
    }
}

public enum GameState: String, Codable, Sendable {
    case pre, live = "in", post, postponed, unknown
}

public struct Competitor: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String            // "Leeds United" / "Kimi Antonelli"
    public var shortName: String       // "Leeds" / "K. Antonelli"
    /// Build 10: names for display — the Arabic club name in Arabic when the free data has it (stored names stay English,
    /// they are what lookups and matching use).
    public var displayName: String { isAthlete ? name : (TeamNames.arabic(name, alt: shortName) ?? name) }
    public var displayShort: String { isAthlete ? shortName : (TeamNames.arabic(name, alt: shortName) ?? shortName) }
    public var abbreviation: String    // "LEE"
    public var logoURL: URL?           // team logo or country flag
    public var headshotURL: URL?
    public var colorHex: String?       // "1d428a"
    public var altColorHex: String?
    public var homeAway: String?       // "home" | "away"
    public var score: String?
    public var isWinner: Bool?
    public var record: String?         // "4-5-2"
    public var seed: String?
    public var order: Int?
    public var linescores: [String]
    public var isAthlete: Bool
    /// Tennis: tiebreak points per set ("" when the set had none), parallel to `linescores`.
    public var tiebreaks: [String]? = nil
    /// Tennis doubles: one flag per player (singles use `logoURL`).
    public var flags: [URL]? = nil
    /// Tennis doubles: "Riera / Herrero".
    public var pairName: String? = nil
    /// Build 25: timeouts this team has left, only when ESPN gives them (NBA/WNBA header `timeoutsRemaining`,
    /// NFL/college `situation.homeTimeouts/awayTimeouts`).
    public var timeoutsLeft: Int? = nil
    /// volleyball-gaps: per-set winner flags, derived from the set scores (the feed carries no flag) —
    /// the linescore card bolds the winning side's set score. Live games leave the current set unflagged.
    public var setWins: [Bool]? = nil
    /// Rest-gaps: record splits beyond the first line ("10-13-3" total, then home / road summaries), NHL & co.
    public var recordLines: [String]? = nil
    /// Rest-gaps (baseball): hits / errors from the competition's own counters (the R/H/E line),
    /// plus the per-inning hits / errors the linescore entries carry, parallel to `linescores`.
    public var hits: Int? = nil
    public var errors: Int? = nil
    public var lineHits: [Int]? = nil
    public var lineErrors: [Int]? = nil
    /// Rest-gaps (tennis): this side serves the current game (`competitors[].possession` on the live feed).
    public var serving: Bool? = nil
    /// Rest-gaps (golf): rounds 1-4 with hole-by-hole cards where the feed carries them (PGA / Champions).
    public var rounds: [GolfRound]? = nil
    /// Rest-gaps (MMA): judges' cards — per judge, the round scores in order; `judgeTotals` the same judges' totals.
    public var judgeCards: [[Int]]? = nil
    public var judgeTotals: [Int]? = nil

    public init(id: String, name: String, shortName: String, abbreviation: String, logoURL: URL? = nil,
                headshotURL: URL? = nil, colorHex: String? = nil, altColorHex: String? = nil, homeAway: String? = nil,
                score: String? = nil, isWinner: Bool? = nil, record: String? = nil, seed: String? = nil,
                order: Int? = nil, linescores: [String] = [], isAthlete: Bool = false) {
        self.id = id; self.name = name; self.shortName = shortName; self.abbreviation = abbreviation
        self.logoURL = logoURL; self.headshotURL = headshotURL; self.colorHex = colorHex; self.altColorHex = altColorHex
        self.homeAway = homeAway; self.score = score; self.isWinner = isWinner; self.record = record; self.seed = seed
        self.order = order; self.linescores = linescores; self.isAthlete = isAthlete
    }
}

public struct Situation: Codable, Hashable, Sendable {
    public var downDistance: String?   // "2nd & 7 at IND 26"
    public var possessionTeamId: String?
    public var balls: Int?
    public var strikes: Int?
    public var outs: Int?
    public var onFirst: Bool?
    public var onSecond: Bool?
    public var onThird: Bool?
    public var lastPlay: String?
}

public struct Game: Codable, Hashable, Sendable, Identifiable {
    public var id: String              // competition id (unique within ESPN)
    public var eventId: String
    public var leagueKey: String       // "soccer/eng.1"
    public var date: Date
    public var name: String            // "Coventry City at Leeds United"
    public var eventName: String?      // "UFC Fight Night: ..." for multi-match events
    public var note: String?           // "East RD 1 · Match 2", weight class, session
    public var state: GameState
    public var statusDetail: String    // "Final", "76'", "2nd 2:22", "Sat 10:00 AM"
    public var shortDetail: String
    public var clock: String?
    public var period: Int?
    public var competitors: [Competitor]
    public var broadcast: String?
    public var venue: String?
    public var situation: Situation?
    /// Raw game clock in seconds and when it was read, so the UI can tick the soccer minute locally between polls.
    public var clockSeconds: Double? = nil
    public var fetchedAt: Date? = nil
    /// Build 10: soccer goals from the scoreboard itself (scorer + minute per team), so Home rows can show
    /// "Hugo Duro 14'" without loading the game. Nil when the feed has none.
    public var goals: [RowGoal]? = nil
    /// Build 20: the competition's own name when a club schedule mixes competitions ("Champions League", "Carabao Cup").
    public var competition: String? = nil
    /// Build 20: red cards per team id (soccer scoreboard details).
    public var redCards: [String: Int]? = nil
    /// Build 25 (owner IMG_9061/62): ESPN's status.type.name ("STATUS_HALFTIME", "STATUS_END_PERIOD", "STATUS_DELAYED" …),
    /// so a break never shows as "Q2 0:00" with a live dot.
    public var statusName: String? = nil
    /// Build 25: the latest play is a timeout — the team id that called it, "" for an official / TV timeout. Nil otherwise.
    public var timeoutBy: String? = nil
    /// Build 25: at a break, each team's top scorer so far ("Z. Williamson 19"), by team id, from the box score.
    public var breakLeaders: [String: String]? = nil
    /// Rest-gaps: what a "period" is called in this competition ("Set", "Quarter", "Half"), from the
    /// summary's format.regulation.displayName — period titles stop saying "Period N" where the feed names them.
    public var periodName: String? = nil
    /// Rest-gaps (tennis): the round ("Quarterfinal", "Round of 16") from `competitions[].round.displayName`.
    public var roundName: String? = nil
    /// Rest-gaps (tennis): the court name (`venue.court`) — `venue` itself stays the city / arena line.
    public var venueCourt: String? = nil
    /// Rest-gaps (MMA): how the fight ended ("KO/TKO", "Submission", "Decision") from the event log's winner entry.
    public var finishMethod: String? = nil
    /// Rest-gaps (MMA): a belt is on the line (an athlete accolade names a title).
    public var titleFight: Bool? = nil
    /// Rest-gaps (MMA): scheduled rounds (`format.regulation.periods`: 5 for title / main-event fights, else 3).
    public var scheduledRounds: Int? = nil
    /// Rest-gaps (MMA): the feed's own fight log worth showing (knockdowns, takedowns, submission attempts,
    /// reversals) as type texts in feed order. The feed gives no athlete or clock for these — never invented.
    public var fightLog: [String]? = nil

    public var home: Competitor? { competitors.first { $0.homeAway == "home" } ?? competitors.last }
    public var away: Competitor? { competitors.first { $0.homeAway == "away" } ?? competitors.first }
    public var isLive: Bool { state == .live }
    public var sport: Sport { Sport(rawValue: String(leagueKey.split(separator: "/").first ?? "")) ?? .soccer }
    public var involvedTeamIds: [String] { competitors.map(\.id) }
}

public struct RowGoal: Codable, Hashable, Sendable {
    public var teamId: String
    public var name: String
    public var minute: String
    public var ownGoal: Bool
    public var penalty: Bool
    public init(teamId: String, name: String, minute: String, ownGoal: Bool, penalty: Bool) {
        self.teamId = teamId; self.name = name; self.minute = minute; self.ownGoal = ownGoal; self.penalty = penalty
    }
}

extension Game {
    /// Soccer lists the home side first (left); North American sports list the away side first.
    public var homeFirst: Bool { sport == .soccer }
    public var leftSide: Competitor? { homeFirst ? home : away }
    public var rightSide: Competitor? { homeFirst ? away : home }
}

// MARK: Standings

public struct StandingsTable: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var columns: [String]       // e.g. ["GP","W","D","L","GD","PTS"]
    public var rows: [StandingsRow]
    public var zones: [StandingsZone]  // legend
}

public struct StandingsRow: Codable, Hashable, Sendable, Identifiable {
    public var id: String { teamId }
    public var teamId: String
    public var rank: Int
    public var name: String
    public var abbreviation: String
    public var logoURL: URL?
    public var values: [String]        // aligned with table.columns
    public var zoneColorHex: String?
    public var zoneName: String?
    public var clincher: String?       // "x", "y", "z", "e"
    /// Build 13: provisional live table — places gained (+) or lost (−) since kick-off; nil when not live.
    public var liveMove: Int? = nil
    /// Build 13: the team is playing right now (live table).
    public var playingLive: Bool? = nil
}

public struct StandingsZone: Codable, Hashable, Sendable {
    public var name: String
    public var colorHex: String
    public var ranks: [Int]
    public var label: String {         // "1-4: Champions League"
        guard let lo = ranks.min(), let hi = ranks.max() else { return name }
        return lo == hi ? "\(lo): \(name)" : "\(lo)-\(hi): \(name)"
    }
}

// MARK: Game detail (summary endpoint)

public struct TeamStat: Codable, Hashable, Sendable, Identifiable {
    public var id: String { key }
    public var key: String
    public var label: String
    public var away: String
    public var home: String
    public var awayValue: Double
    public var homeValue: Double
}

public struct Play: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var clock: String
    public var period: Int?
    public var teamId: String?
    public var isScoring: Bool
    public var isKey: Bool
    public var awayScore: Int?
    public var homeScore: Int?
    /// Play type as sent by the feed ("Foul", "Goal", "Corner Kick"), used as the card title.
    public var kind: String? = nil
    /// nba-gaps: ESPN play type id ("16" timeout, "213"/"215"/"216" challenge, "278"/"279" review, "615" jump ball).
    public var typeId: String? = nil
    /// nba-gaps: shot location in ESPN court coordinates (x 0…50 across, y up the court); nil for
    /// non-shots and for the feed's sentinel value on plays without a real location.
    public var shotX: Double? = nil
    public var shotY: Double? = nil
    public var shootingPlay: Bool? = nil
    public var scoreValue: Int? = nil
    /// nba-gaps: participant athlete ids in feed order (actor first, then assist / block / sub partner).
    public var participantIds: [String]? = nil
    /// nba-gaps: the play's real-world time (feed `wallclock`).
    public var wallclock: Date? = nil
    /// nfl-gaps: the down & distance the play started with ("1st & 10") and the ball spot ("BAL 15"),
    /// from the play's `start` situation — nil for sports/feeds that don't carry it.
    public var downText: String? = nil
    public var spotText: String? = nil
    /// nfl-gaps: yards the play gained (`statYardage`), when the feed gives it.
    public var yards: Int? = nil
    /// nfl-gaps: structured penalty on the play (name / yards / enforcement), when the feed flags one.
    public var penaltyName: String? = nil
    public var penaltyYards: Int? = nil
    public var penaltyStatus: String? = nil
    /// nfl-gaps: the play was a turnover (interception / lost fumble), when the feed flags it.
    public var isTurnover: Bool? = nil

    /// nba-gaps: timeout / challenge / review play (proper badge in the feed, timeouts tallied per team).
    public var isBreakEvent: Bool {
        if let t = typeId, ["16", "213", "215", "216", "278", "279"].contains(t) { return true }
        let k = (kind ?? "").lowercased()
        return k.contains("timeout") || k.contains("challenge") || k.contains("review")
    }
    /// nba-gaps: distance of a located shot from the hoop (25, 1.5) in feet — fitted against the
    /// feed's own distance labels (mean error 0.54 ft over the audit fixture's labelled shots).
    public var shotDistanceFeet: Double? {
        guard let x = shotX, let y = shotY else { return nil }
        let dx = x - 25, dy = y - 1.5
        return (dx * dx + dy * dy).squareRoot()
    }
    /// Rest-gaps: the play's own coordinates where the feed carries them — hockey shot location
    /// (`coordinate`, rink feet), baseball pitch location (`pitchCoordinate`, the feed's 0-250 grid).
    public var x: Double? = nil
    public var y: Double? = nil
    /// Rest-gaps (hockey): manpower state of the play, short form ("EV", "PP", "SH") from `strength`.
    public var strength: String? = nil
    /// Rest-gaps: structured participants (scorer / assister / goalie, pitcher / batter, shooter / saver…)
    /// with the feed's own role text. Names only — ids stay in the parser.
    public var parts: [PlayPart]? = nil
    /// Rest-gaps (hockey): penalty detail on an infraction play ("Minor · 2 min · Tripping").
    public var penalty: String? = nil
    /// Rest-gaps (baseball): the pitch itself ("Sinker · 95 mph") and the count after it ("2-1").
    public var pitch: String? = nil
    public var count: String? = nil
    /// Rest-gaps (baseball): base runners by name after the play ("1B: J. Cox"), from the play's own
    /// onFirst/onSecond/onThird athlete objects resolved against the box score.
    public var runners: String? = nil
    /// Rest-gaps: home win probability (0...1) attached to this play by the feed's `winprobability[].playId`.
    public var winPct: Double? = nil
    /// Rest-gaps: the play is a shot attempt (`shootingPlay` in the feed — hockey shots, basketball attempts).
    public var isShot: Bool = false
}

/// One structured participant of a play, with the feed's role text ("scorer", "pitcher", "face-off-winner").
public struct PlayPart: Codable, Hashable, Sendable {
    public var name: String
    public var role: String
    public init(name: String, role: String) { self.name = name; self.role = role }
}

public struct LineupPlayer: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var shortName: String
    public var jersey: String
    public var position: String        // "G", "CD-L", "SUB"
    public var formationPlace: Int     // 1..11 for starters, 0 for bench
    public var starter: Bool
    public var subbedIn: Bool
    public var subbedOut: Bool
    public var subMinute: String?
    public var replacedName: String?   // for subs: "for I. Fray"
    public var yellowCard: Bool
    public var redCard: Bool
    public var goals: Int
    public var headshotURL: URL?
    /// Build 41 (owner IMG_9184: Güler showed "3 goals" for 1 goal + 2 assists): the roster's own per-play flags —
    /// `didScore` = a goal, `didAssist` = an assist, own goals apart. nil on copies saved by older builds.
    public var assists: Int? = nil
    public var ownGoals: Int? = nil
}

public struct Lineup: Codable, Hashable, Sendable {
    public var teamId: String
    public var formation: String?
    public var players: [LineupPlayer]
    public var starters: [LineupPlayer] { players.filter(\.starter).sorted { $0.formationPlace < $1.formationPlace } }
    public var bench: [LineupPlayer] { players.filter { !$0.starter } }
}

public struct BoxScoreTable: Codable, Hashable, Sendable, Identifiable {
    public var id: String { teamId + title }
    public var teamId: String
    public var title: String           // "Starters" / "Bench" / "Passing"
    public var labels: [String]
    public var rows: [BoxScoreRow]
    /// nba-gaps: the team's totals line, aligned with `labels` (feed `totals`); nil when the feed has none.
    public var totals: [String]? = nil
    /// nba-gaps: a "Did Not Play" table — rows carry a reason instead of stats and render as a plain list.
    public var isDNP: Bool? = nil
}

public struct BoxScoreRow: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var values: [String]
    public var headshotURL: URL? = nil
    public var jersey: String? = nil
    /// Build 25 (owner IMG_9050): on the court right now (live basketball only; nil = unknown / not shown).
    public var onCourt: Bool? = nil
    /// nba-gaps: position abbreviation from the box score ("G", "F", "C").
    public var position: String? = nil
    /// nba-gaps: ejected from the game (feed flag) — marked in the name cell.
    public var ejected: Bool? = nil
    /// nba-gaps: did-not-play reason ("COACH'S DECISION"); non-nil marks a DNP row.
    public var dnpReason: String? = nil
}

/// b38: one recent game of a team (summary `lastFiveGames`): the result from that team's view, the opponent, home or
/// away, the team's own score and the opponent's, and the date.
public struct FormResult: Codable, Hashable, Sendable {
    public var result: String
    public var opponent: String
    public var opponentAbbr: String?
    public var home: Bool
    public var own: String?
    public var opp: String?
    public var date: Date?
    public init(result: String, opponent: String, opponentAbbr: String?, home: Bool, own: String?, opp: String?, date: Date?) {
        self.result = result; self.opponent = opponent; self.opponentAbbr = opponentAbbr; self.home = home
        self.own = own; self.opp = opp; self.date = date
    }
}

public struct GameDetail: Codable, Hashable, Sendable {
    public var game: Game
    public var teamStats: [TeamStat]
    public var plays: [Play]
    public var lineups: [Lineup]
    public var boxScore: [BoxScoreTable]
    public var standings: [StandingsTable]
    public var previousMeetings: [Game]
    public var seriesSummary: String?
    public var scorers: [String: [String]] // teamId -> ["S. Rodríguez 90+2'"]
    /// Home-team win probability (0…1) after each play, from ESPN `winprobability` (US sports).
    public var winProbability: [Double]? = nil
    /// Soccer gaps #9: pre-match 1X2 probabilities (home, draw, away — normalized implied probabilities
    /// from the summary's odds line; the provider is never named in the UI). Nil when no line exists.
    public var oddsProbs: [Double]? = nil
    /// Official clips listed in the game JSON (b41: any length), played inline.
    public var videos: [VideoClip]? = nil
    /// Recent form per team id, newest first: "WDLWW" (soccer `lastFiveGames`).
    public var form: [String: String]? = nil
    /// b38: the games behind `form`, per team id, as the summary lists them (`lastFiveGames` events: opponent,
    /// home / away, both scores, date). Every sport whose summary carries them.
    public var formGames: [String: [FormResult]]? = nil
    /// Soccer goals in match order, from the basic event list (always there, even when the match centre isn't).
    public var goals: [GoalEvent]? = nil
    /// Build 12: season leaders per team id (US sports summaries, pre-game "key players"), best first.
    public var leaders: [String: [KeyLeader]]? = nil
    /// nba-gaps: per-team injury lists from the summary (`injuries`), in feed order.
    public var injuries: [TeamInjuries]? = nil
    /// nba-gaps: officials from `gameInfo` (name + role), when the feed names them.
    public var officials: [GameOfficial]? = nil
    /// nba-gaps: announced attendance from `gameInfo`.
    public var attendance: Int? = nil
    /// nba-gaps: venue photo + city from `gameInfo.venue` (the header game already carries the name).
    public var venueImage: URL? = nil
    public var venueCity: String? = nil
    /// b37: the venue name from `gameInfo.venue.fullName` (the header game often has none for NBA).
    public var venueName: String? = nil
    /// nba-gaps: the game's own post-game recap (summary `article`).
    public var recap: GameRecap? = nil
    /// nba-gaps odds: the feed's pickcenter line, when the summary carries one.
    public var odds: GameOdds? = nil
    /// nba-gaps: athlete id → display name, from the box score / leaders / injuries of this summary —
    /// resolves play participants for tap-through.
    public var athleteNames: [String: String]? = nil
    /// nfl-gaps: the game's drives, oldest first (football summaries), and the drive in progress live.
    public var drives: [DriveInfo]? = nil
    public var currentDrive: DriveInfo? = nil
    /// nfl-gaps: the feed's ready-made scoring summary (score plays with PAT / 2-pt detail), in game order.
    public var scoringSummary: [ScoringPlayInfo]? = nil
    /// nfl-gaps: win probability with the tie share kept and each point tied to its play id.
    public var winProbPoints: [WinProbPoint]? = nil
    /// nfl-gaps: every broadcast outlet the feed lists (name + station), not just the first.
    public var broadcastNames: [String]? = nil
    /// nfl-gaps: venue surface from `gameInfo.venue.grass` (true = natural grass).
    public var venueGrass: Bool? = nil
    /// nba-gaps: anything for the game-info card (officials, attendance, venue photo).
    public var hasGameInfo: Bool { officials?.isEmpty == false || attendance != nil || venueImage != nil || venueName != nil }
    /// cricket-gaps: player of the match (header status.featuredAthletes).
    public var potm: String? = nil
    /// cricket-gaps: the feed's match notes — the toss first, then powerplay / milestone / DRS notes.
    public var infoNotes: [String]? = nil
    /// cricket-gaps: the live chase equation ("Need 51 off 24 balls · req 12.75"), payload numbers only.
    public var chaseLine: String? = nil
    /// afl-gaps: the last-ten-scores timeline (team ids in order) from the summary's lastTen.
    public var momentum: [String]? = nil
    // (Injuries / officials / attendance / broadcasts: the basketball round's TeamInjuries /
    // GameOfficial / attendance / broadcastNames models cover them — rest-gaps reuses those.)
    /// Rest-gaps (hockey): who is on the ice now, team id -> player names (live summaries carry `onIce`).
    public var onIce: [String: [String]]? = nil
    /// Rest-gaps (baseball): team stats in the feed's own groups (Batting / Pitching / Fielding) — the flat
    /// `teamStats` pairing breaks on this shape (it produced four phantom rows), so grouped sports use this.
    public var statGroups: [TeamStatGroup]? = nil
    /// Rest-gaps (baseball): probable starting pitchers with their season line, pre-game.
    public var probables: [ProbablePitcher]? = nil
    /// Rest-gaps (baseball): batting orders from `rosters` (starters in bat order + bench), per team.
    public var battingOrders: [BattingOrder]? = nil
    /// Rest-gaps (baseball): the live situation with names — batter, pitcher, on-deck from the summary.
    public var liveSituation: LiveSituation? = nil
}

/// nfl-gaps: one drive from the summary's `drives` — the chart row (start spot, plays/yards/time, result).
public struct DriveInfo: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var teamId: String?
    public var description: String        // "8 plays, 85 yards, 4:06"
    public var startText: String?         // "BAL 15"
    public var endText: String?
    public var result: String?            // "TD", "PUNT", "INT"…
    public var displayResult: String?     // "Touchdown"
    public var yards: Int?
    public var playsCount: Int?
    public var timeElapsed: String?       // "4:06"
    public var isScore: Bool = false
    /// Drive start in yards-to-endzone terms (85 = own 15), for the average-drive-start line.
    public var startYardLine: Int? = nil
    public var startPeriod: Int? = nil
    public var startClock: String? = nil
    /// The drive's last play text (the live "current drive" card).
    public var lastPlayText: String? = nil
    public init(id: String, teamId: String?, description: String, startText: String?, endText: String?, result: String?,
                displayResult: String?, yards: Int?, playsCount: Int?, timeElapsed: String?, isScore: Bool) {
        self.id = id; self.teamId = teamId; self.description = description; self.startText = startText; self.endText = endText
        self.result = result; self.displayResult = displayResult; self.yards = yards; self.playsCount = playsCount
        self.timeElapsed = timeElapsed; self.isScore = isScore
    }
}

/// nfl-gaps: one scoring play from the summary's `scoringPlays` list.
public struct ScoringPlayInfo: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var teamId: String?
    public var text: String               // "Devontez Walker 38 Yd pass from Lamar Jackson (Tyler Loop Kick)"
    public var typeText: String?          // "Passing Touchdown"
    public var clock: String
    public var period: Int?
    public var awayScore: Int?
    public var homeScore: Int?
    public init(id: String, teamId: String?, text: String, typeText: String?, clock: String, period: Int?, awayScore: Int?, homeScore: Int?) {
        self.id = id; self.teamId = teamId; self.text = text; self.typeText = typeText; self.clock = clock
        self.period = period; self.awayScore = awayScore; self.homeScore = homeScore
    }
}

/// nfl-gaps: one win-probability sample: home win share, tie share, and the play it followed.
public struct WinProbPoint: Codable, Hashable, Sendable {
    public var home: Double
    public var tie: Double = 0
    public var playId: String? = nil
    public init(home: Double, tie: Double = 0, playId: String? = nil) {
        self.home = home; self.tie = tie; self.playId = playId
    }
}

/// nba-gaps: one team's injury list from the game summary.
public struct TeamInjuries: Codable, Hashable, Sendable, Identifiable {
    public var id: String { teamId }
    public var teamId: String
    public var entries: [InjuryEntry]
}

/// nba-gaps: one injured player: status ("Out", "Day-To-Day"), what it is, and the expected return.
public struct InjuryEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var status: String
    public var detail: String? = nil
    public var returnDate: String? = nil
    public var headshot: URL? = nil
}

/// nba-gaps: one official from `gameInfo.officials`.
public struct GameOfficial: Codable, Hashable, Sendable, Identifiable {
    public var id: String { name }
    public var name: String
    public var role: String? = nil
}

/// nba-gaps: the summary's own recap article (headline + story lead).
public struct GameRecap: Codable, Hashable, Sendable {
    public var headline: String
    public var text: String
}

/// nba-gaps odds: one bookmaker line from `pickcenter` (spread text, total, money lines).
public struct GameOdds: Codable, Hashable, Sendable {
    public var provider: String? = nil
    public var details: String? = nil
    public var overUnder: Double? = nil
    public var awayMoneyLine: Int? = nil
    public var homeMoneyLine: Int? = nil
}


/// Team stats under the feed's own group title (baseball's Batting / Pitching / Fielding).
public struct TeamStatGroup: Codable, Hashable, Sendable, Identifiable {
    public var id: String { title }
    public var title: String
    public var stats: [TeamStat]
    public init(title: String, stats: [TeamStat]) { self.title = title; self.stats = stats }
}

/// A probable starting pitcher and the season line the feed prints for him.
public struct ProbablePitcher: Codable, Hashable, Sendable, Identifiable {
    public var id: String { teamId }
    public var teamId: String
    public var name: String
    public var line: String?           // "12-4 · 3.21 ERA · 168 K" as the feed's own stats read
    public var headshotURL: URL?
    public init(teamId: String, name: String, line: String?, headshotURL: URL?) {
        self.teamId = teamId; self.name = name; self.line = line; self.headshotURL = headshotURL
    }
}

/// One spot in a batting order.
public struct BattingSpot: Codable, Hashable, Sendable, Identifiable {
    public var id: String { name }
    public var name: String
    public var position: String        // "SS", "C", "DH"
    public var jersey: String?
    public var headshotURL: URL?
    public init(name: String, position: String, jersey: String?, headshotURL: URL?) {
        self.name = name; self.position = position; self.jersey = jersey; self.headshotURL = headshotURL
    }
}

/// A team's batting order: the nine starters in order, then the bench.
public struct BattingOrder: Codable, Hashable, Sendable, Identifiable {
    public var id: String { teamId }
    public var teamId: String
    public var starters: [BattingSpot]
    public var bench: [BattingSpot]
    public init(teamId: String, starters: [BattingSpot], bench: [BattingSpot]) {
        self.teamId = teamId; self.starters = starters; self.bench = bench
    }
}

/// Baseball's live situation with the people named (the summary's situation + the latest play's people).
public struct LiveSituation: Codable, Hashable, Sendable {
    public var batter: String?
    public var pitcher: String?
    public var onDeck: String?
    public var inHole: String?
    public init(batter: String?, pitcher: String?, onDeck: String?, inHole: String?) {
        self.batter = batter; self.pitcher = pitcher; self.onDeck = onDeck; self.inHole = inHole
    }
}

/// One golf round: total strokes, the to-par line, and the hole-by-hole card when the feed carries it.
public struct GolfRound: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { number }
    public var number: Int             // 1...4 (playoff holes, period 5+, are not rounds)
    public var strokes: Int?           // `linescores[].value`
    public var toPar: String           // `linescores[].displayValue` ("-4", "E")
    public var holes: [GolfHole]
    public init(number: Int, strokes: Int?, toPar: String, holes: [GolfHole]) {
        self.number = number; self.strokes = strokes; self.toPar = toPar; self.holes = holes
    }
}

/// One hole of a golf round card, in the order played.
public struct GolfHole: Codable, Hashable, Sendable, Identifiable {
    public var id: Int { hole }
    public var hole: Int               // the hole number (`period` of the nested linescore)
    public var strokes: Int?
    public var scoreType: String       // relative to par as the feed prints it ("E", "-1", "+2")
    public init(hole: Int, strokes: Int?, scoreType: String) {
        self.hole = hole; self.strokes = strokes; self.scoreType = scoreType
    }
}

/// Build 12: one team leader from the game summary ("Points · 28.1 · J. Tatum").
public struct KeyLeader: Codable, Hashable, Sendable, Identifiable {
    public var id: String { title + name }
    public var title: String
    public var name: String
    public var value: String
    public var athleteId: String?
    public var headshot: URL?
    public init(title: String, name: String, value: String, athleteId: String?, headshot: URL?) {
        self.title = title; self.name = name; self.value = value; self.athleteId = athleteId; self.headshot = headshot
    }
}

/// One goal from the game summary's key events: minute, scorer (+ photo id), assist, score after it.
public struct GoalEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var teamId: String
    public var clock: String            // "36'", "90'+2'"
    public var scorer: String
    public var scorerId: String?
    public var assist: String?
    public var ownGoal: Bool
    public var penalty: Bool
    public var homeScore: Int
    public var awayScore: Int
    public init(id: String, teamId: String, clock: String, scorer: String, scorerId: String?, assist: String?, ownGoal: Bool, penalty: Bool, homeScore: Int, awayScore: Int) {
        self.id = id; self.teamId = teamId; self.clock = clock; self.scorer = scorer; self.scorerId = scorerId; self.assist = assist
        self.ownGoal = ownGoal; self.penalty = penalty; self.homeScore = homeScore; self.awayScore = awayScore
    }
    /// ESPN soccer headshot (404 for many players: callers show initials then).
    public var photoURL: URL? { scorerId.flatMap { URL(string: "https://a.espncdn.com/i/headshots/soccer/players/full/\($0).png") } }
}

public struct VideoClip: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var duration: Int
    public var thumbnail: URL?
    public var mp4: URL?
    public var web: URL?
    /// b41: the adaptive stream (lighter on mobile data than the MP4), when the game JSON lists one.
    public var hls: URL? = nil
}

// MARK: Teams

public struct TeamInfo: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var leagueKey: String
    public var name: String
    public var shortName: String
    public var abbreviation: String
    public var logoURL: URL?
    public var colorHex: String?
    public var altColorHex: String?
    public var standingSummary: String?
    public var record: String?
    public var displayName: String { TeamNames.arabic(name, alt: shortName) ?? name }
    public var displayShort: String { TeamNames.arabic(name, alt: shortName) ?? shortName }
}

public struct RosterPlayer: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var jersey: String?
    public var position: String?
    public var age: Int?
    public var headshotURL: URL?
    public var nationality: String?
}

public struct TeamPage: Codable, Hashable, Sendable {
    public var team: TeamInfo
    public var schedule: [Game]        // full season, sorted by date
    public var roster: [RosterPlayer]
}

// MARK: Follows

public struct FollowedTeam: Codable, Hashable, Sendable, Identifiable {
    public var id: String { leagueKey + "#" + teamId }
    public var teamId: String
    public var leagueKey: String
    public var name: String
    public var abbreviation: String
    public var logoURL: URL?
    public var colorHex: String?
    public var displayName: String { TeamNames.arabic(name) ?? name }
}
