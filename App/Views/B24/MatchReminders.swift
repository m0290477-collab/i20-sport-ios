import SwiftUI
import UserNotifications

// MARK: - Build 24 (owner): match reminders — 15 minutes and / or 1 hour before a game, as local notifications.
//
// Set from the Kick-off card on any game page (every league / sport). Saved on the phone with the game's start
// time; whenever the game is seen again (game page, Home / league lists) a changed start time re-plans the
// reminder and a finished, postponed or past game drops it. System default sound, no permission prompt beyond
// the standard one (asked only on the user's own tap if they have never answered it).

@MainActor
enum MatchReminders {
    static let leads = [15, 60]
    private static let prefix = "i24.remind."
    private static let key = "i24.matchReminders"

    struct Entry: Codable, Equatable {
        var minutes: [Int]
        var start: Double
        var league: String
        var event: String
        var title: String
        var body: String
        /// Build 41: the crest shown as the reminder's thumbnail (followed team, else home); nil = text only.
        var crest: String? = nil
    }

    /// Build 29 (hang hunt #2 item 11): decoded once and kept in memory; a write updates memory and disk.
    private static var memo: [String: Entry]?
    static var all: [String: Entry] {
        get {
            if let memo { return memo }
            let d = (try? JSONDecoder().decode([String: Entry].self, from: UserDefaults.standard.data(forKey: key) ?? Data())) ?? [:]
            memo = d
            return d
        }
        set {
            guard newValue != memo else { return }
            memo = newValue
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key)
        }
    }

    static func minutes(_ g: Game) -> Set<Int> { Set(all[g.id]?.minutes ?? []) }

    /// A lead can be set while the game has not started and the reminder time is still ahead.
    static func canSet(_ g: Game, _ m: Int) -> Bool { g.state == .pre && g.date.addingTimeInterval(TimeInterval(-m * 60)) > Date().addingTimeInterval(30) }

    /// Turns one lead on or off. Returns nil when notifications are off for the app (the caller explains).
    static func toggle(_ g: Game, _ m: Int) async -> Bool? {
        var e = all[g.id] ?? entry(g, minutes: [])
        let on = !e.minutes.contains(m)
        if on {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            switch s.authorizationStatus {
            case .denied: return nil
            case .notDetermined: if !(await MatchAlerts.enable()) { return nil }
            default: break
            }
            e.minutes = Array(Set(e.minutes + [m])).sorted()
        } else {
            e.minutes.removeAll { $0 == m }
        }
        var a = all
        if e.minutes.isEmpty { a[g.id] = nil } else { a[g.id] = e }
        all = a
        await plan(id: g.id, e.minutes.isEmpty ? nil : e)
        return on
    }

    /// The game was seen with fresh data: re-plan when its start time moved, drop it when it is over or past.
    static func refresh(_ games: [Game]) async {
        var a = all
        guard !a.isEmpty else { return }
        var changed = false
        for g in games {
            guard let old = a[g.id] else { continue }
            if g.state == .post || g.state == .postponed || g.state == .live {
                a[g.id] = nil; changed = true; await plan(id: g.id, nil); continue
            }
            if abs(old.start - g.date.timeIntervalSince1970) > 59 {
                let e = entry(g, minutes: old.minutes)
                a[g.id] = e; changed = true; await plan(id: g.id, e)
            }
        }
        // Old entries whose time has passed.
        let now = Date().timeIntervalSince1970
        for (k, e) in a where e.start < now - 6 * 3600 { a[k] = nil; changed = true }
        if changed { all = a }
    }

    private static func entry(_ g: Game, minutes: [Int]) -> Entry {
        let names = g.competitors.count == 2 ? "\(g.leftSide?.shortName ?? "") – \(g.rightSide?.shortName ?? "")" : (g.eventName ?? g.name)
        let body = [LeagueCatalog.league(g.leagueKey)?.name(L.language), g.venue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let p = DataStore.shared.prefs
        let mine = g.competitors.first { p.isFollowing(teamId: $0.id, leagueKey: g.leagueKey) }
        let crest = g.sport.isTeamSport ? (mine ?? g.home ?? g.competitors.first)?.logoURL : LeagueCatalog.league(g.leagueKey)?.logoURL
        return Entry(minutes: minutes, start: g.date.timeIntervalSince1970, league: g.leagueKey, event: g.eventId, title: names, body: body,
                     crest: crest.flatMap { $0.scheme == "https" ? $0.absoluteString : nil })
    }

    private static func plan(id: String, _ e: Entry?) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: leads.map { prefix + id + "." + String($0) })
        guard let e else { return }
        let start = Date(timeIntervalSince1970: e.start)
        for m in e.minutes {
            let fire = start.addingTimeInterval(TimeInterval(-m * 60))
            guard fire > Date() else { continue }
            let c = UNMutableNotificationContent()
            c.title = m >= 60 ? L.f("%@ in 1 hour", e.title) : L.f("%@ in %d minutes", e.title, m)
            c.body = e.body
            c.sound = .default
            c.threadIdentifier = e.event
            c.userInfo = ["league": e.league, "eventId": e.event]
            c.categoryIdentifier = NotifActions.gameCategory   // build 41: Open game / Mute this game
            if let u = e.crest.flatMap(URL.init(string:)), let att = await ReminderImage.attachment(u) { c.attachments = [att] }
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            try? await center.add(UNNotificationRequest(identifier: prefix + id + "." + String(m), content: c,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}

/// "Remind me" row on the Kick-off card: two chips, 15 min and 1 hour.
struct MatchReminderRow: View {
    let game: Game
    @State private var on: Set<Int> = []
    @State private var denied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            HStack(spacing: 7.5) {
                I20Icon("alarm", size: 12.5, weight: .bold).foregroundStyle(DS.amber)
                    .frame(width: 27, height: 27).background(Circle().fill(DS.amber.opacity(0.16)))
                Text(L.s("Remind me")).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                ForEach(MatchReminders.leads, id: \.self) { m in chip(m) }
            }
            if denied {
                Text(L.s("Notifications are off for i24 Sports in the phone's Settings."))
                    .font(.rounded(12, .semibold)).foregroundStyle(Theme.live).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: game.date) {
            await MatchReminders.refresh([game])
            on = MatchReminders.minutes(game)
        }
    }

    private func label(_ m: Int) -> String { m >= 60 ? L.s("1 hour before") : L.f("%d min before", m) }

    private func chip(_ m: Int) -> some View {
        let isOn = on.contains(m), can = MatchReminders.canSet(game, m)
        return Button {
            Haptics.select()
            Task {
                guard let r = await MatchReminders.toggle(game, m) else { denied = true; return }
                denied = false
                on = MatchReminders.minutes(game)
                if r { ToastCenter.shared.show(m >= 60 ? L.s("Reminder set: 1 hour before") : L.f("Reminder set: %d minutes before", m), symbol: "alarm.fill") }
            }
        } label: {
            HStack(spacing: 4) {
                if isOn { I20Icon("checkmark", size: 10, weight: .heavy) }
                Text(label(m)).font(.rounded(13, .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isOn ? Color.black : DS.pearl)
            .padding(.horizontal, 10).frame(minHeight: 32)
            .background(Capsule().fill(isOn ? DS.amber : Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(isOn ? Color.clear : DS.hairline))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!can && !isOn)
        .opacity(!can && !isOn ? 0.4 : 1)
        .accessibilityLabel(label(m))
        .accessibilityValue(isOn ? L.s("On") : L.s("Off"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Build 41: a local reminder carries its crest like the pushed alerts (attachment files are moved into the system's
/// store when the request is added, so each request gets its own copy). Real crest only; none = text only.
enum ReminderImage {
    static func attachment(_ url: URL) async -> UNNotificationAttachment? {
        guard let img = await ImageCache.shared.image(url, maxPixel: 300) else { return nil }
        let side: CGFloat = 300, inset: CGFloat = 48
        let r = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; return f }())
        let tile = r.image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let box = side - 2 * inset, k = min(box / max(img.size.width, 1), box / max(img.size.height, 1))
            let w = img.size.width * k, h = img.size.height * k
            img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        guard let data = tile.jpegData(compressionQuality: 0.88) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("crest.jpg")
        guard (try? data.write(to: f)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "crest", url: f, options: nil)
    }
}
