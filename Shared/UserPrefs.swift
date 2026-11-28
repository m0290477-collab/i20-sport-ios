import Foundation

/// Everything the user chooses. Stored as one JSON blob in the App Group so the widget
/// extension and Live Activity read exactly what the app wrote.
public struct UserPrefs: Codable, Equatable, Sendable {
    public var followedLeagues: [String] = LeagueCatalog.defaultFollowed   // ordered; drives menu + Home order
    public var followedTeams: [FollowedTeam] = []                           // ordered
    public var showOdds: Bool = true
    public var oddsFormat: OddsFormat = .american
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
    /// Local goal notifications for these teams ("{leagueKey}#{teamId}").
    public var goalAlertTeams: Set<String> = []

    public init() {}

    enum CodingKeys: String, CodingKey {
        case followedLeagues, followedTeams, showOdds, oddsFormat, language, spoilerTeams, spoilerAll,
             liveActivityTeams, liveActivityLeagues, goalHaptics, onboarded, dismissedTips, goalAlertTeams
    }

    /// Tolerant decoding: a field added in a later version never wipes the user's follows.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = UserPrefs()
        followedLeagues = try c.decodeIfPresent([String].self, forKey: .followedLeagues) ?? d.followedLeagues
        followedTeams = try c.decodeIfPresent([FollowedTeam].self, forKey: .followedTeams) ?? d.followedTeams
        showOdds = try c.decodeIfPresent(Bool.self, forKey: .showOdds) ?? d.showOdds
        oddsFormat = try c.decodeIfPresent(OddsFormat.self, forKey: .oddsFormat) ?? d.oddsFormat
        language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? d.language
        spoilerTeams = try c.decodeIfPresent(Set<String>.self, forKey: .spoilerTeams) ?? d.spoilerTeams
        spoilerAll = try c.decodeIfPresent(Bool.self, forKey: .spoilerAll) ?? d.spoilerAll
        liveActivityTeams = try c.decodeIfPresent(Set<String>.self, forKey: .liveActivityTeams) ?? d.liveActivityTeams
        liveActivityLeagues = try c.decodeIfPresent(Set<String>.self, forKey: .liveActivityLeagues) ?? d.liveActivityLeagues
        goalHaptics = try c.decodeIfPresent(Bool.self, forKey: .goalHaptics) ?? d.goalHaptics
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? d.onboarded
        dismissedTips = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedTips) ?? d.dismissedTips
        goalAlertTeams = try c.decodeIfPresent(Set<String>.self, forKey: .goalAlertTeams) ?? d.goalAlertTeams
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
