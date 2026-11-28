import Foundation
import SwiftUI
import UIKit
import WidgetKit

enum DayTab: String, CaseIterable, Identifiable {
    case yesterday, today, upcoming
    var id: String { rawValue }
    var title: String {
        switch self { case .yesterday: L.s("Yesterday")
        case .today: L.s("Today")
        case .upcoming: L.s("Upcoming") }
    }
    var emptyText: String {
        switch self { case .yesterday: L.s("No Events Yesterday")
        case .today: L.s("No Events Today")
        case .upcoming: L.s("No Upcoming Events") }
    }
    /// ESPN `dates=` value for this tab, in the user's time zone.
    var dates: String {
        let cal = Calendar.current, now = Date()
        switch self {
        case .yesterday: return ESPNDate.dayKey(cal.date(byAdding: .day, value: -1, to: now)!)
        case .today: return ESPNDate.dayKey(now)
        case .upcoming:
            return ESPNDate.dayKey(cal.date(byAdding: .day, value: 1, to: now)!) + "-" + ESPNDate.dayKey(cal.date(byAdding: .day, value: 7, to: now)!)
        }
    }
}

/// The single source of truth. Every screen reads from here; nothing else talks to the network.
/// Strategy: show the disk copy instantly (stale-while-revalidate), refresh in parallel,
/// coalesce duplicate requests, and only poll what is live.
@MainActor
@Observable
final class DataStore {
    static let shared = DataStore()

    var prefs: UserPrefs {
        didSet {
            guard prefs != oldValue else { return }
            prefs.save()
            L.language = prefs.language.resolved
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private(set) var scoreboards: [String: ESPNClient.Scoreboard] = [:]   // "league|dates"
    private(set) var standings: [String: [StandingsTable]] = [:]
    private(set) var details: [String: GameDetail] = [:]                  // game id
    private(set) var teams: [String: [TeamInfo]] = [:]                    // league
    private(set) var teamPages: [String: TeamPage] = [:]                  // "league#team"
    private(set) var failed: Set<String> = []
    /// Spoiler mode: game ids the user tapped to reveal this session.
    var revealed: Set<String> = []
    /// Bumped whenever a score changes in a game the user is looking at (drives haptics/animation).
    private(set) var scoreTick: [String: Int] = [:]
    /// True after a refresh failed; screens keep showing the disk cache and a small banner.
    private(set) var isOffline = false

    @ObservationIgnored private let api = ESPNClient.shared
    @ObservationIgnored private let cache = DiskCache.shared
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]
    @ObservationIgnored private var inFlight: [String: Task<Void, Never>] = [:]

    init() {
        prefs = UserPrefs.load()
        L.language = prefs.language.resolved
    }

    // MARK: - Keys / TTL

    private func sbKey(_ league: String, _ day: DayTab) -> String { "\(league)|\(day.dates)" }

    private func ttl(for sb: ESPNClient.Scoreboard?, day: DayTab) -> TimeInterval {
        if sb?.games.contains(where: \.isLive) == true { return 10 }
        switch day {
        case .today: return 60
        case .yesterday: return 1800
        case .upcoming: return 600
        }
    }

    // MARK: - Reads

    func scoreboard(_ league: String, _ day: DayTab) -> ESPNClient.Scoreboard? { scoreboards[sbKey(league, day)] }

    func games(_ league: String, _ day: DayTab) -> [Game] { scoreboard(league, day)?.games ?? [] }

    func isOffseason(_ league: String) -> Bool {
        guard let sb = scoreboard(league, .today) ?? scoreboard(league, .upcoming) else { return false }
        let empty = games(league, .today).isEmpty && games(league, .upcoming).isEmpty && games(league, .yesterday).isEmpty
        if let end = sb.seasonEnd, end < Date(), empty { return true }
        return false
    }

    /// Games of followed teams across their leagues for a day tab.
    func myTeamsGames(_ day: DayTab) -> [Game] {
        let byLeague = Dictionary(grouping: prefs.followedTeams, by: \.leagueKey)
        var out: [Game] = []
        for (league, ts) in byLeague {
            let ids = Set(ts.map(\.teamId))
            out += games(league, day).filter { g in g.competitors.contains { ids.contains($0.id) } }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.id).inserted }.sorted { a, b in
            if a.isLive != b.isLive { return a.isLive }
            return a.date < b.date
        }
    }

    var myTeamLeagues: [String] { Array(Set(prefs.followedTeams.map(\.leagueKey))) }

    func scoreHidden(_ g: Game) -> Bool { prefs.hidesScore(for: g) && !revealed.contains(g.id) }

    // MARK: - Loads (stale-while-revalidate)

    func loadScoreboard(_ league: String, _ day: DayTab, force: Bool = false) async {
        let key = sbKey(league, day)
        if scoreboards[key] == nil, let disk = await cache.read(ESPNClient.Scoreboard.self, key: "sb|" + key) {
            scoreboards[key] = disk.value
            fetchedAt[key] = disk.savedAt
        }
        let age = Date().timeIntervalSince(fetchedAt[key] ?? .distantPast)
        guard force || age > ttl(for: scoreboards[key], day: day) else { return }
        await coalesce(key) { [api, cache] in
            do {
                let fresh = try await api.scoreboard(league, dates: day.dates)
                await MainActor.run { self.apply(fresh, key: key) }
                await cache.write(fresh, key: "sb|" + key)
            } catch {
                await MainActor.run { _ = self.failed.insert(key); self.isOffline = true }
            }
        }
    }

    private func apply(_ fresh: ESPNClient.Scoreboard, key: String) {
        if let old = scoreboards[key] {
            let oldScores = Dictionary(old.games.map { ($0.id, $0.competitors.map { $0.score ?? "" }) }, uniquingKeysWith: { a, _ in a })
            for g in fresh.games where g.isLive {
                if let prev = oldScores[g.id], prev != g.competitors.map({ $0.score ?? "" }) {
                    scoreTick[g.id, default: 0] += 1
                    if g.competitors.contains(where: { prefs.goalAlertTeams.contains(g.leagueKey + "#" + $0.id) }) {
                        GoalAlerts.notify(g, prefs: prefs)
                    }
                }
            }
        }
        scoreboards[key] = fresh
        fetchedAt[key] = Date()
        failed.remove(key)
        isOffline = false
        LiveActivityManager.shared.sync(with: fresh.games, store: self)
    }

    /// Loads every scoreboard the given view needs, in parallel.
    func loadViews(leagues: [String], day: DayTab, force: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for l in Set(leagues) { group.addTask { await self.loadScoreboard(l, day, force: force) } }
        }
    }

    func loadStandings(_ league: String, force: Bool = false) async {
        let key = "st|" + league
        if standings[league] == nil, let disk = await cache.read([StandingsTable].self, key: key) {
            standings[league] = disk.value; fetchedAt[key] = disk.savedAt
        }
        guard force || Date().timeIntervalSince(fetchedAt[key] ?? .distantPast) > 1800 else { return }
        await coalesce(key) { [api, cache] in
            guard let t = try? await api.standings(league) else { return }
            await MainActor.run { self.standings[league] = t; self.fetchedAt[key] = Date() }
            await cache.write(t, key: key)
        }
    }

    func loadDetail(_ game: Game, force: Bool = false) async {
        let key = "gd|" + game.id
        if details[game.id] == nil, let disk = await cache.read(GameDetail.self, key: key) {
            details[game.id] = disk.value; fetchedAt[key] = disk.savedAt
        }
        let maxAge: TimeInterval = game.isLive ? 10 : (game.state == .post ? 3600 : 300)
        guard force || Date().timeIntervalSince(fetchedAt[key] ?? .distantPast) > maxAge else { return }
        await coalesce(key) { [api, cache] in
            guard let d = try? await api.summary(game.leagueKey, eventId: game.eventId, base: game) else { return }
            await MainActor.run {
                if let old = self.details[game.id],
                   old.game.competitors.map({ $0.score ?? "" }) != d.game.competitors.map({ $0.score ?? "" }) {
                    self.scoreTick[game.id, default: 0] += 1
                }
                self.details[game.id] = d; self.fetchedAt[key] = Date()
            }
            await cache.write(d, key: key)
        }
    }

    func loadTeams(_ league: String) async {
        let key = "tm|" + league
        if teams[league] == nil, let disk = await cache.read([TeamInfo].self, key: key) {
            teams[league] = disk.value; fetchedAt[key] = disk.savedAt
        }
        guard Date().timeIntervalSince(fetchedAt[key] ?? .distantPast) > 7 * 86_400 else { return }
        await coalesce(key) { [api, cache] in
            guard let t = try? await api.teams(league) else { return }
            await MainActor.run { self.teams[league] = t; self.fetchedAt[key] = Date() }
            await cache.write(t, key: key)
        }
    }

    func loadTeamPage(_ league: String, teamId: String, force: Bool = false) async {
        let id = league + "#" + teamId, key = "tp|" + id
        if teamPages[id] == nil, let disk = await cache.read(TeamPage.self, key: key) {
            teamPages[id] = disk.value; fetchedAt[key] = disk.savedAt
        }
        guard force || Date().timeIntervalSince(fetchedAt[key] ?? .distantPast) > 1800 else { return }
        await coalesce(key) { [api, cache] in
            guard let p = try? await api.teamPage(league, teamId: teamId) else { return }
            await MainActor.run { self.teamPages[id] = p; self.fetchedAt[key] = Date() }
            await cache.write(p, key: key)
        }
    }

    func teamPage(_ league: String, _ teamId: String) -> TeamPage? { teamPages[league + "#" + teamId] }

    /// Runs `work` once per key at a time; concurrent callers await the same task.
    private func coalesce(_ key: String, _ work: @escaping @Sendable () async -> Void) async {
        if let t = inFlight[key] { await t.value; return }
        let t = Task { await work() }
        inFlight[key] = t
        await t.value
        inFlight[key] = nil
    }

    // MARK: - Live polling (only while a screen is visible and something is live)

    /// Call from a view's `.task`. Polls every 12 s while any of `leagues` has a live game today.
    func pollLive(leagues: [String]) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(12))
            let live = leagues.filter { games($0, .today).contains(where: \.isLive) }
            guard !live.isEmpty else { continue }
            await loadViews(leagues: live, day: .today)
        }
    }

    // MARK: - Follow helpers

    func toggleLeague(_ key: String) {
        if let i = prefs.followedLeagues.firstIndex(of: key) { prefs.followedLeagues.remove(at: i) }
        else { prefs.followedLeagues.append(key) }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func toggleTeam(_ t: TeamInfo) {
        if let i = prefs.followedTeams.firstIndex(where: { $0.teamId == t.id && $0.leagueKey == t.leagueKey }) {
            prefs.followedTeams.remove(at: i)
        } else {
            prefs.followedTeams.append(FollowedTeam(teamId: t.id, leagueKey: t.leagueKey, name: t.name,
                                                    abbreviation: t.abbreviation, logoURL: t.logoURL,
                                                    colorHex: TeamColor.usable(t.colorHex, t.altColorHex)))
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func toggleSpoiler(teamId: String, leagueKey: String) {
        let k = leagueKey + "#" + teamId
        if prefs.spoilerTeams.contains(k) { prefs.spoilerTeams.remove(k) } else { prefs.spoilerTeams.insert(k) }
    }

    // MARK: - Background refresh entry point

    /// Refreshes today's scoreboards for followed leagues/teams. Used by BGAppRefreshTask.
    func backgroundRefresh() async {
        let leagues = Array(Set(prefs.followedLeagues + myTeamLeagues))
        await loadViews(leagues: leagues, day: .today, force: true)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
