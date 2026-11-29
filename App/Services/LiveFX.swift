import AudioToolbox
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
        case .goal: L.s("Goal horn")
        case .red: L.s("Sharp whistle")
        case .varCheck: L.s("Double beep")
        case .kickoff: L.s("Rising whistle")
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
        case .goal: "soccerball"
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

/// Short system sounds (≤2 s, decoded once, played by the system mixer: no audio session, no CPU while idle).
/// They follow the ring/silent switch like any alert sound.
@MainActor
enum SoundFX {
    private static var ids: [String: SystemSoundID] = [:]

    private static func id(_ resource: String) -> SystemSoundID? {
        if let i = ids[resource] { return i }
        guard let url = Bundle.main.url(forResource: resource, withExtension: "caf") else { return nil }
        var sid: SystemSoundID = 0
        guard AudioServicesCreateSystemSoundID(url as CFURL, &sid) == kAudioServicesNoError else { return nil }
        ids[resource] = sid
        return sid
    }

    /// In-app effect sound for an event key ("soccer.goal"), honouring the user's switches and sound choice.
    static func play(key: String, prefs: UserPrefs) {
        guard prefs.inAppSounds, prefs.alertKinds.contains(key) else { return }
        play(file: NotifCatalog.soundFile(key, prefs: prefs))
    }

    static func play(file: String) {
        if file == "none" { return }
        if file == "default" { AudioServicesPlaySystemSound(1007); return }
        let res = file.hasSuffix(".caf") ? String(file.dropLast(4)) : file
        if let s = id(res) { AudioServicesPlaySystemSound(s) }
    }

    static func preview(_ k: AlertKind) { play(file: k.file + ".caf") }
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
        let players: [[String: String]] = p.followedPlayers.map { ["id": $0.playerId, "name": $0.name, "team": $0.team ?? ""] }
        var body: [String: Any] = [
            "token": token, "master": p.matchAlerts,
            "teams": p.followedTeams.map { $0.leagueKey + "#" + $0.teamId },
            "leagues": p.followedLeagues, "onlyTeams": p.onlyTeams,
            "events": Array(p.alertKinds), "sounds": p.alertSounds,
            "device": RelayClient.shared.deviceId, "lang": L.isArabic ? "ar" : "en",
            "muted": Array(p.mutedTeams),
            // Build 8: followed players (their goals, red cards, full-time rating) and Match Day.
            "players": players,
            "playerKinds": Array(p.playerAlertKinds),
            "matchDay": p.matchDay,
            "leagueNames": leagueNames,
        ]
        if p.quietHours {
            body["quiet"] = ["start": p.quietStart, "end": p.quietEnd, "tz": TimeZone.current.secondsFromGMT() / 60]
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

/// Short team-colour glow on a goal, a red flash on a red card. Nothing with Reduce Motion on.
struct GameFXOverlay: View {
    let fx: GameFX?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow: Double = 0
    @State private var color: Color = .clear

    var body: some View {
        Rectangle()
            .fill(RadialGradient(colors: [color.opacity(0.75), color.opacity(0.25), .clear], center: .top, startRadius: 10, endRadius: 520))
            .opacity(glow)
            .allowsHitTesting(false)
            .onChange(of: fx) { _, new in
                guard let new, !reduceMotion else { return }
                color = new.kind == .red ? Theme.live : new.color
                let peak = new.kind == .red ? 0.9 : 0.8
                withAnimation(.easeOut(duration: 0.18)) { glow = peak }
                withAnimation(.easeIn(duration: new.kind == .red ? 0.45 : 1.1).delay(0.2)) { glow = 0 }
            }
    }
}
