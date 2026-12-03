import ActivityKit
import SwiftUI

/// Build 8 — Match Day: about an hour before a followed team's game the relay starts its Live Activity with a
/// push-to-start (the token is registered by `LiveActivityManager.observePushToStart`). Opt-in, off by default.
/// The app only has to (1) tell the relay the user opted in (MatchAlerts.sync sends `matchDay`), (2) keep the
/// teams' crests in the App Group so the activity can draw them, and (3) pick up activities the system started
/// so their update tokens reach the relay.
@MainActor
enum MatchDay {
    private static var watching = false

    static func onLaunch(store: DataStore) {
        observeStarted()
        Task { await cacheCrests(store: store) }
    }

    /// Activities started by a push appear here; their update token goes to the relay like any other activity.
    static func observeStarted() {
        guard !watching else { return }
        watching = true
        Task {
            for await activity in Activity<GameActivityAttributes>.activityUpdates {
                LiveActivityManager.shared.reattachRunning()
                _ = activity
            }
        }
    }

    /// Crests of followed teams' games in the next two days, as the small files Live Activities read.
    static func cacheCrests(store: DataStore) async {
        guard store.prefs.matchDay, !store.prefs.followedTeams.isEmpty else { return }
        let ids = Set(store.prefs.followedTeams.map(\.id))
        var urls = Set<URL>()
        for k in store.myTeamLeagues {
            for g in store.games(k, .today) + store.games(k, .upcoming) where g.state == .pre && g.date < Date().addingTimeInterval(48 * 3600) {
                guard g.competitors.contains(where: { ids.contains(g.leagueKey + "#" + $0.id) }) else { continue }
                for c in g.competitors { if let u = c.logoURL { urls.insert(u) } }
            }
        }
        for t in store.prefs.followedTeams { if let u = t.logoURL { urls.insert(u) } }
        for u in urls { await LogoStore.ensure(u) }
    }
}

/// Settings → Notifications: Match Day + followed-player alerts.
struct MatchDayPlayersGroup: View {
    @Environment(DataStore.self) private var store

    var body: some View {
        GroupLabel(text: L.s("Match Day & players"))
        GroupCard {
            EmptyView().featureIntro(.matchDay)
            HStack(spacing: 12) {
                IconChip(symbol: "sportscourt.fill", tint: Theme.brand)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.s("Match Day")).font(.rounded(16, .semibold))
                    Text(L.s("The Live pin starts by itself about an hour before your team plays"))
                        .font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { store.prefs.matchDay }, set: { on in
                    store.prefs.matchDay = on
                    if on {
                        LiveActivityManager.userStartedOnce = true
                        LiveActivityManager.shared.observePushToStart()
                        // The relay finds this phone by its push registration, so Match Day needs it (one system prompt).
                        Task { _ = await MatchAlerts.enable(); await MatchDay.cacheCrests(store: store); MatchAlerts.scheduleSync() }
                        ToastCenter.shared.show(L.s("Match Day on"), symbol: "sportscourt.fill")
                    }
                    MatchAlerts.scheduleSync()
                })).labelsHidden()
            }
            .padding(14)
            ForEach(PlayerAlertKind.all) { item in
                let k = item.id
                let icon = item.icon
                let title = L.s(item.title)
                RowDivider()
                let usable = LegalData.playerAlertAvailable(k)   // build 46: cards / ratings have no legal source
                HStack(spacing: 12) {
                    IconChip(symbol: icon, tint: Theme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.rounded(16, .semibold))
                        Text(!usable ? L.legal("Not available yet") : store.prefs.followedPlayers.isEmpty ? L.s("Follow players in Customize") : L.f("%d players", store.prefs.followedPlayers.count))
                            .font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { usable && store.prefs.playerAlertKinds.contains(k) }, set: { on in
                        if on { store.prefs.playerAlertKinds.insert(k) } else { store.prefs.playerAlertKinds.remove(k) }
                        MatchAlerts.scheduleSync()
                    })).labelsHidden().disabled(!usable)
                }
                .opacity(usable ? 1 : 0.55)
                .padding(14)
            }
        }
    }
}

struct PlayerAlertKind: Identifiable {
    let id: String; let icon: String; let title: String
    static let all = [PlayerAlertKind(id: "goal", icon: "soccerball", title: "Player goals"),
                      PlayerAlertKind(id: "card", icon: "rectangle.portrait.fill", title: "Player red cards"),
                      PlayerAlertKind(id: "rating", icon: "star.leadinghalf.filled", title: "Player rating at full time")]
}
