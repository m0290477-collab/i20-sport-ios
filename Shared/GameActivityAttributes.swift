#if canImport(ActivityKit)
import ActivityKit
import Foundation

/// Live Activity / Dynamic Island payload for one game. Shared by the app (which starts and
/// updates it) and the widget extension (which draws it).
///
/// Updates today come from the app itself (foreground polling + background refresh), because
/// there is no paid push server. The ContentState is kept small and Codable so a free push
/// relay can later send the exact same JSON as an ActivityKit push ("content-state").
public struct GameActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var awayScore: String
        public var homeScore: String
        public var status: String          // "76'", "Q3 4:12", "Final"
        public var isLive: Bool
        public var isFinal: Bool
        public var lastPlay: String?
        public var lastPlayTeamIsHome: Bool?
        public var hidden: Bool            // spoiler mode: show "–"
        public var updatedAt: Date
        /// Soccer: the moment the match clock read 0:00, so the Lock Screen can tick the clock by itself
        /// between updates (`Text(timerInterval:)`). Nil when the clock is stopped or not a running clock.
        public var clockAnchor: Date?
        /// Countdown clocks (basketball, football, hockey): the moment the running game clock reaches 0:00.
        /// Nil while the clock is stopped (the status text then shows the frozen time).
        public var clockEnd: Date?
        /// Build 8: the most-reacted moment of the game ("GOAL · Salah 67'"), set by the relay from fans' reactions.
        public var hotMoment: String? = nil
        /// Build 25: the game is live but at a break (halftime, end of a period, delay) — a steady amber dot, no clock.
        public var paused: Bool? = nil
        /// Build 25: "Timeout · Pelicans" while the latest play is a timeout.
        public var timeout: String? = nil
        /// Whether the Lock Screen should show the break look (the app's flag, else the status text for relay pushes).
        public var isBreak: Bool { isLive && (paused ?? GameText.isBreakStatus(status)) }

        public init(awayScore: String, homeScore: String, status: String, isLive: Bool, isFinal: Bool,
                    lastPlay: String?, lastPlayTeamIsHome: Bool?, hidden: Bool, updatedAt: Date, clockAnchor: Date? = nil, clockEnd: Date? = nil) {
            self.clockEnd = clockEnd
            self.awayScore = awayScore; self.homeScore = homeScore; self.status = status
            self.isLive = isLive; self.isFinal = isFinal; self.lastPlay = lastPlay
            self.lastPlayTeamIsHome = lastPlayTeamIsHome; self.hidden = hidden; self.updatedAt = updatedAt
            self.clockAnchor = clockAnchor
        }
    }

    public var gameId: String
    public var eventId: String
    public var leagueKey: String
    public var leagueName: String
    public var awayAbbr: String
    public var homeAbbr: String
    public var awayColorHex: String
    public var homeColorHex: String
    /// File names inside the App Group "logos" folder (Live Activities cannot download images).
    public var awayLogoFile: String?
    public var homeLogoFile: String?
    /// A star next to the team the user follows.
    public var awayFollowed: Bool?
    public var homeFollowed: Bool?
    /// Kick-off time (pre-game layout: day + time and a countdown in the last 24 h).
    public var kickoff: Date?
    /// Small line under the league: stage / matchday · venue.
    public var subtitle: String?
    /// Build 12: full team names (English as stored; drawn in Arabic when the app is in Arabic). Older payloads
    /// without them fall back to the abbreviation.
    public var awayName: String? = nil
    public var homeName: String? = nil

    public init(gameId: String, eventId: String, leagueKey: String, leagueName: String,
                awayAbbr: String, homeAbbr: String, awayColorHex: String, homeColorHex: String,
                awayLogoFile: String?, homeLogoFile: String?, awayFollowed: Bool? = nil, homeFollowed: Bool? = nil,
                kickoff: Date? = nil, subtitle: String? = nil, awayName: String? = nil, homeName: String? = nil) {
        self.kickoff = kickoff; self.subtitle = subtitle; self.awayName = awayName; self.homeName = homeName
        self.gameId = gameId; self.eventId = eventId; self.leagueKey = leagueKey; self.leagueName = leagueName
        self.awayAbbr = awayAbbr; self.homeAbbr = homeAbbr; self.awayColorHex = awayColorHex
        self.homeColorHex = homeColorHex; self.awayLogoFile = awayLogoFile; self.homeLogoFile = homeLogoFile
        self.awayFollowed = awayFollowed; self.homeFollowed = homeFollowed
    }
}
#endif
