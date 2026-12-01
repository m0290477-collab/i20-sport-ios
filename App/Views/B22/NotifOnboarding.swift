import SwiftUI
import UserNotifications

// MARK: - Build 22 onboarding step "Notifications" (owner, LiveScore / ESPN reference)
//
// After leagues and teams: Match Alerts / News / Videos, one row per followed team and league (crest + switch),
// defaults as in Settings (teams: all on; leagues: Match Alerts + Videos on; Build 27: News on for the leagues picked here). Next asks iOS for permission
// (alert, badge, sound) — the only place onboarding asks, never at launch. Denied: each row shows "Turn on in
// Settings" (the app's page in the phone's Settings), and Next moves on. Skip keeps the defaults without asking.

struct NotifPickStep: View {
    @Environment(DataStore.self) private var store
    var onBack: (() -> Void)?
    let onNext: () -> Void
    var onSkip: (() -> Void)? = nil
    @State private var query = ""
    @State private var denied = false
    @State private var asking = false

    private enum Kind { case match, news, videos }

    var body: some View {
        let p = store.prefs
        let leagues = p.followedLeagues.compactMap(LeagueCatalog.league)
        OnboardStepChrome(step: 3, title: L.s("Notifications"), subtitle: L.s("Choose what you want for your favourites"),
                          count: 0, nextTitle: L.s("Next"), query: $query, prompt: "",
                          onBack: onBack, onSkip: onSkip, onNext: next,
                          showsSearch: false, footer: L.s("You can change this later in Settings")) {
            if denied {
                Button { openSettings() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "bell.slash.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.live)
                        Text(L.s("Notifications are off for i24 Sports in the phone's Settings.")).font(.rounded(14, .semibold))
                            .foregroundStyle(.white).multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Text(L.s("Turn on in Settings")).font(.rounded(13.5, .bold)).foregroundStyle(Theme.brand)
                    }
                    .padding(12.5)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            if p.followedTeams.isEmpty && leagues.isEmpty {
                Text(L.s("Follow a team, league or player to choose its alerts."))
                    .font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.vertical, 30)
            }
            ForEach([Kind.match, .news, .videos], id: \.self) { k in
                OnboardSection(title: title(k))
                VStack(spacing: 0) {
                    ForEach(Array(p.followedTeams.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { RowDivider() }
                        row(name: t.displayName, id: t.leagueKey + "#" + t.teamId, kind: k) {
                            TeamLogo(url: t.logoURL, size: 30, fallbackText: t.abbreviation)
                        }
                    }
                    ForEach(Array(leagues.enumerated()), id: \.element.key) { i, l in
                        if i > 0 || !p.followedTeams.isEmpty { RowDivider() }
                        row(name: l.name(L.language), id: l.key, kind: k) {
                            LeagueLogo(league: l, size: 24).frame(width: 30, height: 30)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.05)))
            }
        }
        .task {
            // Build 27 (owner IMG_9073): the leagues picked a step ago start ON for News like teams do (Match Alerts
            // and Videos already default on); a choice the user already made for a league is kept.
            for k in store.prefs.followedLeagues where store.prefs.mediaAlerts["\(MediaAlertType.news.rawValue)|\(k)"] == nil {
                store.prefs.setMedia(.news, id: k, true)
            }
            let s = await UNUserNotificationCenter.current().notificationSettings()
            denied = s.authorizationStatus == .denied
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "notifdenied") { denied = true }   // QA shot of the denied state
            #endif
        }
    }

    private func title(_ k: Kind) -> String {
        switch k { case .match: L.s("Match Alerts"); case .news: L.s("News"); case .videos: L.s("Videos") }
    }

    private func isOn(_ k: Kind, _ id: String) -> Bool {
        let p = store.prefs
        switch k {
        case .match: return id.contains("#") ? !p.mutedTeams.contains(id) : !p.mutedLeagues.contains(id)
        case .news: return p.mediaOn(.news, id: id)
        case .videos: return p.mediaOn(.videos, id: id)
        }
    }

    private func set(_ k: Kind, _ id: String, _ on: Bool) {
        switch k {
        case .match:
            if id.contains("#") { if on { store.prefs.mutedTeams.remove(id) } else { store.prefs.mutedTeams.insert(id) } }
            else { if on { store.prefs.mutedLeagues.remove(id) } else { store.prefs.mutedLeagues.insert(id) } }
        case .news: store.prefs.setMedia(.news, id: id, on)
        case .videos: store.prefs.setMedia(.videos, id: id, on)
        }
    }

    private func row<Logo: View>(name: String, id: String, kind: Kind, @ViewBuilder logo: () -> Logo) -> some View {
        HStack(spacing: 10.5) {
            logo()
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.rounded(16, .semibold)).lineLimit(2)
                if denied {
                    Button { openSettings() } label: {
                        Text(L.s("Turn on in Settings")).font(.rounded(12.5, .semibold)).foregroundStyle(Theme.brand)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 6)
            Toggle("", isOn: Binding(get: { isOn(kind, id) }, set: { set(kind, id, $0) }))
                .labelsHidden()
                .accessibilityLabel("\(name), \(title(kind))")
        }
        .padding(.horizontal, 12.5).padding(.vertical, 10)
    }

    /// Next: the permission prompt, only here and only when something is on. Granted → alerts on and registered.
    private func next() {
        guard !asking else { return }
        let p = store.prefs
        let ids = p.followedTeams.map { $0.leagueKey + "#" + $0.teamId } + p.followedLeagues
        let anyOn = ids.contains { id in [Kind.match, .news, .videos].contains { isOn($0, id) } }
        guard anyOn else { onNext(); return }
        asking = true
        Task { @MainActor in
            let s = await UNUserNotificationCenter.current().notificationSettings()
            var ok = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional || s.authorizationStatus == .ephemeral
            if s.authorizationStatus == .notDetermined { ok = await MatchAlerts.enable() }
            else if ok { UIApplication.shared.registerForRemoteNotifications() }
            asking = false
            store.prefs.matchAlerts = ok
            MatchAlerts.scheduleSync()
            if !ok && !denied { denied = true; return }   // show "Turn on in Settings" once; the next Next moves on
            onNext()
        }
    }

    private func openSettings() {
        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
    }
}
