import SwiftUI
import UserNotifications

/// What a bell is for: one game, every game in a league, or one team.
enum NotifyTarget: Identifiable, Hashable {
    case game(Game)
    case league(String)
    case team(TeamInfo)

    var id: String { draftID }
    var scope: AlertSub.Scope {
        switch self { case .game: .game; case .league: .league; case .team: .team }
    }
    var leagueKey: String {
        switch self { case .game(let g): g.leagueKey; case .league(let k): k; case .team(let t): t.leagueKey }
    }
    var targetId: String {
        switch self { case .game(let g): g.eventId; case .league(let k): k; case .team(let t): t.id }
    }
    var draftID: String { scope.rawValue + "|" + leagueKey + "|" + targetId }
}

/// Bell subscriptions (per game, per league, per team). Stored in prefs, mirrored to the relay
/// (keyed by the device's push token). Game subscriptions end by themselves after full time.
@MainActor
enum AlertSubs {
    static func sport(for leagueKey: String) -> NotifSport? {
        let id = String(leagueKey.split(separator: "/").first ?? "")
        return NotifCatalog.sports.first { $0.id == id }
    }

    static func events(for leagueKey: String) -> [NotifEvent] { sport(for: leagueKey)?.events ?? [] }

    /// A bell only appears where the relay has events to send.
    static func supports(_ leagueKey: String) -> Bool { !events(for: leagueKey).isEmpty }

    /// Starting toggles for a new subscription: the user's sport-wide choices, else the catalogue defaults.
    static func defaultKinds(_ leagueKey: String, prefs: UserPrefs) -> [String] {
        let all = events(for: leagueKey).map(\.key)
        let mine = all.filter { prefs.alertKinds.contains($0) }
        return mine.isEmpty ? all.filter { UserPrefs.defaultAlertKinds.contains($0) } : mine
    }

    static func existing(_ t: NotifyTarget, prefs: UserPrefs) -> AlertSub? { prefs.sub(t.scope, t.leagueKey, t.targetId) }

    /// Whether the bell for this target shows as filled.
    static func isOn(_ t: NotifyTarget, prefs: UserPrefs) -> Bool {
        guard prefs.matchAlerts else { return false }
        if let s = existing(t, prefs: prefs) { return !s.kinds.isEmpty }
        if case .team(let team) = t {
            let key = team.leagueKey + "#" + team.id
            return prefs.isFollowing(teamId: team.id, leagueKey: team.leagueKey) && !prefs.mutedTeams.contains(key)
        }
        return false
    }

    static func draft(_ t: NotifyTarget, prefs: UserPrefs) -> AlertSub {
        if let s = existing(t, prefs: prefs) { return s }
        let kinds = defaultKinds(t.leagueKey, prefs: prefs)
        switch t {
        case .game(let g):
            let l = g.leftSide, r = g.rightSide
            let title = g.sport.isTeamSport && g.competitors.count == 2
                ? "\(l?.shortName ?? "") – \(r?.shortName ?? "")"
                : (g.eventName ?? g.name)
            return AlertSub(scope: .game, leagueKey: g.leagueKey, targetId: g.eventId, title: title,
                            subtitle: LeagueCatalog.league(g.leagueKey)?.name(L.language),
                            logoURL: g.sport.isTeamSport ? l?.logoURL : LeagueCatalog.league(g.leagueKey)?.logoURL,
                            logo2URL: g.sport.isTeamSport ? r?.logoURL : nil,
                            kinds: kinds, liveActivity: false,
                            expires: g.date.addingTimeInterval(8 * 3600), gameDate: g.date)
        case .league(let k):
            let def = LeagueCatalog.league(k)
            return AlertSub(scope: .league, leagueKey: k, targetId: k, title: def?.name(L.language) ?? k,
                            subtitle: L.s("All games"), logoURL: def?.logoURL, kinds: kinds)
        case .team(let team):
            let kinds2 = prefs.isFollowing(teamId: team.id, leagueKey: team.leagueKey) ? kinds : kinds
            return AlertSub(scope: .team, leagueKey: team.leagueKey, targetId: team.id, title: team.name,
                            subtitle: LeagueCatalog.league(team.leagueKey)?.name(L.language), logoURL: team.logoURL, kinds: kinds2)
        }
    }

    enum Permission { case granted, denied }

    /// Asks for notification permission the first time, registers for pushes and turns the master switch on.
    static func ensurePermission() async -> Permission {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        switch s.authorizationStatus {
        case .denied: return .denied
        case .notDetermined:
            guard await MatchAlerts.enable() else { return .denied }
        default:
            UIApplication.shared.registerForRemoteNotifications()
        }
        if !DataStore.shared.prefs.matchAlerts { DataStore.shared.prefs.matchAlerts = true }
        return .granted
    }

    /// Saves (adds or updates) a subscription. Team subscriptions also follow the team.
    static func save(_ sub: AlertSub, team: TeamInfo? = nil) {
        let store = DataStore.shared
        var p = store.prefs
        p.alertSubs.removeAll { $0.id == sub.id }
        p.alertSubs.append(sub)
        if sub.scope == .team {
            p.mutedTeams.remove(sub.leagueKey + "#" + sub.targetId)
        }
        store.prefs = p
        if let team, sub.scope == .team, !store.prefs.isFollowing(teamId: team.id, leagueKey: team.leagueKey) { store.toggleTeam(team) }
        Task { await push(sub) }
        MatchAlerts.scheduleSync()
    }

    /// Removes a subscription. Turning off a followed team's bell mutes that team (it stays followed).
    static func remove(_ sub: AlertSub) {
        let store = DataStore.shared
        var p = store.prefs
        p.alertSubs.removeAll { $0.id == sub.id }
        if sub.scope == .team, p.isFollowing(teamId: sub.targetId, leagueKey: sub.leagueKey) {
            p.mutedTeams.insert(sub.leagueKey + "#" + sub.targetId)
        }
        store.prefs = p
        Task { await unsubscribe(sub) }
        MatchAlerts.scheduleSync()
    }

    /// Called with every fresh scoreboard: ends game subscriptions at full time and starts the
    /// Live Activity for subscribed games that asked for one.
    static func onScoreboard(_ games: [Game], store: DataStore) {
        let gameSubs = store.prefs.alertSubs.filter { $0.scope == .game }
        guard !gameSubs.isEmpty else { return }
        var ended: [AlertSub] = []
        for s in gameSubs {
            guard let g = games.first(where: { $0.eventId == s.targetId && $0.leagueKey == s.leagueKey }) else { continue }
            if g.state == .post || g.state == .postponed { ended.append(s); continue }
            if s.liveActivity, g.sport.isTeamSport, !LiveActivityManager.shared.isRunning(g.id) {
                let soon = g.state == .live || (g.state == .pre && g.date.timeIntervalSinceNow < 60 * 60)
                if soon { Task { await LiveActivityManager.shared.start(g, store: store) } }
            }
        }
        if !ended.isEmpty || store.prefs.alertSubs.contains(where: { ($0.expires ?? .distantFuture) < Date() }) {
            var p = store.prefs
            let ids = Set(ended.map(\.id))
            p.alertSubs.removeAll { ids.contains($0.id) }
            p.pruneExpiredSubs()
            store.prefs = p
        }
    }

    // MARK: relay

    private static func body(_ s: AlertSub) -> [String: Any]? {
        guard let token = AppGroup.defaults.string(forKey: "i20.apnsToken") else { return nil }
        var b: [String: Any] = ["token": token, "device": RelayClient.shared.deviceId, "scope": s.scope.rawValue,
                                "league": s.leagueKey, "id": s.targetId, "events": s.kinds]
        if let e = s.expires { b["until"] = Int(e.timeIntervalSince1970 * 1000) }
        return b
    }

    static func push(_ s: AlertSub) async {
        // Build 44: without Pro the relay only ever gets the free list (see syncAll).
        if !ProStore.shared.isPro {
            if let token = AppGroup.defaults.string(forKey: "i20.apnsToken") { await syncAll(token: token) }
            return
        }
        guard let b = body(s) else { return }   // no token yet: MatchAlerts.sync sends the full list when it arrives
        _ = await RelayClient.shared.post("subscribe", b)
    }

    static func unsubscribe(_ s: AlertSub) async {
        guard let b = body(s) else { return }
        _ = await RelayClient.shared.post("unsubscribe", b)
    }

    /// Full list (used on launch and when the push token changes).
    static func syncAll(token: String) async {
        var subs = DataStore.shared.prefs.alertSubs
        // Build 44: free = only the free team's bell, final-score events only. Saved bells stay on the phone.
        if !ProStore.shared.isPro {
            let free = ProRules.freeTeamKey(DataStore.shared.prefs)
            subs = subs.filter { $0.scope == .team && $0.leagueKey + "#" + $0.targetId == free }.map { s in
                var c = s
                c.kinds = s.kinds.filter { ProRules.isFinalKind($0) }
                return c
            }
        }
        let list: [[String: Any]] = subs.map { s in
            var d: [String: Any] = ["scope": s.scope.rawValue, "league": s.leagueKey, "id": s.targetId, "events": s.kinds]
            if let e = s.expires { d["until"] = Int(e.timeIntervalSince1970 * 1000) }
            return d
        }
        _ = await RelayClient.shared.post("subs/sync", ["token": token, "device": RelayClient.shared.deviceId, "subs": list])
    }
}
