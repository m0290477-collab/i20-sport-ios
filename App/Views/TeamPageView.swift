import SwiftUI

/// Real team page (beyond the reference app): schedule, results, roster, standing,
/// follow, spoiler mode and Live Activity auto-start for this team.
struct TeamPageView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let ref: TeamRef
    @State private var section: TeamSection

    init(ref: TeamRef) {
        self.ref = ref
        _section = State(initialValue: Self.sections(ref.leagueKey).first ?? .schedule)
    }
    @State private var calendarNote: String?

    enum TeamSection: Hashable {
        case overview, stats, transfers, schedule, results, roster
        var title: String {
            switch self {
            case .overview: return L.s("Overview")
            case .stats: return L.s("Stats")
            case .transfers: return L.s("Transfers")
            case .schedule: return L.s("Schedule")
            case .results: return L.s("Results")
            case .roster: return L.s("Roster")
            }
        }
    }

    private var page: TeamPage? { store.teamPage(ref.leagueKey, ref.teamId) }

    /// "LaLiga · 3rd · 33 pts · 11-0-2" built from our own league name and the table.
    private var summaryLine: String {
        var parts: [String] = []
        if let n = LeagueCatalog.league(ref.leagueKey)?.name(L.language) { parts.append(n) }
        let tables = store.standings[ref.leagueKey] ?? []
        for t in tables {
            if let row = t.rows.first(where: { $0.teamId == ref.teamId }) {
                let f = NumberFormatter(); f.numberStyle = .ordinal; f.locale = L.language.locale
                parts.append(f.string(from: NSNumber(value: row.rank)) ?? "\(row.rank)")
                if let i = t.columns.firstIndex(of: "PTS"), let v = row.values[safe: i] { parts.append(L.f("%@ pts", v)) }
                break
            }
        }
        if let r = page?.team.record, !r.isEmpty { parts.append(r) }
        return parts.joined(separator: " · ")
    }
    /// Build 14 (owner: pages open on skeletons): the team as the scoreboard already knows it (name, crest, colours),
    /// so the header is real in the first frame while the full page loads from disk / network.
    private var seed: Competitor? {
        for d in DayTab.allCases {
            for g in store.games(ref.leagueKey, d) { if let c = g.competitors.first(where: { $0.id == ref.teamId }) { return c } }
        }
        for g in store.myTeamsGames(.today) + store.myTeamsGames(.upcoming) where g.leagueKey == ref.leagueKey {
            if let c = g.competitors.first(where: { $0.id == ref.teamId }) { return c }
        }
        return nil
    }
    private var color: Color {
        if let t = page?.team { return Color(hex: TeamColor.usable(t.colorHex, t.altColorHex)) }
        let c = seed
        return Color(hex: TeamColor.usable(c?.colorHex, c?.altColorHex))
    }
    private var key: String { ref.leagueKey + "#" + ref.teamId }
    /// Build 15: football clubs get Overview + Transfers, US teams (NFL / NBA / NHL / MLB) a Stats hub first.
    private var sections: [TeamSection] { Self.sections(ref.leagueKey) }
    static func sections(_ leagueKey: String) -> [TeamSection] {
        // Build 18 (owner): every club page has its own transfers (new signings from the relay, all sports).
        if CentreStore.supports(leagueKey) { return [.overview, .transfers, .schedule, .results, .roster] }
        if TeamHub.supports(leagueKey) { return [.stats, .transfers, .schedule, .results, .roster] }
        return [.schedule, .results, .roster, .transfers]
    }

    #if DEBUG
    @State private var debugScroll = ScrollPosition(edge: .top)
    #endif

    var body: some View { PerfHooks.body("team") { bodyCore } }

    @ViewBuilder private var bodyCore: some View {
        ScrollView {
            VStack(spacing: 11) {
                header
                PillTabs(items: sections, selection: $section) { $0.title }
                Group {
                    switch section {
                    case .overview:
                        if let n = page?.team.name ?? seed?.name {
                            VStack(spacing: 11) {
                                // Build 19: the club's latest official videos, its overview, then headlines.
                                TeamVideosCard(leagueKey: ref.leagueKey, teamName: n)
                                TeamOverviewCards(leagueKey: ref.leagueKey, teamName: n, color: color)
                                NewsCard(leagueKey: ref.leagueKey, names: [n])
                            }
                        } else { Color.clear.frame(height: 176) }
                    case .stats:
                        VStack(spacing: 11) {
                            if let n = page?.team.name ?? seed?.name { TeamVideosCard(leagueKey: ref.leagueKey, teamName: n) }
                            TeamHubSection(leagueKey: ref.leagueKey, teamId: ref.teamId, color: color)
                            if let n = page?.team.name ?? seed?.name { NewsCard(leagueKey: ref.leagueKey, names: [n]) }
                        }
                    case .transfers:
                        if let n = page?.team.name ?? seed?.name {
                            VStack(spacing: 11) {
                                TeamSigningsCard(leagueKey: ref.leagueKey, teamId: ref.teamId, teamName: n, color: color)
                                if CentreStore.supports(ref.leagueKey) { TeamTransfersSection(leagueKey: ref.leagueKey, teamName: n, color: color) }
                            }
                        } else { SkeletonCard(lines: 4) }
                    case .schedule: games(upcoming: true)
                    case .results:
                        VStack(spacing: 11) {
                            // Build 14 (owner item 5): the month in one shareable card.
                            if page != nil, ref.leagueKey.hasPrefix("soccer/") || ["basketball/nba", "basketball/wnba", "hockey/nhl", "football/nfl"].contains(ref.leagueKey) {
                                MonthRecapCard(leagueKey: ref.leagueKey, teamId: ref.teamId, color: color)
                            }
                            if let p = page { SeasonPositionCard(leagueKey: ref.leagueKey, teamId: ref.teamId, schedule: p.schedule, color: color) }
                            games(upcoming: false)
                        }
                    case .roster: roster
                    }
                }
                .padding(.horizontal, 9.5)
                StandingsSection(leagueKey: ref.leagueKey, highlight: [ref.teamId], pushTeams: true)
                    .padding(.horizontal, 9.5)
            }
            .padding(.bottom, 32)
        }
        #if DEBUG
        .scrollPosition($debugScroll)
        .task {
            let y = UserDefaults.standard.integer(forKey: "teamscrolly")
            guard y > 0 else { return }
            try? await Task.sleep(for: .seconds(8))
            debugScroll.scrollTo(y: CGFloat(y))
        }
        #endif
        .background(ScreenBackground(tint: color))
        .pageChrome()
        .onAppear { PerfNav.appeared("team"); if page != nil || seed != nil { PerfNav.content("team") } }
        .onChange(of: page?.team.id) { _, v in if v != nil { PerfNav.content("team") } }
        #if DEBUG
        .onAppear { if page != nil || seed != nil { PerfProbe.endAfterFrame("team_first_ms") } }
        .onChange(of: page?.team.id) { _, v in if v != nil { PerfProbe.endAfterFrame("team_first_ms") } }
        #endif
        .task {
            // Build 15: US teams open on their Stats hub; leagues without either open on the schedule.
            if !sections.contains(section) { section = sections.first ?? .schedule }
            #if DEBUG
            switch UserDefaults.standard.string(forKey: "teamtab") {
            case "results": section = .results
            case "stats" where sections.contains(.stats): section = .stats
            case "transfers" where sections.contains(.transfers): section = .transfers
            case "roster": section = .roster
            default: break
            }
            #endif
            async let sb: Void = store.loadViews(leagues: [ref.leagueKey], day: .today)
            async let st: Void = store.loadStandings(ref.leagueKey)
            await store.loadTeamPage(ref.leagueKey, teamId: ref.teamId)
            await sb
            await st
        }
        .ballRefreshable { await store.loadTeamPage(ref.leagueKey, teamId: ref.teamId, force: true) }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        VStack(spacing: 8) {
            TeamLogo(url: page?.team.logoURL ?? seed?.logoURL, size: 67, fallbackText: page?.team.abbreviation ?? seed?.abbreviation ?? "")
                .padding(.top, 32)
            Text(page?.team.displayName ?? seed?.displayName ?? " ").font(.rounded(28, .bold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Text(summaryLine).font(.rounded(15, .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
            // Build 14 (owner item 3): the team's runs ("Unbeaten in 7", "Won 3 in a row").
            if let p = page {
                let facts = StreakFacts.facts(teamId: ref.teamId, schedule: p.schedule.map { store.freshest($0) }, sport: p.schedule.first?.sport ?? .soccer, max: 3)
                if !facts.isEmpty { StreakChips(facts: facts).padding(.horizontal, 16).fixedSize(horizontal: false, vertical: true) }
            }
            HStack(spacing: 8) {
                if let t = page?.team {
                    let following = store.prefs.isFollowing(teamId: t.id, leagueKey: t.leagueKey)
                    Button { store.toggleTeam(t) } label: {
                        Label(following ? L.s("Following") : L.s("Follow"), systemImage: following ? "star.fill" : "star")
                            .font(.rounded(17, .bold))
                            .padding(.horizontal, 14.5).padding(.vertical, 8)
                            .foregroundStyle(following ? .black : .white)
                            .background(Capsule().fill(following ? Color.white : Color.white.opacity(0.15)))
                    }
                }
                Button { store.toggleSpoiler(teamId: ref.teamId, leagueKey: ref.leagueKey) } label: {
                    let on = store.prefs.spoilerTeams.contains(key)
                    Image(systemName: on ? "eye.slash.fill" : "eye")
                        .font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32)
                        .foregroundStyle(on ? Color.black : Color.white)
                        .background(Circle().fill(on ? Color.white : Color.white.opacity(0.15)))
                }
                .accessibilityLabel(L.s("Spoiler Mode"))
                Button {
                    if store.prefs.liveActivityTeams.contains(key) { store.prefs.liveActivityTeams.remove(key) }
                    else { store.prefs.liveActivityTeams.insert(key) }
                } label: {
                    let on = store.prefs.liveActivityTeams.contains(key)
                    Image(systemName: "rectangle.inset.filled")
                        .font(.system(size: 13, weight: .bold)).frame(width: 32, height: 32)
                        .foregroundStyle(on ? Color.black : Color.white)
                        .background(Circle().fill(on ? Color.white : Color.white.opacity(0.15)))
                }
                .accessibilityLabel(L.s("Lock Screen score"))
                if let t = page?.team, AlertSubs.supports(t.leagueKey) {
                    NotifyBellButton(target: .team(t), size: 32)
                }
                Button {
                    Task {
                        let n = await FixtureCalendar.add(page?.schedule ?? [], teamName: page?.team.name ?? "")
                        calendarNote = L.f("Added %d games to Calendar", n)
                    }
                } label: {
                    I20Icon("calendar.badge.plus", size: 13, weight: .bold).frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.15)))
                }
                .accessibilityLabel(L.s("Add fixtures to Calendar"))
            }
            .buttonStyle(.plain)
            if let n = calendarNote { Text(n).font(.rounded(12, .regular)).foregroundStyle(Theme.secondary) }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private func games(upcoming: Bool) -> some View {
        let all = (page?.schedule ?? []).map { store.freshest($0) }
        let list = upcoming ? all.filter { $0.state != .post } : Array(all.filter { $0.state == .post }.reversed())
        VStack(spacing: 0) {
            if page == nil { ForEach(0..<3, id: \.self) { _ in SkeletonGameRow() } }
            else if list.isEmpty {
                Text(upcoming ? L.s("No Upcoming Events") : L.s("No results yet")).font(.rounded(16, .semibold))
                    .foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.vertical, 22.5)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, g in
                if i > 0 { Divider().overlay(Theme.hairline) }
                // Build 11: the same game card as everywhere (no pushed game page).
                Button { Haptics.select(); router.push(g) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(GameText.shortDate(g.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).padding(.top, 8)
                        GameRow(game: g)
                    }
                    .contentShape(Rectangle())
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
                HStack(spacing: 9.5) {
                    if ref.leagueKey.hasPrefix("soccer") {
                        PlayerFaceAsync(name: p.name, number: p.jersey ?? "", color: color, size: 29, espn: p.headshotURL)
                    } else {
                        PlayerDot(urls: [p.headshotURL].compactMap { $0 }, number: p.jersey ?? "", color: color, size: 29)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(p.name).font(.rounded(15, .semibold))
                            NewBadge(name: p.name, team: page?.team.name ?? seed?.name)
                        }
                        Text([p.position, p.nationality].compactMap { $0 }.joined(separator: " · ")).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
                    }
                    Spacer()
                    if let j = p.jersey { Text("#\(j)").font(.rounded(15, .bold)).foregroundStyle(Theme.secondary) }
                    if let a = p.age { Text(L.f("age %d", a)).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary) }
                }
                .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 6.5)
                Divider().overlay(Theme.hairline)
            }
        }
        .card()
    }
}
