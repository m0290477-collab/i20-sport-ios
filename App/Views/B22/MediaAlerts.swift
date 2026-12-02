import SwiftUI

// MARK: - Build 22: news + video push alerts (owner 15:42)
//
// Settings → Notifications → "News & videos": two master switches (News, Videos) and one screen with every followed
// team, league and player, each with three switches: Scores (goals / results — the match alerts), News, Videos.
// Defaults: teams and players News + Videos on; leagues News off, Videos on. Quiet hours (General) apply to these
// too. The relay matches every new headline / official upload against the follows (team aliases, both clubs of a
// game highlight) and sends at most one news alert per team per hour ("+N more"), never for items older than
// 30 minutes, with the phone's default sound. A news alert opens the publisher's page; a video alert the player.

@MainActor
enum MediaAlerts {
    /// What the relay's /register/device gets under `media`.
    static func body(_ p: UserPrefs) -> [String: Any] {
        var items: [String: [String: Bool]] = [:]
        func add(_ id: String) { items[id] = ["n": p.mediaOn(.news, id: id), "v": p.mediaOn(.videos, id: id)] }
        for t in p.followedTeams { add(t.leagueKey + "#" + t.teamId) }
        for k in p.followedLeagues { add(k) }
        for pl in p.followedPlayers { add("p:" + pl.playerId) }
        return ["news": p.newsAlerts, "videos": p.videoAlerts, "goalVideos": p.goalVideoAlerts, "items": items]
    }
}

/// The group on the Notifications screen.
struct MediaAlertsGroup: View {
    @Environment(DataStore.self) private var store
    @Binding var showTargets: Bool
    var body: some View {
        GroupLabel(text: L.s("News & videos"))
        GroupCard {
            toggleRow(symbol: "newspaper.fill", tint: DS.mint, title: L.s("News"), sub: L.s("Headlines about your teams and players"),
                      isOn: Binding(get: { store.prefs.newsAlerts }, set: { store.prefs.newsAlerts = $0; MatchAlerts.scheduleSync() }))
            RowDivider()
            toggleRow(symbol: "play.rectangle.fill", tint: Color(red: 1.0, green: 0.42, blue: 0.38), title: L.s("Videos"), sub: L.s("Highlights and official videos"),
                      isOn: Binding(get: { store.prefs.videoAlerts }, set: { store.prefs.videoAlerts = $0; MatchAlerts.scheduleSync() }))
            RowDivider()
            // Build 41 (owner): goal clips + the full highlight of your teams' games, with the clip's picture.
            toggleRow(symbol: "soccerball", tint: DS.mint, title: L.s("Goal videos"), sub: L.s("A clip of each goal and the full highlights of your teams' games"),
                      isOn: Binding(get: { store.prefs.goalVideoAlerts }, set: { store.prefs.goalVideoAlerts = $0; MatchAlerts.scheduleSync() }))
            RowDivider()
            Button { showTargets = true } label: {
                HStack(spacing: 10.5) {
                    IconChip(symbol: "slider.horizontal.3", tint: Color(red: 0.55, green: 0.75, blue: 1.0))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.s("Teams, leagues and players")).font(.rounded(16, .semibold))
                        Text(L.s("Scores, News and Videos for each one")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    I20Icon("chevron.forward", size: 12.0, weight: .bold).foregroundStyle(Theme.tertiary)
                }
                .padding(12.5).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func toggleRow(symbol: String, tint: Color, title: String, sub: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10.5) {
            IconChip(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(16, .semibold))
                Text(sub).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: isOn).labelsHidden()
        }
        .padding(12.5)
    }
}

/// Every followed team, league and player with its Scores · News · Videos switches.
struct MediaTargetsView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = store.prefs
        ScrollView {
            VStack(spacing: 10.5) {
                if !p.newsAlerts || !p.videoAlerts || !p.matchAlerts {
                    Text(note(p)).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 14.5).frame(maxWidth: .infinity, alignment: .leading)
                }
                if !p.followedTeams.isEmpty {
                    GroupLabel(text: L.s("Teams"))
                    GroupCard {
                        ForEach(Array(p.followedTeams.enumerated()), id: \.element.id) { i, t in
                            if i > 0 { RowDivider() }
                            let id = t.leagueKey + "#" + t.teamId
                            row(name: t.displayName, sub: LeagueCatalog.league(t.leagueKey)?.name(L.language),
                                scores: !p.mutedTeams.contains(id), id: id) {
                                TeamLogo(url: t.logoURL, size: 32.5, fallbackText: t.abbreviation)
                            } setScores: { on in if on { store.prefs.mutedTeams.remove(id) } else { store.prefs.mutedTeams.insert(id) } }
                        }
                    }
                }
                let leagues = p.followedLeagues.compactMap(LeagueCatalog.league)
                if !leagues.isEmpty {
                    GroupLabel(text: L.s("Leagues"))
                    GroupCard {
                        ForEach(Array(leagues.enumerated()), id: \.element.key) { i, l in
                            if i > 0 { RowDivider() }
                            row(name: l.name(L.language), sub: nil, scores: !p.mutedLeagues.contains(l.key), id: l.key) {
                                LeagueLogo(league: l, size: 26).frame(width: 32.5, height: 32.5)
                            } setScores: { on in if on { store.prefs.mutedLeagues.remove(l.key) } else { store.prefs.mutedLeagues.insert(l.key) } }
                        }
                    }
                }
                if !p.followedPlayers.isEmpty {
                    GroupLabel(text: L.s("Players"))
                    GroupCard {
                        ForEach(Array(p.followedPlayers.enumerated()), id: \.element.id) { i, pl in
                            if i > 0 { RowDivider() }
                            row(name: pl.name, sub: pl.team, scores: !p.mutedPlayers.contains(pl.playerId), id: "p:" + pl.playerId) {
                                CachedImage(urls: pl.photoURL.map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 32.5)) {
                                    Circle().fill(Color.white.opacity(0.08))
                                }
                                .frame(width: 32.5, height: 32.5).clipShape(Circle())
                            } setScores: { on in if on { store.prefs.mutedPlayers.remove(pl.playerId) } else { store.prefs.mutedPlayers.insert(pl.playerId) } }
                        }
                    }
                }
                if p.followedTeams.isEmpty && p.followedLeagues.isEmpty && p.followedPlayers.isEmpty {
                    Text(L.s("Follow a team, league or player to choose its alerts."))
                        .font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).padding(.top, 30)
                }
                Text(L.s("At most one news alert per team each hour; older stories never alert. Quiet hours apply."))
                    .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 14.5).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12.5).padding(.bottom, 36)
        }
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: L.s("News & videos"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }))
                .background(Theme.base)
        }
        .tint(Theme.brand)
    }

    private func note(_ p: UserPrefs) -> String {
        if !p.matchAlerts { return L.s("Notifications are off. Turn on Allow i24 notifications first.") }
        if !p.newsAlerts && !p.videoAlerts { return L.s("News and Videos are off for everything.") }
        return !p.newsAlerts ? L.s("News is off for everything.") : L.s("Videos are off for everything.")
    }

    private func row<Logo: View>(name: String, sub: String?, scores: Bool, id: String, @ViewBuilder logo: () -> Logo,
                                 setScores: @escaping (Bool) -> Void) -> some View {
        let p = store.prefs
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10.5) {
                logo()
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.rounded(16, .semibold)).lineLimit(2)
                    if let sub, !sub.isEmpty { Text(sub).font(.rounded(12.5, .medium)).foregroundStyle(Theme.secondary).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 7) {
                chip(L.s("Scores"), symbol: "sportscourt.fill", on: scores, enabled: p.matchAlerts) { setScores(!scores); MatchAlerts.scheduleSync() }
                chip(L.s("News"), symbol: "newspaper.fill", on: p.mediaOn(.news, id: id), enabled: p.newsAlerts) {
                    store.prefs.setMedia(.news, id: id, !store.prefs.mediaOn(.news, id: id)); MatchAlerts.scheduleSync()
                }
                chip(L.s("Videos"), symbol: "play.rectangle.fill", on: p.mediaOn(.videos, id: id), enabled: p.videoAlerts) {
                    store.prefs.setMedia(.videos, id: id, !store.prefs.mediaOn(.videos, id: id)); MatchAlerts.scheduleSync()
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 43)
        }
        .padding(12.5)
    }

    /// A switch as a small capsule: filled when on. Dimmed when its master switch is off.
    private func chip(_ title: String, symbol: String, on: Bool, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark" : symbol).font(.system(size: 11.5, weight: .bold))
                Text(title).font(.rounded(13.5, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? Color.black : Theme.secondary)
            .padding(.horizontal, 11).frame(height: 32)
            .background(Capsule().fill(on ? Theme.brand : Color.white.opacity(0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityLabel(title)
        .accessibilityValue(on ? L.s("On") : L.s("Off"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// A video alert's tap: the official upload in the in-app player (bottom drawer).
struct PushVideoSheet: View {
    let videoId: String
    let title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            YouTubeEmbed(videoId: videoId)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
            if !title.isEmpty {
                Text(title).font(.rounded(16, .semibold)).foregroundStyle(DS.pearl).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }
}
