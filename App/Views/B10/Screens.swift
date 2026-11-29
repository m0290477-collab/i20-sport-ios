import SwiftUI

// MARK: - Build 10 main screens that did not exist as screens before (menu quick buttons)

/// Turns an older "present a sheet when this is set" state into a push / section switch: whenever `item` is set,
/// `perform` runs and the item is cleared again (so the same value can be picked twice).
struct PushOnSet<T: Equatable>: ViewModifier {
    @Binding var item: T?
    let perform: (T) -> Void
    func body(content: Content) -> some View {
        content.onChange(of: item) { _, v in
            guard let v else { return }
            perform(v)
            item = nil
        }
    }
}

struct PushOnTrue: ViewModifier {
    @Binding var flag: Bool
    let perform: () -> Void
    func body(content: Content) -> some View {
        content.onChange(of: flag) { _, v in
            guard v else { return }
            perform()
            flag = false
        }
    }
}

extension View {
    func pushOnSet<T: Equatable>(_ item: Binding<T?>, perform: @escaping (T) -> Void) -> some View {
        modifier(PushOnSet(item: item, perform: perform))
    }
    func pushOnTrue(_ flag: Binding<Bool>, perform: @escaping () -> Void) -> some View {
        modifier(PushOnTrue(flag: flag, perform: perform))
    }
}

/// Opens a favourite player's profile (soccer players are looked up in the player directory first).
@MainActor
enum PlayerOpener {
    static func open(_ p: FollowedPlayer, store: DataStore, router: Router) {
        Haptics.tap()
        if p.source == "espn", let k = p.leagueKey {
            router.push(PlayerRef(leagueKey: k, athleteId: p.playerId, name: p.name))
            return
        }
        Task {
            if let ref = await PlayerSearch.profileRef(for: p) { router.push(ref) }
            else if let g = store.todayGame(for: p) { router.open(store.games(g.leagueKey, .today), at: g) }
            else { ToastCenter.shared.show(L.s("Profile not available yet"), symbol: "person.fill", anchor: .center) }
        }
    }
}

// MARK: My Players

struct MyPlayersScreen: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var adding = false

    var body: some View {
        let players = store.prefs.followedPlayers
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                MainTitle(title: L.s("My Players"), glyph: "shirt", tint: Color(hex: "FF7A70"),
                          subtitle: players.isEmpty ? L.s("Follow players to see their games, goals and ratings here.") : L.f("%d players", players.count))
                if !players.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(players.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { Rectangle().fill(DS.separator).frame(height: 1).padding(.leading, 76) }
                            row(p)
                        }
                    }
                    .padding(.vertical, 6)
                    .glassCard()
                }
                if adding || players.isEmpty {
                    PlayerPickStep(onBack: nil, onNext: { withAnimation(DS.Motion.move) { adding = false } })
                        .frame(minHeight: 520)
                        .glassCard()
                } else {
                    Button { withAnimation(DS.Motion.move) { adding = true } } label: {
                        HStack(spacing: 8) {
                            Glyph(name: "plus", size: 18)
                            Text(L.s("Add players")).font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(DS.pearl)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .contentShape(Capsule())
                        .i20Glass(Capsule(), tint: DS.emerald.opacity(0.4), interactive: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
    }

    private func row(_ p: FollowedPlayer) -> some View {
        let g = store.todayGame(for: p)
        return Button { PlayerOpener.open(p, store: store, router: router) } label: {
            HStack(spacing: 12) {
                PlayerAvatar(player: p, size: 52, ring: g?.isLive == true ? DS.coral : Color.white.opacity(0.14))
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1)
                    Text([p.team, p.position].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(DS.mist).lineLimit(1)
                    if let g {
                        Text(g.isLive ? L.s("Live now") : (g.state == .post ? L.s("Played today") : L.s("Today") + " " + GameText.time(g.date)))
                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(g.isLive ? DS.coralText : DS.slate)
                    }
                }
                Spacer(minLength: 0)
                Glyph(name: "chev", size: 15).foregroundStyle(DS.slate)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
        .contextMenu {
            Button(role: .destructive) { withAnimation(Theme.spring) { store.togglePlayer(p) } } label: { Label(L.s("Unfollow"), systemImage: "star.slash") }
        }
    }
}

// MARK: Rivalries (legends head-to-heads, grouped by sport)

struct RivalriesScreen: View {
    @Environment(LegendsStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let rivals = store.matchups
        let sportIds = rivals.compactMap { store.legends[$0.a]?.sport }
        var seen = Set<String>()
        let order = sportIds.filter { seen.insert($0).inserted }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                MainTitle(title: L.s("Rivalries"), glyph: "bolt", tint: DS.champagne,
                          subtitle: L.f("%d great rivalries", rivals.count), tip: .legends)
                ForEach(order, id: \.self) { sid in
                    Text(sportName(sid)).overlineStyle(DS.champagne).padding(.top, 8)
                    ForEach(rivals.filter { store.legends[$0.a]?.sport == sid }) { m in
                        Button { router.push(m) } label: { RivalryCard(matchup: m) }.buttonStyle(PressableRowStyle())
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .task { await store.refreshLive() }
    }

    private func sportName(_ id: String) -> String {
        guard let s = store.file?.sports.first(where: { $0.id == id }) else { return id.capitalized }
        return L.isArabic ? s.ar : s.en
    }
}

// MARK: On this day

struct OnThisDayScreen: View {
    @Environment(LegendsStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let events = store.onThisDay()
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                MainTitle(title: L.s("On this day"), glyph: "clock", tint: DS.amber, subtitle: GameText.longDate(Date()))
                if events.isEmpty {
                    // Never an empty screen: today's legend instead.
                    if let l = store.all.first {
                        Text(L.s("Nothing on this date yet. Meet a legend instead:")).font(.system(size: 15, weight: .medium)).foregroundStyle(DS.mist)
                        Button { router.push(DetailRoute.legend(l.id)) } label: { LegendListCard(legend: l) }.buttonStyle(PressableRowStyle())
                    }
                } else {
                    OnThisDayCard()
                        .padding(16)
                        .glassCard(tint: DS.amber.opacity(0.18))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: Widget (how to add)

struct WidgetHowToScreen: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                MainTitle(title: L.s("Widget"), glyph: "pin", tint: DS.lilac,
                          subtitle: L.s("Scores on your Home Screen and Lock Screen."), tip: .widgets)
                step(1, L.s("Touch and hold an empty spot on your Home Screen until the apps jiggle."))
                step(2, L.s("Tap Edit, then Add Widget, and search for i20 Sport."))
                step(3, L.s("Pick My Team, Today or League table, choose a size, and tap Add Widget."))
                step(4, L.s("For the Lock Screen: touch and hold the Lock Screen, tap Customize, then tap the widget area."))
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.s("Widgets")).overlineStyle()
                    kind("star_on", L.s("My Team"), L.s("Next game with a countdown, live score when it is on."))
                    kind("scores", L.s("Today"), L.s("Today's live scores from the leagues you follow."))
                    kind("trophy", L.s("League table"), L.s("The top of your league's table."))
                }
                .padding(16)
                .glassCard()
            }
            .padding(.horizontal, 16).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.num(16, .bold)).foregroundStyle(DS.night)
                .frame(width: 30, height: 30).background(Circle().fill(DS.lilac))
            Text(text).font(.system(size: 15.5, weight: .medium)).foregroundStyle(DS.pearl)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .glassCard(radius: 20)
    }

    private func kind(_ glyph: String, _ title: String, _ sub: String) -> some View {
        HStack(spacing: 12) {
            Glyph(name: glyph, size: 20).foregroundStyle(DS.lilac).frame(width: 34, height: 34)
                .background(Circle().fill(DS.lilac.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15.5, weight: .semibold)).foregroundStyle(DS.pearl)
                Text(sub).font(.system(size: 13, weight: .medium)).foregroundStyle(DS.mist).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
