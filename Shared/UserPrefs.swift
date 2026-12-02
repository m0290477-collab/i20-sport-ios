import Foundation

/// A bell subscription. `targetId` is the event id (game), the league key (league) or the team id (team).
public struct AlertSub: Codable, Hashable, Sendable, Identifiable {
    public enum Scope: String, Codable, Sendable { case game, league, team }
    public var scope: Scope
    public var leagueKey: String
    public var targetId: String
    public var title: String
    public var subtitle: String?
    public var logoURL: URL?
    public var logo2URL: URL?
    /// "sport.kind" keys (see NotifCatalog).
    public var kinds: [String]
    public var liveActivity: Bool = false
    /// Game subscriptions only: safety expiry (kick-off + 8 h). They are also removed at full time.
    public var expires: Date?
    public var gameDate: Date?
    public var id: String { scope.rawValue + "|" + leagueKey + "|" + targetId }

    public init(scope: Scope, leagueKey: String, targetId: String, title: String, subtitle: String? = nil, logoURL: URL? = nil,
                logo2URL: URL? = nil, kinds: [String], liveActivity: Bool = false, expires: Date? = nil, gameDate: Date? = nil) {
        self.scope = scope; self.leagueKey = leagueKey; self.targetId = targetId; self.title = title; self.subtitle = subtitle
        self.logoURL = logoURL; self.logo2URL = logo2URL; self.kinds = kinds; self.liveActivity = liveActivity
        self.expires = expires; self.gameDate = gameDate
    }
}

/// Build 8: a favourite player. `source` "fm" = soccer (match-centre ids, photo from its image host),
/// "espn" = every other sport (athlete id + league key, headshot from the scoreboard image host).
/// Build 22: the two kinds of media push alerts.
public enum MediaAlertType: String, Codable, Sendable { case news = "n", videos = "v" }

public struct FollowedPlayer: Codable, Hashable, Sendable, Identifiable {
    public var id: String { source + ":" + playerId }
    public var playerId: String
    public var source: String
    public var name: String
    public var team: String?
    public var teamId: String?
    public var leagueKey: String?
    public var photoURL: URL?
    public var flag: String?
    public var position: String?
    public init(playerId: String, source: String, name: String, team: String? = nil, teamId: String? = nil, leagueKey: String? = nil,
                photoURL: URL? = nil, flag: String? = nil, position: String? = nil) {
        self.playerId = playerId; self.source = source; self.name = name; self.team = team; self.teamId = teamId
        self.leagueKey = leagueKey; self.photoURL = photoURL; self.flag = flag; self.position = position
    }
}

/// Everything the user chooses. Stored as one JSON blob in the App Group so the widget
/// extension and Live Activity read exactly what the app wrote.
public struct UserPrefs: Codable, Equatable, Sendable {
    public var followedLeagues: [String] = LeagueCatalog.defaultFollowed   // ordered; drives menu + Home order
    public var followedTeams: [FollowedTeam] = []                           // ordered
    public var language: AppLanguage = .system
    /// Spoiler mode: scores hidden for these team ids ("{leagueKey}#{teamId}") until tapped.
    public var spoilerTeams: Set<String> = []
    /// Global spoiler switch hides every score.
    public var spoilerAll: Bool = false
    /// Auto-start Live Activities for these teams / leagues.
    public var liveActivityTeams: Set<String> = []
    public var liveActivityLeagues: Set<String> = []
    public var goalHaptics: Bool = true
    public var onboarded: Bool = false
    public var dismissedTips: Set<String> = []
    /// Match alerts (push from the relay) for followed teams, and which events alert (each with its own sound).
    public var matchAlerts: Bool = false
    /// "sport.kind" keys, e.g. "soccer.goal", "basketball.close" (see NotifCatalog).
    public var alertKinds: Set<String> = UserPrefs.defaultAlertKinds
    /// One-time decode migration: stored sets from before the second-half whistle kind existed gain it
    /// once (it defaults on); the flag is stored with the prefs, so turning the kind off stays off.
    public var secondHalfKindAdded: Bool = false
    /// Rest-gaps: the seven sports that gained alert kinds later (cricket, rugby, AFL, lacrosse,
    /// volleyball, golf) join a stored alertKinds set exactly once, like secondhalf did.
    public var restSportsKindsAdded: Bool = false
    /// Same one-time migration for the tennis set kind (rest-gaps): stored sets gain it once.
    public var tennisSetKindAdded: Bool = false
    /// Legacy (build ≤ 7) per-event sound picks. No longer used or sent: every event has its own fixed sound.
    public var alertSounds: [String: String] = [:]
    /// Alert sounds: "on" = each event's own i20 sound, "default" = the standard iOS sound, "off" = silent banners.
    public var soundMode: SoundMode = .on
    public var quietHours: Bool = false
    public var quietStart: Int = 23 * 60
    public var quietEnd: Int = 7 * 60
    /// On: alerts only for followed teams. Off: every game in followed leagues.
    public var onlyTeams: Bool = true
    public static let defaultAlertKinds: Set<String> = [
        "soccer.goal", "soccer.red", "soccer.var", "soccer.kickoff", "soccer.secondhalf", "soccer.fulltime",
        "basketball.start", "basketball.close", "basketball.final",
        "football.td", "football.fg", "football.turnover", "football.final",
        "hockey.goal", "hockey.final", "baseball.hr", "baseball.close", "baseball.final",
        "tennis.set", "tennis.match", "racing.start", "racing.finish", "mma.start", "mma.result", "boxing.start", "boxing.result",
        "cricket.start", "cricket.wicket", "cricket.milestone", "cricket.final",
        "rugby.start", "rugby.try", "rugby.final", "rugby-league.start", "rugby-league.try", "rugby-league.final",
        "australian-football.start", "australian-football.goal", "australian-football.behind", "australian-football.final",
        "lacrosse.start", "lacrosse.goal", "lacrosse.final", "volleyball.start", "volleyball.final",
        "golf.start", "golf.finish"]
    /// Short effect sounds inside the app (goal, red card, …) while a game page is open.
    public var inAppSounds: Bool = true
    /// Bell subscriptions: one game, a whole league, or a team, each with its own events.
    public var alertSubs: [AlertSub] = []
    /// Followed teams whose bell the user turned off (still followed, no alerts).
    public var mutedTeams: Set<String> = []
    /// Order of every league (followed or not), set by dragging in Customize; drives Home and the menu.
    /// Leagues missing from it (new in a later version) follow in catalogue order.
    public var leagueOrder: [String] = []
    /// Leagues the user hid from the menu (Edit in the menu).
    public var menuHidden: Set<String> = []
    /// Build 8: favourite players (Home row + alerts for their goals, red cards and full-time rating).
    public var followedPlayers: [FollowedPlayer] = []
    /// "goal", "card", "rating" — which followed-player alerts the relay sends.
    public var playerAlertKinds: Set<String> = ["goal", "card", "rating"]
    /// Match Day: a Live Activity starts by itself about an hour before a followed team's game (relay push-to-start).
    public var matchDay: Bool = false
    /// Build 10 smart alerts (opt-in): "lineups are out" about an hour before a followed team's game (relay push),
    /// and a reminder 10 minutes before kick-off (scheduled on this phone).
    public var lineupAlerts: Bool = false
    public var kickoffReminder: Bool = false
    /// Build 22: push alerts for news and videos about what the user follows. Master switches, then per target
    /// ("n|<id>" / "v|<id>" → on/off; id = "league#teamId", a league key, or "p:<playerId>"). Missing = default:
    /// teams and players News + Videos on; leagues News off, Videos on.
    public var newsAlerts: Bool = true
    /// Build 22: the onboarding Notifications step was seen (shown once to upgrading users who never saw it).
    public var notifOnboarded: Bool = false
    public var videoAlerts: Bool = true
    /// Build 41 (owner): a push when a new goal clip / the full highlight of a followed team's game is out (default on).
    public var goalVideoAlerts: Bool = true
    public var mediaAlerts: [String: Bool] = [:]
    /// Build 22: per-league and per-player Scores / Goals switches (followed teams keep `mutedTeams`).
    public var mutedLeagues: Set<String> = []
    public var mutedPlayers: Set<String> = []
    /// Build 41: "Mute this game" (notification long-press): "league#eventId" → until (seconds since 1970).
    public var mutedGames: [String: Double] = [:]
    public static func mediaDefault(_ type: MediaAlertType, id: String) -> Bool {
        let isLeague = !id.contains("#") && !id.hasPrefix("p:")
        return isLeague ? type == .videos : true
    }
    public func mediaOn(_ type: MediaAlertType, id: String) -> Bool { mediaAlerts[type.rawValue + "|" + id] ?? Self.mediaDefault(type, id: id) }
    public mutating func setMedia(_ type: MediaAlertType, id: String, _ on: Bool) {
        let k = type.rawValue + "|" + id
        if on == Self.mediaDefault(type, id: id) { mediaAlerts.removeValue(forKey: k) } else { mediaAlerts[k] = on }
    }
    /// Onboarding version the user finished (2 = build 8: leagues → teams → players).
    public var onboardingVersion: Int = 0
    /// Bump when onboarding changes enough that existing users should see it once more (2 = build 8 favourites).
    public static let onboardingCurrent = 2
    /// Existing install that finished an older onboarding: show the new one once (pre-filled, with Skip).
    public var needsOnboardingUpgrade: Bool { onboarded && onboardingVersion < Self.onboardingCurrent }

    /// Every catalogue league in the user's order: followed leagues first (in their order) for a new install.
    public var orderedLeagues: [String] {
        let all = LeagueCatalog.all.map(\.key)
        var out = leagueOrder.filter { all.contains($0) }
        if out.isEmpty { out = followedLeagues.filter { all.contains($0) } }
        // Build 41: leagues outside the user's own order follow the shared popularity rank (was catalogue order).
        for d in LeagueCatalog.byPopularity where !out.contains(d.key) { out.append(d.key) }
        return out
    }

    // MARK: build 41 — one club = one follow (the same club listed under its league AND a cup / continental section)

    /// The id space a team id belongs to: ESPN soccer ids are global across every ESPN soccer competition (Real
    /// Madrid is 86 in LaLiga and in the Champions League); FotMob-fed leagues have their own ids; other sports keep
    /// one id space per sport.
    public static func teamSpace(_ leagueKey: String) -> String {
        leagueKey.hasPrefix("soccer/fm.") ? "fm" : String(leagueKey.split(separator: "/").first ?? "")
    }
    /// Same club? Same id space + same id; outside soccer the name must match too (US leagues reuse small numbers).
    public static func sameTeam(_ aId: String, _ aLeague: String, _ aName: String, _ bId: String, _ bLeague: String, _ bName: String) -> Bool {
        guard aId == bId, teamSpace(aLeague) == teamSpace(bLeague) else { return false }
        if aLeague == bLeague || aLeague.hasPrefix("soccer/") { return true }
        return aName.caseInsensitiveCompare(bName) == .orderedSame
    }
    public func followIndices(teamId: String, leagueKey: String, name: String) -> [Int] {
        followedTeams.indices.filter { Self.sameTeam(followedTeams[$0].teamId, followedTeams[$0].leagueKey, followedTeams[$0].name, teamId, leagueKey, name) }
    }
    public func isFollowingClub(teamId: String, leagueKey: String, name: String) -> Bool {
        !followIndices(teamId: teamId, leagueKey: leagueKey, name: name).isEmpty
    }
    /// Followed clubs counted once each (Next button).
    public var uniqueFollowedTeams: [FollowedTeam] {
        var out: [FollowedTeam] = []
        for t in followedTeams where !out.contains(where: { Self.sameTeam($0.teamId, $0.leagueKey, $0.name, t.teamId, t.leagueKey, t.name) }) { out.append(t) }
        return out
    }
    /// What Home and the page swipe show: followed leagues in order, minus those hidden with the eye in menu Edit.
    public var homeLeagues: [String] { followedLeagues.filter { !menuHidden.contains($0) } }
    /// Keeps followedLeagues in the user's league order.
    public mutating func sortFollowed() {
        let o = orderedLeagues
        followedLeagues.sort { (o.firstIndex(of: $0) ?? 999) < (o.firstIndex(of: $1) ?? 999) }
    }

    public init() {}

    enum CodingKeys: String, CodingKey {
        case followedLeagues, followedTeams, language, spoilerTeams, spoilerAll,
             liveActivityTeams, liveActivityLeagues, goalHaptics, onboarded,
             matchAlerts, alertKinds, secondHalfKindAdded, restSportsKindsAdded, tennisSetKindAdded, quietHours, quietStart, quietEnd, onlyTeams, alertSubs, mutedTeams,
             leagueOrder, menuHidden, followedPlayers, playerAlertKinds, matchDay, onboardingVersion, soundMode,
             lineupAlerts, kickoffReminder, newsAlerts, videoAlerts, goalVideoAlerts, mediaAlerts, mutedLeagues, mutedPlayers, mutedGames, notifOnboarded,
             dismissedTips, alertSounds, inAppSounds
    }

    /// Tolerant decoding: a field added in a later version never wipes the user's follows.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = UserPrefs()
        followedLeagues = try c.decodeIfPresent([String].self, forKey: .followedLeagues) ?? d.followedLeagues
        followedTeams = try c.decodeIfPresent([FollowedTeam].self, forKey: .followedTeams) ?? d.followedTeams
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? d.language
        spoilerTeams = try c.decodeIfPresent(Set<String>.self, forKey: .spoilerTeams) ?? d.spoilerTeams
        spoilerAll = try c.decodeIfPresent(Bool.self, forKey: .spoilerAll) ?? d.spoilerAll
        liveActivityTeams = try c.decodeIfPresent(Set<String>.self, forKey: .liveActivityTeams) ?? d.liveActivityTeams
        liveActivityLeagues = try c.decodeIfPresent(Set<String>.self, forKey: .liveActivityLeagues) ?? d.liveActivityLeagues
        goalHaptics = try c.decodeIfPresent(Bool.self, forKey: .goalHaptics) ?? d.goalHaptics
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? d.onboarded
        dismissedTips = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedTips) ?? d.dismissedTips
        matchAlerts = try c.decodeIfPresent(Bool.self, forKey: .matchAlerts) ?? d.matchAlerts
        let kinds = try c.decodeIfPresent(Set<String>.self, forKey: .alertKinds) ?? d.alertKinds
        // Build-5 dev builds stored soccer kinds without a sport prefix.
        alertKinds = Set(kinds.map { $0.contains(".") ? $0 : "soccer." + $0 })
        // The second-half whistle kind arrived later and defaults on: a stored set gains it exactly once.
        secondHalfKindAdded = try c.decodeIfPresent(Bool.self, forKey: .secondHalfKindAdded) ?? d.secondHalfKindAdded
        if !secondHalfKindAdded { alertKinds.insert("soccer.secondhalf"); secondHalfKindAdded = true }
        restSportsKindsAdded = try c.decodeIfPresent(Bool.self, forKey: .restSportsKindsAdded) ?? d.restSportsKindsAdded
        if !restSportsKindsAdded {
            alertKinds.formUnion(["cricket.start", "cricket.wicket", "cricket.milestone", "cricket.final",
                "rugby.start", "rugby.try", "rugby.final", "rugby-league.start", "rugby-league.try", "rugby-league.final",
                "australian-football.start", "australian-football.goal", "australian-football.behind", "australian-football.final",
                "lacrosse.start", "lacrosse.goal", "lacrosse.final", "volleyball.start", "volleyball.final",
                "golf.start", "golf.finish"])
            restSportsKindsAdded = true
        }
        tennisSetKindAdded = try c.decodeIfPresent(Bool.self, forKey: .tennisSetKindAdded) ?? d.tennisSetKindAdded
        if !tennisSetKindAdded { alertKinds.insert("tennis.set"); tennisSetKindAdded = true }
        alertSounds = try c.decodeIfPresent([String: String].self, forKey: .alertSounds) ?? d.alertSounds
        quietHours = try c.decodeIfPresent(Bool.self, forKey: .quietHours) ?? d.quietHours
        quietStart = try c.decodeIfPresent(Int.self, forKey: .quietStart) ?? d.quietStart
        quietEnd = try c.decodeIfPresent(Int.self, forKey: .quietEnd) ?? d.quietEnd
        onlyTeams = try c.decodeIfPresent(Bool.self, forKey: .onlyTeams) ?? d.onlyTeams
        inAppSounds = try c.decodeIfPresent(Bool.self, forKey: .inAppSounds) ?? d.inAppSounds
        alertSubs = (try? c.decodeIfPresent([AlertSub].self, forKey: .alertSubs)) ?? d.alertSubs
        mutedTeams = (try? c.decodeIfPresent(Set<String>.self, forKey: .mutedTeams)) ?? d.mutedTeams
        leagueOrder = (try? c.decodeIfPresent([String].self, forKey: .leagueOrder)) ?? d.leagueOrder
        menuHidden = (try? c.decodeIfPresent(Set<String>.self, forKey: .menuHidden)) ?? d.menuHidden
        followedPlayers = (try? c.decodeIfPresent([FollowedPlayer].self, forKey: .followedPlayers)) ?? d.followedPlayers
        playerAlertKinds = (try? c.decodeIfPresent(Set<String>.self, forKey: .playerAlertKinds)) ?? d.playerAlertKinds
        matchDay = (try? c.decodeIfPresent(Bool.self, forKey: .matchDay)) ?? d.matchDay
        onboardingVersion = (try? c.decodeIfPresent(Int.self, forKey: .onboardingVersion)) ?? d.onboardingVersion
        soundMode = (try? c.decodeIfPresent(SoundMode.self, forKey: .soundMode)) ?? d.soundMode
        lineupAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .lineupAlerts)) ?? d.lineupAlerts
        kickoffReminder = (try? c.decodeIfPresent(Bool.self, forKey: .kickoffReminder)) ?? d.kickoffReminder
        newsAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .newsAlerts)) ?? d.newsAlerts
        notifOnboarded = (try? c.decodeIfPresent(Bool.self, forKey: .notifOnboarded)) ?? d.notifOnboarded
        videoAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .videoAlerts)) ?? d.videoAlerts
        goalVideoAlerts = (try? c.decodeIfPresent(Bool.self, forKey: .goalVideoAlerts)) ?? d.goalVideoAlerts
        mediaAlerts = (try? c.decodeIfPresent([String: Bool].self, forKey: .mediaAlerts)) ?? d.mediaAlerts
        mutedLeagues = (try? c.decodeIfPresent(Set<String>.self, forKey: .mutedLeagues)) ?? d.mutedLeagues
        mutedPlayers = (try? c.decodeIfPresent(Set<String>.self, forKey: .mutedPlayers)) ?? d.mutedPlayers
        mutedGames = (try? c.decodeIfPresent([String: Double].self, forKey: .mutedGames)) ?? d.mutedGames
    }

    public func sub(_ scope: AlertSub.Scope, _ leagueKey: String, _ target: String) -> AlertSub? {
        alertSubs.first { $0.scope == scope && $0.leagueKey == leagueKey && $0.targetId == target }
    }

    /// Drops game subscriptions whose game is over (or whose safety expiry passed).
    @discardableResult
    public mutating func pruneExpiredSubs(now: Date = Date()) -> Bool {
        let before = alertSubs.count
        alertSubs.removeAll { $0.scope == .game && ($0.expires.map { $0 < now } ?? false) }
        return alertSubs.count != before
    }

    public func isFollowing(teamId: String, leagueKey: String) -> Bool {
        followedTeams.contains { $0.teamId == teamId && $0.leagueKey == leagueKey }
    }

    /// Whether a score for this game must be hidden right now (before any tap-to-reveal).
    public func hidesScore(for game: Game) -> Bool {
        if spoilerAll { return true }
        return game.competitors.contains { spoilerTeams.contains(game.leagueKey + "#" + $0.id) }
    }

    // MARK: persistence

    private static let key = "i20.userPrefs.v1"

    public static func load() -> UserPrefs {
        guard let data = AppGroup.defaults.data(forKey: key),
              let p = try? JSONDecoder().decode(UserPrefs.self, from: data) else { return UserPrefs() }
        return p
    }

    public func save() {
        if let data = try? JSONEncoder().encode(self) { AppGroup.defaults.set(data, forKey: Self.key) }
    }
}

/// One switch for every alert sound (no per-event lists).
public enum SoundMode: String, Codable, CaseIterable, Sendable {
    case on, systemDefault = "default", off
}

