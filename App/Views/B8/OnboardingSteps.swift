import SwiftUI

// MARK: - First launch (build 8): leagues → teams → players. What is picked here is exactly what Home shows.

/// Shared chrome for one onboarding step: progress, title, subtitle, content, bottom bar with search + Next.
struct OnboardStepChrome<Content: View>: View {
    let step: Int            // 1…3
    let title: String
    let subtitle: String
    let count: Int
    let nextTitle: String
    @Binding var query: String
    let prompt: String
    var onBack: (() -> Void)?
    var onSkip: (() -> Void)? = nil
    let onNext: () -> Void
    /// Build 22: the Notifications step has no search field, a footer line and a 4-step progress bar.
    var showsSearch: Bool = true
    var footer: String? = nil
    var total: Int = 4
    /// Build 27 (owner IMG_9072: the league list sat at the bottom under a big empty gradient): short lists (leagues,
    /// ~120 rows) are a plain VStack — a LazyVStack left rows above the scroll position unbuilt after the keyboard
    /// went away — and every step opens at its top, title under the progress bar.
    var lazy: Bool = true
    @ViewBuilder var content: () -> Content
    @FocusState private var searching: Bool

    var body: some View {
        ScrollView(showsIndicators: false) {
            Group {
                if lazy { LazyVStack(alignment: .leading, spacing: 0) { stack } }
                else { VStack(alignment: .leading, spacing: 0) { stack } }
            }
                .frame(maxWidth: .infinity, alignment: .top)
                .padding(.horizontal, 14.5)
                .padding(.bottom, 21.5)
        }
        .defaultScrollAnchor(.top)
        .modifier(DebugScrollY())
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 9) {
                HStack(spacing: 9) {
                    if let onBack {
                        CircleIconButton(systemImage: "chevron.backward", size: 36) { onBack() }
                            .accessibilityLabel(L.s("Back"))
                    }
                    HStack(spacing: 5.5) {
                        ForEach(1...total, id: \.self) { i in
                            Capsule().fill(i <= step ? Theme.brand : Color.white.opacity(0.16)).frame(height: 4.5)
                        }
                    }
                    .accessibilityElement().accessibilityLabel(L.f("Step %d of %d", step, total))
                    if let onSkip {
                        Button { Haptics.select(); searching = false; onSkip() } label: {
                            Text(L.s("Skip")).font(.rounded(16, .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 14.5).frame(height: 36)
                                .background(Capsule().fill(Color.white.opacity(0.12)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(L.s("Keeps what you follow now"))
                    }
                }
                .frame(minHeight: 36)
            }
            .padding(.horizontal, 14.5).padding(.top, 7.5).padding(.bottom, 9)
            .pinnedTopBar()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 9) {
                if showsSearch { SearchField(text: $query, prompt: prompt, focused: $searching) }
                Button { Haptics.select(); searching = false; onNext() } label: {
                    HStack(spacing: 7.5) {
                        Text(nextTitle).font(.rounded(19, .heavy))
                        if count > 0 {
                            Text("\(count)").font(.num(14, .black)).monospacedDigit()
                                .padding(.horizontal, 7.5).padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.12)))
                        }
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 14.5)
                    .background(Capsule().fill(Color.white))
                }
                .buttonStyle(.plain)
                if let footer {
                    Text(footer).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 14.5).padding(.top, 9).padding(.bottom, 7.5)
            .pinnedBottomBar()
        }
        .background { ScreenBackground(tint: Theme.brand) }
    }
}

extension OnboardStepChrome {
    @ViewBuilder fileprivate var stack: some View {
        // The title scrolls away with the list; only back · progress · Skip stay pinned (on a solid bar).
        VStack(spacing: 3.5) {
            Text(title).font(.rounded(30, .heavy)).multilineTextAlignment(.center)
            Text(subtitle).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 5.5).padding(.bottom, 7.5)
        content()
    }
}

/// Section label inside a step list.
struct OnboardSection: View {
    let title: String
    /// Small inline spinner while more results are on their way (the list itself is never blank).
    var pending: Bool = false
    var body: some View {
        HStack(spacing: 7.5) {
            Text(title).font(.rounded(13, .heavy)).foregroundStyle(Theme.tertiary).textCase(.uppercase).tracking(L.isArabic ? 0 : 0.6)
            if pending { ProgressView().controlSize(.mini).tint(Theme.tertiary).accessibilityLabel(L.s("Searching…")) }
        }
        .padding(.top, 16.5).padding(.bottom, 5.5)
    }
}

/// Step 1: every league in one flat list (the phone's Sports-app way). Star to follow; nothing new is on by default.
struct LeaguePickStep: View {
    @Environment(DataStore.self) private var store
    var onBack: (() -> Void)?
    let onNext: () -> Void
    var onSkip: (() -> Void)? = nil
    @State private var query = ""

    private var leagues: [LeagueDef] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        // Results-only competitions (no live data) are not offered here; they stay reachable from the leagues menu.
        // Build 41 (owner): most-followed first (one shared rank, LeagueCatalog.popularity).
        let all = LeagueCatalog.byPopularity.filter { !LeagueCatalog.isResultsOnly($0.key) }
        guard !q.isEmpty else { return all }
        return all.filter { $0.nameEn.lowercased().contains(q) || $0.nameAr.contains(query) || $0.shortEn.lowercased().contains(q) || L.s($0.group).lowercased().contains(q) || $0.group.lowercased().contains(q) }
    }

    var body: some View {
        let list = leagues
        OnboardStepChrome(step: 1, title: L.s("Pick your leagues"), subtitle: L.s("Star every league you want on Home. You can change it any time."),
                          count: store.prefs.followedLeagues.count, nextTitle: L.s("Next"), query: $query, prompt: L.s("Search leagues"),
                          onBack: onBack, onSkip: onSkip, onNext: onNext, lazy: false) {
            if list.isEmpty {
                Text(L.s("No leagues found")).font(.rounded(17, .semibold)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 36)
            }
            ForEach(list) { l in
                let on = store.prefs.followedLeagues.contains(l.key)
                Button { withAnimation(Theme.spring) { store.toggleLeague(l.key) } } label: {
                    HStack(spacing: 12.5) {
                        LeagueLogo(league: l, size: 30.5)
                            .frame(width: 39.5, height: 39.5)
                            .background(Circle().fill(Color.white.opacity(0.06)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(l.name(L.language)).font(.rounded(18, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(L.s(l.group)).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary)
                        }
                        Spacer(minLength: 6)
                        StarDisc(on: on)
                    }
                    .padding(.vertical, 6.0)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.name(L.language))
                .accessibilityValue(on ? L.s("Following") : "")
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 52.5)
            }
        }
    }
}

/// Step 2: teams. Without a search: the teams of every followed team-sport league, league by league.
/// With a search: every team the app can load from followed leagues plus the big leagues.
struct TeamPickStep: View {
    @Environment(DataStore.self) private var store
    var onBack: (() -> Void)?
    let onNext: () -> Void
    var onSkip: (() -> Void)? = nil
    @State private var query = ""

    private static let searchPool = ["soccer/eng.1", "soccer/esp.1", "soccer/ita.1", "soccer/ger.1", "soccer/fra.1", "soccer/ksa.1",
                                     "soccer/fm.524", "soccer/fm.519", "soccer/fm.535", "soccer/fm.538", "soccer/fm.530", "soccer/uefa.champions",
                                     "soccer/usa.1", "basketball/nba", "football/nfl", "hockey/nhl", "baseball/mlb"]

    /// Build 41: domestic leagues first (in follow order), then cups / continental / international competitions.
    private var teamLeagues: [String] {
        let ks = store.prefs.followedLeagues.filter { LeagueCatalog.league($0)?.sport.isTeamSport == true }
        return ks.filter { !LeagueCatalog.isCupOrContinental($0) } + ks.filter(LeagueCatalog.isCupOrContinental)
    }

    /// Build 41 (owner IMG_9182: Real Madrid under LaLiga AND the Champions League, one tap = "Next 2"): each club once,
    /// under the first section that lists it; a later section keeps only clubs not shown above (none left = no section).
    struct PickSection: Identifiable { let key: String; let teams: [TeamInfo]; let loading: Bool; var id: String { key } }
    private func sections() -> [PickSection] {
        var shown: [TeamInfo] = []
        var out: [PickSection] = []
        for k in teamLeagues {
            guard let list = store.teams[k] else { out.append(PickSection(key: k, teams: [], loading: true)); continue }
            let fresh = list.filter { t in !shown.contains { UserPrefs.sameTeam($0.id, $0.leagueKey, $0.name, t.id, t.leagueKey, t.name) } }
            shown.append(contentsOf: fresh)
            if !fresh.isEmpty { out.append(PickSection(key: k, teams: fresh, loading: false)) }
        }
        return out
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        OnboardStepChrome(step: 2, title: L.s("Pick your teams"), subtitle: L.s("Their games come first on Home, with alerts if you want them."),
                          count: store.prefs.uniqueFollowedTeams.count, nextTitle: L.s("Next"), query: $query, prompt: L.s("Search teams"),
                          onBack: onBack, onSkip: onSkip, onNext: onNext) {
            if !store.prefs.followedTeams.isEmpty, q.isEmpty {
                OnboardSection(title: L.s("My Teams"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(store.prefs.uniqueFollowedTeams) { t in
                            VStack(spacing: 5.5) {
                                TeamLogo(url: t.logoURL, size: 36, fallbackText: t.abbreviation)
                                Text(t.abbreviation).font(.rounded(12, .heavy)).lineLimit(1)
                            }
                            .frame(width: 55.5)
                        }
                    }
                }
            }
            if q.isEmpty {
                if teamLeagues.isEmpty {
                    Text(L.s("Star a league first, or search for any team below."))
                        .font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 27)
                }
                ForEach(sections()) { sec in
                    if let l = LeagueCatalog.league(sec.key) {
                        OnboardSection(title: l.name(L.language))
                        teamGrid(sec.teams, loading: sec.loading)
                    }
                }
                Color.clear.frame(height: 1)
                    .task(id: teamLeagues) { await withTaskGroup(of: Void.self) { g in for k in teamLeagues { g.addTask { await store.loadTeams(k) } } } }
                    // Build 41: the players step's personal lists are fetched while the user is still picking teams.
                    .task(id: store.prefs.uniqueFollowedTeams.map(\.id)) { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { PlayerSuggest.prefetch(store) } }
            } else {
                let pool: [String] = searchLeagues
                let hits: [TeamInfo] = searchHits(q, in: pool)
                OnboardSection(title: L.s("Results"))
                if hits.isEmpty {
                    Text(stillLoading(pool) ? L.s("Searching…") : L.s("No teams found"))
                        .font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 21.5)
                }
                ForEach(Array(hits.prefix(40))) { t in teamRow(t) }
                Color.clear.frame(height: 1)
                    .task(id: q.count >= 2) {
                        guard q.count >= 2 else { return }
                        await withTaskGroup(of: Void.self) { g in for k in pool { g.addTask { await store.loadTeams(k) } } }
                    }
            }
        }
    }

    private var searchLeagues: [String] {
        var out: [String] = teamLeagues
        for k in Self.searchPool where !out.contains(k) { out.append(k) }
        return out
    }

    private func stillLoading(_ pool: [String]) -> Bool {
        pool.contains { (k: String) -> Bool in store.teams[k] == nil }
    }

    private func searchHits(_ q: String, in pool: [String]) -> [TeamInfo] {
        var all: [TeamInfo] = []
        for k in pool { all.append(contentsOf: store.teams[k] ?? []) }
        // Build 41: one row per club — its domestic-league entry when the pool lists it twice.
        all.sort { (a: TeamInfo, b: TeamInfo) -> Bool in
            LeagueCatalog.isCupOrContinental(a.leagueKey) == LeagueCatalog.isCupOrContinental(b.leagueKey) ? false : !LeagueCatalog.isCupOrContinental(a.leagueKey)
        }
        var uniq: [TeamInfo] = []
        for t in all where !uniq.contains(where: { UserPrefs.sameTeam($0.id, $0.leagueKey, $0.name, t.id, t.leagueKey, t.name) }) { uniq.append(t) }
        all = uniq
        let found: [TeamInfo] = all.filter { (t: TeamInfo) -> Bool in
            if t.name.localizedCaseInsensitiveContains(q) { return true }
            if t.shortName.localizedCaseInsensitiveContains(q) { return true }
            return t.abbreviation.caseInsensitiveCompare(q) == .orderedSame
        }
        // pop-order (2026-12-01): the same results, in global club-popularity order instead of by name.
        return found.sorted { (a: TeamInfo, b: TeamInfo) -> Bool in
            let ka = ClubPopularity.key(leagueKey: a.leagueKey, name: a.name), kb = ClubPopularity.key(leagueKey: b.leagueKey, name: b.name)
            return ka != kb ? ka < kb : a.name < b.name
        }
    }

    private func teamGrid(_ teams: [TeamInfo], loading: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7.5), count: 4), spacing: 9) {
            if loading { ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: 16.5).fill(Color.white.opacity(0.05)).frame(height: 82.5) } }
            ForEach(teams) { t in
                let on = store.isFollowingClub(t)
                Button { withAnimation(Theme.spring) { store.toggleClub(t) } } label: {
                    VStack(spacing: 5.5) {
                        TeamLogo(url: t.logoURL, size: 36, fallbackText: t.abbreviation)
                        Text(t.shortName).font(.rounded(12, .bold)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 82.5)
                    .padding(.horizontal, 3.5)
                    .background(RoundedRectangle(cornerRadius: 16.5, style: .continuous).fill(on ? Theme.brand.opacity(0.22) : Color.white.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 16.5, style: .continuous).strokeBorder(on ? Theme.brand : Color.white.opacity(0.06), lineWidth: on ? 2 : 1))
                    .overlay(alignment: .topTrailing) {
                        if on { I20Icon("star.fill", size: 9, weight: .black).foregroundStyle(Theme.gold).padding(6.0) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.name)
                .accessibilityValue(on ? L.s("Following") : "")
            }
        }
    }

    private func teamRow(_ t: TeamInfo) -> some View {
        let on = store.isFollowingClub(t)
        return Button { withAnimation(Theme.spring) { store.toggleClub(t) } } label: {
            HStack(spacing: 12.5) {
                TeamLogo(url: t.logoURL, size: 34.5, fallbackText: t.abbreviation)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.name).font(.rounded(18, .bold)).lineLimit(1)
                    Text(LeagueCatalog.league(t.leagueKey)?.name(L.language) ?? "").font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 6)
                StarDisc(on: on)
            }
            .padding(.vertical, 5.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Step 3: favourite players, searched by name with photos. Followed players get a Home row and their own alerts.
struct PlayerPickStep: View {
    @Environment(DataStore.self) private var store
    var onBack: (() -> Void)?
    let onNext: () -> Void
    var onSkip: (() -> Void)? = nil
    @State private var query = ""
    @State private var hits: [FollowHit] = []
    @State private var suggested: [FollowHit] = []
    @State private var searching = false
    @State private var tick = 0   // build 41: US league leaders landed (not observable on their own)

    // pop-order (2026-12-01): global follower order (Ronaldo ~670M, Messi ~510M, Neymar ~235M, Mbappé,
    // Salah, Yamal, Haaland; LeBron and Curry lead the NBA) — Neymar was missing from this list entirely.
    private static let suggestions = ["Cristiano Ronaldo", "Lionel Messi", "Neymar", "Kylian Mbappé", "Mohamed Salah", "Lamine Yamal", "Erling Haaland", "LeBron James", "Stephen Curry"]

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        OnboardStepChrome(step: 3, title: L.s("Favourite players"), subtitle: L.s("Get an alert when they score, see red, or get their rating at full time."),
                          count: store.prefs.followedPlayers.count, nextTitle: L.s("Done"), query: $query, prompt: L.s("Search any player"),
                          onBack: onBack, onSkip: onSkip, onNext: onNext) {
            if q.count < 2 {
                if !store.prefs.followedPlayers.isEmpty {
                    OnboardSection(title: L.s("Your Players"))
                    ForEach(store.prefs.followedPlayers) { p in FollowHitRow(hit: FollowHit(player: p)) }
                }
                // Build 41 (owner IMG_9183): personal first — the picked teams' key players, then the starred leagues'
                // top scorers / leaders, then the global Popular list; no player twice, real data only.
                let personal = { _ = tick; return PlayerSuggest.sections(store.prefs) }()
                if !personal.teams.isEmpty {
                    OnboardSection(title: L.s("From your teams"))
                    ForEach(personal.teams) { h in FollowHitRow(hit: h) }
                }
                if !personal.leagues.isEmpty {
                    OnboardSection(title: L.s("From your leagues"))
                    ForEach(personal.leagues) { h in FollowHitRow(hit: h) }
                }
                OnboardSection(title: L.s("Popular"))
                if suggested.isEmpty { ForEach(0..<5, id: \.self) { _ in SkeletonRow() } }
                ForEach(popular(excluding: personal)) { h in FollowHitRow(hit: h) }
            } else {
                OnboardSection(title: L.s("Results"))
                if hits.isEmpty {
                    if searching { ForEach(0..<4, id: \.self) { _ in SkeletonRow() } }
                    else { Text(L.s("No players found")).font(.rounded(16, .semibold)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity).padding(.vertical, 21.5) }
                }
                ForEach(hits) { h in FollowHitRow(hit: h) }
            }
        }
        .task(id: q) {
            guard q.count >= 2 else { hits = []; searching = false; return }
            // Build 9: on-device index first (every keystroke), then soccer relay + other sports after 250 ms.
            SearchIndex.shared.warm()
            let local = SearchIndex.shared.searchPlayers(q, limit: 12, followedTeams: Set(store.prefs.followedTeams.map(\.teamId)))
                .map { FollowHit(player: PlayerQuery.hit($0).followed) }
            if !local.isEmpty { hits = local }
            searching = true
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let r = await PlayerSearch.search(q)
            guard !Task.isCancelled else { return }
            var seen = Set(local.map(\.id))
            // Build 13: one ranking over both answers (messi → Lionel Messi first).
            let followed = Set(store.prefs.followedTeams.map(\.teamId))
            hits = PlayerRank.sort(local + r.filter { seen.insert($0.id).inserted }, query: q, name: \.player.name,
                                   followed: { h in h.player.teamId.map(followed.contains) ?? false },
                                   rank: { h in h.player.source == "fm" ? (SearchIndex.shared.player(id: h.player.playerId)?.rank ?? 9999) : 300 })
            searching = false
        }
        .task {
            // Build 41: the personal sections' data (usually already fetched during the teams step).
            PlayerSuggest.prefetch(store)
            for k in store.prefs.followedLeagues where PlayerSuggest.usLeagues.contains(k) { await PlayerSuggest.loadUS(k); tick += 1 }
        }
        .task {
            guard suggested.isEmpty else { return }
            var out: [FollowHit] = []
            for name in Self.suggestions {
                if let first = await PlayerSearch.search(name).first(where: { $0.player.name.localizedCaseInsensitiveContains(name.split(separator: " ").last.map(String.init) ?? name) }) {
                    out.append(first)
                    suggested = out
                }
            }
        }
        #if DEBUG
        .onAppear { if let s = UserDefaults.standard.string(forKey: "onbq") { query = s } }
        #endif
    }
}

extension PlayerPickStep {
    /// Build 41: the global list minus anyone followed or already shown in the personal sections (id or name).
    func popular(excluding personal: PlayerSuggest.Sections) -> [FollowHit] {
        let shown: [FollowHit] = personal.teams + personal.leagues
        var ids = Set<String>(shown.map(\.id)), names = Set<String>(shown.map { PlayerSuggest.fold($0.player.name) })
        for p in store.prefs.followedPlayers { ids.insert(p.id); names.insert(PlayerSuggest.fold(p.name)) }
        return suggested.filter { (h: FollowHit) -> Bool in !ids.contains(h.id) && !names.contains(PlayerSuggest.fold(h.player.name)) }
    }
}

/// Grey placeholder row while a search runs (never a spinner on its own).
struct SkeletonRow: View {
    var body: some View {
        HStack(spacing: 12.5) {
            Circle().fill(Color.white.opacity(0.07)).frame(width: 46.5, height: 46.5)
            VStack(alignment: .leading, spacing: 6.0) {
                RoundedRectangle(cornerRadius: 3.5).fill(Color.white.opacity(0.08)).frame(width: 135, height: 12.5)
                RoundedRectangle(cornerRadius: 3.5).fill(Color.white.opacity(0.05)).frame(width: 90, height: 10)
            }
            Spacer()
        }
        .padding(.vertical, 5.5)
        .accessibilityHidden(true)
    }
}
