import SwiftUI

// MARK: - C5 menu (approved 2026-11-29, i20-menu 30/31/34/36)
//
// A glass popover that grows out of the header pill. It only CONTROLS navigation: picking anything closes it and
// switches the main screen behind (no content inside the popover). Top: avatar + name, gear (Settings), Edit
// (Customize: follow / reorder / hide leagues, teams and players: one place for all of it). Then the search pill,
// the swipeable row of 16 round section buttons (4 per page, page dots), My Teams, and Your leagues (live first
// highlighted with a coral edge), ending with All leagues.

struct C5Menu: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var page = 0
    private var status: LeagueStatus { LeagueStatus.shared }

    private var nick: String { PredictStore.shared.nickname.trimmingCharacters(in: .whitespaces) }
    private var initials: String {
        let parts = nick.split(separator: " ")
        let s = parts.prefix(2).compactMap(\.first).map(String.init).joined()
        return s.isEmpty ? "i20" : s.uppercased()
    }

    var body: some View {
        VStack(spacing: 0) {
            top
            searchPill
            quickRow
            Rectangle().fill(Color.white.opacity(0.09)).frame(height: 0.5).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 0) {
                    myTeamsRow
                    leagues
                }
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 330)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
        .padding(.horizontal, 8).padding(.top, 10).padding(.bottom, 6)
        .frame(maxWidth: 370)
        .i20Glass(RoundedRectangle(cornerRadius: 28, style: .continuous), tint: Color(hex: "1D252A").opacity(0.55))
        .shadow(color: .black.opacity(0.5), radius: 34, y: 18)
        .task {
            await status.refresh()
            // The next date under a quiet league ("Tue, Dec 8 · 8:00 PM") instead of just its sport.
            for k in store.prefs.followedLeagues.prefix(12) where store.games(k, .today).allSatisfy({ $0.state != .pre }) && store.games(k, .upcoming).isEmpty {
                await store.loadScoreboard(k, .upcoming)
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: top

    private var top: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(AngularGradient(colors: [DS.mint, DS.sky, DS.lilac, DS.champagne, DS.mint], center: .center, startAngle: .degrees(210), endAngle: .degrees(570)))
                    .frame(width: 44, height: 44)
                Circle().fill(Color(hex: "2A343A")).frame(width: 40, height: 40)
                Text(initials).font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(DS.pearl)
                    .lineLimit(1).minimumScaleFactor(0.6).frame(width: 34)
            }
            Text(nick.isEmpty ? "i20 Sport" : nick).font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.slate).lineLimit(1)
            Spacer(minLength: 4)
            Button { router.go(.settings) } label: {
                Glyph(name: "settings", size: 21).foregroundStyle(DS.pearl)
                    .frame(width: 42, height: 42).contentShape(Circle())
                    .i20Glass(Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.s("Settings"))
            Button { router.go(.customize) } label: {
                Text(L.s("Edit")).font(.system(size: 15, weight: .semibold)).foregroundStyle(DS.pearl)
                    .padding(.horizontal, 16).frame(height: 42).contentShape(Capsule())
                    .i20Glass(Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6).padding(.bottom, 10)
    }

    private var searchPill: some View {
        Button { router.go(.search) } label: {
            HStack(spacing: 10) {
                Glyph(name: "search", size: 19)
                Text(L.s("Teams, players, leagues")).font(.system(size: 15.5)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(DS.slate)
            .padding(.horizontal, 16).frame(height: 48)
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(Capsule().stroke(Color.white.opacity(0.07), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6).padding(.bottom, 10)
    }

    // MARK: quick row (16 sections, 4 per page)

    private var pages: [[MainSection]] {
        stride(from: 0, to: MainSection.quick.count, by: 4).map { Array(MainSection.quick[$0..<min($0 + 4, MainSection.quick.count)]) }
    }

    private var quickRow: some View {
        VStack(spacing: 7) {
            TabView(selection: $page) {
                ForEach(Array(pages.enumerated()), id: \.offset) { i, items in
                    HStack(spacing: 0) {
                        ForEach(items, id: \.self) { s in quick(s).frame(maxWidth: .infinity) }
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 80)
            HStack(spacing: 5) {
                ForEach(0..<pages.count, id: \.self) { i in
                    Capsule().fill(i == page ? DS.pearl.opacity(0.85) : Color.white.opacity(0.2))
                        .frame(width: i == page ? 14 : 5, height: 5)
                }
            }
            .animation(DS.Motion.move, value: page)
            .accessibilityHidden(true)
        }
        .onAppear {
            // Open on the page that holds the current section.
            if let i = MainSection.quick.firstIndex(of: router.main) { page = i / 4 }
        }
    }

    private var anyLive: Bool { store.prefs.homeLeagues.contains { status.live($0, store: store) > 0 } }

    private func quick(_ s: MainSection) -> some View {
        let on = router.main == s || (s == .home && router.main == .myTeams)
        let tint = Color(hex: s.tintHex)
        return Button { router.go(s) } label: {
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [tint.opacity(on ? 0.55 : 0.34), tint.opacity(on ? 0.26 : 0.16)],
                                                 center: UnitPoint(x: 0.3, y: 0.2), startRadius: 0, endRadius: 40))
                    Circle().stroke(tint.opacity(on ? 0.95 : 0.22), lineWidth: on ? 1.5 : 1)
                    Glyph(name: s.glyph, size: 24, on: on).foregroundStyle(DS.pearl)
                }
                .frame(width: 52, height: 52)
                .shadow(color: on ? tint.opacity(0.38) : .clear, radius: 8)
                .overlay(alignment: .topTrailing) {
                    if s == .home, anyLive {
                        Circle().fill(DS.coral).frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Color(hex: "1D252A"), lineWidth: 2.5))
                            .offset(x: -1, y: 1)
                    }
                }
                Text(s.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(on ? DS.pearl : DS.mist)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityLabel(s.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: My Teams

    private var nextMine: Game? {
        let now = Date()
        let all = (store.myTeamsGames(.today) + store.myTeamsGames(.upcoming))
        return all.first(where: { $0.isLive }) ?? all.filter { $0.state == .pre && $0.date > now }.sorted { $0.date < $1.date }.first
    }

    /// The followed teams' own schedules (loaded by Home's My Teams card): the next game beyond the scoreboard window.
    private var nextFromTeamPages: Game? {
        let now = Date()
        return store.prefs.followedTeams.compactMap { t in store.teamPage(t.leagueKey, t.teamId)?.schedule.first { $0.state == .pre && $0.date > now } }
            .sorted { $0.date < $1.date }.first
    }

    private var lastFromTeamPages: (FollowedTeam, Game)? {
        store.prefs.followedTeams.compactMap { t -> (FollowedTeam, Game)? in
            store.teamPage(t.leagueKey, t.teamId)?.schedule.last { $0.state == .post }.map { (t, $0) }
        }.max { $0.1.date < $1.1.date }
    }

    private var myTeamsRow: some View {
        let teams = store.prefs.followedTeams
        return Button { router.go(.myTeams) } label: {
            HStack(spacing: 10) {
                HStack(spacing: -9) {
                    if teams.isEmpty {
                        Glyph(name: "star_on", size: 18).foregroundStyle(DS.champagne)
                            .frame(width: 26, height: 26).background(Circle().fill(Color(hex: "2A343A")))
                    }
                    ForEach(teams.prefix(3)) { t in
                        TeamLogo(url: t.logoURL, size: 17, fallbackText: t.abbreviation)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color(hex: "2A343A")))
                            .overlay(Circle().stroke(Color(hex: "1D252A"), lineWidth: 2))
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        Text(L.s("My Teams")).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(DS.pearl)
                        if !teams.isEmpty {
                            Text("\(teams.count)").font(.num(11.5, .bold)).foregroundStyle(DS.champagne)
                                .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18)
                                .background(Capsule().fill(DS.champagne.opacity(0.16)))
                        }
                    }
                    Text(nextLine).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DS.slate).lineLimit(1)
                }
                Spacer(minLength: 0)
                Glyph(name: "chev", size: 16).foregroundStyle(DS.slate)
            }
            .padding(.horizontal, 10).frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(router.main == .myTeams ? Color.white.opacity(0.10) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }

    private var nextLine: String {
        if store.prefs.followedTeams.isEmpty { return L.s("Follow your teams") }
        guard let g = nextMine ?? nextFromTeamPages else {
            // No game ahead in the feeds yet: the last result instead of "No games today".
            if let tl = lastFromTeamPages, let me = tl.1.competitors.first(where: { $0.id == tl.0.teamId }),
               let opp = tl.1.competitors.first(where: { $0.id != tl.0.teamId }) {
                return tl.0.displayName + " · " + L.s("Last:") + " \u{2066}\(me.score ?? "0")–\(opp.score ?? "0")\u{2069} " + opp.displayShort
            }
            return L.s("No games today")
        }
        let mine = g.competitors.first { c in store.prefs.isFollowing(teamId: c.id, leagueKey: g.leagueKey) }
        let who = mine?.displayShort ?? g.name
        if g.isLive { return who + " · " + L.s("Live") }
        let day = Calendar.current.isDateInToday(g.date) ? L.s("Today") : GameText.shortDate(g.date)
        return who + " · " + day + " " + GameText.time(g.date)
    }

    // MARK: leagues

    private var leagues: some View {
        let keys = store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }
        // Live leagues first, then the user's order.
        let sorted = keys.filter { status.live($0, store: store) > 0 } + keys.filter { status.live($0, store: store) == 0 }
        let liveN = keys.filter { status.live($0, store: store) > 0 }.count
        return VStack(spacing: 0) {
            HStack {
                Text(L.s("Your leagues")).overlineStyle()
                Spacer()
                if liveN > 0 {
                    HStack(spacing: 5) {
                        LiveDot(size: 6)
                        Text(L.f("%d live", liveN)).font(.system(size: 11.5, weight: .bold)).foregroundStyle(DS.coralText)
                    }
                    .padding(.horizontal, 8).frame(height: 20)
                    .background(Capsule().fill(DS.coral.opacity(0.14)))
                }
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4)
            ForEach(Array(sorted.enumerated()), id: \.element) { i, k in
                if let l = LeagueCatalog.league(k) {
                    if i > 0 { Rectangle().fill(Color.white.opacity(0.075)).frame(height: 0.5).padding(.leading, 54).padding(.trailing, 12) }
                    leagueRow(l)
                }
            }
            Rectangle().fill(Color.white.opacity(0.075)).frame(height: 0.5).padding(.leading, 54).padding(.trailing, 12)
            Button { router.go(.search) } label: {
                HStack(spacing: 12) {
                    Glyph(name: "leagues", size: 20).foregroundStyle(DS.mint).frame(width: 30, height: 30)
                    Text(L.s("All leagues")).font(.system(size: 16, weight: .semibold)).foregroundStyle(DS.pearl)
                    Spacer(minLength: 0)
                    Glyph(name: "chev", size: 15).foregroundStyle(DS.slate)
                }
                .padding(.horizontal, 12).frame(minHeight: 50).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
        }
    }

    private func leagueRow(_ l: LeagueDef) -> some View {
        let live = status.live(l.key, store: store)
        let on = router.main == .league(l.key)
        return Button { router.go(.league(l.key)) } label: {
            HStack(spacing: 12) {
                LeagueLogo(league: l, size: 26).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    FadingText(text: l.name(L.language), font: .system(size: 16, weight: .semibold))
                    Text(statusLine(l, live: live)).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(live > 0 ? Color(hex: "FF6A60") : DS.pearl.opacity(0.42)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).frame(minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(on ? Color.white.opacity(0.10) : .clear))
            .overlay(alignment: .leading) {
                if live > 0 {
                    Capsule().fill(LinearGradient(colors: [Color(hex: "FF7A70"), DS.coral], startPoint: .top, endPoint: .bottom))
                        .frame(width: 2.5).padding(.vertical, 13).padding(.leading, 2)
                        .shadow(color: DS.coral.opacity(0.45), radius: 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }

    private func statusLine(_ l: LeagueDef, live: Int) -> String {
        if live > 0 { return live == 1 ? L.s("Live · 1 game") : L.f("Live · %d games", live) }
        if LeagueCatalog.isResultsOnly(l.key) { return L.s("Results only") }
        if let g = store.games(l.key, .today).filter({ $0.state == .pre }).sorted(by: { $0.date < $1.date }).first {
            return L.s("Today") + " · " + GameText.time(g.date)
        }
        if status.offseason(l.key, store: store) { return L.s("Offseason") }
        if let g = store.games(l.key, .upcoming).filter({ $0.state == .pre }).sorted(by: { $0.date < $1.date }).first {
            return GameText.shortDate(g.date) + " · " + GameText.time(g.date)
        }
        return LeagueStatus.sportTag(l) ?? L.s(l.group)
    }
}
