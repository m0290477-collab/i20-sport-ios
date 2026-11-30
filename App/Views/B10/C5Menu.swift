import SwiftUI

// MARK: - Build 20 menu (owner 2026-11-30 11:17, Apple Sports league menu reference)
//
// A glass panel that springs out of the header pill (top-right anchor) and only CONTROLS navigation. ~60% of the
// screen wide, from under the header to near the bottom, 28-pt continuous corners, tinted by the current section's
// colour. Header row: avatar initials · name, then Play (small, red dot when something is live), Settings, Edit.
// Then ONE plain list: Search, Home, My Teams, Legends (a shortcut the user can remove / add back in Edit), News,
// then every league one per row (icon + name, small grey line such as "Offseason" or "Live · 1 game"). The current
// section is a soft rounded pill. Tap outside or pick a row closes it with the reverse spring.

/// Menu shortcuts the user can remove and add back (persisted). Default: all shown.
@MainActor
@Observable
final class MenuShortcuts {
    static let shared = MenuShortcuts()
    static let all: [MainSection] = [.legends]
    private static let key = "b20.menu.hiddenShortcuts"
    private(set) var hidden: Set<String> = Set(UserDefaults.standard.stringArray(forKey: MenuShortcuts.key) ?? [])
    static func id(_ s: MainSection) -> String { String(describing: s) }
    func shown(_ s: MainSection) -> Bool { !hidden.contains(Self.id(s)) }
    func set(_ s: MainSection, shown: Bool) {
        if shown { hidden.remove(Self.id(s)) } else { hidden.insert(Self.id(s)) }
        UserDefaults.standard.set(Array(hidden), forKey: Self.key)
    }
}

struct C5Menu: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    private var status: LeagueStatus { LeagueStatus.shared }
    @State private var shortcuts = MenuShortcuts.shared
    @State private var editing = false

    private enum M {
        static let radius: CGFloat = 31.5
        static let rowH: CGFloat = 40.5
        static let icon: CGFloat = 20
        static let t3 = Color(hex: "94A0A5")
    }

    private var width: CGFloat { min(270, max(228, UIScreen.main.bounds.width * 0.6)) }
    private var maxH: CGFloat { UIScreen.main.bounds.height - 48 - 70 - 30 }

    private var nick: String { PredictStore.shared.nickname.trimmingCharacters(in: .whitespaces) }
    private var initials: String {
        let s = nick.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        return s.isEmpty ? "i24" : s.uppercased()
    }

    private var tint: Color { router.main.palette.glowColor }

    var body: some View {
        VStack(spacing: 0) {
            top
            ScrollView {
                LazyVStack(spacing: 2) {
                    row(.search, glyph: "search", title: L.s("Search"))
                    row(.home, glyph: "home", title: L.s("Home"), sub: homeLine, live: liveGames > 0)
                    row(.myTeams, glyph: "star_on", title: L.s("My Teams"))
                    ForEach(MenuShortcuts.all, id: \.self) { s in
                        if shortcuts.shown(s) { shortcutRow(s) }
                    }
                    row(.news, symbol: "newspaper", title: L.s("News"))
                    leagues
                    if editing { editExtras }
                }
                .padding(.horizontal, 9).padding(.bottom, 13.5)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.top, 11)
        .frame(width: width)
        .frame(height: maxH, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: M.radius, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.30), Color(hex: "151C1F").opacity(0.80)], startPoint: .top, endPoint: .bottom))
        )
        .i20Glass(RoundedRectangle(cornerRadius: M.radius, style: .continuous), tint: tint.opacity(0.30))
        .overlay(RoundedRectangle(cornerRadius: M.radius, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5).allowsHitTesting(false))
        .clipShape(RoundedRectangle(cornerRadius: M.radius, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 27, y: 18)
        .animation(DS.Motion.move, value: editing)
        .animation(DS.Motion.move, value: shortcuts.hidden)
        .task {
            await status.refresh()
            for k in store.prefs.followedLeagues.prefix(12) where store.games(k, .today).allSatisfy({ $0.state != .pre }) && store.games(k, .upcoming).isEmpty {
                await store.loadScoreboard(k, .upcoming)
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: header row

    private var anyLive: Bool { store.prefs.homeLeagues.contains { status.live($0, store: store) > 0 } }
    private var liveGames: Int { store.prefs.homeLeagues.reduce(0) { $0 + status.live($1, store: store) } }

    private var top: some View {
        HStack(spacing: 7) {
            Text(initials).font(.system(size: 13.5, weight: .bold, design: .rounded)).foregroundStyle(DS.pearl)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 34, height: 34)
                .background(Circle().fill(LinearGradient(colors: [Color(hex: "6B7A82"), Color(hex: "3A464D")], startPoint: .top, endPoint: .bottom)))
            Text(nick.isEmpty ? "i24 Sport" : nick).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
            Spacer(minLength: 2)
            headerIcon("play", label: L.s("Play"), dot: anyLive, on: router.main == .play || MainSection.playGames.contains(router.main)) { router.go(.play) }
            headerIcon("settings", label: L.s("Settings"), dot: false, on: router.main == .settings) { router.go(.settings) }
            Button { editing.toggle() } label: {
                Text(editing ? L.s("Done") : L.s("Edit")).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(DS.mint)
                    .padding(.horizontal, 4.5).frame(height: 34).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
        }
        .padding(.horizontal, 13.5).padding(.bottom, 9)
    }

    private func headerIcon(_ g: String, label: String, dot: Bool, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Glyph(name: g, size: 19, on: on).foregroundStyle(on ? DS.pearl : DS.mist)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.white.opacity(on ? 0.14 : 0.06)))
                .overlay(alignment: .topTrailing) {
                    if dot {
                        Circle().fill(DS.coral).frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color(hex: "1E2B29"), lineWidth: 1.5))
                            .offset(x: 1, y: -1)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityLabel(label)
    }

    // MARK: rows

    private func isOn(_ s: MainSection) -> Bool { router.main == s }

    private func row(_ s: MainSection, glyph: String? = nil, symbol: String? = nil, title: String, sub: String? = nil, live: Bool = false) -> some View {
        Button { router.go(s) } label: {
            rowBody(on: isOn(s), title: title, sub: sub, live: live) {
                if let glyph { Glyph(name: glyph, size: 19, on: isOn(s)).foregroundStyle(DS.pearl) }
                else if let symbol { Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(DS.pearl) }
            }
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityAddTraits(isOn(s) ? .isSelected : [])
    }

    private func shortcutRow(_ s: MainSection) -> some View {
        HStack(spacing: 0) {
            if editing {
                Button { shortcuts.set(s, shown: false) } label: {
                    Image(systemName: "minus.circle.fill").font(.system(size: 19)).foregroundStyle(.white, DS.coral)
                        .frame(width: 31.5, height: M.rowH)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.f("Remove %@", s.title))
                .transition(.scale.combined(with: .opacity))
            }
            row(s, glyph: s.glyph, title: s.title).disabled(editing)
        }
    }

    @ViewBuilder private var editExtras: some View {
        let hiddenOnes = MenuShortcuts.all.filter { !shortcuts.shown($0) }
        Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5).padding(.vertical, 7).padding(.horizontal, 9)
        ForEach(hiddenOnes, id: \.self) { s in
            Button { shortcuts.set(s, shown: true) } label: {
                rowBody(on: false, title: L.f("Add %@", s.title), sub: nil, live: false) {
                    Image(systemName: "plus.circle.fill").font(.system(size: 19)).foregroundStyle(.white, DS.emerald)
                }
            }
            .buttonStyle(PressableRowStyle())
        }
        Button { editing = false; router.go(.customize) } label: {
            rowBody(on: false, title: L.s("Customize leagues"), sub: nil, live: false) {
                Glyph(name: "filter", size: 18).foregroundStyle(DS.mint)
            }
        }
        .buttonStyle(PressableRowStyle())
    }

    private func rowBody<I: View>(on: Bool, title: String, sub: String?, live: Bool, @ViewBuilder icon: () -> I) -> some View {
        HStack(spacing: 12.5) {
            icon().frame(width: M.icon, height: M.icon)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(DS.pearl)
                    .lineLimit(1).truncationMode(.tail)
                if let sub, !sub.isEmpty {
                    HStack(spacing: 4.5) {
                        if live { LiveDot(size: 5.5) }
                        Text(sub).font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(live ? Color(hex: "FF6A60") : M.t3).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .frame(minHeight: M.rowH)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 13.5, style: .continuous).fill(on ? Color.white.opacity(0.13) : .clear))
        .contentShape(Rectangle())
    }

    private var homeLine: String? {
        if liveGames > 0 { return liveGames == 1 ? L.s("Live · 1 game") : L.f("Live · %d games", liveGames) }
        return nil
    }

    // MARK: leagues

    private var leagues: some View {
        let keys = store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }
        return ForEach(keys, id: \.self) { k in
            if let l = LeagueCatalog.league(k) { leagueRow(l) }
        }
    }

    private func leagueRow(_ l: LeagueDef) -> some View {
        let live = status.live(l.key, store: store)
        let on = router.main == .league(l.key)
        return Button { router.go(.league(l.key)) } label: {
            rowBody(on: on, title: l.name(L.language), sub: statusLine(l, live: live), live: live > 0) {
                LeagueLogo(league: l, size: 20)
            }
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Apple-style quiet subtitle: only when it says something ("Live · 1 game", "Offseason", "Results only").
    private func statusLine(_ l: LeagueDef, live: Int) -> String? {
        if live > 0 { return live == 1 ? L.s("Live · 1 game") : L.f("Live · %d games", live) }
        if LeagueCatalog.isResultsOnly(l.key) { return L.s("Results only") }
        if status.offseason(l.key, store: store) { return L.s("Offseason") }
        return nil
    }
}

// MARK: - News (menu entry): headlines of the user's leagues

struct NewsScreen: View {
    @Environment(DataStore.self) private var store
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 11) {
                MainTitle(title: L.s("News"), glyph: "timeline", tint: DS.mint)
                ForEach(store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }.prefix(10), id: \.self) { k in
                    NewsCard(leagueKey: k, names: [], title: LeagueCatalog.league(k)?.name(L.language) ?? L.s("News"))
                }
                Spacer(minLength: DS.S.tabBarClearance)
            }
            .padding(.horizontal, DS.S.margin)
        }
        .scrollIndicators(.hidden)
    }
}
