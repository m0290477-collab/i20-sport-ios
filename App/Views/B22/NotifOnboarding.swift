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

    /// Build 30 (owner): what the alerts are about, picked once here and wired to the same settings as
    /// Settings → Alerts (alert kinds sent to our server; line-ups = the "Lineups are out" smart alert). Every push uses
    /// the phone's standard notification sound — no custom sounds.
    enum AlertType: String, CaseIterable, Identifiable {
        case goals, lineups, kickoff, fulltime, red
        var id: String { rawValue }
        /// The alert kinds this switch covers (all sports where the same moment exists). Line-ups is a separate flag.
        var kinds: [String] {
            switch self {
            case .goals: return ["soccer.goal", "hockey.goal"]
            case .lineups: return []
            case .kickoff: return ["soccer.kickoff", "basketball.start", "racing.start", "mma.start", "boxing.start"]
            case .fulltime: return ["soccer.fulltime", "basketball.final", "football.final", "hockey.final", "baseball.final",
                                    "tennis.match", "racing.finish", "mma.result", "boxing.result"]
            case .red: return ["soccer.red"]
            }
        }
        var title: String {
            switch self {
            case .goals: L.s("Goals"); case .lineups: L.s("Line-ups"); case .kickoff: L.s("Kick-off")
            case .fulltime: L.s("Full time"); case .red: L.s("Red cards")
            }
        }
        var subtitle: String {
            switch self {
            case .goals: L.s("Scorer, minute and score")
            case .lineups: L.s("About an hour before your teams play")
            case .kickoff: L.s("When the match starts")
            case .fulltime: L.s("The final score")
            case .red: L.s("Player and minute")
            }
        }
        var symbol: String {
            switch self {
            case .goals: "soccerball"; case .lineups: "person.3.fill"; case .kickoff: "flag.fill"
            case .fulltime: "flag.checkered"; case .red: "rectangle.portrait.fill"
            }
        }
        var tint: Color {
            switch self {
            case .goals: Theme.brand; case .lineups: DS.sky; case .kickoff: Color.white.opacity(0.75)
            case .fulltime: Color.white.opacity(0.75); case .red: Theme.live
            }
        }
    }

    private func typeOn(_ t: AlertType) -> Bool {
        if t == .lineups { return store.prefs.lineupAlerts }
        return t.kinds.contains { store.prefs.alertKinds.contains($0) }
    }
    private func setType(_ t: AlertType, _ on: Bool) {
        Haptics.select()
        if t == .lineups { store.prefs.lineupAlerts = on; return }
        var k = store.prefs.alertKinds
        for x in t.kinds { if on { k.insert(x) } else { k.remove(x) } }
        store.prefs.alertKinds = k
    }

    @ViewBuilder private var typeSection: some View {
        OnboardSection(title: L.s("Alerts you get"))
        VStack(spacing: 0) {
            ForEach(Array(AlertType.allCases.enumerated()), id: \.element) { i, t in
                if i > 0 { RowDivider() }
                HStack(spacing: 10.5) {
                    I20Icon(t.symbol, size: 14, weight: .bold).foregroundStyle(t.tint)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8.5, style: .continuous).fill(t.tint.opacity(0.16)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(t.title).font(.rounded(16, .semibold)).lineLimit(1)
                        Text(t.subtitle).font(.rounded(12.5, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    Toggle("", isOn: Binding(get: { typeOn(t) }, set: { setType(t, $0) }))
                        .labelsHidden()
                        .accessibilityLabel(t.title)
                }
                .padding(.horizontal, 12.5).padding(.vertical, 10)
            }
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.05)))
        Text(L.s("Alerts use your phone's standard notification sound."))
            .font(.rounded(12.5, .medium)).foregroundStyle(Theme.tertiary)
            .padding(.top, 6).padding(.horizontal, 4)
    }

    var body: some View {
        let p = store.prefs
        let leagues = p.followedLeagues.compactMap(LeagueCatalog.league)
        OnboardStepChrome(step: 4, title: L.s("Notifications"), subtitle: L.s("Choose what you want for your favourites"),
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
            typeSection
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
        // Build 30: match alerts count only when at least one alert type is on; news / videos count on their own.
        let anyType = AlertType.allCases.contains { typeOn($0) }
        let anyMatch = anyType && ids.contains { isOn(.match, $0) }
        let anyMedia = ids.contains { id in isOn(.news, id) || isOn(.videos, id) }
        let anyOn = anyMatch || anyMedia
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
