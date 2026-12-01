import AppIntents
import Foundation

/// Siri / Shortcuts: "Is Real Madrid playing today in i24 Sports?", "Next game for Lakers", "Score for Arsenal".
struct TeamEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Team"
    static var defaultQuery = TeamQuery()

    var id: String            // "{leagueKey}#{teamId}"
    var name: String
    var leagueKey: String { String(id.split(separator: "#").first ?? "") }
    var teamId: String { String(id.split(separator: "#").last ?? "") }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct TeamQuery: EntityStringQuery {
    /// Followed teams first, then every team list the app has cached (Customize / Search fill it).
    private func all() async -> [TeamEntity] {
        var out = UserPrefs.load().followedTeams.map { TeamEntity(id: $0.leagueKey + "#" + $0.teamId, name: $0.name) }
        for l in LeagueCatalog.all where l.sport.isTeamSport {
            if let cached = await DiskCache.shared.read([TeamInfo].self, key: "tm|" + l.key)?.value {
                out += cached.map { TeamEntity(id: $0.leagueKey + "#" + $0.id, name: $0.name) }
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }
    }

    func entities(for identifiers: [String]) async throws -> [TeamEntity] {
        await all().filter { identifiers.contains($0.id) }
    }
    func entities(matching string: String) async throws -> [TeamEntity] {
        await all().filter { $0.name.localizedCaseInsensitiveContains(string) }
    }
    func suggestedEntities() async throws -> [TeamEntity] {
        UserPrefs.load().followedTeams.map { TeamEntity(id: $0.leagueKey + "#" + $0.teamId, name: $0.name) }
    }
}

enum TeamIntentLogic {
    static func schedule(_ t: TeamEntity) async -> [Game] {
        L.language = UserPrefs.load().language.resolved
        return (try? await ESPNClient.shared.teamPage(t.leagueKey, teamId: t.teamId).schedule) ?? []
    }
    static func opponent(_ g: Game, of teamId: String) -> String {
        g.competitors.first { $0.id != teamId }?.shortName ?? ""
    }
}

struct IsTeamPlayingTodayIntent: AppIntent {
    static var title: LocalizedStringResource = "Is my team playing today?"
    @Parameter(title: "Team") var team: TeamEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let games = await TeamIntentLogic.schedule(team)
        let cal = Calendar.current
        if let g = games.first(where: { cal.isDateInToday($0.date) }) {
            return .result(dialog: "\(L.f("%@ plays today at %@ vs %@.", team.name, GameText.time(g.date), TeamIntentLogic.opponent(g, of: team.teamId)))")
        }
        if let n = games.first(where: { $0.date > Date() && $0.state == .pre }) {
            return .result(dialog: "\(L.f("%@ doesn't play today. Next: %@ vs %@, %@.", team.name, team.name, TeamIntentLogic.opponent(n, of: team.teamId), GameText.dayTime(n.date)))")
        }
        return .result(dialog: "\(L.f("No upcoming game found for %@.", team.name))")
    }
}

struct NextGameIntent: AppIntent {
    static var title: LocalizedStringResource = "Next game"
    @Parameter(title: "Team") var team: TeamEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let games = await TeamIntentLogic.schedule(team)
        if let n = games.first(where: { $0.state != .post && $0.date > Date().addingTimeInterval(-4 * 3600) }) {
            return .result(dialog: "\(team.name) vs \(TeamIntentLogic.opponent(n, of: team.teamId)) · \(GameText.dayTime(n.date))")
        }
        return .result(dialog: "\(L.f("No upcoming game found for %@.", team.name))")
    }
}

struct TeamScoreIntent: AppIntent {
    static var title: LocalizedStringResource = "Latest score"
    @Parameter(title: "Team") var team: TeamEntity

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let prefs = UserPrefs.load()
        let games = await TeamIntentLogic.schedule(team)
        // Live game if any, else the most recent finished one. Respects spoiler mode.
        guard let g = games.first(where: \.isLive) ?? games.last(where: { $0.state == .post }),
              let a = g.away, let h = g.home else {
            return .result(dialog: "\(L.f("No upcoming game found for %@.", team.name))")
        }
        if prefs.hidesScore(for: g) { return .result(dialog: "\(L.s("Score hidden"))") }
        return .result(dialog: "\(L.f("%@: %@ %@ – %@ %@ (%@).", team.name, a.shortName, a.score ?? "0", h.score ?? "0", h.shortName, GameText.status(g)))")
    }
}

struct I20Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: IsTeamPlayingTodayIntent(),
                    phrases: ["Is \(\.$team) playing today in \(.applicationName)", "Does \(\.$team) play today in \(.applicationName)"],
                    shortTitle: "Playing today?", systemImageName: "calendar")
        AppShortcut(intent: NextGameIntent(),
                    phrases: ["Next \(\.$team) game in \(.applicationName)", "When is the next \(\.$team) game in \(.applicationName)",
                              "Next game of \(\.$team) in \(.applicationName)"],
                    shortTitle: "Next game", systemImageName: "clock")
        AppShortcut(intent: TeamScoreIntent(),
                    phrases: ["\(\.$team) score in \(.applicationName)", "What's the \(\.$team) score in \(.applicationName)",
                              "Score of \(\.$team) in \(.applicationName)"],
                    shortTitle: "Score", systemImageName: "sportscourt")
        AppShortcut(intent: OpenMyTeamLiveIntent(),
                    phrases: ["Open my team's live game in \(.applicationName)", "My team live in \(.applicationName)"],
                    shortTitle: "My team live", systemImageName: "dot.radiowaves.left.and.right")
    }
}
