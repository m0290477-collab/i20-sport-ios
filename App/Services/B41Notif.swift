import SwiftUI
import UserNotifications

// Build 41 (owner-approved mockups /notifmock): rich alerts. The relay sends every alert with mutable-content and an
// `image` (scorer photo / crest / league logo / the story's own picture); the I20Notifications service extension
// attaches it as the thumbnail on the right. Game alerts carry the "i24.game" category: a long press shows the big
// picture plus two actions, Open game and Mute this game (no more alerts for that game on this phone).

@MainActor
enum NotifActions {
    static let gameCategory = "i24.game"
    static let open = "i24.open"
    static let mute = "i24.mute"

    /// Registers the category with titles in the app's own language (called on launch and when the language changes).
    static func register() {
        let openA = UNNotificationAction(identifier: open, title: L.s("Open game"), options: [.foreground],
                                         icon: UNNotificationActionIcon(systemImageName: "sportscourt"))
        let muteA = UNNotificationAction(identifier: mute, title: L.s("Mute this game"), options: [.destructive],
                                         icon: UNNotificationActionIcon(systemImageName: "bell.slash"))
        let game = UNNotificationCategory(identifier: gameCategory, actions: [openA, muteA], intentIdentifiers: [],
                                          options: [.customDismissAction])
        UNUserNotificationCenter.current().setNotificationCategories([game])
    }

    static func gameKey(_ league: String, _ event: String) -> String { league + "#" + event }

    /// Mutes one game on this phone (kept ~18 h, after the game is long over) and tells the relay at once.
    static func muteGame(league: String, event: String) async {
        var p = DataStore.shared.prefs
        let now = Date().timeIntervalSince1970
        p.mutedGames = p.mutedGames.filter { $0.value > now }
        p.mutedGames[gameKey(league, event)] = now + 18 * 3600
        DataStore.shared.prefs = p
        // The game's own bell subscription goes too, so its bell shows off.
        if let s = p.sub(.game, league, event) { AlertSubs.remove(s) }
        guard let token = AppGroup.defaults.string(forKey: "i20.apnsToken") else { return }
        _ = await RelayClient.shared.post("mute/game", ["token": token, "league": league, "id": event])
    }

    static func isMuted(league: String, event: String) -> Bool {
        (DataStore.shared.prefs.mutedGames[gameKey(league, event)] ?? 0) > Date().timeIntervalSince1970
    }

    /// The list the device sync sends (expired ones dropped).
    static func syncList(_ p: UserPrefs) -> [[String: Any]] {
        let now = Date().timeIntervalSince1970
        return p.mutedGames.filter { $0.value > now }.map { ["k": $0.key, "until": Int($0.value * 1000)] }
    }
}

/// A news alert's story, carried from the notification to the article page.
@MainActor
enum PushArticle {
    static func ref(from info: [AnyHashable: Any]) -> ArticleRef? {
        guard let s = info["url"] as? String, let link = URL(string: s), link.scheme == "https" else { return nil }
        let title = (info["title"] as? String) ?? ""
        let thumb = ((info["thumb"] as? String) ?? (info["image2"] as? String)).flatMap(URL.init(string:))
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        let pub = (info["published"] as? String).flatMap { iso.date(from: $0) ?? iso2.date(from: $0) }
        let desc = (info["desc"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let news = MediaNews(title: title, source: (info["source"] as? String) ?? "", link: link, published: pub, thumb: thumb, summary: desc)
        // Related stories: the followed team / player / league this alert was for.
        let target = (info["target"] as? String) ?? ""
        let league = (info["league"] as? String) ?? ""
        let prefs = DataStore.shared.prefs
        var names: [String] = []
        if target.contains("#"), let t = prefs.followedTeams.first(where: { $0.leagueKey + "#" + $0.teamId == target }) { names = [t.name] }
        else if target.hasPrefix("p:"), let p = prefs.followedPlayers.first(where: { "p:" + $0.playerId == target }) { names = [p.name] }
        let lk = league.isEmpty ? (target.contains("#") ? String(target.split(separator: "#").first ?? "") : (target.contains("/") ? target : "")) : league
        return ArticleRef(news: news, leagueKey: lk, names: names, path: names.isEmpty ? "x/news/latest" : "x/news")
    }
}
