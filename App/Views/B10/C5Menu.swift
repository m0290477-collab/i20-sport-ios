import SwiftUI

// MARK: - C5 menu (approved 2026-11-29, i20-menu 30/31/34/36)
//
// A glass popover that grows out of the header pill. It only CONTROLS navigation: picking anything closes it and
// switches the main screen behind (no content inside the popover). Top: avatar + name, gear (Settings), Edit
// (Customize: follow / reorder / hide leagues, teams and players: one place for all of it). Then the search pill,
// the swipeable row of round section buttons (8 since build 11: 2 pages of 4, page dots only when paged), My Teams, and Your leagues (live first
// highlighted with a coral edge), ending with All leagues.

// MARK: - C5 menu, build 11: the owner's glass mockup 34_C5_glass (i20-menu/gen/c5.py + h3.py, 440-pt phone) at
// its own measurements: panel 278 wide, 12 from the right edge, 30 corners, green-tinted glass; 44 avatar ring;
// 48 search field; 52 circles on a 58 step (4 + a peek, page dots when paged); Home and My Teams as 52-high glass
// cards; league rows 52 high, 16.5 / 12.5 type, coral bar on live rows. Home is a card (not a circle).

struct C5Menu: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var page: Int? = 0
    private var status: LeagueStatus { LeagueStatus.shared }

    // Mockup numbers.
    private enum M {
        static let width: CGFloat = 278
        static let radius: CGFloat = 30
        static let maxHeight: CGFloat = 765
        static let step: CGFloat = 58
        static let circle: CGFloat = 52
        static let popBG = Color(hex: "1E2B29")
        static let t2 = Color(hex: "B4BEC2")
        static let t3 = Color(hex: "94A0A5")
        static let field = Color(hex: "AEB8BC")
    }

    private var nick: String { PredictStore.shared.nickname.trimmingCharacters(in: .whitespaces) }
    private var initials: String {
        let parts = nick.split(separator: " ")
        let s = parts.prefix(2).compactMap(\.first).map(String.init).joined()
        return s.isEmpty ? "i20" : s.uppercased()
    }

    /// The fixed part above the leagues list: padding 10 + top 44 + 10 + search 62 + circles 79 + dots 12 + divider 16 + cards 112.
    private var listMax: CGFloat {
        let screen = UIScreen.main.bounds.height
        let pop = min(M.maxHeight, screen - 118 - 34)
        return max(200, pop - 345)
    }

    var body: some View {
        VStack(spacing: 0) {
            top
            searchPill
            quickRow
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)
            ScrollView {
                VStack(spacing: 0) {
                    homeRow
                    myTeamsRow.padding(.top, 8)
                    leagues
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: listMax)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88), .init(color: .black.opacity(0.03), location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
        .padding(.horizontal, 8).padding(.top, 10)
        .frame(width: M.width)
        .background(
            RoundedRectangle(cornerRadius: M.radius, style: .continuous)
                .fill(LinearGradient(stops: [.init(color: Color(red: 40/255, green: 60/255, blue: 54/255).opacity(0.58), location: 0),
                                             .init(color: Color(red: 22/255, green: 32/255, blue: 32/255).opacity(0.70), location: 0.45),
                                             .init(color: Color(red: 18/255, green: 26/255, blue: 28/255).opacity(0.76), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
        )
        .overlay(
            RoundedRectangle(cornerRadius: M.radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.42), Color.white.opacity(0.12), Color.white.opacity(0.06), Color(red: 160/255, green: 1, blue: 215/255).opacity(0.22)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
                .allowsHitTesting(false)
        )
        .i20Glass(RoundedRectangle(cornerRadius: M.radius, style: .continuous), tint: Color(hex: "1E3A31").opacity(0.45))
        .shadow(color: .black.opacity(0.55), radius: 35, y: 30)
        .shadow(color: .black.opacity(0.30), radius: 11, y: 8)
        .task {
            await status.refresh()
            // The next date under a quiet league ("Tue, Dec 8 · 8:00 PM") instead of just its sport.
            for k in store.prefs.followedLeagues.prefix(12) where store.games(k, .today).allSatisfy({ $0.state != .pre }) && store.games(k, .upcoming).isEmpty {
                await store.loadScoreboard(k, .upcoming)
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: top (avatar ring 44 · name 14 · gear 38 · Edit 16 mint)

    private var top: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(AngularGradient(colors: [DS.mint, DS.sky, DS.lilac, DS.champagne, DS.mint], center: .center, startAngle: .degrees(210), endAngle: .degrees(570)))
                    .frame(width: 44, height: 44)
                Circle().fill(LinearGradient(colors: [Color(hex: "5B6A72"), Color(hex: "3A464D")], startPoint: .top, endPoint: .bottom))
                    .frame(width: 40.5, height: 40.5)
                    .overlay(Circle().stroke(M.popBG, lineWidth: 2))
                Text(initials).font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(DS.pearl)
                    .lineLimit(1).minimumScaleFactor(0.6).frame(width: 34)
            }
            Text(nick.isEmpty ? "i20 Sport" : nick).font(.system(size: 14, weight: .semibold)).foregroundStyle(M.field).lineLimit(1)
            Spacer(minLength: 4)
            Button { router.go(.settings) } label: {
                Glyph(name: "settings", size: 22).foregroundStyle(DS.mist)
                    .frame(width: 38, height: 38).contentShape(Circle())
            }
            .buttonStyle(PressableRowStyle())
            .accessibilityLabel(L.s("Settings"))
            Button { router.go(.customize) } label: {
                Text(L.s("Edit")).font(.system(size: 16, weight: .semibold)).foregroundStyle(DS.mint)
                    .padding(.horizontal, 6).frame(height: 38).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
        }
        .padding(.horizontal, 6).padding(.bottom, 10)
    }

    // MARK: search field (48 high, 24 corners)

    private var searchPill: some View {
        Button { router.go(.search) } label: {
            HStack(spacing: 10) {
                Glyph(name: "search", size: 19)
                Text(L.s("Teams, players, leagues")).font(.system(size: 15.5)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(M.field)
            .padding(.horizontal, 16).frame(height: 48)
            .background(Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.10)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 12)
    }

    // MARK: quick circles (52 on a 58 step; swipe by 4, the next one peeks)

    private var pages: [[MainSection]] {
        stride(from: 0, to: MainSection.quick.count, by: 4).map { Array(MainSection.quick[$0..<min($0 + 4, MainSection.quick.count)]) }
    }

    private var quickRow: some View {
        VStack(spacing: 7) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(Array(pages.enumerated()), id: \.offset) { i, items in
                        HStack(spacing: 0) { ForEach(items, id: \.self) { s in quick(s).frame(width: M.step) } }
                            .frame(width: M.step * 4, alignment: .leading)
                            .id(i)
                    }
                }
                .scrollTargetLayout()
                .padding(.leading, 2)
                .padding(.trailing, M.width - 16 - M.step * 4 - 2)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $page)
            .frame(height: 79)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.865),
                                         .init(color: .black.opacity(0.28), location: 0.93), .init(color: .clear, location: 0.98)],
                                 startPoint: .leading, endPoint: .trailing))
            if pages.count > 1 {
                HStack(spacing: 5) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        Capsule().fill(i == (page ?? 0) ? DS.pearl.opacity(0.85) : Color.white.opacity(0.2))
                            .frame(width: i == (page ?? 0) ? 14 : 5, height: 5)
                    }
                }
                .animation(DS.Motion.move, value: page)
                .accessibilityHidden(true)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear {
            // Open on the page that holds the current section.
            if let i = MainSection.quick.firstIndex(of: router.main) { page = i / 4 }
        }
    }

    private var anyLive: Bool { store.prefs.homeLeagues.contains { status.live($0, store: store) > 0 } }
    private var liveGames: Int { store.prefs.homeLeagues.reduce(0) { $0 + status.live($1, store: store) } }

    private enum Badge { case count(Int), dot }
    private func badge(_ s: MainSection) -> Badge? {
        switch s {
        case .moments: return liveGames > 0 ? .count(liveGames) : nil        // live games making moments now
        case .predict: return anyLive ? .dot : nil
        default: return nil
        }
    }

    private func quick(_ s: MainSection) -> some View {
        let on = router.main == s
        let tint = Color(hex: s.tintHex)
        return Button { router.go(s) } label: {
            VStack(spacing: 7) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [tint.opacity(on ? 0.62 : 0.40), tint.opacity(on ? 0.28 : 0.14)],
                                                 center: UnitPoint(x: 0.3, y: 0.15), startRadius: 0, endRadius: 38))
                    // Specular top + rim, as the mockup's glass circles.
                    Circle().fill(RadialGradient(colors: [Color.white.opacity(0.30), .clear], center: UnitPoint(x: 0.35, y: 0.08), startRadius: 0, endRadius: 26))
                    Circle().strokeBorder(on ? tint.opacity(0.9) : tint.opacity(0.45), lineWidth: on ? 1.5 : 0.5)
                    Circle().strokeBorder(Color.white.opacity(0.42), lineWidth: 0.5).mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .center))
                    Glyph(name: s.glyph, size: 24, on: on).foregroundStyle(Color(hex: "F6F8F7"))
                }
                .frame(width: M.circle, height: M.circle)
                .shadow(color: on ? tint.opacity(0.40) : .black.opacity(0.22), radius: on ? 9 : 5, y: on ? 0 : 4)
                .overlay(alignment: .topTrailing) {
                    switch badge(s) {
                    case .count(let n):
                        Text("\(n)").font(.system(size: 10.5, weight: .heavy)).monospacedDigit().foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                            .background(Capsule().fill(Color(hex: "D4251B")))
                            .overlay(Capsule().stroke(M.popBG, lineWidth: 2.5))
                            .offset(x: 4, y: -3)
                    case .dot:
                        Circle().fill(DS.coral).frame(width: 11, height: 11)
                            .overlay(Circle().stroke(M.popBG, lineWidth: 2.5))
                            .shadow(color: DS.coral.opacity(0.7), radius: 5)
                            .offset(x: -1, y: 1)
                    case nil: EmptyView()
                    }
                }
                Text(s.title).font(.system(size: 11, weight: .semibold)).tracking(-0.2).foregroundStyle(on ? DS.pearl : M.t2)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .padding(.top, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityLabel(s.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: glass cards (Home above My Teams; 52 high, 18 corners)

    private func glassCard<V: View>(on: Bool, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .padding(.leading, 10).padding(.trailing, 6).frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(on ? 0.14 : 0.08), Color.white.opacity(on ? 0.07 : 0.03)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0.09)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6))
            .padding(.horizontal, 2)
            .contentShape(Rectangle())
    }

    private var homeLine: String {
        if liveGames > 0 { return liveGames == 1 ? L.s("Live · 1 game") : L.f("Live · %d games", liveGames) }
        let n = store.prefs.homeLeagues.reduce(0) { $0 + store.games($1, .today).count }
        return n > 0 ? L.s("Today") + " · " + L.f("%d games", n) : L.s("Today")
    }

    private var homeRow: some View {
        let on = router.main == .home
        return Button { router.go(.home) } label: {
            glassCard(on: on) {
                HStack(spacing: 10) {
                    Glyph(name: "home", size: 18, on: true).foregroundStyle(DS.mint)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(DS.mint.opacity(on ? 0.26 : 0.16)))
                        .overlay(Circle().stroke(DS.mint.opacity(on ? 0.7 : 0.25), lineWidth: on ? 1.2 : 0.6))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(L.s("Home")).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(DS.pearl)
                            if liveGames > 0 {
                                HStack(spacing: 4) {
                                    LiveDot(size: 6)
                                    Text("\(liveGames)").font(.num(11.5, .bold)).foregroundStyle(Color(hex: "FFA59C"))
                                }
                                .padding(.horizontal, 6).frame(minHeight: 18)
                                .background(Capsule().fill(DS.coral.opacity(0.16)))
                            }
                        }
                        Text(homeLine).font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(liveGames > 0 ? Color(hex: "FF8A80") : M.t3).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Glyph(name: "chev", size: 16).foregroundStyle(M.t3)
                }
            }
        }
        .buttonStyle(PressableRowStyle())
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
        let on = router.main == .myTeams
        return Button { router.go(.myTeams) } label: {
            glassCard(on: on) {
                HStack(spacing: 10) {
                    HStack(spacing: -9) {
                        if teams.isEmpty {
                            Glyph(name: "star_on", size: 16).foregroundStyle(DS.champagne)
                                .frame(width: 24, height: 24).background(Circle().fill(Color(hex: "2A343A")))
                        }
                        ForEach(teams.prefix(3)) { t in
                            TeamLogo(url: t.logoURL, size: 17, fallbackText: t.abbreviation)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color(hex: "2A343A")))
                                .overlay(Circle().stroke(M.popBG, lineWidth: 2))
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            Text(L.s("My Teams")).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(DS.pearl)
                            if !teams.isEmpty {
                                Text("\(teams.count)").font(.system(size: 11.5, weight: .bold)).foregroundStyle(DS.champagne)
                                    .padding(.horizontal, 6).frame(minWidth: 18, minHeight: 18)
                                    .background(Capsule().fill(DS.champagne.opacity(0.16)))
                            }
                        }
                        nextText.font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Glyph(name: "chev", size: 16).foregroundStyle(M.t3)
                }
            }
        }
        .buttonStyle(PressableRowStyle())
    }

    /// "Real Madrid · Today 12:00": the team in the brighter grey, the rest quieter (mockup).
    private var nextText: Text {
        let line = nextLine
        if let r = line.range(of: " · ") {
            return Text(String(line[..<r.lowerBound])).foregroundStyle(M.t2) + Text(String(line[r.lowerBound...])).foregroundStyle(M.t3)
        }
        return Text(line).foregroundStyle(M.t3)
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
                Text(L.s("Your leagues")).font(.system(size: 11.5, weight: .bold)).tracking(L.isArabic ? 0 : 0.92)
                    .textCase(.uppercase).foregroundStyle(M.t3)
                Spacer()
                if liveN > 0 {
                    HStack(spacing: 5) {
                        LiveDot(size: 6)
                        Text(L.f("%d live", liveN)).font(.system(size: 11.5, weight: .bold)).foregroundStyle(Color(hex: "FFA59C"))
                    }
                    .padding(.horizontal, 8).frame(height: 20)
                    .background(Capsule().fill(LinearGradient(colors: [Color(hex: "FF786C").opacity(0.28), DS.coral.opacity(0.12)], startPoint: .top, endPoint: .bottom)))
                    .overlay(Capsule().strokeBorder(Color(hex: "FF786C").opacity(0.28), lineWidth: 0.5))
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
                    Glyph(name: "leagues", size: 20).foregroundStyle(DS.mint).frame(width: 28, height: 28)
                    Text(L.s("All leagues")).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(DS.pearl)
                    Spacer(minLength: 0)
                    Glyph(name: "chev", size: 15).foregroundStyle(DS.slate)
                }
                .padding(.horizontal, 12).frame(minHeight: 52).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
        }
    }

    private func leagueRow(_ l: LeagueDef) -> some View {
        let live = status.live(l.key, store: store)
        let on = router.main == .league(l.key)
        return Button { router.go(.league(l.key)) } label: {
            HStack(spacing: 14) {
                LeagueLogo(league: l, size: 26).frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.name(L.language)).font(.system(size: 16.5, weight: .semibold)).tracking(-0.16).foregroundStyle(DS.pearl)
                        .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        if live > 0 {
                            Circle().fill(DS.coral).frame(width: 6, height: 6)
                                .background(Circle().fill(DS.coral.opacity(0.18)).frame(width: 12, height: 12))
                        }
                        Text(statusLine(l, live: live)).font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(live > 0 ? Color(hex: "FF6A60") : DS.pearl.opacity(0.42)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 52)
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
