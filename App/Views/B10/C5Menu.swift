import SwiftUI

// MARK: - Build 20 menu (owner 2026-11-30 11:17, Apple Sports league menu reference)
//
// A glass panel that springs out of the header pill (top-right anchor) and only CONTROLS navigation. ~60% of the
// screen wide, from under the header to near the bottom, 28-pt continuous corners, tinted by the current section's
// colour. Header row: avatar initials · name, then Settings, Edit (b35: Play removed).
// Then ONE plain list: Search, Home, My Teams, Awards (a shortcut the user can remove / add back in Edit), News,
// then every league one per row (icon + name, small grey line such as "Offseason" or "Live · 1 game"). The current
// section is a soft rounded pill. Tap outside or pick a row closes it with the reverse spring.

/// Menu shortcuts the user can remove and add back (persisted). Default: all shown.
@MainActor
@Observable
final class MenuShortcuts {
    static let shared = MenuShortcuts()
    static let all: [MainSection] = [.awards]
    private static let key = "b20.menu.hiddenShortcuts"
    private(set) var hidden: Set<String> = MenuShortcuts.loadHidden()

    /// b35 (owner: Play removed): saved entries for shortcuts that no longer exist (Play, Predict, My XI) are dropped
    /// once, and the Predict nickname left on the phone is removed with them.
    private static func loadHidden() -> Set<String> {
        let saved = UserDefaults.standard.stringArray(forKey: key) ?? []
        let known = Set(all.map(id))
        let kept = saved.filter { known.contains($0) }
        if kept.count != saved.count { UserDefaults.standard.set(kept, forKey: key) }
        AppGroup.defaults.removeObject(forKey: "i20.nick")
        return Set(kept)
    }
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
    /// Room the panel may take; the list hugs its content below this and scrolls above it.
    let maxHeight: CGFloat
    @State private var contentH: CGFloat = C5Menu.lastHeight

    enum M {
        static let rowH: CGFloat = 52
        static let rowSubH: CGFloat = 60
        static let icon: CGFloat = 22
        static let iconCol: CGFloat = 28
        static let inset: CGFloat = 10
        static let headerH: CGFloat = 76
        static let t3 = Color.white.opacity(0.45)
    }
    /// Remembered between openings so the panel opens at its final height in the first frame.
    nonisolated(unsafe) static var lastHeight: CGFloat = 0

    var body: some View {
        let listMax = max(120, maxHeight - M.headerH)
        let h = contentH > 0 ? contentH : estimate
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(spacing: 0) {
                    row(.search, glyph: "search", title: L.s("Search"))
                    row(.home, glyph: "home", title: L.s("Home"), sub: homeLine, live: liveGames > 0)
                    // Build 22: My Teams, Awards (b34, was Legends) and News moved to the icon bar; the list is Search, Home, leagues.
                    leagues
                }
                .padding(.bottom, 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { v in
                    contentH = v; C5Menu.lastHeight = v
                }
            }
            .scrollIndicators(h > listMax ? .visible : .hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(h, listMax))
            // Scrolls inside only when the rows exceed the room; then the last rows fade out at the bottom edge.
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    if h > listMax { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28) }
                }
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    /// First-ever opening: the height from the row count, so the panel never opens empty and then grows.
    private var estimate: CGFloat {
        let leaguesN = store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }.count
        let n = 2 + leaguesN
        return CGFloat(n) * M.rowH + 6
    }

    // MARK: header row

    private var liveGames: Int { store.prefs.homeLeagues.reduce(0) { $0 + status.live($1, store: store) } }

    /// Build 22 (approved mock v4): one glass capsule bar, monochrome SF Symbols — My Teams, Awards, News,
    /// Settings, Edit (b35: Games / Play removed). No i24 badge, no "Edit" text, no colours. Edit opens Customize (leagues & teams).
    private var top: some View {
        MenuIconBar(items: [
            .init(id: "teams", symbol: "star.fill", label: L.s("My Teams"), selected: router.main == .myTeams) { router.go(.myTeams) },
            .init(id: "awards", symbol: "trophy", label: L.s("Awards"), selected: router.main == .awards) { router.go(.awards) },   // b34: Awards replaces Legends
            .init(id: "news", symbol: "newspaper", label: L.s("News"), selected: router.main == .news) { router.go(.news) },
            .init(id: "settings", symbol: "gearshape.fill", label: L.s("Settings"), selected: router.main == .settings) { router.go(.settings) },
            .init(id: "edit", symbol: "pencil", label: L.s("Edit"), selected: router.main == .customize) { router.go(.customize) },
        ])
        .padding(.horizontal, 12)
        .padding(.top, 12).padding(.bottom, 12)
        .frame(height: M.headerH)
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

    private func rowBody<I: View>(on: Bool, title: String, short: String? = nil, sub: String?, live: Bool, @ViewBuilder icon: () -> I) -> some View {
        let hasSub = !(sub ?? "").isEmpty
        return HStack(spacing: 14) {
            icon().frame(width: M.icon, height: M.icon).frame(width: M.iconCol).fixedSize()
            VStack(alignment: .leading, spacing: 1) {
                // Build 22 (owner IMG_9014-9016): the label takes the width left after the fixed icon slot and never
                // pushes the row wider: full name when it fits, else the short name (80 % scale, then "…").
                FitName(full: title, short: short ?? title).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let sub, hasSub {
                    HStack(spacing: 4) {
                        if live { LiveDot(size: 6) }
                        Text(sub).font(.system(size: TypeScale.snap(12), weight: .semibold))
                            .foregroundStyle(live ? Color(hex: "FF6A60") : M.t3).lineLimit(1)
                    }
                }
            }
        }
        .padding(.leading, 12).padding(.trailing, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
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
            rowBody(on: on, title: l.name(L.language), short: l.menuName(L.language), sub: statusLine(l, live: live), live: live > 0) {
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
    @State private var media = MediaStore.shared
    /// b35: the screen's one ~6 s window; a league with nothing by then leaves the page (no stuck skeletons).
    @State private var expired = false
    @State private var deadline = Date().addingTimeInterval(6)

    private var keys: [String] { Array(store.prefs.homeLeagues.filter { LeagueCatalog.league($0) != nil }.prefix(10)) }

    /// b35 (owner): fixed order, except that a league whose newest story is over 3 days old moves below the leagues
    /// with fresh stories (so a stale section never sits above fresh ones).
    private var ordered: [String] {
        let cut = Date().addingTimeInterval(-3 * 86400)
        let stale: (String) -> Bool = { k in
            guard let n = NewsCard.newest(media.news[NewsCard.key(k, [], path: "x/news/latest")] ?? []) else { return false }
            return n < cut
        }
        let ks = keys
        return ks.filter { !stale($0) } + ks.filter(stale)
    }

    private static let path = "x/news/latest"
    private func list(_ k: String) -> [MediaNews] { NewsCard.fresh(media.news[NewsCard.key(k, [], path: Self.path)] ?? []) }

    var body: some View {
        let ks = ordered
        // b36 (owner IMG_9157: 4+ skeleton cards stayed for ever under the first section): the screen itself decides
        // what is drawn. Only leagues that HAVE stories get a section; leagues still waiting share at most two
        // skeleton cards at the bottom, and only inside the ~6 s window (a Date deadline read on every redraw plus a
        // timer, so a lost task can't keep them). Nothing animates in or out of the lazy stack (b35's animated
        // removal inside the no-animation shell left ghost skeleton rows behind).
        let withNews = ks.filter { !list($0).isEmpty }
        let waiting = ks.filter { list($0).isEmpty && !media.hasAnswered(news: NewsCard.key($0, [], path: Self.path)) }
        let skeletons = (LegalData.on || expired || Date() >= deadline) ? 0 : min(2, waiting.count)
        ScrollView {
            LazyVStack(spacing: 11) {
                MainTitle(title: L.s("News"), glyph: "sf:newspaper.fill", tint: DS.mint)
                if LegalData.on {
                    NotAvailableCard(title: L.s("News"))   // build 45: no official-only news source yet
                } else if ks.isEmpty {
                    NewsCard(leagueKey: "", names: [], title: L.s("Latest"), limit: 15, path: Self.path, emptyText: L.s("No news right now"))
                }
                ForEach(withNews, id: \.self) { k in
                    NewsCard(leagueKey: k, names: [], title: LeagueCatalog.league(k)?.name(L.language) ?? L.s("News"),
                             limit: 6, path: Self.path, collapse: true, expired: true, freshOnly: true)
                }
                ForEach(0..<skeletons, id: \.self) { _ in SkeletonCard(lines: 3) }
                Spacer(minLength: DS.S.tabBarClearance)
            }
            .padding(.horizontal, DS.S.margin)
            .transaction { $0.animation = nil }
        }
        .scrollIndicators(.hidden)
        .modifier(DebugScrollY())
        // Every league asked at once (in parallel, not only the rows on screen), then again every ~30 s while open;
        // each request has a hard deadline (MediaStore.fetch), answers kept per league by MediaStore.
        .task {
            if LegalData.on { return }   // build 45: nothing is asked
            while !Task.isCancelled {
                let ks = keys
                await withTaskGroup(of: Void.self) { g in
                    for k in ks {
                        g.addTask { @MainActor in
                            await MediaStore.shared.loadNews(key: NewsCard.key(k, [], path: Self.path), query: ["league": k], path: Self.path, ttl: 25)
                        }
                    }
                }
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(6))
            expired = true
        }
        .onAppear {
            deadline = Date().addingTimeInterval(6)
            // A second, task-independent timer: the window closes even if the task above was cancelled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.2) { expired = true }
        }
    }
}
