import AVFoundation
import Foundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - Match event kinds (each with its own short i20 sound)

enum AlertKind: String, CaseIterable, Identifiable {
    case goal, red, varCheck = "var", kickoff, halftime, fulltime
    var id: String { rawValue }

    var title: String {
        switch self {
        case .goal: L.s("Goals")
        case .red: L.s("Red cards")
        case .varCheck: L.s("Offside & VAR")
        case .kickoff: L.s("Kick-off")
        case .halftime: L.s("Half-time")
        case .fulltime: L.s("Full-time")
        }
    }
    var soundName: String {
        switch self {
        case .goal: L.s("Ball in the net")
        case .red: L.s("Whistle and card")
        case .varCheck: L.s("Double whistle")
        case .kickoff: L.s("One whistle")
        case .halftime: L.s("Two short whistles")
        case .fulltime: L.s("Three whistles")
        }
    }
    var file: String {
        switch self {
        case .goal: "i20_goal"
        case .red: "i20_red"
        case .varCheck: "i20_var"
        case .kickoff: "i20_kickoff"
        case .halftime: "i20_half"
        case .fulltime: "i20_full"
        }
    }
    var symbol: String {
        switch self {
        case .goal: "goal.ball"
        case .red: "rectangle.portrait.fill"
        case .varCheck: "display"
        case .kickoff: "whistle"
        case .halftime: "clock"
        case .fulltime: "trophy.fill"
        }
    }
    var tint: Color {
        switch self {
        case .goal: Theme.brand
        case .red: Theme.live
        case .varCheck: Color(red: 1.0, green: 0.62, blue: 0.2)
        case .kickoff: Color(red: 0.3, green: 0.55, blue: 1.0)
        case .halftime: Color.white.opacity(0.7)
        case .fulltime: Theme.gold
        }
    }
}

// MARK: - Sounds

/// Build 10 (owner, 2026-11-29: "we don't need them"): no custom sounds anywhere. Alerts use the phone's default
/// sound; inside the app there are no effect sounds. Kept as no-ops so older call sites stay simple.
@MainActor
enum SoundFX {
    static func play(key: String, prefs: UserPrefs) {}
    static func play(file: String) {}
}

// MARK: - Live match events (from the relay, or detected locally when the relay is down)

struct LiveEvent: Equatable, Identifiable {
    let id = UUID()
    let kind: AlertKind
    /// Full "sport.kind" key (drives the sound); `kind` drives the visual effect.
    let key: String
    let gameId: String          // "league|eventId" style id used by Game
    let eventId: String
    let isHome: Bool?
}

/// One place every match event goes through. The open game page reacts (effect + sound); duplicates
/// from the relay and the local diff within 20 s are dropped.
@MainActor
@Observable
final class LiveEventBus {
    static let shared = LiveEventBus()
    private(set) var last: LiveEvent?
    /// The game page that is on screen right now (eventId), so pushes for it are not shown twice.
    var openEventId: String?
    @ObservationIgnored private var seen: [String: Date] = [:]

    func post(_ kind: AlertKind, eventId: String, gameId: String, isHome: Bool? = nil, key: String? = nil) {
        let full = key ?? ("soccer." + kind.rawValue)
        let dedupe = eventId + ":" + full
        if let t = seen[dedupe], Date().timeIntervalSince(t) < 20 { return }
        seen[dedupe] = Date()
        if seen.count > 200 { seen = seen.filter { Date().timeIntervalSince($0.value) < 120 } }
        last = LiveEvent(kind: kind, key: full, gameId: gameId, eventId: eventId, isHome: isHome)
    }

    /// Visual effect for any sport's event key.
    static func effect(for key: String) -> AlertKind {
        let k = String(key.split(separator: ".").last ?? "")
        switch k {
        case "goal", "td", "hr": return .goal
        case "red", "turnover": return .red
        case "var", "lead", "close", "fg": return .varCheck
        case "kickoff", "start": return .kickoff
        case "halftime": return .halftime
        default: return .fulltime
        }
    }
}

// MARK: - Remote notifications (match alerts via the relay's APNs sender)

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        MainActor.assumeIsolated { NotifActions.register() }   // build 41: Open game / Mute this game
        PerfRecorder.shared.start()   // build 16: TestFlight-only speed telemetry (before MetricKit, which feeds it)
        CrashLog.shared.start()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in
            AppGroup.defaults.set(hex, forKey: "i20.apnsToken")
            await MatchAlerts.sync()
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    /// b42: portrait on iPhone except while a video is full screen; every orientation on iPad / Mac.
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { OrientationGate.mask }
    }

    /// Foreground: the open game page already shows the event with its own effect, so its banner is skipped.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let info = notification.request.content.userInfo
        let eventId = info["eventId"] as? String
        let open = await MainActor.run { LiveEventBus.shared.openEventId }
        if let eventId, eventId == open { return [] }
        return [.banner, .sound, .list]
    }

    /// Tapping an alert opens its game.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if response.actionIdentifier == UNNotificationDismissActionIdentifier { return }
        // Build 41: "Mute this game" from the long-press menu (the app may be running in the background).
        if response.actionIdentifier == NotifActions.mute {
            if let league = info["league"] as? String, let event = info["eventId"] as? String { await NotifActions.muteGame(league: league, event: event) }
            return
        }
        // Build 41 (owner): a news alert opens our own article page straight away (no publisher website, no Home first).
        if let kind = info["kind"] as? String, kind == "news" {
            await MainActor.run {
                if let ref = PushArticle.ref(from: info) { ArticleNav.pending = ref; LaunchGate.shared.dismissForDeepLink() }
                DeepLink.pending = URL(string: "i20sport://article")
            }
            return
        }
        // Build 22: a video alert opens the in-app player.
        if let kind = info["kind"] as? String, kind == "news" || kind == "video" {
            var c = URLComponents(); c.scheme = "i20sport"; c.host = kind
            // b41: a goal-video / highlights alert carries the clip's own stream: played by the system player.
            let clip = info["clip"] as? [String: Any]
            c.queryItems = [URLQueryItem(name: "url", value: info["url"] as? String), URLQueryItem(name: "id", value: info["videoId"] as? String),
                            URLQueryItem(name: "title", value: info["title"] as? String),
                            URLQueryItem(name: "stream", value: (clip?["hls"] as? String) ?? (clip?["mp4"] as? String))]
            if let url = c.url { await MainActor.run { DeepLink.pending = url } }
            return
        }
        guard let league = info["league"] as? String, let event = info["eventId"] as? String,
              let url = URL(string: "i20sport://game?league=\(league)&event=\(event)") else { return }
        await MainActor.run { DeepLink.pending = url }
    }
}

/// A deep link that arrived before the UI was ready (notification tap on a cold start).
@MainActor
@Observable
final class DeepLink {
    static let shared = DeepLink()
    var url: URL?
    static var pending: URL? {
        get { shared.url }
        set { shared.url = newValue }
    }
}

@MainActor
enum MatchAlerts {
    /// Asks for permission (once) and registers with APNs. Returns false when the user said no.
    static func enable() async -> Bool {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if ok { UIApplication.shared.registerForRemoteNotifications() }
        return ok
    }

    /// Sends the current teams + event choices to the relay (no account; the token is the only id).
    static func sync() async {
        let p = DataStore.shared.prefs
        guard let token = AppGroup.defaults.string(forKey: "i20.apnsToken") else { return }
        var leagueNames: [String: String] = [:]
        for t in p.followedTeams { if let l = LeagueCatalog.league(t.leagueKey) { leagueNames[t.leagueKey] = l.name(L.language) } }
        for k in p.followedLeagues { if let l = LeagueCatalog.league(k) { leagueNames[k] = l.name(L.language) } }   // build 22: league news / video titles
        let players: [[String: String]] = p.followedPlayers.map { ["id": $0.playerId, "name": $0.name, "team": $0.team ?? ""] }
        var body: [String: Any] = [
            "token": token, "master": p.matchAlerts,
            "teams": p.followedTeams.map { $0.leagueKey + "#" + $0.teamId },
            "leagues": p.followedLeagues, "onlyTeams": p.onlyTeams,
            // Each event's sound is fixed (relay EVENT_SOUND); only the one switch is sent.
            "events": Array(p.alertKinds), "soundMode": SoundMode.systemDefault.rawValue,
            // This build bundles whistle.caf (App/Resources/Sounds): the relay may name it as the sound
            // of the two whistle moments (kick-off + second-half restart) for this device.
            "whistleSound": true,
            // Build 46: the relay sends this device alerts only from the legal sources (same ids as the app's boards).
            "data": LegalData.on ? "legal" : "old",
            "device": RelayClient.shared.deviceId, "lang": L.code,
            "muted": Array(p.mutedTeams),
            // Notif-fix B1: spoiler state — the relay must never push a score this device hides in the app
            // (push titles carry the live score). Same "league#teamId" keys as `teams` / `muted`.
            "spoilerAll": p.spoilerAll,
            "spoilerTeams": Array(p.spoilerTeams),
            // Build 8: followed players (their goals, red cards, full-time rating) and Match Day.
            "players": players,
            "playerKinds": Array(p.playerAlertKinds),
            "matchDay": p.matchDay,
            // Build 10: "lineups are out" ~1 h before a followed team's game.
            "lineups": p.lineupAlerts,
            "leagueNames": leagueNames,
            // Build 22: news / video alerts — team names for matching (English) and titles (the app's language),
            // per-league / per-player Scores switches, News / Videos master switches + every target's choice.
            "teamNames": Dictionary(p.followedTeams.map { ($0.leagueKey + "#" + $0.teamId, $0.name) }, uniquingKeysWith: { a, _ in a }),
            "teamTitles": Dictionary(p.followedTeams.map { ($0.leagueKey + "#" + $0.teamId, $0.displayName) }, uniquingKeysWith: { a, _ in a }),
            "mutedLeagues": Array(p.mutedLeagues),
            "mutedPlayers": Array(p.mutedPlayers),
            "mutedGames": NotifActions.syncList(p),   // build 41
            "media": MediaAlerts.body(p),
        ]
        if p.quietHours {
            body["quiet"] = ["start": p.quietStart, "end": p.quietEnd, "tz": TimeZone.current.secondsFromGMT() / 60]
        }
        // Build 44: free = the final-score alert of one team (the first followed, not muted). Instant alerts (goal,
        // card, sub, VAR, line-ups), more teams, players and league-wide alerts are Pro. The user's own choices stay
        // saved on the phone and come back the moment Pro is active.
        if ProStore.shared.isPro {
            body["pro"] = true
        } else {
            body["pro"] = false
            body["teams"] = ProRules.freeTeamKey(p).map { [$0] } ?? [String]()
            body["onlyTeams"] = true
            body["events"] = Array(p.alertKinds).filter { ProRules.isFinalKind($0) }
            body["players"] = [[String: String]]()
            body["playerKinds"] = [String]()
            body["lineups"] = false
            body["mutedLeagues"] = p.followedLeagues
        }
        _ = await RelayClient.shared.post("register/device", body)
        await AlertSubs.syncAll(token: token)
    }

    /// Debounced re-sync after a settings change (one request, not one per toggle).
    private static var pending: Task<Void, Never>?
    static func scheduleSync() {
        pending?.cancel()
        pending = Task { try? await Task.sleep(for: .seconds(1.2)); if !Task.isCancelled { await sync() } }
    }

    /// Re-registers on launch when alerts are on (tokens can change).
    static func refreshOnLaunch() {
        var p = DataStore.shared.prefs
        if p.pruneExpiredSubs() { DataStore.shared.prefs = p }
        guard DataStore.shared.prefs.matchAlerts else { return }
        Task {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            if s.authorizationStatus == .authorized { UIApplication.shared.registerForRemoteNotifications() }
        }
    }
}

// MARK: - Visual effects on the game page (one-shot, never looping)

struct GameFX: Equatable {
    let kind: AlertKind
    let color: Color
    let seq: Int
}

/// Short team-colour glow on a goal, a red flash on a red card; a goal also fires a one-shot ~1.2 s particle burst.
/// Nothing with Reduce Motion on. The same goal reported twice (score change + relay event) plays once.
struct GameFXOverlay: View {
    let fx: GameFX?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow: Double = 0
    @State private var color: Color = .clear
    @State private var burstSeq = 0
    @State private var lastGoal = Date.distantPast

    var body: some View {
        ZStack {
            Rectangle()
                .fill(RadialGradient(colors: [color.opacity(0.75), color.opacity(0.25), .clear], center: .top, startRadius: 10, endRadius: 520))
                .opacity(glow)
            ParticleBurst(color: color, seq: burstSeq)
        }
        .allowsHitTesting(false)
        .onChange(of: fx) { _, new in
            guard let new, !reduceMotion else { return }
            if new.kind == .goal {
                guard Date().timeIntervalSince(lastGoal) > 8 else { return }
                lastGoal = Date()
            }
            color = new.kind == .red ? Theme.live : new.color
            let peak = new.kind == .red ? 0.9 : 0.8
            withAnimation(.easeOut(duration: 0.18)) { glow = peak }
            withAnimation(.easeIn(duration: new.kind == .red ? 0.45 : 1.1).delay(0.2)) { glow = 0 }
            if new.kind == .goal { burstSeq += 1 }
        }
    }
}

