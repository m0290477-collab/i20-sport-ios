import SwiftUI
import UIKit

// Build 26: seasonal / occasion themes (Christmas, New Year, Ramadan, Eid, Turkish Republic Day, finals, Clásico).
// The relay picks the theme (GET /x/theme, server/b26theme.js) from the device's local time, app language and
// region, so a theme starts and ends by date with no app update. The app only draws it:
//   • the header wordmark decoration (stays on while the theme lasts),
//   • a short particle layer on Home that plays once per app open (a few seconds, then gone),
//   • a small dismissible greeting banner on Home (shown on the first few opens of a theme),
//   • optionally an alternate app icon, only when the user turned "Seasonal icon" on (default off).
// The last answer is cached; offline with no valid cached theme there is simply no theme.
// Reduce Motion: no particles and no moving decoration (static art only). No sounds, haptics or permissions.
//
// Debug / QA launch arguments:  -seasonal ramadan|christmas|newyear|eidfitr|eidadha|republic|superbowl|nbafinals|uclfinal|clasico
//   -seasonalintensity light   (MENA version)   -seasonalhold YES (particles keep playing, for screenshots)
//   -seasonalbanner YES (banner always shown)    -seasonaloff YES (no theme)

struct SeasonalTheme: Codable, Equatable, Sendable {
    struct Accent: Codable, Equatable, Sendable { let primary: String; let secondary: String; let glow: String }
    let id: String
    let kind: String
    let start: String
    let end: String
    let zone: String          // "local" = device wall-clock times, "utc" = ISO instants
    let accent: Accent
    let decor: String         // Home particles: snow | lanterns | confetti | stars | none
    let wordmark: String      // santa | sparkle | fireworks | crescent | trophy | gold | ribbon
    let intensity: String     // full | light
    let greeting: [String: String]
    let icon: String?

    var light: Bool { intensity == "light" }
    var primary: Color { Color(hex: accent.primary, fallback: DS.mint) }
    var secondary: Color { Color(hex: accent.secondary, fallback: DS.mint) }
    var glow: Color { Color(hex: accent.glow, fallback: .white) }
    var text: String { greeting[L.code] ?? greeting["en"] ?? "" }

    /// Is the theme's window open right now on this device?
    func isActive(at now: Date = Date()) -> Bool {
        if zone == "utc" {
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let g = ISO8601DateFormatter()
            guard let s = f.date(from: start) ?? g.date(from: start), let e = f.date(from: end) ?? g.date(from: end) else { return false }
            return now >= s && now < e
        }
        let w = SeasonalStore.wall(now)
        return w >= String(start.prefix(16)) && w < String(end.prefix(16))
    }
}

private struct SeasonalAnswer: Codable { let theme: SeasonalTheme?; let ttl: Double?; let preview: Bool? }
private struct SeasonalCache: Codable { let theme: SeasonalTheme?; let fetched: Date; let lang: String }

@MainActor @Observable
final class SeasonalStore {
    static let shared = SeasonalStore()

    private(set) var theme: SeasonalTheme?
    /// Bumped once per app open (cold launch, or back after 30+ min in the background): the particles play again.
    private(set) var openID = 0
    /// The particles for this open already played (or were skipped).
    var particlesDone = false

    @ObservationIgnored private let d = UserDefaults.standard
    @ObservationIgnored private var lastFetch = Date.distantPast
    @ObservationIgnored private var backgroundAt: Date?
    @ObservationIgnored private var started = false

    nonisolated static var preview: String? {
        if UserDefaults.standard.bool(forKey: "seasonaloff") { return nil }
        return UserDefaults.standard.string(forKey: "seasonal")?.lowercased()
    }
    nonisolated static var off: Bool { UserDefaults.standard.bool(forKey: "seasonaloff") }
    nonisolated static var hold: Bool { UserDefaults.standard.bool(forKey: "seasonalhold") }

    nonisolated static func wall(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current; f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f.string(from: d)
    }

    private init() {
        if !Self.off, Self.preview == nil, let data = d.data(forKey: "seasonal.cache"),
           let c = try? JSONDecoder().decode(SeasonalCache.self, from: data), c.lang == L.code,
           let t = c.theme, t.isActive() {
            theme = t
            lastFetch = c.fetched
        }
    }

    /// Called from the header once it is on screen: loads the theme and keeps it current.
    func start() {
        guard !started else { return }
        started = true
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in SeasonalStore.shared.backgroundAt = Date() }
        }
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in SeasonalStore.shared.cameBack() }
        }
        Task { await refresh() }
    }

    private func cameBack() {
        if let b = backgroundAt, Date().timeIntervalSince(b) > 1800 { openID += 1; particlesDone = false }
        backgroundAt = nil
        if let t = theme, !t.isActive() { theme = nil; SeasonalIcon.apply(nil) }
        if Date().timeIntervalSince(lastFetch) > 3 * 3600 { Task { await refresh() } }
    }

    func refresh() async {
        if Self.off { theme = nil; return }
        var c = URLComponents(string: RelayHost.base + "x/theme")
        var q = [URLQueryItem(name: "lang", value: L.code),
                 URLQueryItem(name: "region", value: Locale.current.region?.identifier ?? ""),
                 URLQueryItem(name: "t", value: Self.wall(Date()))]
        if let p = Self.preview {
            q.append(URLQueryItem(name: "theme", value: p))
            if let i = d.string(forKey: "seasonalintensity") { q.append(URLQueryItem(name: "intensity", value: i)) }
        }
        c?.queryItems = q
        guard let url = c?.url else { return }
        var req = URLRequest(url: url); req.timeoutInterval = 6
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let a = try JSONDecoder().decode(SeasonalAnswer.self, from: data)
            lastFetch = Date()
            let t = (a.preview == true) ? a.theme : a.theme.flatMap { $0.isActive() ? $0 : nil }
            if t != theme { withAnimation(.easeOut(duration: 0.3)) { theme = t } }
            if a.preview != true, let enc = try? JSONEncoder().encode(SeasonalCache(theme: a.theme, fetched: lastFetch, lang: L.code)) {
                d.set(enc, forKey: "seasonal.cache")
            }
            if a.preview != true { SeasonalIcon.apply(t) }
        } catch {
            RelayHost.failed(url)
            // Offline: keep a cached theme only while its window is still open; otherwise no theme.
            if let t = theme, !t.isActive() { theme = nil }
        }
    }

    // MARK: Greeting banner

    /// Shown on the first 3 opens of a theme until dismissed, so a month-long theme never nags.
    func bannerVisible(_ t: SeasonalTheme) -> Bool {
        if d.bool(forKey: "seasonalbanner") { return true }
        if d.bool(forKey: "seasonal.dismissed." + t.id) { return false }
        return d.integer(forKey: "seasonal.seen." + t.id) < 3
    }
    @ObservationIgnored private var countedOpen: [String: Int] = [:]
    func noteBannerShown(_ t: SeasonalTheme) {
        guard Self.preview == nil, countedOpen[t.id] != openID else { return }   // QA previews never use up the 3 opens
        countedOpen[t.id] = openID
        d.set(d.integer(forKey: "seasonal.seen." + t.id) + 1, forKey: "seasonal.seen." + t.id)
    }
    func dismissBanner(_ t: SeasonalTheme) { d.set(true, forKey: "seasonal.dismissed." + t.id) }
}

// MARK: - Optional seasonal app icon (opt-in, default off)

enum SeasonalIcon {
    static let names: Set<String> = ["AppIcon-Winter", "AppIcon-Ramadan"]
    private static let optKey = "seasonal.icon.optin", prevKey = "seasonal.icon.prev"

    static var optedIn: Bool {
        get { UserDefaults.standard.bool(forKey: optKey) }
        set { UserDefaults.standard.set(newValue, forKey: optKey) }
    }

    /// Switches to the theme's icon when the user opted in; goes back to the user's own icon otherwise.
    /// iOS shows its own alert for every change, so this only runs when the wanted icon really differs.
    @MainActor static func apply(_ t: SeasonalTheme?) {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.applicationState == .active, SeasonalStore.preview == nil else { return }
        let cur = app.alternateIconName
        let want: String? = (optedIn ? t?.icon : nil).flatMap { names.contains($0) ? $0 : nil }
        if let want {
            guard cur != want else { return }
            if cur == nil || !names.contains(cur!) { UserDefaults.standard.set(cur ?? "", forKey: prevKey) }
            app.setAlternateIconName(want) { _ in }
        } else if let cur, names.contains(cur) {
            let prev = UserDefaults.standard.string(forKey: prevKey) ?? ""
            app.setAlternateIconName(prev.isEmpty ? nil : prev) { _ in }
        }
    }
}
