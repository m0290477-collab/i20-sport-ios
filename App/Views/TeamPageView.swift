import SwiftUI

/// Real team page (beyond the reference app): schedule, results, roster, standing,
/// follow, spoiler mode and Live Activity auto-start for this team.
struct TeamPageView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let ref: TeamRef
    @State private var section: TeamSection = .schedule
    @State private var calendarNote: String?

    enum TeamSection: Hashable {
        case schedule, results, roster
        var title: String {
            switch self {
            case .schedule: return L.s("Schedule")
            case .results: return L.s("Results")
            case .roster: return L.s("Roster")
            }
        }
    }

    private var page: TeamPage? { store.teamPage(ref.leagueKey, ref.teamId) }
    private var color: Color { Color(hex: TeamColor.usable(page?.team.colorHex, page?.team.altColorHex)) }
    private var key: String { ref.leagueKey + "#" + ref.teamId }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                PillTabs(items: [TeamSection.schedule, .results, .roster], selection: $section) { $0.title }
                Group {
                    switch section {
                    case .schedule: games(upcoming: true)
                    case .results: games(upcoming: false)
                    case .roster: roster
                    }
                }
                .padding(.horizontal, 12)
                StandingsSection(leagueKey: ref.leagueKey, highlight: [ref.teamId], pushTeams: true)
                    .padding(.horizontal, 12)
            }
            .padding(.bottom, 40)
        }
        .background(LinearGradient(colors: [color.opacity(0.9), Theme.base, Theme.base], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button(L.s("Done")) { dismiss() } }
        }
        .task { await store.loadTeamPage(ref.leagueKey, teamId: ref.teamId) }
        .refreshable { await store.loadTeamPage(ref.leagueKey, teamId: ref.teamId, force: true) }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(spacing: 10) {
            TeamLogo(url: page?.team.logoURL, size: 88, fallbackText: page?.team.abbreviation ?? "")
            Text(page?.team.name ?? " ").font(.title2.weight(.bold))
            if let s = page?.team.standingSummary { Text(s).font(.subheadline).foregroundStyle(.white.opacity(0.75)) }
            if let r = page?.team.record { Text(r).font(.caption).foregroundStyle(.white.opacity(0.6)) }
            HStack(spacing: 10) {
                if let t = page?.team {
                    let following = store.prefs.isFollowing(teamId: t.id, leagueKey: t.leagueKey)
                    Button { store.toggleTeam(t) } label: {
                        Label(following ? L.s("Following") : L.s("Follow"), systemImage: following ? "star.fill" : "star")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(following ? .black : .white)
                            .background(Capsule().fill(following ? Color.white : Color.white.opacity(0.15)))
                    }
                }
                Button { store.toggleSpoiler(teamId: ref.teamId, leagueKey: ref.leagueKey) } label: {
                    let on = store.prefs.spoilerTeams.contains(key)
                    Label(L.s("Spoiler Mode"), systemImage: on ? "eye.slash.fill" : "eye")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Capsule().fill(on ? Theme.gold.opacity(0.35) : Color.white.opacity(0.15)))
                }
                Button {
                    if store.prefs.liveActivityTeams.contains(key) { store.prefs.liveActivityTeams.remove(key) }
                    else { store.prefs.liveActivityTeams.insert(key) }
                } label: {
                    let on = store.prefs.liveActivityTeams.contains(key)
                    Image(systemName: on ? "bell.and.waves.left.and.right.fill" : "bell")
                        .font(.subheadline.weight(.semibold)).frame(width: 36, height: 36)
                        .background(Circle().fill(on ? Color.white.opacity(0.35) : Color.white.opacity(0.15)))
                }
                .accessibilityLabel(L.s("Live Activities"))
                Button {
                    Task {
                        if store.prefs.goalAlertTeams.contains(key) { store.prefs.goalAlertTeams.remove(key) }
                        else if await GoalAlerts.requestPermission() { store.prefs.goalAlertTeams.insert(key) }
                    }
                } label: {
                    let on = store.prefs.goalAlertTeams.contains(key)
                    Image(systemName: on ? "soccerball.inverse" : "soccerball")
                        .font(.subheadline.weight(.semibold)).frame(width: 36, height: 36)
                        .background(Circle().fill(on ? Color.white.opacity(0.35) : Color.white.opacity(0.15)))
                }
                .accessibilityLabel(L.s("Goal alerts"))
                Button {
                    Task {
                        let n = await FixtureCalendar.add(page?.schedule ?? [], teamName: page?.team.name ?? "")
                        calendarNote = L.f("Added %d games to Calendar", n)
                    }
                } label: {
                    Image(systemName: "calendar.badge.plus").font(.subheadline.weight(.semibold)).frame(width: 36, height: 36)
                        .background(Circle().fill(Color.white.opacity(0.15)))
                }
                .accessibilityLabel(L.s("Add fixtures to Calendar"))
            }
            .buttonStyle(.plain)
            if let n = calendarNote { Text(n).font(.caption).foregroundStyle(Theme.secondary) }
        }
        .padding(.top, 10)
    }

    @ViewBuilder
    private func games(upcoming: Bool) -> some View {
        let all = page?.schedule ?? []
        let list = upcoming ? all.filter { $0.state != .post } : Array(all.filter { $0.state == .post }.reversed())
        VStack(spacing: 0) {
            if page == nil { ProgressView().padding(30) }
            else if list.isEmpty { Text(L.s("No Upcoming Events")).foregroundStyle(Theme.secondary).padding(24) }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, g in
                if i > 0 { Divider().overlay(Theme.hairline) }
                NavigationLink(value: g) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(GameText.shortDate(g.date)).font(.caption2.weight(.semibold)).foregroundStyle(Theme.tertiary).padding(.top, 8)
                        GameRow(game: g)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private var roster: some View {
        VStack(spacing: 0) {
            ForEach(page?.roster ?? []) { p in
                NavigationLink(value: PlayerRef(leagueKey: ref.leagueKey, athleteId: p.id, name: p.name)) {
                HStack(spacing: 12) {
                    if ref.leagueKey.hasPrefix("soccer") {
                        PlayerFaceAsync(name: p.name, number: p.jersey ?? "", color: color, size: 36, espn: p.headshotURL)
                    } else {
                        PlayerDot(urls: [p.headshotURL].compactMap { $0 }, number: p.jersey ?? "", color: color, size: 36)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.subheadline.weight(.semibold))
                        Text([p.position, p.nationality].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.tertiary)
                    }
                    Spacer()
                    if let j = p.jersey { Text("#\(j)").font(.subheadline.weight(.bold)).foregroundStyle(Theme.secondary) }
                    if let a = p.age { Text(L.f("age %d", a)).font(.caption).foregroundStyle(Theme.tertiary) }
                }
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 8)
                Divider().overlay(Theme.hairline)
            }
        }
        .card()
    }
}
