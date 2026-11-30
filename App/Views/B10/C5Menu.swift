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

/// Build 21 (owner 14:16, Apple Sports recording 14-15-02, measured on a 440-pt screen): the menu's CONTENTS only.
/// The glass, the size and the morph out of the Home pill live in `MenuMorphLayer` (App/Views/B21/MenuMorph.swift).
/// Absolute sizes on purpose (not scaled with DS.k): avatar 44, rows 52 (60 with a grey subtitle), icon 22 in a
/// 28-pt column, title 17 semibold, subtitle 12, selected row a soft capsule ~46 tall at white 12 %, inset 10.
/// Nothing loads on open: the list is built from what the store already holds (league status is refreshed by the
/// shell at launch / foreground, not here).
struct C5Menu: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    private var status: LeagueStatus { LeagueStatus.shared }
    @State private var shortcuts = MenuShortcuts.shared
    @State private var editing = false
    @Environment(\.layoutDirection) private var dir
    /// Room the panel may take; the list hugs its content below this and scrolls above it.
    let maxHeight: CGFloat
    @State private var contentH: CGFloat = C5Menu.lastHeight

    enum M {
        static let rowH: CGFloat = 52
        static let rowSubH: CGFloat = 60
        static let icon: CGFloat = 22
        static let iconCol: CGFloat = 28
        static let inset: CGFloat = 10
        static let headerH: CGFloat = 64
        static let t3 = Color.white.opacity(0.45)
    }
    /// Remembered between openings so the panel opens at its final height in the first frame.
    nonisolated(unsafe) static var lastHeight: CGFloat = 0

    private var nick: String { PredictStore.shared.nickname.trimmingCharacters(in: .whitespaces) }
    private var initials: String {
        let s = nick.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        return s.isEmpty ? "i24" : s.uppercased()
    }

    var body: some View {
        let listMax = max(120, maxHeight - M.headerH)
        let h = contentH > 0 ? contentH : estimate
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(spacing: 0) {
                    row(.search, glyph: "search", title: L.s("Search"))
                    row(.home, glyph: "home", title: L.s("Home"), sub: homeLine, live: liveGames > 0)
                    row(.myTeams, glyph: "star_on", title: L.s("My Teams"))
                    ForEach(MenuShortcuts.all, id: \.self) { s in
                        if shortcuts.shown(s) { shortcutRow(s) }
                    }
                    row(.news, symbol: "newspaper.fill", title: L.s("News"))
                    leagues
                    if editing { editExtras }
                }
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { v in
                    contentH = v; C5Menu.lastHeight = v
                }
            }
            .scrollIndicators(h > listMax ? .visible : .hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(h, listMax))
        }
        .animation(.snappy(duration: 0.22), value: editing)
        .animation(.snappy(duration: 0.22), value: shortcuts.hidden)
        .accessibilityAddTraits(.isModal)
    }

    /// First-ever opening: the height from the row count, so the panel never opens empty and then grows.
    private var estimate: CGFloat {
        let leaguesN = store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }.count
        let n = 4 + MenuShortcuts.all.filter { shortcuts.shown($0) }.count + leaguesN
        return CGFloat(n) * M.rowH + 8
    }

    // MARK: header row

    private var anyLive: Bool { store.prefs.homeLeagues.contains { status.live($0, store: store) > 0 } }
    private var liveGames: Int { store.prefs.homeLeagues.reduce(0) { $0 + status.live($1, store: store) } }

    private var top: some View {
        HStack(spacing: 10) {
            Text(initials).font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.22)))
            Spacer(minLength: 2)
            headerIcon("play", label: L.s("Play"), dot: anyLive, on: router.main == .play || MainSection.playGames.contains(router.main)) { router.go(.play) }
            headerIcon("settings", label: L.s("Settings"), dot: false, on: router.main == .settings) { router.go(.settings) }
            Button { editing.toggle() } label: {
                Text(editing ? L.s("Done") : L.s("Edit")).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white.opacity(editing ? 1 : 0.55))
                    .padding(.horizontal, 4).frame(height: 44).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
        }
        .padding(.leading, 14).padding(.trailing, 16)
        .frame(height: M.headerH)
    }

    private func headerIcon(_ g: String, label: String, dot: Bool, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Glyph(name: g, size: 22, on: on).foregroundStyle(.white.opacity(on ? 1 : 0.55))
                .frame(width: 36, height: 44)
                .overlay(alignment: .topTrailing) {
                    if dot {
                        Circle().fill(DS.coral).frame(width: 8, height: 8).offset(x: -2, y: 9)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityLabel(label)
    }

    // MARK: rows

    private func isOn(_ s: MainSection) -> Bool { router.main == s }

    private func row(_ s: MainSection, glyph: String? = nil, symbol: String? = nil, title: String, sub: String? = nil, live: Bool = false) -> some View {
        Button { router.go(s) } label: {
            rowBody(on: isOn(s), title: title, sub: sub, live: live) {
                if let glyph { Glyph(name: glyph, size: M.icon, on: true).foregroundStyle(.white) }
                else if let symbol { Image(systemName: symbol).font(.system(size: 19, weight: .semibold)).foregroundStyle(.white) }
            }
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityAddTraits(isOn(s) ? .isSelected : [])
    }

    private func shortcutRow(_ s: MainSection) -> some View {
        HStack(spacing: 0) {
            if editing {
                Button { shortcuts.set(s, shown: false) } label: {
                    Image(systemName: "minus.circle.fill").font(.system(size: 20)).foregroundStyle(.white, DS.coral)
                        .frame(width: 34, height: M.rowH)
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
                .accessibilityLabel(L.f("Remove %@", s.title))
                .transition(.scale.combined(with: .opacity))
            }
            row(s, glyph: s.glyph, title: s.title).disabled(editing)
        }
    }

    @ViewBuilder private var editExtras: some View {
        let hiddenOnes = MenuShortcuts.all.filter { !shortcuts.shown($0) }
        Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.5).padding(.vertical, 6).padding(.horizontal, 20)
        ForEach(hiddenOnes, id: \.self) { s in
            Button { shortcuts.set(s, shown: true) } label: {
                rowBody(on: false, title: L.f("Add %@", s.title), sub: nil, live: false) {
                    Image(systemName: "plus.circle.fill").font(.system(size: 20)).foregroundStyle(.white, DS.emerald)
                }
            }
            .buttonStyle(PressableRowStyle())
        }
        Button { editing = false; router.go(.customize) } label: {
            rowBody(on: false, title: L.s("Customize leagues"), sub: nil, live: false) {
                Glyph(name: "filter", size: 20).foregroundStyle(.white)
            }
        }
        .buttonStyle(PressableRowStyle())
    }

    private func rowBody<I: View>(on: Bool, title: String, sub: String?, live: Bool, @ViewBuilder icon: () -> I) -> some View {
        let hasSub = !(sub ?? "").isEmpty
        return HStack(spacing: 14) {
            icon().frame(width: M.icon, height: M.icon).frame(width: M.iconCol)
            VStack(alignment: .leading, spacing: 1) {
                // Long names run to the panel edge and fade out there (no "…").
                Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                    .mask(HStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: dir == .rightToLeft ? .trailing : .leading,
                                       endPoint: dir == .rightToLeft ? .leading : .trailing).frame(width: 22)
                    })
                if let sub, hasSub {
                    HStack(spacing: 4) {
                        if live { LiveDot(size: 6) }
                        Text(sub).font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(live ? Color(hex: "FF6A60") : M.t3).lineLimit(1)
                    }
                }
            }
        }
        .padding(.leading, 12).padding(.trailing, 6)
        .frame(height: hasSub ? M.rowSubH : M.rowH)
        .background(Capsule(style: .continuous).fill(on ? Color.white.opacity(0.12) : .clear).frame(height: 46))
        .padding(.horizontal, M.inset)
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
                LeagueLogo(league: l, size: M.icon)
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
// Build 21 (owner IMG_9002, b20 News was empty): each league's newest headlines from /x/news/latest?league=…
// (relay primary, then fallback); a skeleton while the first answer is on its way, a quiet line when a league has
// nothing — the screen is never blank. No followed leagues: the newest headlines across every sport.

struct NewsScreen: View {
    @Environment(DataStore.self) private var store
    var body: some View {
        let keys = Array(store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }.prefix(10))
        ScrollView {
            LazyVStack(spacing: 11) {
                MainTitle(title: L.s("News"), glyph: "timeline", tint: DS.mint)
                if keys.isEmpty {
                    NewsCard(leagueKey: "", names: [], title: L.s("Latest"), limit: 15, path: "x/news/latest", emptyText: L.s("No news right now"))
                }
                ForEach(keys, id: \.self) { k in
                    NewsCard(leagueKey: k, names: [], title: LeagueCatalog.league(k)?.name(L.language) ?? L.s("News"),
                             limit: 6, path: "x/news/latest", emptyText: L.s("No news right now"))
                }
                Spacer(minLength: DS.S.tabBarClearance)
            }
            .padding(.horizontal, DS.S.margin)
        }
        .scrollIndicators(.hidden)
    }
}
