import ActivityKit
import Foundation
import UIKit

/// Starts, updates and ends game Live Activities.
///
/// Update path today: the app polls ESPN while open and BGAppRefreshTask refreshes in the
/// background; every fresh scoreboard calls `sync`. There is no paid push server.
/// Future: set `PushRelay.endpoint` to a free relay (e.g. a Cloudflare Worker) and activities
/// are requested with `pushType: .token`; the token is posted to the relay which then sends
/// ActivityKit pushes using the same `GameActivityAttributes.ContentState` JSON.
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    @MainActor
    enum PushRelay {
        /// Push-to-update tokens are only requested once the relay reports APNs is configured
        /// (otherwise `pushType: .token` would fail without the push entitlement).
        /// Until the relay has answered once, assume push is on (it is in production); a request without the
        /// capability falls back to local updates in `start`.
        static var enabled: Bool { AppGroup.defaults.object(forKey: "i20.relay.apns") == nil ? true : AppGroup.defaults.bool(forKey: "i20.relay.apns") }
        static var endpoint: URL? { enabled ? RelayClient.shared.base.appendingPathComponent("register/activity") : nil }
    }

    private var lastState: [String: GameActivityAttributes.ContentState] = [:]
    /// Games whose request is in flight (sync can fire several times before the first one lands).
    private var starting: Set<String> = []

    var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Set at the first tap on a Live Activity button.
    static var userStartedOnce: Bool {
        get { AppGroup.defaults.bool(forKey: "i20.la.userStarted") }
        set { AppGroup.defaults.set(newValue, forKey: "i20.la.userStarted") }
    }

    func activity(for gameId: String) -> Activity<GameActivityAttributes>? {
        Activity<GameActivityAttributes>.activities.first { $0.attributes.gameId == gameId }
    }

    func isRunning(_ gameId: String) -> Bool { activity(for: gameId) != nil }

    func state(for g: Game, hidden: Bool, lastPlay: Play? = nil) -> GameActivityAttributes.ContentState {
        var st = baseState(for: g, hidden: hidden, lastPlay: lastPlay)
        st.paused = GameText.breakState(g) != nil   // b25: halftime / end of a period → steady amber, no clock
        st.timeout = GameText.timeoutLabel(g)
        if st.paused == true { st.clockEnd = nil; st.clockAnchor = nil }
        return st
    }

    private func baseState(for g: Game, hidden: Bool, lastPlay: Play?) -> GameActivityAttributes.ContentState {
        let pre: Bool = g.state == .pre
        let away: String = pre ? "" : (g.away?.score ?? "0")
        let home: String = pre ? "" : (g.home?.score ?? "0")
        let status: String = pre ? GameText.time(g.date) : GameText.status(g)
        let playText: String? = lastPlay.flatMap { $0.text.isEmpty ? nil : $0.text }
        let shownPlay: String? = hidden ? nil : (playText ?? g.situation?.lastPlay)
        let homeId: String? = g.home?.id
        let playIsHome: Bool? = lastPlay?.teamId.map { $0 == homeId }
        let anchor: Date? = Self.clockAnchor(g)
        let end: Date? = clockEnd(g)
        return .init(awayScore: away, homeScore: home, status: status,
                     isLive: g.isLive, isFinal: g.state == .post,
                     lastPlay: shownPlay, lastPlayTeamIsHome: playIsHome,
                     hidden: hidden, updatedAt: Date(), clockAnchor: anchor, clockEnd: end)
    }

    /// Countdown sports: when the clock moved since the last scoreboard, it is running; the widget then
    /// counts down to the moment it reaches 0:00. A clock that did not move is treated as stopped.
    private var lastClock: [String: Double] = [:]
    private func clockEnd(_ g: Game) -> Date? {
        guard g.isLive, GameText.breakState(g) == nil, [.basketball, .football, .hockey].contains(g.sport), let secs = g.clockSeconds else { return nil }
        defer { lastClock[g.id] = secs }
        guard let prev = lastClock[g.id], prev != secs, secs > 0 else { return nil }
        return (g.fetchedAt ?? Date()).addingTimeInterval(secs)
    }

    /// When a soccer clock is running, the date at which it read 0:00 (so the widget can tick it).
    static func clockAnchor(_ g: Game) -> Date? {
        guard g.isLive, GameText.breakState(g) == nil, g.sport == .soccer, let secs = g.clockSeconds, secs > 0,
              GameText.status(g) != L.s("Half") else { return nil }
        let low = g.shortDetail.lowercased()
        if low.contains("ht") || low.contains("half") || low.contains("ft") { return nil }
        return (g.fetchedAt ?? Date()).addingTimeInterval(-secs)
    }

    func start(_ g: Game, store: DataStore, userTap: Bool = false) async {
        guard enabled, activity(for: g.id) == nil, !starting.contains(g.id), let home = g.home, let away = g.away else { return }
        // Build 44: one pinned game is free; more than one at a time (Lock Screen + Dynamic Island) is Pro.
        // An automatic start never opens the paywall; a tap does.
        if !ProStore.shared.isPro, Activity<GameActivityAttributes>.activities.contains(where: { $0.attributes.gameId != g.id && $0.activityState == .active }) {
            if userTap { ProStore.shared.showPaywall(.liveActivity) }
            return
        }
        starting.insert(g.id)
        defer { starting.remove(g.id) }
        async let al = LogoStore.ensure(away.logoURL)
        async let hl = LogoStore.ensure(home.logoURL)
        let attrs = GameActivityAttributes(
            gameId: g.id, eventId: g.eventId, leagueKey: g.leagueKey,
            leagueName: LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "",
            awayAbbr: away.abbreviation, homeAbbr: home.abbreviation,
            awayColorHex: TeamColor.usable(away.colorHex, away.altColorHex),
            homeColorHex: TeamColor.usable(home.colorHex, home.altColorHex),
            awayLogoFile: await al, homeLogoFile: await hl,
            awayFollowed: store.prefs.isFollowing(teamId: away.id, leagueKey: g.leagueKey),
            homeFollowed: store.prefs.isFollowing(teamId: home.id, leagueKey: g.leagueKey),
            kickoff: g.date,
            subtitle: [GameText.note(g), g.venue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "), awayName: away.name, homeName: home.name)
        let st = state(for: g, hidden: store.scoreHidden(g))
        do {
            let content = ActivityContent(state: st, staleDate: Date().addingTimeInterval(15 * 60))
            let wantsPush = PushRelay.endpoint != nil
            let act: Activity<GameActivityAttributes>
            do {
                act = try Activity.request(attributes: attrs, content: content, pushType: wantsPush ? .token : nil)
            } catch where wantsPush {
                // No push capability on this install: run it on local updates only.
                act = try Activity.request(attributes: attrs, content: content, pushType: nil)
            }
            lastState[g.id] = st
            if wantsPush { observePushToken(act) }
        } catch {
            // Too many activities, or the user turned them off in Settings.
        }
    }

    func end(_ gameId: String) async {
        guard let a = activity(for: gameId) else { return }
        // The relay stops pushing to this activity's token at once.
        _ = await RelayClient.shared.post("la/end", ["league": a.attributes.leagueKey, "eventId": a.attributes.eventId,
                                                     "device": RelayClient.shared.deviceId])
        await a.end(nil, dismissalPolicy: .immediate)
        lastState[gameId] = nil
    }

    /// Called with every fresh scoreboard: updates running activities, ends finished ones
    /// and auto-starts games of teams/leagues the user switched on in Settings.
    func sync(with games: [Game], store: DataStore) {
        let prefs = store.prefs
        // Build 29 (hang hunt #2 item 12): one read of the running activities per sync (was one per game, up to 300
        // games a board), and nothing at all when no activity runs and none may auto-start.
        let running = Dictionary(Activity<GameActivityAttributes>.activities.map { ($0.attributes.gameId, $0) }, uniquingKeysWith: { a, _ in a })
        let canAuto = Self.userStartedOnce && (!prefs.liveActivityLeagues.isEmpty || !prefs.liveActivityTeams.isEmpty)
        guard !running.isEmpty || canAuto else { return }
        for g in games {
            if let a = running[g.id] {
                let st = state(for: g, hidden: store.scoreHidden(g), lastPlay: store.details[g.id]?.plays.first(where: { !$0.text.isEmpty }))
                guard st.awayScore != lastState[g.id]?.awayScore || st.homeScore != lastState[g.id]?.homeScore
                        || st.status != lastState[g.id]?.status || st.hidden != lastState[g.id]?.hidden
                        || (st.clockAnchor == nil) != (lastState[g.id]?.clockAnchor == nil)
                        || (st.clockEnd == nil) != (lastState[g.id]?.clockEnd == nil) else { continue }
                lastState[g.id] = st
                Task {
                    if g.state == .post {
                        await a.end(ActivityContent(state: st, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(30 * 60)))
                    } else {
                        await a.update(ActivityContent(state: st, staleDate: Date().addingTimeInterval(15 * 60)))
                    }
                }
            } else {
                guard canAuto, g.state != .post else { continue }
                let auto = prefs.liveActivityLeagues.contains(g.leagueKey)
                    || g.competitors.contains { prefs.liveActivityTeams.contains(g.leagueKey + "#" + $0.id) }
                // Never start on our own before the user has tapped a Live Activity button once (that tap is where
                // iOS asks for permission), and never for a game more than an hour away.
                let soon = g.state == .live || (g.state == .pre && g.date.timeIntervalSinceNow < 60 * 60)
                if auto, soon, g.sport.isTeamSport, Self.userStartedOnce { Task { await start(g, store: store) } }
            }
        }
    }

    /// iOS 17.2+: the push-to-start token lets the relay start an activity for an auto-start team while the app is closed.
    private var observingStart = false
    func observePushToStart() {
        guard !observingStart, PushRelay.enabled else { return }
        observingStart = true
        Task {
            for await token in Activity<GameActivityAttributes>.pushToStartTokenUpdates {
                let hex = token.map { String(format: "%02x", $0) }.joined()
                _ = await RelayClient.shared.post("la/start-token", ["token": hex, "device": RelayClient.shared.deviceId])
            }
        }
    }

    private var observed: Set<String> = []
    /// After a relaunch the running activities' token streams must be observed again (tokens can rotate).
    func reattachRunning() {
        guard PushRelay.enabled else { return }
        for a in Activity<GameActivityAttributes>.activities where !observed.contains(a.id) { observePushToken(a) }
    }

    private func observePushToken(_ activity: Activity<GameActivityAttributes>) {
        observed.insert(activity.id)
        guard let endpoint = PushRelay.endpoint else { return }
        Task {
            _ = endpoint
            for await token in activity.pushTokenUpdates {
                let hex = token.map { String(format: "%02x", $0) }.joined()
                _ = await RelayClient.shared.post("register/activity", [
                    "token": hex, "league": activity.attributes.leagueKey, "eventId": activity.attributes.eventId,
                    "device": RelayClient.shared.deviceId])
            }
        }
    }
}
