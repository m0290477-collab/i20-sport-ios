import AppIntents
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

extension DayTab {
    /// Build 15 (perf): `dates` builds calendar strings on every call and every store read used it; the strings only
    /// change at midnight, so they are worked out at most once a minute.
    private static let datesLock = NSLock()
    nonisolated(unsafe) private static var datesMemo: (minute: Int, values: [DayTab: String]) = (-1, [:])
    static func cachedDates(_ d: DayTab) -> String {
        let minute = Int(Date().timeIntervalSince1970 / 60)
        datesLock.lock(); defer { datesLock.unlock() }
        if datesMemo.minute != minute {
            var v: [DayTab: String] = [:]
            for t in DayTab.allCases { v[t] = t.dates }
            datesMemo = (minute, v)
        }
        return datesMemo.values[d] ?? d.dates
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
            scheduleWidgetReload()
            // Notif-fix B1: spoiler state rides the relay device sync — re-sync when it changes, the same
            // debounced path the alert fields use, so the relay's push gate never runs on stale spoiler prefs.
            if prefs.spoilerAll != oldValue.spoilerAll || prefs.spoilerTeams != oldValue.spoilerTeams {
                MatchAlerts.scheduleSync()
            }
        }
    }

    /// Perf-rocket5: a burst of prefs changes (following several teams in Customize, alert edits) used to
    /// reload every widget timeline per change, and each reload re-runs the extension's per-league fetches.
    /// Debounced to one reload once the burst settles (the MatchAlerts.scheduleSync pattern); widgets refresh
    /// on 5–30 min cadences, so the short delay is invisible. Background refresh still reloads at once.
    @ObservationIgnored private var widgetReloadTask: Task<Void, Never>?
    private func scheduleWidgetReload() {
        widgetReloadTask?.cancel()
        widgetReloadTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // Build 15 (perf): per-key observable slices. A poll of one league re-renders only the views that read that
    // league/day (or that game), not Home + every open page.
    let scoreboards = Slices<ESPNClient.Scoreboard>()   // "league|dates"
    let standings = Slices<[StandingsTable]>()
    let details = Slices<GameDetail>()                   // game id
    private(set) var teams: [String: [TeamInfo]] = [:]                    // league
    let teamPages = Slices<TeamPage>()                  // "league#team"
    /// Build 15: game id → index in each board, so `freshest` / the game page find a game without scanning lists.
    @ObservationIgnored private var boardIndex: [String: [String: Int]] = [:]
    private let failedBox = Slices<Bool>()
    private var failed: FailedSet { FailedSet(box: failedBox) }
    @MainActor struct FailedSet {
        let box: Slices<Bool>
        func contains(_ k: String) -> Bool { box[k] == true }
        @discardableResult func insert(_ k: String) -> (inserted: Bool, memberAfterInsert: String) {
            if box[k] == true { return (false, k) }; box[k] = true; return (true, k)
        }
        func remove(_ k: String) { if box[k] != nil { box[k] = nil } }
    }
    /// Spoiler mode: game ids the user tapped to reveal this session.
    var revealed: Set<String> = []
    /// Bumped whenever a score changes in a game the user is looking at (drives haptics/animation).
    let scoreTick = Slices<Int>()
    /// True after a refresh failed; screens keep showing the disk cache and a small banner.
    /// Build 15: only written when it changes (an @Observable write always notifies, even with the same value).
    private(set) var isOffline = false
    private func setOffline(_ v: Bool) { if isOffline != v { isOffline = v } }
    private func setBoard(_ key: String, _ incoming: ESPNClient.Scoreboard) {
        // b35 (owner: league lists re-laid out on every refresh): every fetch stamps each game with a new read time, so
        // a refetched board never compared equal and every row was rewritten. A game that is not live and has not
        // changed apart from that stamp keeps the value already on show; a board with nothing new is then not written.
        let sb = Self.keepingUnchanged(latestBoard(key), incoming)
        // Narrowing step A: a value-identical board is not written at all — the box posts on every assignment,
        // so skipping the write stops every reader (Home, the kept-alive covered pages) re-evaluating on a
        // no-change poll. The index derives from the games alone, so it is identical too. Any held copy is
        // dropped: the newest word is "nothing changed". fetchedAt is the caller's, outside this gate.
        if scoreboards[key] == sb { heldBoards[key] = nil; return }
        // Stutter fix (item 4): while a game card slides open or closed, a list that is already on screen keeps its
        // board; the newest copy waits (latest per key) and lands right after the slide. First loads never wait.
        if Date() < boardHoldUntil, scoreboards[key] != nil {
            heldBoards[key] = sb
            scheduleBoardFlush()
            return
        }
        heldBoards[key] = nil
        var ix: [String: Int] = [:]
        for (i, g) in sb.games.enumerated() where ix[g.id] == nil { ix[g.id] = i }
        boardIndex[key] = ix
        scoreboards[key] = sb
    }

    /// Games of `fresh` that are not live and equal to the copy on show apart from `fetchedAt` stay the old value.
    private static func keepingUnchanged(_ old: ESPNClient.Scoreboard?, _ fresh: ESPNClient.Scoreboard) -> ESPNClient.Scoreboard {
        guard let old, !old.games.isEmpty else { return fresh }
        var byId: [String: Game] = [:]
        for g in old.games where byId[g.id] == nil { byId[g.id] = g }
        var out = fresh
        out.games = fresh.games.map { g in
            guard !g.isLive, let o = byId[g.id], !o.isLive else { return g }
            var a = g, b = o
            a.fetchedAt = nil; b.fetchedAt = nil
            return a == b ? o : g
        }
        return out
    }

    // MARK: Transition hold (item 4)

    @ObservationIgnored private var boardHoldUntil = Date.distantPast
    @ObservationIgnored private var heldBoards: [String: ESPNClient.Scoreboard] = [:]
    @ObservationIgnored private var boardFlush: Task<Void, Never>?
    /// True while a game card slides open or closed (the hold window).
    var inTransition: Bool { Date() < boardHoldUntil }
    /// The newest copy of a board, held or applied (what the next update must build on).
    private func latestBoard(_ key: String) -> ESPNClient.Scoreboard? { heldBoards[key] ?? scoreboards[key] }

    /// Holds list updates for at most `seconds` (a game card transition). Never longer than 1.2 s in one go.
    func holdBoardUpdates(for seconds: Double) {
        let until = Date().addingTimeInterval(min(1.2, max(0, seconds)))
        if until > boardHoldUntil { boardHoldUntil = until }
        scheduleBoardFlush()
    }

    /// The transition finished: applies whatever waited, now.
    func endBoardHold() {
        boardHoldUntil = .distantPast
        boardFlush?.cancel(); boardFlush = nil
        flushHeldBoards()
    }

    private func scheduleBoardFlush() {
        guard boardFlush == nil else { return }
        boardFlush = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.boardHoldUntil.timeIntervalSinceNow else { return }
                if wait <= 0 { break }
                try? await Task.sleep(for: .milliseconds(Int(wait * 1000) + 10))
            }
            guard !Task.isCancelled, let store = self else { return }
            store.boardFlush = nil
            store.flushHeldBoards()
        }
    }

    private func flushHeldBoards() {
        guard !heldBoards.isEmpty else { return }
        let held = heldBoards
        heldBoards = [:]
        for (k, sb) in held { setBoard(k, sb) }
    }
    /// The game as the given board has it (observes only that board).
    func boardGame(_ g: Game, _ day: DayTab) -> Game? {
        boardGame(g, key: sbKey(g.leagueKey, day))
    }
    private func boardGame(_ g: Game, key: String) -> Game? {
        guard let sb = scoreboards[key], let i = boardIndex[key]?[g.id], i < sb.games.count, sb.games[i].id == g.id else { return nil }
        return sb.games[i]
    }
    /// The game as the freshest list has it (today, then yesterday, then upcoming).
    func boardGame(_ g: Game) -> Game? {
        for d in [DayTab.today, .yesterday, .upcoming] { if let x = boardGame(g, d) { return x } }
        // F3 fix: the tab keys are derived from "now" and roll at midnight, so a game near midnight can
        // sit in a board no tab currently names — its own day's board before today's load lands, or the
        // range board yesterday's .upcoming fetch stored under. Probe the keys that are functions of
        // the game's own scheduled date (the day convention the scoreboard parser buckets games by):
        // the single-day board for its day, and the 7-day range board that starts on its day (exactly
        // the key an .upcoming fetch on the day before stored it under).
        let probed = Set(DayTab.allCases.map { DayTab.cachedDates($0) })
        let day = ESPNDate.dayKey(g.date)
        if !probed.contains(day), let x = boardGame(g, key: sbKey(g.leagueKey, dates: day)) { return x }
        if let end = Calendar.current.date(byAdding: .day, value: 6, to: g.date) {
            let range = day + "-" + ESPNDate.dayKey(end)
            if !probed.contains(range), let x = boardGame(g, key: sbKey(g.leagueKey, dates: range)) { return x }
        }
        return nil
    }

    @ObservationIgnored private let api = ESPNClient.shared
    @ObservationIgnored private let cache = DiskCache.shared
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]
    @ObservationIgnored private var inFlight: [String: Task<Void, Never>] = [:]
    /// Foreground only: polling pauses while the app is in the background.
    @ObservationIgnored var isForeground = true
    /// Consecutive failures / 429s → exponential back-off (capped at 60 s).
    @ObservationIgnored private var failures = 0

    init() {
        LegalMigration.purgeOnce()   // build 45: before any saved copy from the old feeds is read
        prefs = UserPrefs.load()
        L.language = prefs.language.resolved
    }

    // MARK: - Keys / TTL

    private func sbKey(_ league: String, _ day: DayTab) -> String { "\(league)|\(DayTab.cachedDates(day))" }
    /// F3 fix: the storage key for a board fetched for `dates` — the write path keys by the request itself.
    private func sbKey(_ league: String, dates: String) -> String { "\(league)|\(dates)" }

    private func ttl(for sb: ESPNClient.Scoreboard?, day: DayTab) -> TimeInterval {
        if sb?.games.contains(where: \.isLive) == true { return 4 }
        switch day {
        case .today: return 60
        case .yesterday: return 1800
        case .upcoming: return 3600   // build 14 (audit): month-sized answers, refetched hourly
        }
    }

    // MARK: - Reads

    /// b39 (owner: first open of every screen is slow): before the board is in memory, its last saved copy is drawn
    /// in the first frame (synchronous disk peek, once per key); the load below refreshes it silently.
    func scoreboard(_ league: String, _ day: DayTab) -> ESPNClient.Scoreboard? {
        let key = sbKey(league, day)
        return scoreboards[key] ?? DiskCache.peek(ESPNClient.Scoreboard.self, key: "sb|" + key)
    }
    /// b39: a league's team list now — memory, else the last saved copy (crests in the first frame).
    func teamsNow(_ league: String) -> [TeamInfo]? {
        if let t = teams[league] { return t }
        return DiskCache.peek([TeamInfo].self, key: "tm|" + league).map { ClubPopularity.sort($0, leagueKey: league) }
    }
    /// b39: a league's tables now — memory, else the last saved copy.
    func table(_ league: String) -> [StandingsTable]? { standings[league] ?? DiskCache.peek([StandingsTable].self, key: "st|" + league) }
    /// b39: a game's detail now — memory, else its last saved copy (first frame of a game page, no skeleton).
    func detailNow(_ id: String) -> GameDetail? { details[id] ?? DiskCache.peek(GameDetail.self, key: "gd|" + id) }

    func games(_ league: String, _ day: DayTab) -> [Game] { scoreboard(league, day)?.games ?? [] }
    /// When this day's scores were last fetched (or saved, for scores restored from disk).
    func updatedAt(_ league: String, _ day: DayTab) -> Date? { fetchedAt[sbKey(league, day)] }

    /// The newest copy of a game anywhere in memory (team pages cache their schedule for longer).
    func freshest(_ g: Game) -> Game {
        if let d = details[g.id]?.game { return d }
        return boardGame(g) ?? g
    }

    /// Nothing on screen yet for this league/day (no disk copy, no answer, no failure): show skeletons.
    func isLoading(_ league: String, _ day: DayTab) -> Bool {
        let key = sbKey(league, day)
        return scoreboard(league, day) == nil && !failed.contains(key)
    }

    /// The last attempt for this league/day failed and nothing is cached.
    func hasFailed(_ league: String, _ day: DayTab) -> Bool {
        let key = sbKey(league, day)
        return scoreboard(league, day) == nil && failed.contains(key)
    }

    func isOffseason(_ league: String) -> Bool {
        guard let sb = scoreboard(league, .today) ?? scoreboard(league, .upcoming) else { return false }
        let empty = games(league, .today).isEmpty && games(league, .upcoming).isEmpty && games(league, .yesterday).isEmpty
        if let end = sb.seasonEnd, end < Date(), empty { return true }
        return false
    }

    /// Games of followed teams across their leagues for a day tab.
    func myTeamsGames(_ day: DayTab) -> [Game] { PerfHooks.span("list.myteams") { myTeamsGamesCore(day) } }
    private func myTeamsGamesCore(_ day: DayTab) -> [Game] {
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
        // F3 fix: sample the tab's dates ONCE and derive the key from that same string. The key used to
        // be sampled here while the fetch re-evaluated `day.dates` after the disk-read await, so a load
        // starting just before midnight stored the new day's board under the old day's key — the new
        // day's games then read as yesterday's (and duplicated once the real board loaded), the old
        // day's games missed, and the wrong copy went to disk under the old key. One sample: a board
        // always lands under the dates it was fetched for — for a single day, its games' own day.
        let dates = day.dates
        let key = sbKey(league, dates: dates)
        // Build 45: a league the legal sources don't cover has no games (its list says "Not available yet") — never an
        // offline state, never a request.
        if LegalData.on, !LegalData.covered(league) {
            if scoreboards[key] == nil || !(scoreboards[key]?.games.isEmpty ?? true) { setBoard(key, ESPNClient.Scoreboard(games: [], seasonEnd: nil, seasonStart: nil, logo: nil)) }
            fetchedAt[key] = Date(); failed.remove(key)
            return
        }
        #if DEBUG
        // Screenshot harness: first launch with no network and no cache.
        if UserDefaults.standard.bool(forKey: "offline") { failed.insert(key); setOffline(true); return }
        #endif
        if scoreboards[key] == nil, let disk = await cache.read(ESPNClient.Scoreboard.self, key: "sb|" + key) {
            if scoreboards[key] == nil { setBoard(key, disk.value) }
            fetchedAt[key] = disk.savedAt
        }
        let age = Date().timeIntervalSince(fetchedAt[key] ?? .distantPast)
        guard force || age > ttl(for: scoreboards[key], day: day) else { return }
        let polling = scoreboards[key] != nil
        await coalesce(key) { [api, cache] in
            do {
                let fresh = try await api.scoreboard(league, dates: dates, onlyIfChanged: polling)
                await MainActor.run { self.apply(fresh, key: key); self.failures = 0 }
                await cache.write(fresh, key: "sb|" + key)
            } catch ESPNClient.ClientError.notModified {
                await MainActor.run { self.fetchedAt[key] = Date(); self.failures = 0; self.setOffline(false) }
            } catch {
                await MainActor.run { _ = self.failed.insert(key); self.setOffline(true); self.failures += 1 }
            }
        }
    }

    private func apply(_ fresh: ESPNClient.Scoreboard, key: String) { PerfHooks.span("store.apply") { applyCore(fresh, key: key) } }
    private func applyCore(_ fresh: ESPNClient.Scoreboard, key: String) {
        if let old = latestBoard(key) {
            let oldScores = Dictionary(old.games.map { ($0.id, $0.competitors.map { $0.score ?? "" }) }, uniquingKeysWith: { a, _ in a })
            for g in fresh.games where g.isLive {
                if let prev = oldScores[g.id], prev != g.competitors.map({ $0.score ?? "" }) {
                    scoreTick[g.id, default: 0] += 1
                }
            }
        }
        prewarmFinished(old: latestBoard(key)?.games ?? [], fresh: fresh.games)
        setBoard(key, fresh)
        fetchedAt[key] = Date()
        failed.remove(key)
        setOffline(false)
        LiveActivityManager.shared.sync(with: fresh.games, store: self)
        AlertSubs.onScoreboard(fresh.games, store: self)
    }

    /// Build 21 (b20 audit: story pre-generation): when a followed team's game goes final while the app is open, its
    /// match detail, the on-device story (cached on disk) and the highlight lookup are done in the background, so
    /// opening the game shows the story and the video at once. Any league / sport; at most 3 games per update.
    private func prewarmFinished(old: [Game], fresh: [Game]) {
        guard !old.isEmpty else { return }
        let was = Dictionary(old.map { ($0.id, $0.state) }, uniquingKeysWith: { a, _ in a })
        let followed = Set(prefs.followedTeams.map(\.id))
        let done = fresh.filter { g in
            g.state == .post && (was[g.id] ?? .post) != .post &&
            g.competitors.contains { followed.contains(g.leagueKey + "#" + $0.id) }
        }
        // Build 29 (owner: app slow): detail only — the story and the highlight lookup run when the game is opened.
        for g in done.prefix(3) {
            Task(priority: .utility) { @MainActor [weak self] in
                guard let self else { return }
                await self.loadDetail(g)
            }
        }
    }

    /// Loads every scoreboard the given view needs, in parallel.
    func loadViews(leagues: [String], day: DayTab, force: Bool = false) async {
        await withTaskGroup(of: Void.self) { group in
            for l in Set(leagues) { group.addTask { await self.loadScoreboard(l, day, force: force) } }
        }
    }

    /// Build 14 (owner: a league switch shows a spinner frame): the followed leagues' cached days and tables are read
    /// from disk into memory once Home has settled, so a menu switch draws the cached page in its first frame and only
    /// refreshes in the background.
    func warmFromDisk(leagues: [String]) async {
        // Everything is read first, then published in one assignment per dictionary (one re-render, not forty).
        var boards: [String: ESPNClient.Scoreboard] = [:], tables: [String: [StandingsTable]] = [:], at: [String: Date] = [:]
        for l in leagues {
            for d in DayTab.allCases {
                let key = sbKey(l, d)
                if scoreboards[key] == nil, let disk = await cache.read(ESPNClient.Scoreboard.self, key: "sb|" + key) {
                    boards[key] = disk.value; at[key] = disk.savedAt
                }
            }
            let sk = "st|" + l
            if standings[l] == nil, let disk = await cache.read([StandingsTable].self, key: sk) {
                tables[l] = disk.value; at[sk] = disk.savedAt
            }
        }
        boards = boards.filter { scoreboards[$0.key] == nil }
        tables = tables.filter { standings[$0.key] == nil }
        for (k, v) in boards where scoreboards[k] == nil { setBoard(k, v) }
        for (k, v) in tables where standings[k] == nil { standings[k] = v }
        for (k, v) in at where fetchedAt[k] == nil { fetchedAt[k] = v }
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

    /// Build 14 (game-card paging): neighbours' details fetched ahead land here, unobserved, and move into `details`
    /// when their page is built. A write to the observed `details` re-renders every game page alive, so prefetches
    /// that landed mid-swipe used to cost frames on the page being swiped.
    @ObservationIgnored private var diskWrites: [String: Date] = [:]
    /// Build 14 (audit): leagues on screen right now (lists and the open game card). The relay only refetches these.
    @ObservationIgnored var visibleLeagues: [String: Int] = [:]
    func showLeagues(_ ls: [String]) { for l in ls { visibleLeagues[l, default: 0] += 1 } }
    func hideLeagues(_ ls: [String]) { for l in ls { let n = (visibleLeagues[l] ?? 1) - 1; visibleLeagues[l] = n > 0 ? n : nil } }
    @ObservationIgnored private var warmDetails: [String: (GameDetail, Date)] = [:]

    func prefetchDetail(_ game: Game) async {
        let key = "gd|" + game.id
        guard details[game.id] == nil, warmDetails[game.id] == nil else { return }
        if let disk = await cache.read(GameDetail.self, key: key) {
            warmDetails[game.id] = (disk.value, disk.savedAt)
            let maxAge: TimeInterval = game.isLive ? 3 : (game.state == .post ? 3600 : 300)
            if Date().timeIntervalSince(disk.savedAt) < maxAge { return }
        }
        guard ESPNClient.summarySupported(game.leagueKey) else { return }   // rest-gaps: no summary exists for tennis/golf/MMA/racing
        guard let d = try? await api.summary(game.leagueKey, eventId: game.eventId, base: game) else { return }
        warmDetails[game.id] = (d, Date())
        if warmDetails.count > 12 {
            // Perf-rocket: trim the stalest read-aheads instead of wiping all but one — the wipe threw away the
            // neighbours the pager had just fetched whenever a 13th game was warmed, so the next swipe paid a
            // fresh summary load instead of promoting the warmed copy.
            for (k, _) in warmDetails.sorted(by: { $0.value.1 < $1.value.1 }).prefix(warmDetails.count - 12) { warmDetails[k] = nil }
        }
        await cache.write(d, key: key)
    }

    func loadDetail(_ game: Game, force: Bool = false) async {
        let key = "gd|" + game.id
        if details[game.id] == nil, let (d, at) = warmDetails.removeValue(forKey: game.id) {
            details[game.id] = d; fetchedAt[key] = at
        }
        if details[game.id] == nil, let disk = await cache.read(GameDetail.self, key: key) {
            details[game.id] = disk.value; fetchedAt[key] = disk.savedAt
        }
        let maxAge: TimeInterval = game.isLive ? 3 : (game.state == .post ? 3600 : 300)
        guard force || Date().timeIntervalSince(fetchedAt[key] ?? .distantPast) > maxAge else { return }
        let polling = details[game.id] != nil
        await coalesce(key) { [api, cache] in
            guard ESPNClient.summarySupported(game.leagueKey) || game.leagueKey == "racing/f1" else { return }   // rest-gaps: ditto — the page renders from the board
            let d: GameDetail
            if game.leagueKey == "lacrosse/pll" {
                // lacrosse-gaps: the ESPN summary is a shell — merge the league's own box score in.
                guard let ld = await api.lacrosseDetail(game) else { await MainActor.run { self.failures += 1 }; return }
                d = ld
            } else if game.leagueKey == "racing/f1" {
                // racing-gaps: no ESPN summary exists — the detail is the relay's OpenF1/Jolpica join.
                guard let rd = await api.racingDetail(game) else { await MainActor.run { self.failures += 1 }; return }
                d = rd
            } else {
            do { d = try await api.summary(game.leagueKey, eventId: game.eventId, base: game, onlyIfChanged: polling) }
            catch ESPNClient.ClientError.notModified { await MainActor.run { self.fetchedAt[key] = Date(); self.failures = 0 }; return }
            catch { await MainActor.run { self.failures += 1 }; return }
            }
            // Build 14 (audit: deep compare on main + a disk write every 2 s): the compare runs here, off the main
            // thread; an unchanged answer only stamps the time, and the disk copy is written at most every 30 s while
            // live (always once the game is over).
            let old = await MainActor.run { self.failures = 0; return self.details[game.id] }
            let same = old.map { DataStore.sameContent($0, d) } ?? false
            if same { await MainActor.run { self.fetchedAt[key] = Date() }; return }
            let write = await MainActor.run { () -> Bool in PerfHooks.span("store.detail") {
                if let old = self.details[game.id] {
                    if old.game.competitors.map({ $0.score ?? "" }) != d.game.competitors.map({ $0.score ?? "" }) {
                        self.scoreTick[game.id, default: 0] += 1
                    }
                    Self.detectEvents(old: old, new: d)
                }
                self.details[game.id] = d
                self.fetchedAt[key] = Date()
                let due = d.game.state != .live || Date().timeIntervalSince(self.diskWrites[key] ?? .distantPast) > 30
                if due { self.diskWrites[key] = Date() }
                return due
            } }
            if write { await cache.write(d, key: key) }
        }
    }

    func loadTeams(_ league: String) async {
        let key = "tm|" + league
        if teams[league] == nil, let disk = await cache.read([TeamInfo].self, key: key) {
            // pop-order (2026-12-01): cached lists were stored alphabetically — present them in club-popularity order too.
            teams[league] = ClubPopularity.sort(disk.value, leagueKey: league); fetchedAt[key] = disk.savedAt
        }
        guard Date().timeIntervalSince(fetchedAt[key] ?? .distantPast) > 7 * 86_400 else { return }
        await coalesce(key) { [api, cache] in
            guard let t = try? await api.teams(league) else { return }
            await MainActor.run { self.teams[league] = t; self.fetchedAt[key] = Date() }
            await cache.write(t, key: key)
        }
    }

    /// Build 17 (device: search tap hangs 150–166 ms): Search used to load ~100 team lists one by one, each one a
    /// write to `teams` that re-rendered Search (and every reader) while the user was tapping. Disk copies now land
    /// in one write; only lists older than a week go to the network (four at a time, as before).
    func loadTeamsBatch(_ leagues: [String]) async {
        var add: [String: [TeamInfo]] = [:]
        for l in leagues where teams[l] == nil {
            if let disk = await cache.read([TeamInfo].self, key: "tm|" + l) { add[l] = ClubPopularity.sort(disk.value, leagueKey: l); fetchedAt["tm|" + l] = disk.savedAt }
        }
        if !add.isEmpty { teams.merge(add) { old, _ in old } }
        let stale = leagues.filter { Date().timeIntervalSince(fetchedAt["tm|" + $0] ?? .distantPast) > 7 * 86_400 }
        for chunk in stride(from: 0, to: stale.count, by: 4) {
            await withTaskGroup(of: Void.self) { g in
                for k in stale[chunk..<min(chunk + 4, stale.count)] { g.addTask { await self.loadTeams(k) } }
            }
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

    func teamPage(_ league: String, _ teamId: String) -> TeamPage? {
        let id = league + "#" + teamId
        return teamPages[id] ?? DiskCache.peek(TeamPage.self, key: "tp|" + id)   // b39: last saved page in the first frame
    }
    var teamPagesSnapshot: [String: TeamPage] {
        var out: [String: TeamPage] = [:]
        for k in teamPages.keys { out[k] = teamPages[k] }
        return out
    }

    /// Build 14 → 15 (game card first frame): moves a neighbour's prefetched detail into the store right before its
    /// page is built, so the page's first frame already has it (no second build when `.task` would have done it).
    func promoteWarm(_ id: String) {
        guard details[id] == nil, let (d, at) = warmDetails.removeValue(forKey: id) else { return }
        details[id] = d; fetchedAt["gd|" + id] = at
    }

    /// Build 15 (relay diffs): score / clock / status for changed games patch today's board in memory, no refetch.
    /// Returns true when a full refetch is still worth doing (a soccer goal: the scorer line; a game starting or ending;
    /// a game the board does not have).
    func applyDiffs(_ league: String, _ diffs: [J]) -> Bool { PerfHooks.span("store.diffs") { applyDiffsCore(league, diffs) } }
    /// Build 29: when the relay last patched each league (poll loops skip a league the relay just updated).
    @ObservationIgnored private var lastDiffAt: [String: Date] = [:]
    private func applyDiffsCore(_ league: String, _ diffs: [J]) -> Bool {
        let key = sbKey(league, .today)
        if !diffs.isEmpty { lastDiffAt[league] = Date() }
        guard !diffs.isEmpty, var sb = latestBoard(key) else { return true }
        // A held (not yet applied) board may order its games differently from the index of the one on screen.
        let ix = heldBoards[key] == nil ? boardIndex[key] : nil
        var full = false, any = false
        for d in diffs {
            let cid = d["c"].string ?? ""
            let found = ix?[cid] ?? sb.games.firstIndex(where: { $0.id == cid }) ?? sb.games.firstIndex(where: { $0.eventId == d["e"].string })
            guard let i = found, i < sb.games.count else { full = true; continue }
            var g = sb.games[i]
            let oldScores = g.competitors.map { $0.score ?? "" }, oldState = g.state
            // F1 (owner decision): the diff's status name (sn) carries postponed-ness — the same field the
            // scoreboard parser keys on. A postponed name puts the game into .postponed; a diff whose name is
            // present and no longer postponed releases a game the board holds as .postponed, so it can reach
            // its real state without waiting for the next full parse. No sn (old relay) = the old behaviour.
            let sn = d["sn"].string ?? ""
            if sn.contains("POSTPONED") || sn.contains("CANCELED") { g.state = .postponed }
            else if let st = d["st"].string, let s = GameState(rawValue: st), g.state != .postponed || !sn.isEmpty { g.state = s }
            if let x = d["d"].string { g.statusDetail = x }
            if let x = d["sd"].string { g.shortDetail = x }
            if let p = d["p"].int { g.period = p }
            if let dc = d["dc"].string { g.clock = dc }
            g.clockSeconds = d["k"].double ?? ESPNClient.clockSeconds(d["dc"].string, soccer: g.sport == .soccer) ?? g.clockSeconds
            g.fetchedAt = Date()
            for ci in g.competitors.indices { if let v = d["s"][g.competitors[ci].id].string, !v.isEmpty { g.competitors[ci].score = v } }
            if g.competitors.map({ $0.score ?? "" }) != oldScores {
                scoreTick[g.id, default: 0] += 1
                if g.sport == .soccer { full = true }
            }
            if g.state != oldState { full = true }
            if g != sb.games[i] { sb.games[i] = g; any = true }
        }
        if any { setBoard(key, sb); fetchedAt[key] = Date() }
        return full
    }

    /// Runs `work` once per key at a time; concurrent callers await the same task.
    private func coalesce(_ key: String, _ work: @escaping @Sendable () async -> Void) async {
        if let t = inFlight[key] { await t.value; return }
        let t = Task { await work() }
        inFlight[key] = t
        await t.value
        inFlight[key] = nil
    }

    // MARK: - Live polling (only while a screen is visible and something is live)

    /// Next poll delay: `base` seconds ±15 % jitter, doubled per consecutive failure (429/5xx/offline), max 60 s.
    /// With the relay connected, list polling relaxes to 15 s because the relay pings us on every change.
    func pollDelay(base: Double) -> Duration {
        var b = base
        // b25: live lists polled ~8 s as a safety net for a missed relay push. Build 29 (owner: app slow; hang hunt #2
        // item 13): 20 s — the relay pushes every change at once, this only catches a missed push.
        // b41 (owner 2026-12-02 13:56: everything live within seconds): 10 s safety net while something is live.
        if RelayClient.shared.isConnected && base < 30 { b = base < 10 ? 10 : 30 }
        b = min(60, b * pow(2, Double(min(failures, 5)))) * Heat.factor
        return .milliseconds(Int(b * Double.random(in: 0.85...1.15) * 1000))
    }

    /// Call from a view's `.task`. Lists poll every ~5 s while something is live, ~60 s otherwise,
    /// only for what is on screen, and never in the background.
    func pollLive(leagues: [String]) async {
        pollLeagues = leagues
        while !Task.isCancelled {
            // b25c: a night game still live on yesterday's list (Home's featured card) is polled too.
            let liveY = leagues.filter { games($0, .yesterday).contains(where: \.isLive) }
            let anyLive = !liveY.isEmpty || leagues.contains { games($0, .today).contains(where: \.isLive) }
            // b41: a game at / just past kick-off (not live on the list yet) is checked every ~5–10 s too, so the row
            // turns live within seconds; otherwise 60 s as before.
            let starting = leagues.contains { games($0, .today).contains { $0.state == .pre && $0.date.timeIntervalSinceNow < 120 && $0.date.timeIntervalSinceNow > -3 * 3600 } }
            try? await Task.sleep(for: pollDelay(base: anyLive || starting ? 5 : 60))
            guard !Task.isCancelled else { return }
            await waitForForeground()
            let todayLive = leagues.filter { games($0, .today).contains(where: \.isLive) }
            // Build 29: a league the relay patched within the last 20 s is already fresh — no full reload for it.
            let relayFresh: (String) -> Bool = { k in RelayClient.shared.isConnected && Date().timeIntervalSince(self.lastDiffAt[k] ?? .distantPast) < 20 }
            let startingL = leagues.filter { games($0, .today).contains { $0.state == .pre && $0.date.timeIntervalSinceNow < 120 && $0.date.timeIntervalSinceNow > -3 * 3600 } }
            let targets = (anyLive ? Array(Set(todayLive + startingL)) : leagues).filter { !relayFresh($0) }
            if !targets.isEmpty { await loadViews(leagues: targets, day: .today, force: true) }
            if !liveY.isEmpty { await loadViews(leagues: liveY, day: .yesterday, force: true) }
        }
    }

    /// The open game page: every ~2 s while live (jitter + back-off), stops when it ends.
    /// b41: games with a running summary poll (one loop per game, however many views ask).
    @ObservationIgnored private var polling: Set<String> = []
    /// `startedLive`: the caller saw the game go live (the saved summary may still say pre-game): poll at least once.
    func pollGame(_ game: Game, startedLive: Bool = false) async {
        guard !polling.contains(game.id) else { return }
        polling.insert(game.id); defer { polling.remove(game.id) }
        var first = startedLive
        while !Task.isCancelled {
            let live = first || (details[game.id]?.game ?? game).isLive
            first = false
            guard live else { return }
            // With the relay connected this is only a safety net (changes arrive over the one shared stream).
            // Build 9: ~2 s for every league with live data (same as football); the relay stream still pushes changes at once.
            // Build 14 (audit / heat): 4 s without the relay, 20 s with it (the relay pushes changes at once), slower when hot.
            // b25 (owner IMG_9056): ~6 s even with the relay (box score / plays come from the summary). Build 29 (owner:
            // app slow; hang hunt #2 item 13): 10 s with the relay — scores and clock still arrive at once over the relay
            // stream, only plays / box score refresh on this cadence; 4 s without the relay as before.
            let base: Double = (RelayClient.shared.isConnected ? 10 : 4) * Heat.factor
            try? await Task.sleep(for: .milliseconds(Int(min(60, base * pow(2, Double(min(failures, 4)))) * Double.random(in: 0.9...1.1) * 1000)))
            guard !Task.isCancelled else { return }
            await waitForForeground()
            await loadDetail(game, force: true)
        }
    }

    /// Equal apart from read time / raw clock seconds (the soccer minute ticks locally from the older anchor).
    nonisolated static func sameContent(_ a: GameDetail, _ b: GameDetail) -> Bool {
        var x = a, y = b
        x.game.fetchedAt = nil; y.game.fetchedAt = nil
        if x.game.sport == .soccer { x.game.clockSeconds = nil; y.game.clockSeconds = nil }
        return x == y
    }

    /// Build 34 (owner: live scores stuck after reopening the app until you tap in): the leagues the visible list polls.
    @ObservationIgnored var pollLeagues: [String] = []
    @ObservationIgnored private var resumeTask: Task<Void, Never>?

    /// Back in the foreground: the list's live games reload at once instead of waiting out the poll's sleep
    /// (the relay stream was closed in the background, so pushes made meanwhile were missed).
    func refreshOnResume() {
        let leagues = pollLeagues
        guard !leagues.isEmpty else { return }
        resumeTask?.cancel()
        resumeTask = Task { @MainActor in
            let live = leagues.filter { games($0, .today).contains(where: \.isLive) || games($0, .today).contains { $0.state == .pre && $0.date < Date() } }
            let liveY = leagues.filter { games($0, .yesterday).contains(where: \.isLive) }
            if !live.isEmpty { await loadViews(leagues: live, day: .today, force: true) }
            if !liveY.isEmpty { await loadViews(leagues: liveY, day: .yesterday, force: true) }
        }
    }

    /// Parks a poll loop while the app is in the background (no timers, no network, no CPU).
    func waitForForeground() async {
        while !isForeground, !Task.isCancelled { try? await Task.sleep(for: .seconds(2)) }
    }

    /// Local event detection for the game page (used when the relay stream is down; the bus drops duplicates).
    static func detectEvents(old: GameDetail, new: GameDetail) {
        let o = old.game, n = new.game
        let bus = LiveEventBus.shared
        let sp = n.sport.rawValue
        let soccer = n.sport == .soccer
        if o.state == .pre && n.state == .live { bus.post(.kickoff, eventId: n.eventId, gameId: n.id, key: soccer ? "soccer.kickoff" : sp + ".start") }
        if o.state == .live && n.state == .post { bus.post(.fulltime, eventId: n.eventId, gameId: n.id, key: soccer ? "soccer.fulltime" : sp + ".final") }
        guard soccer || n.sport == .hockey else { return }
        let half = { (g: Game) -> Bool in let d = g.shortDetail.lowercased(); return g.isLive && (d == "ht" || d.contains("halftime") || d.contains("half time")) }
        if soccer, !half(o) && half(n) { bus.post(.halftime, eventId: n.eventId, gameId: n.id) }
        let os = o.competitors.map { Int($0.score ?? "") ?? 0 }, ns = n.competitors.map { Int($0.score ?? "") ?? 0 }
        if os.count == ns.count, let i = ns.indices.first(where: { ns[$0] > os[$0] }) {
            bus.post(.goal, eventId: n.eventId, gameId: n.id, isHome: n.competitors[i].id == n.home?.id, key: sp + ".goal")
        }
        let reds = { (d: GameDetail) -> Int in d.plays.filter { ($0.kind ?? "").lowercased().contains("red card") }.count }
        if soccer, reds(new) > reds(old) { bus.post(.red, eventId: n.eventId, gameId: n.id) }
        let vars = { (d: GameDetail) -> Int in d.plays.filter { let k = ($0.kind ?? "").lowercased(); return k.contains("var") || k.contains("offside") }.count }
        if vars(new) > vars(old), n.sport == .soccer { bus.post(.varCheck, eventId: n.eventId, gameId: n.id) }
    }

    // MARK: - Follow helpers

    /// Drag in Customize: moves a league in the full order and keeps the followed list in that order.
    func moveLeague(from: IndexSet, to: Int) {
        var o = prefs.orderedLeagues
        o.move(fromOffsets: from, toOffset: to)
        prefs.leagueOrder = o
        prefs.sortFollowed()
    }

    func toggleLeague(_ key: String) {
        if let i = prefs.followedLeagues.firstIndex(of: key) { prefs.followedLeagues.remove(at: i) }
        else { prefs.followedLeagues.append(key); prefs.sortFollowed() }
        Haptics.action()
    }

    func toggleTeam(_ t: TeamInfo) {
        if let i = prefs.followedTeams.firstIndex(where: { $0.teamId == t.id && $0.leagueKey == t.leagueKey }) {
            prefs.followedTeams.remove(at: i)
        } else {
            prefs.followedTeams.append(FollowedTeam(teamId: t.id, leagueKey: t.leagueKey, name: t.name,
                                                    abbreviation: t.abbreviation, logoURL: t.logoURL,
                                                    colorHex: TeamColor.usable(t.colorHex, t.altColorHex)))
        }
        Haptics.action()
        // Voice phrases ("Score of <team>") list the followed teams by name.
        I20Shortcuts.updateAppShortcutParameters()
    }

    /// Build 41: one club = one follow. A club already followed under ANY of its competitions (its league or a cup /
    /// continental list) is unfollowed everywhere; otherwise it is followed once, under the competition tapped.
    func toggleClub(_ t: TeamInfo) {
        let idx = prefs.followIndices(teamId: t.id, leagueKey: t.leagueKey, name: t.name)
        if idx.isEmpty { toggleTeam(t); return }
        var p = prefs
        for i in idx.sorted(by: >) { p.followedTeams.remove(at: i) }
        prefs = p
        Haptics.action()
        I20Shortcuts.updateAppShortcutParameters()
    }
    func isFollowingClub(_ t: TeamInfo) -> Bool { prefs.isFollowingClub(teamId: t.id, leagueKey: t.leagueKey, name: t.name) }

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

extension DataStore {
    /// Games on one calendar day across the given leagues (calendar jump). Cached per day for the session.
    func gamesOn(_ day: Date, leagues: [String]) async -> [(String, [Game])] {
        let key = ESPNDate.dayKey(day)
        let out: [(String, [Game])] = await withTaskGroup(of: (String, [Game]).self) { group in
            for l in leagues {
                group.addTask {
                    let sb = try? await ESPNClient.shared.scoreboard(l, dates: key)
                    return (l, sb?.games ?? [])
                }
            }
            var r: [(String, [Game])] = []
            for await x in group where !x.1.isEmpty { r.append(x) }
            return r
        }
        return out.sorted { (leagues.firstIndex(of: $0.0) ?? 99) < (leagues.firstIndex(of: $1.0) ?? 99) }
    }
}
