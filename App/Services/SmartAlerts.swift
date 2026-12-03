import SwiftUI
import UserNotifications

// MARK: - Build 10 smart alerts (opt-in)
//
// • Lineups: the relay pushes "Lineups are out" about an hour before a followed team's game, once the line-ups
//   are published (the app only sends the switch in the alert sync).
// • Kick-off reminder: scheduled on this phone, 10 minutes before each followed team's game in the next 7 days.
//   Re-planned whenever Home loads fresh games or the switch / followed teams change. System default sound.

@MainActor
enum KickoffReminders {
    private static let prefix = "i20.kickoff."

    /// Replans every pending reminder from the games the app knows (today + upcoming) for followed teams.
    static func replan(store: DataStore) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard store.prefs.kickoffReminder else { return }
        let now = Date()
        var seen = Set<String>()
        let games = (store.myTeamsGames(.today) + store.myTeamsGames(.upcoming))
            .filter { $0.state == .pre && $0.date.timeIntervalSince(now) > 11 * 60 && $0.date.timeIntervalSince(now) < 7 * 86400 }
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.date < $1.date }
            .prefix(40)   // iOS keeps at most 64 pending local notifications per app
        for g in games {
            let c = UNMutableNotificationContent()
            let left = g.leftSide?.shortName ?? "", right = g.rightSide?.shortName ?? ""
            c.title = L.f("%@ – %@ in 10 minutes", left, right)
            if let r = Rivalry.of(g) { c.title = "👑 " + r.name + " · " + c.title }   // build 20: rivalry name first
            c.body = [LeagueCatalog.league(g.leagueKey)?.name(L.language), g.venue].compactMap { $0 }.joined(separator: " · ")
            c.sound = .default
            c.threadIdentifier = g.eventId
            c.userInfo = ["league": g.leagueKey, "event": g.eventId]
            let fire = g.date.addingTimeInterval(-600)
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let req = UNNotificationRequest(identifier: prefix + g.id, content: c,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(req)
        }
    }
}

/// Alerts → "Smart alerts": two opt-in switches.
struct SmartAlertsGroup: View {
    @Environment(DataStore.self) private var store
    var body: some View {
        GroupLabel(text: L.s("Smart alerts"))
        GroupCard {
            toggle("person.3.fill", DS.sky, L.s("Lineups are out"),
                   LegalData.lineupAlertsAvailable ? L.s("About an hour before your teams play") : L.legal("Not available yet"),
                   Binding(get: { LegalData.lineupAlertsAvailable && store.prefs.lineupAlerts }, set: { on in
                       store.prefs.lineupAlerts = on
                       if on { Task { _ = await MatchAlerts.enable(); MatchAlerts.scheduleSync() } } else { MatchAlerts.scheduleSync() }
                   }))
                .disabled(!LegalData.lineupAlertsAvailable).opacity(LegalData.lineupAlertsAvailable ? 1 : 0.55)   // build 46
            RowDivider()
            toggle("clock.fill", DS.amber, L.s("10 minutes before kick-off"), L.s("A reminder for each of your teams' games"),
                   Binding(get: { store.prefs.kickoffReminder }, set: { on in
                       store.prefs.kickoffReminder = on
                       Task {
                           if on { _ = await MatchAlerts.enable() }
                           await KickoffReminders.replan(store: store)
                       }
                   }))
        }
    }

    private func toggle(_ icon: String, _ tint: Color, _ title: String, _ sub: String, _ b: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            IconChip(symbol: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(16, .semibold))
                Text(sub).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: b).labelsHidden()
        }
        .padding(14)
    }
}
