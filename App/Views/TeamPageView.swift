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
    @State private var rosterAll = false
    /// b40: results / fixtures open with their first `gamesFirst` games (a US season is 80+ full game rows).
    @State private var gamesAll = false
    @Environment(\.openURL) private var openURL
    /// Build 20: Results / Schedule competition filter (nil = all competitions).
    @State private var compFilter: String?
    @State private var headerH: CGFloat = 300
    /// b37 (owner recording 00:31): the page's scroll offset for the shared collapsing top bar (read only by the bar).
    @State private var track = ScrollTrack()

    enum TeamSection: Hashable {
        case overview, stats, transfers, schedule, results, roster, news, videos, trophies
        var title: String {
            switch self {
            case .news: return L.s("News")
            case .videos: return L.s("Videos")
            case .trophies: return L.s("Trophies")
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
    /// b37 (owner IMG_9171): the header line's league — the team's domestic league when the page was opened from a
    /// cup / international competition (Club World Cup, Champions League …), else the page's own league.
    private var primaryKey: String {
        if TeamPrimaryLeague.isDomestic(ref.leagueKey) { return ref.leagueKey }
        return TeamPrimaryLeague.domestic(teamId: ref.teamId, store: store, schedule: page?.schedule ?? []) ?? ref.leagueKey
    }
    private var summaryLine: String {
        var parts: [String] = []
        let key = primaryKey
        if let n = LeagueCatalog.league(key)?.name(L.language) { parts.append(n) }
        let tables = store.standings[key] ?? []
        var record: String?
        for t in tables {
            if let row = t.rows.first(where: { $0.teamId == ref.teamId }) {
                let f = NumberFormatter(); f.numberStyle = .ordinal; f.locale = L.language.locale
                parts.append(f.string(from: NSNumber(value: row.rank)) ?? "\(row.rank)")
                if let i = t.columns.firstIndex(of: "PTS"), let v = row.values[safe: i] { parts.append(L.f("%@ pts", v)) }
                // b37: the record from the same table row, so W-D-L always matches the points beside it.
                record = TeamPrimaryLeague.record(t, row)
                break
            }
        }
        // The page's own record only when it is for that same league (a cup page's "0-0-0" never sits beside league points).
        if record == nil, key == ref.leagueKey, let r = page?.team.record ?? seed?.record, !r.isEmpty { record = r }
        if let record { parts.append(record) }
        return parts.joined(separator: " · ")
    }
    /// Build 14 (owner: pages open on skeletons): the team as the scoreboard already knows it (name, crest, colours),
    /// so the header is real in the first frame while the full page loads from disk / network.
    private var seed: Competitor? {
        if let s = TeamSeeds.get(ref.leagueKey, ref.teamId) { return s }
        for d in DayTab.allCases {
            for g in store.games(ref.leagueKey, d) { if let c = g.competitors.first(where: { $0.id == ref.teamId }) { return c } }
        }
        for g in store.myTeamsGames(.today) + store.myTeamsGames(.upcoming) where g.leagueKey == ref.leagueKey {
            if let c = g.competitors.first(where: { $0.id == ref.teamId }) { return c }
        }
        // b35b (owner: US Biskra opened on a blank header): a team with no game on the boards still has its row in
        // the league table — name and crest from there in the first frame.
        for t in store.standings[ref.leagueKey] ?? [] {
            if let r = t.rows.first(where: { $0.teamId == ref.teamId }) {
                return Competitor(id: r.teamId, name: r.name, shortName: r.name, abbreviation: r.abbreviation, logoURL: r.logoURL)
            }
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
    /// b35 (owner: Transfers said "no signings" while Overview listed transactions): a US team's Transfers tab draws
    /// the same transactions as its Stats hub, and leaves the bar when the hub has none.
    private var sections: [TeamSection] {
        // Build 45: every section stays; the ones without a legal data source say "Not available yet".
        if LegalData.on {
            var all: [TeamSection] = ref.leagueKey.hasPrefix("soccer") ? [.overview, .results, .schedule, .roster, .transfers, .trophies, .videos, .news]
                                                                        : [.stats, .results, .schedule, .roster, .transfers, .videos, .news]
            if !hasVideos { all.removeAll { $0 == .videos } }
            return all
        }
        var all = Self.sections(ref.leagueKey)
        if TeamHub.supports(ref.leagueKey), let h = TeamHubStore.shared.hub(ref.leagueKey, ref.teamId), h.transactions.isEmpty {
            all.removeAll { $0 == .transfers }
        }
        // b35b (owner: MB Rouissat's "No videos yet" tab): the Videos tab is on the bar only while the team has clips
        // that play in the app (read as the page opens); never an empty tab.
        if !hasVideos { all.removeAll { $0 == .videos } }
        // Same for a squad the source doesn't list (Algerian clubs): no empty Roster tab once the page is in.
        if let p = page, p.roster.isEmpty { all.removeAll { $0 == .roster } }
        return all
    }
    private var hasVideos: Bool {
        guard let n = page?.team.name ?? seed?.name else { return false }
        return !TeamVideosCard.list(leagueKey: ref.leagueKey, teamName: n, MediaStore.shared).isEmpty
    }
    static func sections(_ leagueKey: String) -> [TeamSection] {
        // Build 18 (owner): every club page has its own transfers (new signings from the relay, all sports).
        // Build 20 (owner, team-profile reference): News and Videos tabs on every club; Trophies for football.
        // b34 (owner): Videos before News.
        if CentreStore.supports(leagueKey) { return [.overview, .videos, .news, .results, .schedule, .roster, .transfers, .trophies] }
        if TeamHub.supports(leagueKey) { return [.stats, .videos, .news, .results, .schedule, .roster, .transfers] }
        return [.schedule, .results, .videos, .news, .roster, .transfers]
    }

    /// b35b: no page after ~6 s (slow or failed source) — the tabs stop on a retry card instead of skeletons forever.
    @State private var loadGaveUp = false
    @ViewBuilder private var pendingCard: some View {
        if loadGaveUp { OfflineCard { retryPage() }.card() } else { SkeletonCard(lines: 4) }
    }
    private func retryPage() {
        loadGaveUp = false
        Task {
            await store.loadTeamPage(ref.leagueKey, teamId: ref.teamId, force: true)
            if page == nil { loadGaveUp = true }
        }
    }

    private static func loadVideos(_ ref: TeamRef, _ name: String?) async {
        guard let n = name, !n.isEmpty else { return }
        await MediaStore.shared.loadVideos(key: MediaStore.teamKey(ref.leagueKey, n),
                                           query: TeamVideosCard.query(leagueKey: ref.leagueKey, teamName: n, teamId: ref.teamId), ttl: 600)
    }

    /// b36 (owner IMG_9163: switching to News froze): the team's headlines are read with the page, into the same
    /// cache the News tab draws from, and their thumbnails decoded ahead (off the main thread, 240 px), so the tab
    /// opens with its rows and pictures already there.
    private static func loadNews(_ ref: TeamRef, _ name: String?) async {
        guard let n = name, !n.isEmpty else { return }
        let key = NewsCard.key(ref.leagueKey, [n])
        await MediaStore.shared.loadNews(key: key, query: ["league": ref.leagueKey, "team": n], ttl: 4.5)
        NewsThumbs.warm((MediaStore.shared.news[key] ?? []).prefix(15).compactMap(\.thumb))
    }

    private static func loadHub(_ ref: TeamRef) async {
        if TeamHub.supports(ref.leagueKey) { await TeamHubStore.shared.load(ref.leagueKey, ref.teamId) }
    }

    #if DEBUG
    @State private var debugScroll = ScrollPosition(edge: .top)
    #endif

    var body: some View { PerfHooks.body("team") { bodyCore } }

    @ViewBuilder private var bodyCore: some View {
        ScrollView {
            LazyVStack(spacing: 12.5, pinnedViews: [.sectionHeaders]) {
                header
                    .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { headerH = $0 }
                Section {
                Group {
                    switch section {
                    case .overview where LegalData.on:
                        VStack(spacing: 12.5) {
                            nextMatchCard
                            StandingsSection(leagueKey: ref.leagueKey, highlight: [ref.teamId], pushTeams: true)
                            stadiumCard
                        }
                    case .schedule where LegalData.on && !LegalData.covered(ref.leagueKey), .results where LegalData.on && !LegalData.covered(ref.leagueKey):
                        NotAvailableCard(title: L.legal("Games"))
                    case .stats where LegalData.on:
                        NotAvailableCard(title: L.legal("Team stats"))
                    case .transfers where LegalData.on:
                        NotAvailableCard(title: L.s("Transfers"))
                    case .roster where LegalData.on && page != nil && (page?.roster.isEmpty ?? true):
                        NotAvailableCard(title: L.legal("Squad"))
                    case .trophies where LegalData.on:
                        if let n = page?.team.name ?? seed?.name { LegalTeamTrophies(teamName: n, color: color) } else { pendingCard }
                    case .overview:
                        if let n = page?.team.name ?? seed?.name {
                            VStack(spacing: 12.5) {
                                // Build 20 (owner, team-profile reference): next match first, then form, fixture
                                // difficulty, top scorer, the table and the ground. b34 (owner: no repeats): videos,
                                // headlines and honours live only in their own tabs (Videos, News, Trophies).
                                nextMatchCard
                                TeamOverviewCards(leagueKey: ref.leagueKey, teamName: n, color: color, teamLogo: page?.team.logoURL ?? seed?.logoURL, colorHex: page?.team.colorHex ?? seed?.colorHex)
                                // Build 34 (owner IMG_9115-9123): the league table lives on Overview only, not under every tab.
                                StandingsSection(leagueKey: ref.leagueKey, highlight: [ref.teamId], pushTeams: true)
                                stadiumCard
                            }
                        } else { Color.clear.frame(height: 198) }
                    case .stats:
                        // Build 34: stats only (videos and news have their own tabs).
                        TeamHubSection(leagueKey: ref.leagueKey, teamId: ref.teamId, color: color)
                    case .transfers where TeamHub.supports(ref.leagueKey):
                        TeamMovesTab(leagueKey: ref.leagueKey, teamId: ref.teamId, color: color)
                    case .transfers:
                        if let n = page?.team.name ?? seed?.name {
                            VStack(spacing: 12.5) {
                                TeamSigningsCard(leagueKey: ref.leagueKey, teamId: ref.teamId, teamName: n, color: color)
                                if CentreStore.supports(ref.leagueKey) { TeamTransfersSection(leagueKey: ref.leagueKey, teamName: n, color: color) }
                            }
                        } else { pendingCard }
                    case .schedule: games(upcoming: true)
                    case .results:
                        VStack(spacing: 12.5) {
                            // Build 14 (owner item 5): the month in one shareable card.
                            if page != nil, ref.leagueKey.hasPrefix("soccer/") || ["basketball/nba", "basketball/wnba", "hockey/nhl", "football/nfl"].contains(ref.leagueKey) {
                                MonthRecapCard(leagueKey: ref.leagueKey, teamId: ref.teamId, color: color)
                            }
                            if let p = page { SeasonPositionCard(leagueKey: ref.leagueKey, teamId: ref.teamId, schedule: p.schedule.filter { $0.leagueKey == ref.leagueKey }, color: color) }
                            games(upcoming: false)
                        }
                    case .roster: roster
                    case .news:
                        if let n = page?.team.name ?? seed?.name {
                            MediaTab(kind: .news, leagueKey: ref.leagueKey, teamName: n)
                        } else { pendingCard }
                    case .videos:
                        if let n = page?.team.name ?? seed?.name {
                            MediaTab(kind: .videos, leagueKey: ref.leagueKey, teamName: n, teamId: ref.teamId)
                        } else { pendingCard }
                    case .trophies:
                        if let n = page?.team.name ?? seed?.name { TeamTrophiesTab(leagueKey: ref.leagueKey, teamName: n, color: color) }
                    }
                }
                .padding(.horizontal, 10.5)
                .id(section)
                // b36 (owner IMG_9163: switching to News froze): a tab switch swaps the content in one frame — no
                // animated cross-fade of the old and new tab inside the page's lazy stack (both were laid out at once
                // for the whole animation). The tab bar's underline still slides.
                .transaction(value: section) { $0.animation = nil }
                } header: {
                    // b37 (owner recording 00:31): the tab strip pins directly under the collapsing top bar (which
                    // carries the back button) and never hides or moves under the status bar — no toggles.
                    PillTabs(items: sections, selection: $section) { $0.title }
                        .padding(.vertical, 4.5)
                        .pinnedTopBarSolid()
                }
            }
            .padding(.bottom, 36)
        }
        .tracksScroll(track)
        .safeAreaInset(edge: .top, spacing: 0) {
            CollapsingTopBar(track: track, title: page?.team.displayName ?? seed?.displayName ?? "",
                             crest: page?.team.logoURL ?? seed?.logoURL, crestFallback: page?.team.abbreviation ?? seed?.abbreviation ?? "",
                             start: 95, length: 50) { dismiss() }
        }
        // Build 20 (owner): swipe left / right on the page switches the tabs (the underline follows).
        .gesture(HSwipe { dir in
            guard let i = sections.firstIndex(of: section) else { return }
            let step = (L.isArabic ? -dir : dir)
            if let n = sections[safe: i + step] { Haptics.select(); withAnimation(DS.Motion.move) { section = n } }
        })
        .onChange(of: section) { gamesAll = false }   // b40: each list tab opens short again
        .onChange(of: sections) { _, now in
            if !now.contains(section) { section = now.first ?? .schedule }
            #if DEBUG
            if UserDefaults.standard.string(forKey: "teamtab") == "videos", now.contains(.videos), section != .videos { section = .videos }
            #endif
        }
        .task(id: page == nil) {
            guard page == nil else { loadGaveUp = false; return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled, page == nil { loadGaveUp = true }
        }
        .onAppear { SwipeBackGate.block += 1 }
        .onDisappear { SwipeBackGate.block = max(0, SwipeBackGate.block - 1) }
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
        .toolbar(.hidden, for: .navigationBar)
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
            case "news" where sections.contains(.news): section = .news
            case "videos" where sections.contains(.videos): section = .videos
            default: break
            }
            #endif
            async let sb: Void = store.loadViews(leagues: [ref.leagueKey], day: .today)
            async let st: Void = store.loadStandings(ref.leagueKey)
            async let hub: Void = Self.loadHub(ref)
            // b35 (owner: Videos blank on first tap): the team's videos are read as the page opens, into the same
            // per-team cache the Videos tab draws from. b35b: at once with the page (from the name the header
            // already has), not after it — the Videos tab joins the bar as soon as the team has clips.
            let early = seed?.name
            async let vids: Void = Self.loadVideos(ref, early)
            async let news: Void = Self.loadNews(ref, early)
            await store.loadTeamPage(ref.leagueKey, teamId: ref.teamId)
            if let n = page?.team.name, n != early {
                async let v2: Void = Self.loadVideos(ref, n)
                async let n2: Void = Self.loadNews(ref, n)
                _ = await (v2, n2)
            }
            await vids
            await news
            await sb
            await st
            await hub
            // b37: the header line's domestic table, when the page is a cup's (the schedule read with the page
            // names the league when nothing else did).
            if !TeamPrimaryLeague.isDomestic(ref.leagueKey), let k = TeamPrimaryLeague.domestic(teamId: ref.teamId, store: store, schedule: page?.schedule ?? []),
               store.standings[k] == nil { await store.loadStandings(k) }
        }
        .ballRefreshable(symbol: RefreshBall.symbol(league: ref.leagueKey)) { await store.loadTeamPage(ref.leagueKey, teamId: ref.teamId, force: true) }
        // Build 29 (item 7): while the squad is on screen, its first players' pages are read ahead (bounded, one at a
        // time, low priority; cancelled when the tab or the page is left), so a tap opens with content.
        .task(id: section == .roster && page != nil) {
            guard section == .roster, let all = page?.roster, !all.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(1200))   // let the tab settle first (b36: was 0.6 s)
            guard !Task.isCancelled else { return }
            await PlayerLoader.warm(rosterGroups.flatMap(\.1).map(playerRef), limit: 12)
        }
        .preferredColorScheme(.dark)
    }

    /// Build 20: the next game in any competition, with a live countdown.
    @ViewBuilder private var nextMatchCard: some View {
        let now = Date()
        if let g = (page?.schedule ?? []).map({ store.freshest($0) }).first(where: { $0.isLive || ($0.state == .pre && $0.date > now) }) {
            Button { Haptics.select(); router.push(g) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        V2CardHeader(symbol: "calendar", tint: DS.mint, title: L.s("Next match"))
                    }
                    HStack(spacing: 7) {
                        Text(GameText.dayTime(g.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                        if let c = g.competition { CompetitionChip(name: c) }
                    }
                    HStack(spacing: 11) {
                        nextSide(g.leftSide)
                        VStack(spacing: 2) {
                            if g.isLive { Text(GameText.status(g)).font(.num(18, .bold)).foregroundStyle(DS.coralText) }
                            else { Text(GameText.time(g.date)).font(.num(20, .bold)).foregroundStyle(DS.pearl) }
                        }
                        .frame(minWidth: 79)
                        nextSide(g.rightSide)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    if g.state == .pre {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in CountdownBlocks(target: g.date, now: ctx.date) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(tint: color.opacity(0.35))
            }
            .buttonStyle(PressableRowStyle())
        }
    }

    private func nextSide(_ c: Competitor?) -> some View {
        VStack(spacing: 5.5) {
            TeamLogo(url: c?.logoURL, size: 38, fallbackText: c?.abbreviation ?? "")
            Text(c?.displayShort ?? "").font(.rounded(14, .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    /// Build 20: the home ground, from the club's own home fixtures (hidden when no venue is known).
    @ViewBuilder private var stadiumCard: some View {
        let homeGames = (page?.schedule ?? []).filter { $0.home?.id == ref.teamId && !($0.venue ?? "").isEmpty }
        if let v = homeGames.last?.venue {
            HStack(spacing: 11) {
                I20Icon("building.columns.fill", size: 16, weight: .bold).foregroundStyle(DS.mint)
                    .frame(width: 36, height: 36).background(Circle().fill(DS.mint.opacity(0.16)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L.s("Stadium")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(v).font(.rounded(16, .bold)).foregroundStyle(DS.pearl).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private var header: some View {
        VStack(spacing: 9) {
            TeamLogo(url: page?.team.logoURL ?? seed?.logoURL, size: 75.5, fallbackText: page?.team.abbreviation ?? seed?.abbreviation ?? "")
            Text(page?.team.displayName ?? seed?.displayName ?? " ").font(.rounded(28, .bold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Text(summaryLine).font(.rounded(15, .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.8)
            // Build 14 (owner item 3): the team's runs ("Unbeaten in 7", "Won 3 in a row").
            // b36 (owner IMG_9162 / IMG_9163): the chips are worked out once per schedule change (not on every redraw —
            // a tab switch redrew the header and re-ran the whole season's streak scan), and they fade out before
            // they scroll under the back button.
            if let p = page {
                TeamStreakSlot(teamId: ref.teamId, schedule: p.schedule, sport: p.schedule.first?.sport ?? .soccer, hidden: false)
                    .fadesBeforeTopBar(track)
            }
            HStack(spacing: 9) {
                if let t = page?.team {
                    let following = store.isFollowingClub(t)
                    Button { store.toggleClub(t) } label: {
                        Label(following ? L.s("Following") : L.s("Follow"), systemImage: following ? "star.fill" : "star")
                            .font(.rounded(17, .bold))
                            .padding(.horizontal, 16.5).padding(.vertical, 9)
                            .foregroundStyle(following ? .black : .white)
                            .background(Capsule().fill(following ? Color.white : Color.white.opacity(0.15)))
                    }
                }
                Button { store.toggleSpoiler(teamId: ref.teamId, leagueKey: ref.leagueKey) } label: {
                    let on = store.prefs.spoilerTeams.contains(key)
                    Image(systemName: on ? "eye.slash.fill" : "eye")
                        .font(.system(size: 14.5, weight: .bold)).frame(width: 36, height: 36)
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
                        .font(.system(size: 14.5, weight: .bold)).frame(width: 36, height: 36)
                        .foregroundStyle(on ? Color.black : Color.white)
                        .background(Circle().fill(on ? Color.white : Color.white.opacity(0.15)))
                }
                .accessibilityLabel(L.s("Lock Screen score"))
                if let t = page?.team, AlertSubs.supports(t.leagueKey) {
                    NotifyBellButton(target: .team(t), size: 36)
                }
                // Build 24 (owner): a subscribed calendar (webcal) that keeps itself up to date; no permission.
                if !ref.leagueKey.contains("/fm.") { Button {
                    // Build 44: the self-updating fixtures calendar is Pro (the button stays, with a small lock).
                    guard ProStore.shared.isPro else { ProStore.shared.showPaywall(.calendar); return }
                    guard let u = FixtureCalendar.subscribeURL(leagueKey: ref.leagueKey, teamId: ref.teamId) else { return }
                    Haptics.select()
                    openURL(u)
                    calendarNote = L.s("Calendar keeps these fixtures up to date by itself")
                } label: {
                    I20Icon("calendar.badge.plus", size: 14.5, weight: .bold).frame(width: 36, height: 36)
                        .background(Circle().fill(Color.white.opacity(0.15)))
                        .overlay(alignment: .topTrailing) { if !ProStore.shared.isPro { ProMiniLock().scaleEffect(0.8).offset(x: 4, y: -4) } }
                }
                .accessibilityLabel(L.s("Add fixtures to Calendar")) }
            }
            .buttonStyle(.plain)
            // b37: the action row fades out before it reaches the top bar — never drawn under the island.
            .fadesBeforeTopBar(track)
            if let n = calendarNote { Text(n).font(.rounded(12, .regular)).foregroundStyle(Theme.secondary) }
        }
        .padding(.top, 9)
    }

    @ViewBuilder
    private func games(upcoming: Bool) -> some View {
        let all = (page?.schedule ?? []).map { store.freshest($0) }
        let raw = upcoming ? all.filter { $0.state != .post } : Array(all.filter { $0.state == .post }.reversed())
        let comps = Array(Set(raw.compactMap(\.competition))).sorted()
        let full = compFilter.map { f in raw.filter { $0.competition == f } } ?? raw
        let list = gamesAll ? full : Array(full.prefix(Self.gamesFirst))
        VStack(spacing: 0) {
            // Build 20 (owner 11:02): "All competitions" filter when the club played in more than one.
            if comps.count > 1 {
                HStack {
                    Menu {
                        Button(L.s("All competitions")) { compFilter = nil }
                        ForEach(comps, id: \.self) { c in Button(c) { compFilter = c } }
                    } label: {
                        HStack(spacing: 5.5) {
                            Text(compFilter ?? L.s("All competitions")).font(.rounded(14, .semibold)).lineLimit(1)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(DS.pearl).padding(.horizontal, 12.5).frame(height: 31.5)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                    }
                    Spacer()
                }
                .padding(.vertical, 9)
            }
            if page == nil {
                // b35b (owner: US Biskra opened on an endless skeleton): rows for the first ~6 s, then a retry.
                if loadGaveUp { OfflineCard { retryPage() } } else { ForEach(0..<3, id: \.self) { _ in SkeletonGameRow() } }
            }
            else if list.isEmpty {
                Text(upcoming ? L.s("No Upcoming Events") : L.s("No results yet")).font(.rounded(16, .semibold))
                    .foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.vertical, 25.5)
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, g in
                if i > 0 { Divider().overlay(Theme.hairline) }
                // Build 11: the same game card as everywhere (no pushed game page).
                Button { Haptics.select(); router.push(g) } label: {
                    if !upcoming, g.competitors.count == 2 {
                        TeamResultRow(game: g, teamId: ref.teamId, mainLeague: ref.leagueKey)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 7) {
                                Text(GameText.shortDate(g.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                                if let c = g.competition, g.leagueKey != ref.leagueKey { CompetitionChip(name: c) }
                            }
                            .padding(.top, 9)
                            GameRow(game: g).equatable()
                        }
                        .contentShape(Rectangle())
                    }
                }
                .buttonStyle(PressableRowStyle())
            }
            if !gamesAll, full.count > Self.gamesFirst {
                Divider().overlay(Theme.hairline)
                ShowAllButton(more: full.count - Self.gamesFirst) { gamesAll = true }
            }
        }
        .card()
    }
    private static let gamesFirst = 15

    /// Build 20 (owner, reference): the squad grouped — Goalkeepers, Defenders, Midfielders, Forwards (other sports
    /// by their own position names), each player with number, age and nationality.
    private var rosterGroups: [(String, [RosterPlayer])] {
        let all = page?.roster ?? []
        guard ref.leagueKey.hasPrefix("soccer") else {
            var seen = Set<String>()
            let order = all.map { $0.position ?? "" }.filter { seen.insert($0).inserted }
            return order.map { pos in (pos, all.filter { ($0.position ?? "") == pos }) }.filter { !$0.1.isEmpty }
        }
        func group(_ p: RosterPlayer) -> Int {
            let x = (p.position ?? "").uppercased()
            if x.hasPrefix("G") { return 0 }
            if x.hasPrefix("D") || x.contains("BACK") || x == "CB" || x == "LB" || x == "RB" { return 1 }
            if x.hasPrefix("M") { return 2 }
            if x.hasPrefix("F") || x.hasPrefix("A") || x == "ST" || x.contains("W") { return 3 }
            return 4
        }
        let names = [L.s("Goalkeepers"), L.s("Defenders"), L.s("Midfielders"), L.s("Forwards"), L.s("Squad")]
        return (0...4).map { k in (names[k], all.filter { group($0) == k }) }.filter { !$0.1.isEmpty }
    }

    /// Build 29 (item 8): the row's club colour, crest, shirt and position go with the link (final header on frame 1).
    private func playerRef(_ p: RosterPlayer) -> PlayerRef {
        PlayerRef(leagueKey: ref.leagueKey, athleteId: p.id, name: p.name, photo: p.headshotURL, tint: color,
                  team: page?.team.name ?? seed?.name, teamLogo: page?.team.logoURL ?? seed?.logoURL, shirt: p.jersey, position: p.position)
    }

    /// b39 (owner: club pages heavy): the squad tab opens with its first 20 players; "Show all" lists the rest.
    private static let rosterFirst = 20
    private var rosterShown: [(String, [RosterPlayer])] { ShowAll.groups(rosterGroups, first: Self.rosterFirst, all: rosterAll) }

    private var roster: some View {
        let total = rosterGroups.reduce(0) { $0 + $1.1.count }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rosterShown, id: \.0) { grp in
                Text(grp.0).overlineStyle().padding(.top, 11).padding(.bottom, 4.5)
                ForEach(grp.1) { p in
                NavigationLink(value: playerRef(p)) {
                HStack(spacing: 10.5) {
                    if ref.leagueKey.hasPrefix("soccer") {
                        PlayerFaceAsync(name: p.name, number: p.jersey ?? "", color: color, size: 32.5, espn: p.headshotURL)
                    } else {
                        PlayerDot(urls: [p.headshotURL].compactMap { $0 }, number: p.jersey ?? "", color: color, size: 32.5)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5.5) {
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
                .padding(.vertical, 7.5)
                Divider().overlay(Theme.hairline)
                }
            }
            if !rosterAll, total > Self.rosterFirst {
                ShowAllButton(more: total - Self.rosterFirst) { rosterAll = true }
            }
        }
        .card()
    }
}


/// Build 20: small uppercase competition label ("CHAMPIONS LEAGUE", "CARABAO CUP").
struct CompetitionChip: View {
    let name: String
    var body: some View {
        Text(name).font(.system(size: TypeScale.snap(12), weight: .bold)).tracking(L.isArabic ? 0 : 0.5).textCase(.uppercase)
            .foregroundStyle(DS.mist).lineLimit(1)
            .padding(.horizontal, 7).frame(height: 17)
            .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

/// Build 20 (owner 11:02, FotMob reference): one result from THIS team's point of view — date and competition,
/// home crest · score pill (green win, red loss, grey draw) · away crest.
/// Build 42 (owner IMG_9194): the fixed columns every result / fixture row shares.
enum ScoreGrid {
    static let pill: CGFloat = 78
    static let crest: CGFloat = 22.5
}

struct TeamResultRow: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let teamId: String
    let mainLeague: String

    enum Outcome { case win, loss, draw }
    static func outcome(_ g: Game, teamId: String) -> Outcome? {
        guard let me = g.competitors.first(where: { $0.id == teamId }), let op = g.competitors.first(where: { $0.id != teamId }),
              let a = Double(me.score ?? ""), let b = Double(op.score ?? "") else { return nil }
        if a > b { return .win }
        if a < b { return .loss }
        if me.isWinner == true { return .win }
        if op.isWinner == true { return .loss }
        return .draw
    }

    var body: some View {
        let hidden = store.scoreHidden(game)
        let o = hidden ? nil : Self.outcome(game, teamId: teamId)
        // Build 27 (owner IMG_9084 + final rule): green win / red loss with dark digits, grey #8E8E93 draw with white digits.
        let fill = ResultBox.fill(o)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Text(GameText.shortDate(game.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                if let c = game.competition { CompetitionChip(name: c) }
                else if game.leagueKey != mainLeague, let n = LeagueCatalog.league(game.leagueKey)?.name(L.language) { CompetitionChip(name: n) }
                Spacer(minLength: 0)
            }
            HStack(spacing: 9) {
                side(game.home, leading: true)
                Text(hidden ? "– : –" : "\(game.home?.score ?? "0") – \(game.away?.score ?? "0")")
                    .font(.num(15, .heavy)).monospacedDigit().foregroundStyle(ResultBox.digits(o))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    // b42 (owner IMG_9194 "same sizes"): one fixed pill width on every row (111-97 and 116-118 alike).
                    .frame(width: ScoreGrid.pill, height: 29)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(fill))
                    .accessibilityLabel(o == .win ? L.s("Win") : o == .loss ? L.s("Loss") : o == .draw ? L.s("Draw") : "")
                side(game.away, leading: false)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    /// b42 (owner IMG_9194): fixed grid — name (right-aligned) | crest | pill | crest | name (left-aligned); the crest
    /// sits in a fixed slot next to the pill on every row, names one size, cut with "…" when long.
    private func side(_ c: Competitor?, leading: Bool) -> some View {
        HStack(spacing: 7) {
            if !leading { crestSlot(c) }
            Text(c?.displayShort ?? "").font(.rounded(14, c?.id == teamId ? .bold : .medium)).foregroundStyle(DS.pearl)
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: leading ? .trailing : .leading)
            if leading { crestSlot(c) }
        }
        .frame(maxWidth: .infinity)
    }

    private func crestSlot(_ c: Competitor?) -> some View {
        TeamLogo(url: c?.logoURL, size: ScoreGrid.crest, fallbackText: c?.abbreviation ?? "")
            .frame(width: ScoreGrid.crest, height: ScoreGrid.crest)
            .overlay(alignment: .top) { if !store.scoreHidden(game) { RedCardMark(count: game.reds(c)).offset(y: -8) } }
    }
}

/// Build 20: a sideways swipe (left = +1, right = -1) as a UIKit pan that begins only for clearly horizontal drags
/// and runs alongside the scroll view (vertical scrolling is never held).
struct HSwipe: UIGestureRecognizerRepresentable {
    var onSwipe: (Int) -> Void
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let p = UIPanGestureRecognizer(); p.maximumNumberOfTouches = 1; p.cancelsTouchesInView = false
        p.delegate = context.coordinator
        return p
    }
    func handleUIGestureRecognizerAction(_ r: UIPanGestureRecognizer, context: Context) {
        guard r.state == .ended else { return }
        let t = r.translation(in: r.view).x, v = r.velocity(in: r.view).x
        if abs(t) > 60 || abs(v) > 600 { onSwipe(t < 0 ? 1 : -1) }
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return false }
            let v = p.velocity(in: p.view)
            guard abs(v.x) > abs(v.y) * 1.6 else { return false }
            // A horizontal scroller under the finger (chip rows, tables) keeps its swipe.
            var view = p.view?.hitTest(p.location(in: p.view), with: nil)
            while let x = view {
                if let sv = x as? UIScrollView, sv.contentSize.width > sv.bounds.width + 1 { return false }
                view = x.superview
            }
            return true
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
    }
}

/// Build 20: screens that must be left only by their back button (team page) switch the swipe-back off.
@MainActor enum SwipeBackGate { static var block = 0 }


/// Build 20: a team's News or Videos tab — the full list, or one quiet line when nothing is out there.
/// Build 21: a skeleton until the server has really answered (never "No news right now" on a slow or failed first
/// request); failed requests are asked again after ~6 s.
struct MediaTab: View {
    enum Kind { case news, videos }
    let kind: Kind
    let leagueKey: String
    let teamName: String
    var teamId: String = ""
    var body: some View {
        VStack(spacing: 11) {
            switch kind {
            case .videos: TeamVideosCard(leagueKey: leagueKey, teamName: teamName, teamId: teamId)
            case .news: NewsCard(leagueKey: leagueKey, names: [teamName], limit: 15, emptyText: L.s("No news right now"))
            }
        }
    }
}

/// Build 20: the club's honours on their own tab.
struct TeamTrophiesTab: View {
    let leagueKey: String
    let teamName: String
    let color: Color
    var body: some View {
        Group {
            if let t = CentreStore.shared.team(leagueKey, teamName)?.trophies, !t.isEmpty {
                TeamHonoursCard(trophies: t, color: color)
            } else if CentreStore.shared.team(leagueKey, teamName) != nil {
                Text(L.s("No trophies listed")).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 25).card()
            } else { SkeletonCard(lines: 4) }
        }
        .task { await CentreStore.shared.loadTeam(leagueKey, name: teamName) }
    }
}


/// b36: the header's streak chips — computed once per schedule signature (memoised across redraws and revisits),
/// faded out while the header is scrolled up under the back button.
private struct TeamStreakSlot: View {
    let teamId: String
    let schedule: [Game]
    let sport: Sport
    let hidden: Bool
    @Environment(DataStore.self) private var store
    @State private var facts: [StreakFact]
    @MainActor private static var memo: [Int: [StreakFact]] = [:]

    init(teamId: String, schedule: [Game], sport: Sport, hidden: Bool) {
        self.teamId = teamId; self.schedule = schedule; self.sport = sport; self.hidden = hidden
        _facts = State(initialValue: Self.memo[Self.sig(teamId, schedule)] ?? [])
    }

    private static func sig(_ teamId: String, _ schedule: [Game]) -> Int {
        var h = Hasher(); h.combine(teamId)
        for g in schedule where g.state != .pre { h.combine(g.id); h.combine(g.state); h.combine(g.competitors.map { $0.score ?? "" }) }
        return h.finalize()
    }

    var body: some View {
        let k = Self.sig(teamId, schedule)
        VStack(spacing: 0) {
            if !facts.isEmpty {
                StreakChips(facts: facts).padding(.horizontal, 18).fixedSize(horizontal: false, vertical: true)
                    .opacity(hidden ? 0 : 1)
                    .animation(.easeOut(duration: 0.15), value: hidden)
                    .allowsHitTesting(!hidden)
            }
        }
        .task(id: k) {
            if let hit = Self.memo[k] { if hit != facts { facts = hit }; return }
            let f = StreakFacts.facts(teamId: teamId, schedule: schedule.map { store.freshest($0) }, sport: sport, max: 3)
            if Self.memo.count > 40 { Self.memo.removeAll() }
            Self.memo[k] = f
            if f != facts { facts = f }
        }
    }
}
