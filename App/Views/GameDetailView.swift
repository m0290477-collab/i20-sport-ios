import SwiftUI
import UIKit

/// Game page, full screen and edge to edge: the team-colour header runs under the status bar.
/// Swipe sideways for the previous / next game in the same list; pull the header down (or tap the
/// chevron) to close.
struct GameSheet: View {
    let context: GameSheetContext
    /// Build 14 (owner crash on b13: SIGABRT exclusivity conflict inside SwiftUI's PagingCollectionView, plus pages
    /// repeating / blank / counter jumping): the pager is a plain horizontal paging ScrollView over an immutable
    /// snapshot of the games taken when the card opens (unique ids, never mutated). The counter and the page on show
    /// come only from the scroll position. Pages swap from the light peek to the full page only while scrolling is
    /// idle, never during a swipe, and the page list itself never changes.
    private let games: [Game]
    @State private var pos: String?
    /// The page the scroll view last came to rest on (drives isCurrent: loads, timers, haptics).
    @State private var settled: String
    /// Pages whose full game page is alive (the settled page and its neighbours, filled in at rest).
    @State private var live: Set<String>
    @State private var idle = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Stutter fix (item 1): false while the card slides up. Until then the page on show is the light shell
    /// (`GameCardPeek`: same header geometry, no data loads, no timers) and the day strip waits; the full page and
    /// its data fetch start once the slide has finished.
    @State private var opened = false
    /// Item 2 / 5: the card's pull-to-close offset and its open / close slide, shared with the page without
    /// re-evaluating the pager on every frame.
    @State private var motion = CardMotion()

    init(context: GameSheetContext) {
        self.context = context
        var seen = Set<String>()
        let snap = context.games.filter { seen.insert($0.id).inserted }
        let list = snap.isEmpty ? Array(context.games.prefix(1)) : snap
        self.games = list
        let first = context.games[safe: context.index]?.id ?? list.first?.id ?? ""
        _pos = State(initialValue: first)
        _settled = State(initialValue: first)
        _live = State(initialValue: [first])
    }

    private var current: String { pos ?? settled }
    private var index: Int { games.firstIndex { $0.id == current } ?? 0 }
    private var settledIndex: Int { games.firstIndex { $0.id == settled } ?? 0 }

    /// "Today", "Yesterday", "Tomorrow" or the date of the game on show.
    private var dayTitle: String {
        guard let g = games[safe: index] else { return L.s("Today") }
        let cal = Calendar.current
        if cal.isDateInToday(g.date) { return L.s("Today") }
        if cal.isDateInYesterday(g.date) { return L.s("Yesterday") }
        if cal.isDateInTomorrow(g.date) { return L.s("Tomorrow") }
        return GameText.shortDate(g.date)
    }

    private struct SettleKey: Equatable { let pos: String?; let idle: Bool; let opened: Bool }

    /// The open slide is over: the full page builds (one frame, no animation) and the held list updates land.
    private func finishOpening() {
        guard !opened else { return }
        DataStore.shared.promoteWarm(settled)   // audit 23: the page builds once, with the data read at the tap
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { opened = true }
        motion.opening = false
        DataStore.shared.endBoardHold()
        DataStore.shared.showLeagues(Array(Set(games.map(\.leagueKey))))
        shownLeagues = true
    }
    @State private var shownLeagues = false

    var body: some View { PerfHooks.body("gamesheet") { bodyCore } }

    /// Build 29: waits (at most 3 s, 150 ms steps) until the open game's own detail is in memory, plus a short beat
    /// for its first images, before the neighbours are read ahead.
    @MainActor static func waitForOwnDetail(_ id: String) async {
        let ds = DataStore.shared
        var waited = 0
        while ds.details[id] == nil, waited < 3000, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(150)); waited += 150
        }
        try? await Task.sleep(for: .milliseconds(350))
    }

    @ViewBuilder private var bodyCore: some View {
        GeometryReader { geo in
            let bottom = geo.safeAreaInsets.bottom
            VStack(spacing: 9) {
                // Build 20 (owner IMG_8993: "Today" was cut at the top): a fixed-height strip under the safe area
                // that layout can never squeeze.
                VStack(spacing: 5.5) {
                    Text(dayTitle).font(.system(size: TypeScale.snap(15.0), weight: .semibold)).foregroundStyle(DS.mist)
                        .lineLimit(1).fixedSize()
                    GamePageDots(count: games.count, index: index)
                }
                .frame(height: games.count > 1 ? 34 : 20)
                .padding(.top, 7)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(2)
                .zIndex(1)
                .transaction { $0.animation = nil }
                // Item 1: the day strip (a second "Today / Yesterday" over the list's own) keeps its space but is not
                // drawn while the card slides, so the slide never shows two stacked day headers.
                .modifier(DayStripGate(motion: motion, opened: opened))
                SheetNav {
                    GeometryReader { pg in
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal) {
                                LazyHStack(spacing: 0) {
                                    ForEach(games, id: \.id) { g in
                                        page(g, bottom: bottom)
                                            .frame(width: pg.size.width, height: pg.size.height)
                                            .id(g.id)
                                    }
                                }
                                .scrollTargetLayout()
                            }
                            .scrollIndicators(.hidden)
                            .scrollTargetBehavior(.paging)
                            .scrollPosition(id: $pos)
                            .onScrollPhaseChange { _, ph in
                                let i = ph == .idle
                                if idle != i { idle = i }
                            }
                            .onAppear {
                                var t = Transaction(); t.disablesAnimations = true
                                withTransaction(t) { proxy.scrollTo(settled, anchor: .leading) }
                            }
                        }
                    }
                    .background(DS.ink)
                    .toolbar(.hidden, for: .navigationBar)
                }
                .ignoresSafeArea(edges: .bottom)
            }
            .background(DS.ink.ignoresSafeArea())
        }
        .background(DS.ink.ignoresSafeArea())
        .environment(\.i20CardMotion, motion)
        .background(PresentationEndProbe { finishOpening() }.frame(width: 0, height: 0).allowsHitTesting(false))
        .onAppear {
            TipsCenter.shared.inGameCard = true; if TipsCenter.shared.showing != nil { TipsCenter.shared.showing = nil }
        }
        .task {
            // Safety net: whatever the probe saw, the full page never waits more than 0.7 s.
            try? await Task.sleep(for: .milliseconds(700))
            finishOpening()
        }
        #if DEBUG
        .onReceive(NotificationCenter.default.publisher(for: .perfPage)) { _ in
            if let n = games[safe: index + 1] { withAnimation(.easeInOut(duration: 0.35)) { pos = n.id } }
        }
        .task {
            // Screens harness: `-stressdemo YES` swipes back and forth across the games non-stop (mid-swipe frames).
            guard UserDefaults.standard.bool(forKey: "stressdemo"), games.count > 2 else { return }
            try? await Task.sleep(for: .seconds(6))
            let n = min(10, games.count)
            var k = 0, step = 1
            while !Task.isCancelled {
                k += step
                if k >= n - 1 || k <= 0 { step = -step }
                withAnimation(.easeInOut(duration: 0.45)) { pos = games[max(0, min(n - 1, k))].id }
                try? await Task.sleep(for: .milliseconds(Int.random(in: 120...420)))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .perfPageTo)) { n in
            // Stress harness: jump to page k (no animation when the object says "fast").
            guard let k = (n.object as? [Any])?.first as? Int, let g = games[safe: k] else { return }
            let fast = ((n.object as? [Any])?.last as? String) == "fast"
            if fast { pos = g.id } else { withAnimation(.easeInOut(duration: 0.22)) { pos = g.id } }
        }
        #endif
        .onDisappear {
            TipsCenter.shared.inGameCard = false
            if shownLeagues { DataStore.shared.hideLeagues(Array(Set(games.map(\.leagueKey)))); shownLeagues = false }
        }
        .task(id: SettleKey(pos: pos, idle: idle, opened: opened)) {
            // Only at rest: the page on show becomes current, then (a frame later) its neighbours build. A swipe that
            // starts cancels this before anything changes.
            // Item 1: nothing is promoted, built or read ahead while the card is still sliding up.
            guard idle, opened else { return }
            let p = pos ?? settled
            guard let ci = games.firstIndex(where: { $0.id == p }) else { return }
            var t = Transaction(); t.disablesAnimations = true
            if settled != p || !live.contains(p) {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled else { return }
                // Build 15: a prefetched detail moves in first, so the page is built once, with its data.
                DataStore.shared.promoteWarm(p)
                withTransaction(t) { settled = p; live.insert(p) }
            }
            try? await Task.sleep(for: .milliseconds(140))
            guard !Task.isCancelled else { return }
            // Build 14 (audit): far pages go first, then one neighbour per frame (next, then previous), never two full
            // pages built in one frame.
            // Build 15: neighbours stay the light peek (their data is read ahead, no views built), so nothing heavy
            // is built between swipes; only the page that comes to rest becomes the full page.
            if PeekPager.on {
                if live != [p] { withTransaction(t) { live = [p] } }
                let ds = DataStore.shared
                // Build 29 (owner: game opens slow): the open game's own detail goes first; the neighbours (two, next
                // then previous) are read only once it has landed, so they never compete with it on the connection.
                await Self.waitForOwnDetail(p)
                guard !Task.isCancelled else { return }
                let near = [ci + 1, ci - 1].compactMap { games[safe: $0] }
                if !Heat.constrained { ImageCache.warmCrests(near.flatMap { $0.competitors.map(\.logoURL) }) }
                for g in near { guard !Task.isCancelled else { return }; await ds.prefetchDetail(g) }
                return
            }
            let keep = Set([ci - 1, ci, ci + 1].compactMap { games[safe: $0]?.id })
            if !live.isSubset(of: keep) { withTransaction(t) { live.formIntersection(keep) } }
            // Build 15: neighbours' details are read (disk first) before their pages are built, so a neighbour is
            // built once with its data instead of twice (placeholder, then data).
            let ds = DataStore.shared
            let warm = [ci + 1, ci - 1].compactMap { games[safe: $0] }.filter { !live.contains($0.id) }
            await Self.waitForOwnDetail(p)   // build 29: the open game's own data first
            guard !Task.isCancelled else { return }
            let pre = Task { await withTaskGroup(of: Void.self) { group in for g in warm { group.addTask { await ds.prefetchDetail(g) } } } }
            for n in [ci + 1, ci - 1] {
                guard let id = games[safe: n]?.id, !live.contains(id) else { continue }
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, idle else { pre.cancel(); return }
                ds.promoteWarm(id)
                withTransaction(t) { _ = live.insert(id) }
            }
            await pre.value
            for g in warm { ds.promoteWarm(g.id) }
            // b39: the neighbours' match centre (soccer stats / lineups) is read ahead too, so a swipe lands on a page
            // that already has everything (no cards popping in after it settles).
            for n in [ci + 1, ci - 1] {
                guard !Task.isCancelled, let g = games[safe: n], g.sport == .soccer else { continue }
                await MatchCenterStore.shared.load(g)
            }
            // Then warm the neighbours' data (no views).
            if B13PagingLegacy.on {
                try? await Task.sleep(for: .milliseconds(700))
                for n in [ci + 1, ci - 1] {
                    guard !Task.isCancelled, let g = games[safe: n] else { continue }
                    await DataStore.shared.loadDetail(g)
                }
                return
            }
            if Heat.constrained { return }   // build 14 (heat): no prefetch when Low Power / hot
            // Build 29: no far (±2) detail reads any more — two neighbours at most.
            ImageCache.warmCrests([ci - 1, ci + 1].compactMap { games[safe: $0] }.flatMap { $0.competitors.map(\.logoURL) })
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func page(_ g: Game, bottom: CGFloat) -> some View {
        Group {
            // Build 34 (owner recording 19:07): the game you tapped is the full page from the first frame of the slide;
            // the light peek only stands in for neighbours not yet alive, so opening never flips from a shell to the page.
            if live.contains(g.id), opened || g.id == settled {
                GameDetailView(game: g, isCurrent: g.id == settled, topInset: 0, bottomInset: bottom, card: true)
                    .environment(\.i20PageCurrent, g.id == settled)
            } else {
                GameCardPeek(game: g)
            }
        }
        .background(GameCardBackground(game: g))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 34, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 34, style: .continuous))
        // Item 2: the pull-to-close moves the whole card — its colour background and rounded corners with it — so
        // the page never slides over a background left standing behind it.
        .modifier(CardPullOffset(motion: motion, on: g.id == settled))
        .padding(.horizontal, 7.5)
    }
}

/// Stutter fix: the game card's motion, shared by the pager and its page without re-evaluating either per frame.
/// `pull` is the pull-to-close offset; `opening` / `closing` cover the cover's own slide.
@MainActor @Observable final class CardMotion {
    var pull: CGFloat = 0
    /// Flips only when a pull starts or ends (readers of `moving` are not re-evaluated on every pull frame).
    var pulling = false
    var opening = true
    var closing = false
    /// True while the card is moving (slide in, slide out or pulled): translucent surfaces draw a static fill.
    var moving: Bool { opening || closing || pulling }
}

private struct CardMotionKey: EnvironmentKey { static let defaultValue: CardMotion? = nil }
extension EnvironmentValues {
    /// The enclosing game card's motion (nil outside a game card).
    var i20CardMotion: CardMotion? {
        get { self[CardMotionKey.self] }
        set { self[CardMotionKey.self] = newValue }
    }
}

/// Item 2: the pull offset + slight scale, applied to the whole card (background, clip, content).
private struct CardPullOffset: ViewModifier {
    let motion: CardMotion
    let on: Bool
    func body(content: Content) -> some View {
        let p = on ? motion.pull : 0
        content
            .offset(y: p)
            .scaleEffect(1 - min(p, 300) / 3000, anchor: .top)
    }
}

/// Item 1: the day strip shows once the card is open, and steps aside again while it closes.
private struct DayStripGate: ViewModifier {
    let motion: CardMotion
    let opened: Bool
    func body(content: Content) -> some View {
        let on = opened && !motion.closing
        content
            .opacity(on ? 1 : 0)
            .animation(.easeOut(duration: 0.18), value: on)
            .accessibilityHidden(!on)
    }
}

/// Item 1: calls `onEnd` once the presentation that shows this view has finished its slide (UIKit's transition
/// coordinator); without a running transition it waits one short beat instead. Draws nothing.
struct PresentationEndProbe: UIViewRepresentable {
    let onEnd: () -> Void
    func makeUIView(context: Context) -> ProbeView {
        let v = ProbeView()
        v.onEnd = onEnd
        v.isUserInteractionEnabled = false
        v.isHidden = true
        return v
    }
    func updateUIView(_ v: ProbeView, context: Context) { v.onEnd = onEnd }

    final class ProbeView: UIView {
        var onEnd: (() -> Void)?
        private var armed = false
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !armed else { return }
            armed = true
            // A runloop turn later the presentation has begun and its coordinator is reachable.
            DispatchQueue.main.async { [weak self] in self?.watch() }
        }
        private func watch() {
            var r: UIResponder? = self
            while let n = r, !(n is UIViewController) { r = n.next }
            let vc = r as? UIViewController
            if let tc = vc?.transitionCoordinator ?? vc?.presentedViewController?.transitionCoordinator {
                tc.animate(alongsideTransition: nil) { [weak self] _ in self?.onEnd?() }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) { [weak self] in self?.onEnd?() }
            }
        }
    }
}

/// Build 11: the light stand-in for a game card while it is being swiped to (or is a neighbour): the same header
/// geometry as the full page (grabber, league chip row, crests, full names, score, status) and quiet placeholders
/// below. No data loads, no timers, no scroll view, so paging stays at 60 fps.
struct GameCardPeek: View {
    @Environment(DataStore.self) private var store
    let game: Game
    var body: some View {
        let g = store.boardGame(game) ?? game
        let hidden = store.scoreHidden(g)
        VStack(spacing: 10.5) {
            Capsule().fill(Color.white.opacity(0.35)).frame(width: 36, height: 4.5).padding(.top, 2)
            HStack {
                HStack(spacing: 7.5) {
                    LeagueLogo(league: LeagueCatalog.league(g.leagueKey), size: 18)
                    Text(LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "").font(.system(size: TypeScale.snap(13.5), weight: .semibold)).lineLimit(1)
                }
                .padding(.horizontal, 10.5).frame(height: 36)
                .background(Capsule().fill(Color.black.opacity(0.22)))
                Spacer()
            }
            .frame(height: 39.5)
            Color.clear.frame(height: 16.5)
            if g.competitors.count == 2 {
                HStack(alignment: .top, spacing: 0) {
                    side(g.leftSide, tone: hidden ? .plain : GameText.tone(g.leftSide, in: g))
                    VStack(spacing: 9) {
                        if g.state == .pre {
                            Text(GameText.time(g.date)).font(.num(30, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                        } else {
                            let len = (g.leftSide?.score ?? "0").count + (g.rightSide?.score ?? "0").count
                            let size: CGFloat = len >= 6 ? 38 : (len == 5 ? 44 : (len == 4 ? 50 : 56))
                            Group {
                                if hidden { Text("– –") } else {
                                    let lt = GameText.tone(g.leftSide, in: g), rt = GameText.tone(g.rightSide, in: g)
                                    Text("\(g.leftSide?.score ?? "0")").foregroundStyle(DS.pearl.opacity(lt.opacity))
                                    + Text(" – ").foregroundStyle(DS.slate)
                                    + Text("\(g.rightSide?.score ?? "0")").foregroundStyle(DS.pearl.opacity(rt.opacity))
                                }
                            }
                                .font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 5.5)
                            Text(GameText.status(g)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.top, 16.5)
                    side(g.rightSide, tone: hidden ? .plain : GameText.tone(g.rightSide, in: g))
                }
                .environment(\.layoutDirection, .leftToRight)
            } else {
                Text(g.eventName ?? g.name).font(.rounded(24, .heavy)).multilineTextAlignment(.center)
            }
            // Build 15: real content while swiping (what the list knows), never grey blocks.
            VStack(spacing: 10.5) {
                // b39 (owner recording 03:59): the stand-in carries the same tab strip the page pins, so a page that
                // becomes the full page never adds a tab row (no jump of the content under it).
                let ts = GameDetailView.peekTabs(g)
                PillTabs(items: ts, selection: .constant(ts.first ?? .stats)) { $0.title }
                    .frame(height: 32.5)
                    .transaction { $0.animation = nil }
                BoardFactsCard(game: g, hidden: hidden)
            }
            .padding(.top, 12.5)
            Spacer(minLength: 0)
        }
        .foregroundStyle(DS.pearl)
        .padding(.horizontal, 12.5)
        .padding(.top, 5.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
    }

    private func side(_ c: Competitor?, tone: ResultTone) -> some View {
        VStack(spacing: 7.5) {
            if let c {
                TeamLogo(url: c.logoURL, size: 45, fallbackText: c.abbreviation)
                    .frame(width: 70.5, height: 70.5)
                    .background(Circle().fill(DS.s1))
                    .overlay(Circle().strokeBorder(DS.hairline))
                Text(c.displayName).font(.system(size: TypeScale.snap(14.5), weight: tone.weight(.semibold))).opacity(tone.opacity)
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                // b39: the record line the full page shows (12-9), so the header is the same height before and after.
                if let r = c.record, !r.isEmpty {
                    Text(r).font(.num(12.5, .medium)).foregroundStyle(DS.slate).monospacedDigit()
                }
            }
        }
        .frame(width: GameDetailView.sideWidth)
    }
}

/// Page dots under the day title (a counter instead when there are many games).
struct GamePageDots: View {
    let count: Int
    let index: Int
    var body: some View {
        if count > 1 {
            if count <= 9 {
                HStack(spacing: 5.5) {
                    ForEach(0..<count, id: \.self) { i in
                        Capsule().fill(i == index ? DS.pearl.opacity(0.9) : Color.white.opacity(0.25))
                            .frame(width: i == index ? 22 : 7, height: 6.0)
                    }
                }
                .animation(DS.Motion.move, value: index)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityLabel(L.f("Game %d of %d", index + 1, count))
            } else {
                Text("\(index + 1) / \(count)").font(.num(13, .bold)).foregroundStyle(DS.mist).monospacedDigit()
            }
        }
    }
}

/// Build 19: the game header wash, pre-rendered once per colour pair at a fixed size and stretched to the
/// header (smooth gradients scale without visible change). Same stops as the old live-drawn version.
struct StaticWash: View {
    let left: Color
    let right: Color
    @MainActor private static var cache: [String: UIImage] = [:]
    /// Perf-rocket3: first-seen order for `cache`, so the cap trims the stalest washes instead of wiping
    /// all twelve at once (a wipe made every visible header re-render its wash in the same frame).
    @MainActor private static var order: [String] = []

    var body: some View {
        if let img = Self.image(left, right) {
            Image(uiImage: img).resizable().interpolation(.medium)
        } else {
            DS.night
        }
    }

    @MainActor static func image(_ left: Color, _ right: Color) -> UIImage? {
        let key = "\(left)|\(right)"
        if let hit = cache[key] { return hit }
        let w: CGFloat = 400, h: CGFloat = 640
        let view = ZStack {
            DS.night
            RadialGradient(colors: [left.opacity(0.42), left.opacity(0.10), .clear], center: .init(x: 0.05, y: 0.25), startRadius: 0, endRadius: 330)
            RadialGradient(colors: [right.opacity(0.42), right.opacity(0.10), .clear], center: .init(x: 0.95, y: 0.25), startRadius: 0, endRadius: 330)
        }
        .mask(LinearGradient(stops: [.init(color: .white, location: 0),
                                     .init(color: .white.opacity(0.9), location: 0.6),
                                     .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .frame(width: w, height: h)
        let r = ImageRenderer(content: view)
        r.scale = 1   // ~1 MB per pair; smooth gradients need no more
        r.isOpaque = false
        guard let img = r.uiImage else { return nil }
        cache[key] = img
        order.append(key)
        while cache.count > 12, let old = order.first, old != key {
            order.removeFirst()
            cache[old] = nil
        }
        return img
    }
}

/// The game card's colour: the two teams' colours side by side across the top, fading into night.
struct GameCardBackground: View {
    let game: Game
    var body: some View {
        let left = Color(hex: TeamColor.usable(game.leftSide?.colorHex, game.leftSide?.altColorHex))
        let right = Color(hex: TeamColor.usable(game.rightSide?.colorHex, game.rightSide?.altColorHex))
        // Build 29 (audit 28): drawn once per colour pair (like StaticWash) and stretched — the gradients are in unit
        // space, so the stretched image is the same picture; every pager page and peek reuses it.
        if let img = Self.image(left, right) {
            Image(uiImage: img).resizable().interpolation(.medium)
        } else {
            Self.live(left, right).drawingGroup()
        }
    }

    private static func live(_ left: Color, _ right: Color) -> some View {
        ZStack {
            DS.night
            LinearGradient(colors: [left, right], startPoint: .topLeading, endPoint: .topTrailing)
                .opacity(0.85)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black.opacity(0.55), location: 0.35),
                                             .init(color: .black.opacity(0.18), location: 0.75), .init(color: .black.opacity(0.10), location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            LinearGradient(colors: [Color.black.opacity(0.0), Color.black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
        }
    }

    @MainActor private static var cache: [String: UIImage] = [:]
    /// Perf-rocket3: first-seen order for `cache`, so the cap trims the stalest card washes instead of
    /// wiping all sixteen at once (a wipe made every visible card re-render its wash in the same frame).
    @MainActor private static var order: [String] = []
    @MainActor static func image(_ left: Color, _ right: Color) -> UIImage? {
        let key = "\(left)|\(right)"
        if let hit = cache[key] { return hit }
        let r = ImageRenderer(content: live(left, right).frame(width: 390, height: 844))
        r.scale = 1
        r.isOpaque = true
        guard let img = r.uiImage else { return nil }
        cache[key] = img
        order.append(key)
        while cache.count > 16, let old = order.first, old != key {
            order.removeFirst()
            cache[old] = nil
        }
        return img
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

enum DetailTab: String, Hashable {
    case preview, facts, stats, plays, lineup, box, table, series, results, h2h, tracker, highlights, news
    /// b41: the tabs that refresh in place while the game is live (they carry the small pulsing mark).
    static let liveTabs: Set<DetailTab> = [.facts, .stats, .plays, .lineup, .box, .table, .tracker, .highlights]
    var title: String {
        switch self {
        case .highlights: L.s("Highlights")
        case .news: L.s("News")
        case .preview: L.s("Preview")
        case .facts: L.s("Summary")
        case .h2h: L.s("H2H")
        case .stats: L.s("Stats")
        case .plays: L.s("Plays")
        case .lineup: L.s("Lineups")
        case .box: L.s("Box Score")
        case .table: L.s("Table")
        case .series: L.s("Series")
        case .results: L.s("Results")
        case .tracker: L.s("Live pitch")   // b30: reads as the live court
        }
    }
}

/// The tab the user picked per game, so live refreshes, paging and re-presentation never jump back
/// to the first tab.
@MainActor enum GameTabMemory {
    static var tabs: [String: DetailTab] = [:]
}

/// Item 6 (owner recording, build 28: back from a player / team / coach page reset the game to its first tab at the
/// top). What the reader was looking at on each game page, per game id, for the life of the open card: the tab,
/// each tab's scroll offset and the inner pickers (Box Score team, All / Key plays). Cleared when the card closes
/// (a game opened again starts on Summary, as the owner asked in build 11) and when the user swipes to another game.
@MainActor enum GamePageMemory {
    struct Entry { var tab: DetailTab?; var y: [DetailTab: CGFloat] = [:]; var boxTeam: String?; var keyPlays: Bool? }
    static var entries: [String: Entry] = [:]
    static func clearAll() { if !entries.isEmpty { entries = [:] } }
}

struct GameDetailView: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let isCurrent: Bool
    /// Set when the page is the root of the full-screen game cover: the header then draws under the
    /// status bar. Nil when pushed inside another page.
    var topInset: CGFloat? = nil
    var bottomInset: CGFloat = 0
    /// Build 10: drawn as the game card (colours come from the card behind; league chip + grabber, no X).
    var card: Bool = false
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @State private var tab: DetailTab
    /// True until the user picks a tab: while it holds, the tab follows the Summary tab as the tab list fills in.
    @State private var autoTab = true
    @State private var autoSet: DetailTab?
    /// 0 = full header, 1 = compact bar fully shown (continuous, from the scroll offset).
    /// Build 17 (device: body.game 1096 evaluations, game · scroll 9% dropped): the two scroll-driven values live in
    /// their own observable box, read only by the small modifiers that fade the header and the compact bar, so a
    /// scroll no longer re-evaluates the whole page (header + every card of the tab) up to 40 times.
    /// Soccer gaps #2: Stats tab period (0 = full match, 1 = first half, 2 = second half).
    @State private var mcPeriod = 0
    @State private var hs = GameHeaderScroll()
    @State private var tabsHidden = false
    private var collapse: CGFloat { hs.collapse }
    /// 1 = big header fully visible, 0 = faded (it is under the compact bar).
    private var headerFade: CGFloat { hs.headerFade }
    /// Visible height of the page's scroll view (content is at least this tall, so the header can always fully collapse).
    @State private var viewH: CGFloat = 800
    @State private var headerH: CGFloat = 360
    /// b41: the game was live while this page was open (its end triggers one final reload of every tab).
    @State private var liveSeen = false
    @State private var gaveUp = false
    /// Scroll offsets (from rest) over which the compact bar fades in: starts once the big header's crests and
    /// names are under the bar, ends when the header is gone.
    private var collapseRange: ClosedRange<CGFloat> {
        let end = max(80, headerH - 6)
        return max(60, end - 56)...end
    }
    /// Height of the compact bar (status bar + one row); the tabs pin right under it.
    private var barH: CGFloat { (topInset ?? 0) + 52 }
    /// Build 11: the pull-to-close offset lives in gesture state, so a drag the pager or the scroll view takes over
    /// (cancelled, no onEnded) springs back by itself and the card never stays half-pulled. The axis locks after
    /// the first 10 pt: sideways = paging (the card never moves down), down = close.
    private struct PullState { var axis: Int = 0; var y: CGFloat = 0 }   // axis 0 = undecided, 1 = down, 2 = other
    /// Build 20 (owner 11:21: swiping between games got stuck): the pull is a UIKit pan that only BEGINS for a
    /// downward drag at the top of the page and runs alongside the scroll views, so a sideways swipe is never
    /// held by it (the SwiftUI DragGesture of build 19 sat on the page's scroll view and blocked the pager).
    @State private var pullY: CGFloat = 0
    /// Item 2: inside the game card the pull lives on the card (`CardMotion`), which moves the card as a whole;
    /// `pullY` stays 0 there and only moves a page shown outside a card.
    @Environment(\.i20CardMotion) private var motion
    private var pull: CGFloat { (card ? motion?.pull : nil) ?? pullY }

    /// Closing the card: the slide-out starts with the player torn down and translucent surfaces static.
    private func closeCard() {
        YTPlayerModel.releaseActive()
        // b42: in the wide layout the page is a column, not a presented card — closing clears the column.
        if splitDetail { router.gameSheet = nil; return }
        if card { motion?.closing = true }
        dismiss()
    }
    @Environment(\.i20SplitDetail) private var splitDetail
    /// Where the scroll content really starts on screen (frame top + automatic content inset), so the
    /// header buttons always sit just under the status bar whatever the container does with safe areas.
    @State private var scrollTop: CGFloat = 0
    @State private var contentInsetTop: CGFloat = 0
    /// Per-tab scroll memory: switching tabs while the header is collapsed returns each tab to where it was.
    @State private var scrollPos = ScrollPosition(edge: .top)
    @State private var scrollMem = ScrollMemory()
    @State private var debugInfo: InfoRef?
    /// Item 6: the page already landed on its first tab for this stay on show. A return from a pushed page (the
    /// `.task` below restarts on every re-appear) must not land it on Summary again.
    @State private var landed = false
    final class ScrollMemory { var y: CGFloat = 0; var saved: [DetailTab: CGFloat] = [:] }

    init(game: Game, isCurrent: Bool, topInset: CGFloat? = nil, bottomInset: CGFloat = 0, card: Bool = false) {
        self.game = game
        self.isCurrent = isCurrent
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.card = card
        // Build 11 (owner): a game always opens on Summary (its first tab), never a remembered tab or H2H.
        // Build 12: upcoming games (every sport) open on Preview.
        _tab = State(initialValue: game.state == .pre ? .preview : (game.sport.isTeamSport ? (game.sport == .soccer ? .facts : .stats) : .results))
    }

    /// Top padding of the header: lands the button row 6 pt under the status bar.
    private var headerTopPad: CGFloat {
        guard let top = topInset else { return 8 }
        let pad = top + 6 - scrollTop - max(0, contentInsetTop - barH)
        return min(max(pad, 4), top + 6)
    }

    @State private var fx: GameFX?
    @State private var lastLeft = 0
    @State private var lastRight = 0
    @State private var toast: LiveEvent?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var mc: MatchCenterData? { MatchCenterStore.shared.data[game.id] }
    /// b39 (owner recording 03:59: every game reloads on each swipe): memory first, else the game's last saved detail,
    /// so a page is built with its content in the first frame and the load refreshes it silently.
    private var rawDetail: GameDetail? { store.detailNow(game.id) }
    /// Freshest copy: summary header > latest scoreboard > the row we were opened from.
    private var rawG: Game {
        // Build 15: O(1) through the store's board index (was a scan of three day lists on every read of `g`).
        let board = store.boardGame(game)
        if var d = rawDetail?.game {
            // Build 25 (owner IMG_9056, NOP–SAC 30-22 behind): ESPN's summary feed runs ~10–15 s behind its scoreboard
            // (measured 12.2 s on 2026-11-30), so while the game is live the header takes score, period, clock and
            // status from the scoreboard (relay stream / list poll) whenever that copy is further along.
            if let b = board, b.isLive || b.state == .post, d.isLive, Self.ahead(b, of: d) {
                for i in d.competitors.indices {
                    if let bc = b.competitors.first(where: { $0.id == d.competitors[i].id }) { d.competitors[i].score = bc.score }
                }
                d.period = b.period; d.clock = b.clock; d.clockSeconds = b.clockSeconds; d.fetchedAt = b.fetchedAt
                d.statusDetail = b.statusDetail; d.shortDetail = b.shortDetail; d.state = b.state; d.statusName = b.statusName
                if GameText.breakState(d) == nil { d.breakLeaders = nil }
                return d
            }
            // Build 25: same score and period but the scoreboard already says break / play resumed (it runs ahead of
            // the summary): take its status so the header never shows "Q2 0:00" with a live dot.
            if let b = board, b.isLive, d.isLive, b.period == d.period, b.statusName != nil, b.statusName != d.statusName {
                d.statusDetail = b.statusDetail; d.shortDetail = b.shortDetail; d.statusName = b.statusName
                d.clock = b.clock; d.clockSeconds = b.clockSeconds; d.fetchedAt = b.fetchedAt
                if GameText.breakState(d) == nil { d.breakLeaders = nil }
            }
            // Build 10: the summary header only has the minute text; the scoreboard's raw clock (seconds) is the
            // sharper anchor for the ticking mm:ss, so it is used whenever it describes the same period.
            if let b = board, b.isLive, d.isLive, let bc = b.clockSeconds, b.period == d.period,
               (b.fetchedAt ?? .distantPast) >= (d.fetchedAt ?? .distantPast).addingTimeInterval(-90) {
                d.clockSeconds = bc; d.fetchedAt = b.fetchedAt
            }
            return d
        }
        return board ?? game
    }
    private var g: Game { rawG }
    /// Build 25: is the scoreboard copy `b` further along than the summary copy `d` (finished, later period, more
    /// points, or the same score with the clock further on)?
    static func ahead(_ b: Game, of d: Game) -> Bool {
        if b.state == .post && d.state != .post { return true }
        let tot: (Game) -> Int = { $0.competitors.reduce(0) { $0 + (Int($1.score ?? "") ?? 0) } }
        if (b.period ?? 0) != (d.period ?? 0) { return (b.period ?? 0) > (d.period ?? 0) }
        if tot(b) != tot(d) { return tot(b) > tot(d) }
        if let bc = b.clockSeconds, let dc = d.clockSeconds {
            return b.sport == .soccer ? bc > dc : bc < dc   // soccer counts up, the US sports count down
        }
        return false
    }
    private var detail: GameDetail? { rawDetail }
    private var awayColor: Color { Color(hex: TeamColor.usable(g.away?.colorHex, g.away?.altColorHex)) }
    private var homeColor: Color { Color(hex: TeamColor.usable(g.home?.colorHex, g.home?.altColorHex)) }
    private var hidden: Bool { store.scoreHidden(g) }

    private var leftColor: Color { g.homeFirst ? homeColor : awayColor }
    private var rightColor: Color { g.homeFirst ? awayColor : homeColor }

    /// Summary first: the Summary tab when the game has one, else the tab list's first.
    private func setSummary(_ ts: [DetailTab]) {
        // Every sport (owner, IMG_8910/8912): Summary when there is one, else the first tab that is not H2H.
        // Build 12: finished / live games open on Summary, upcoming ones on Preview.
        let t: DetailTab = ts.contains(.facts) ? .facts : ts.contains(.preview) ? .preview : (ts.first { $0 != .h2h } ?? ts.first ?? .stats)
        autoSet = t
        if tab != t { tab = t }
    }

    /// Build 19 (owner, IMG_8966): a finished/live game whose head-to-head data came back empty drops the H2H tab.
    private var h2hEmpty: Bool {
        guard g.state != .pre else { return false }
        if let m = mc, (m.h2h?.reduce(0, +) ?? 0) > 0 || !m.h2hMatches.isEmpty || (m.form.count == 2 && !m.form[0].isEmpty) { return false }
        if let d = detail { return !HeadToHeadCard.hasContent(d) && (d.formGames?.isEmpty ?? true) }   // b38: summary form keeps the tab
        return gaveUp
    }

    private var tabs: [DetailTab] {
        var t = tabsAll
        if h2hEmpty, !LegalData.on { t = t.filter { $0 != .h2h } }   // b45: sections stay ("Not available yet")
        // rugby-gaps: union + league get a Lineups tab (23 / 19-man rosters) once a lineup has arrived —
        // no other non-soccer sport has one.
        if (g.sport == .rugby || g.sport == .rugbyLeague), detail?.lineups.isEmpty == false, !t.contains(.lineup) {
            if let bi = t.firstIndex(of: .box) { t.insert(.lineup, at: bi + 1) } else { t.append(.lineup) }
        }
        // racing-gaps: F1 gets a Qualifying tab once the relay's join has delivered the Q1/Q2/Q3 table.
        if g.leagueKey == "racing/f1", detail?.boxScore.isEmpty == false, !t.contains(.box) { t.append(.box) }
        // Rest-gaps (NCAA hockey): the feed's summary layer for college hockey is empty at the
        // source — no plays, no box score, no team stats. Once the detail has loaded and confirms
        // that, drop the tabs that would only show fake-empty shells; Stats keeps the honest cards.
        if g.sport == .hockey, g.leagueKey.contains("college"), let d = detail,
           d.plays.isEmpty, d.boxScore.isEmpty, d.teamStats.isEmpty {
            t = t.filter { $0 != .box && $0 != .plays }
        }
        // Build 21 (owner IMG_9009, every league and sport): live and finished games get a Highlights tab right after
        // the first tab (Summary, or Stats where there is no Summary); finished games also get the match News tab.
        // Build 24 (owner IMG_9048/9049): no Highlights tab — the highlights card lives only in Stats / Summary and
        // only when the match has videos.
        if g.state == .post, !t.isEmpty { t.append(.news) }
        return t
    }

    /// b39: the tab strip a game shows before its own data is in (the stand-in page draws it in the same place).
    static func peekTabs(_ g: Game) -> [DetailTab] {
        var t: [DetailTab]
        if !g.sport.isTeamSport { t = g.state == .pre ? [.preview, .results] : [.results] }
        else if g.sport == .soccer { t = g.state == .pre ? [.preview, .h2h, .lineup, .table] : [.facts, .stats, .lineup, .h2h, .table, .plays] }
        else if g.sport == .baseball { t = g.state == .pre ? [.preview, .h2h, .lineup, .stats, .box, .plays, .table] : [.stats, .lineup, .box, .plays, .h2h, .table] }
        else { t = g.state == .pre ? [.preview, .h2h, .stats, .box, .plays, .table] : [.stats, .box, .plays, .h2h, .table] }
        if g.state == .post, !t.isEmpty { t.append(.news) }
        return t
    }

    private var tabsAll: [DetailTab] {
        guard g.sport.isTeamSport else { return g.state == .pre ? [.preview, .results] : [.results] }
        switch g.sport {
        // Head-to-head lives at the bottom of Stats once the game has started (keeps the row to five pills).
        case .soccer:
            if g.state == .pre { return [.preview, .h2h, .lineup, .table] }   // build 12: Preview first   // v3 order: Summary · Stats · Lineups · Replay · H2H · Table, extras after
            // Build 18 (owner): no Replay tab (the goal replay sits in Summary), no Moments tab (Plays covers it).
            if g.state == .post { return [.facts, .stats, .lineup, .h2h, .table, .plays] }
            // The live pitch needs real match data: the tab appears once any feed (momentum, shots or key events) has
            // arrived, never as a stuck skeleton. Build 30: shots / events alone are enough (labelled "Partial data").
            // It sits right after Summary so the live court is one swipe away.
            if !LivePitchData.available(g, mc) { return [.facts, .stats, .lineup, .h2h, .table, .plays] }
            return [.facts, .tracker, .stats, .lineup, .h2h, .table, .plays]
        default:
            // Build 10: head-to-head + form going in on every pre-match card, every team sport (opens on it).
            // Build 18: win probability is a compact line inside Stats (no Win % tab), no Moments tab.
            if g.sport == .baseball {
                return g.state == .pre ? [.preview, .h2h, .lineup, .stats, .box, .plays, .table] : [.stats, .lineup, .box, .plays, .h2h, .table]
            }
            return g.state == .pre ? [.preview, .h2h, .stats, .box, .plays, .table] : [.stats, .box, .plays, .h2h, .table]
        }
    }

    @ViewBuilder private var pageStack: some View {
            LazyVStack(spacing: 12.5, pinnedViews: [.sectionHeaders]) {
                header
                    .modifier(GameHeaderFade(hs: hs, reduceMotion: reduceMotion))
                    .padding(.top, -barH)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { headerH = $0 }
                Section {
                    content.padding(.horizontal, 10.5)
                        // At least a screen tall (minus the bar and tabs): a short tab can still collapse the header.
                        .frame(minHeight: max(420, viewH - barH - 60), alignment: .top)
                        .overlay(alignment: .top) { Color.clear.frame(height: 1).offset(y: 108).id("dbg-mid") }
                } header: {
                    // b41 (owner): a small pulsing "Live" mark on the tabs that update during play.
                    PillTabs(items: tabs, selection: $tab, title: { $0.title }, live: { t in g.isLive && DetailTab.liveTabs.contains(t) })
                        .padding(.bottom, 3.5)
                        // Build 21 (owner IMG_9003): no hard black strip — translucent glass tinted with the two teams'
                        // colours, flush under the compact bar (same surface), fading in as the header leaves.
                        .modifier(GameTabsBackdrop(hs: hs, left: leftColor, right: rightColor))
                        // Build 24 (owner IMG_9038): once pinned, the tabs slide away under the compact bar while
                        // reading down and come back on any scroll up.
                        .offset(y: tabsHidden && collapse >= 1 ? -64 : 0)
                        .opacity(tabsHidden && collapse >= 1 ? 0 : 1)
                        .animation(.easeOut(duration: 0.2), value: tabsHidden)
                }
                #if DEBUG
                Color.clear.frame(height: 1).id("dbg-bottom")
                #endif
            }
            .padding(.bottom, 50.5 + bottomInset)
    }

    private func collapseValue(_ y: CGFloat) -> CGFloat {
        let r = collapseRange
        let span: CGFloat = r.upperBound - r.lowerBound
        let f: CGFloat = min(max((y - r.lowerBound) / span, 0), 1)
        return (f * 20).rounded() / 20
    }

    /// b42 (owner IMG_9211: the big header showed empty — no crests, score or names — with the page at rest): the
    /// header / compact-bar fades are re-derived from the real scroll offset whenever the page appears, becomes the
    /// current page, its header is re-measured, or a full-screen video closes, so a stale fade can never hide both.
    private func resyncHeader() {
        let y = scrollMem.y
        let c = collapseValue(y), f = fadeValue(y)
        if hs.collapse != c { hs.collapse = c }
        if hs.headerFade != f { hs.headerFade = f }
    }

    private func fadeValue(_ y: CGFloat) -> CGFloat {
        let end: CGFloat = collapseRange.lowerBound
        let start: CGFloat = end - 90
        let f: CGFloat = min(max((y - start) / (end - start), 0), 1)
        return ((1 - f) * 20).rounded() / 20
    }

    var body: some View { PerfHooks.body("game") { bodyCore } }

    @ViewBuilder private var scrollArea: some View {
        ScrollViewReader { proxy in
        ScrollView {
            pageStack
        }
        #if DEBUG
        .task(id: isCurrent) {
            let y = UserDefaults.standard.integer(forKey: "scrolly")
            guard isCurrent, y > 0 else { return }
            try? await Task.sleep(for: .seconds(9))
            if y == 1 { withAnimation(nil) { proxy.scrollTo("dbg-mid", anchor: .top) } }
            else { withAnimation(nil) { scrollPos.scrollTo(y: CGFloat(y)) } }
        }
        #endif
        .scrollIndicators(.hidden)
        // b35 (owner: the News tab was slow): the game's news is read as soon as the page is the one on show (not on
        // the tab tap), into the same per-game cache the News tab draws from, thumbnails decoded ahead.
        .task(id: isCurrent) { if isCurrent { await prefetchNews() } }
        .modifier(HideOnScrollDown(hidden: $tabsHidden, active: collapse >= 1))
        .gesture(pullGesture)
        .scrollPosition($scrollPos)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, v in
            scrollMem.y = v
            if isCurrent, landed { GamePageMemory.entries[game.id, default: .init()].y[tab] = v }
        }
        .contentMargins(.top, barH, for: .scrollContent)
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            // The compact bar stays fully transparent until the big header (score, crests, names) has scrolled
            // under it, then fades in over the last strip (scorer lines). No overlap at rest.
            collapseValue(geo.contentOffset.y + geo.contentInsets.top)
        } action: { _, v in if hs.collapse != v { hs.collapse = v } }
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            // The big header fades out as it slides under the bar, so the two never show at once.
            fadeValue(geo.contentOffset.y + geo.contentInsets.top)
        } action: { _, v in if hs.headerFade != v { hs.headerFade = v } }
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height.rounded() } action: { _, v in
            if abs(v - viewH) >= 1 { viewH = v }
        }
        .onScrollPhaseChange { _, phase in
            // Never come to rest half-way through the hand-over: snap to the nearer end.
            guard phase == .idle, collapse > 0, collapse < 1 else { return }
            let r = collapseRange
            let target = collapse >= 0.5 ? r.upperBound : r.lowerBound
            withAnimation(Theme.ease) { scrollPos.scrollTo(y: target - contentInsetTop) }
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.top.rounded() } action: { _, v in
            if abs(v - contentInsetTop) >= 1 { contentInsetTop = v }
        }
        .onAppear { resyncHeader() }
        .onChange(of: isCurrent) { _, _ in resyncHeader() }
        .onChange(of: headerH) { _, _ in resyncHeader() }
        .onReceive(NotificationCenter.default.publisher(for: .i24VideoFullScreenEnded)) { _ in resyncHeader() }
        }
    }

    @ViewBuilder private var framedPage: some View {
        scrollArea
        .ignoresSafeArea(edges: topInset == nil ? [] : .vertical)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY.rounded() } action: { v in
            // Ignore readings taken while the page is pulled down or mid-presentation.
            guard pull == 0, v >= -1, v <= (topInset ?? 0) + 120, abs(v - scrollTop) >= 1 else { return }
            scrollTop = max(0, v)
        }
        .onChange(of: tab) { old, t in
            tabsHidden = false
            if t != autoSet { autoTab = false }
            GameTabMemory.tabs[game.id] = t
            if landed { GamePageMemory.entries[game.id, default: .init()].tab = t }
            // Tabs pin once the header has scrolled away; keep them pinned and restore the tab's own position.
            // Build 21: land exactly where the tabs pin, so the first card starts just under them (nothing hidden).
            let pinY = max(0, headerH + 12.5)
            let y = scrollMem.y
            scrollMem.saved[old] = y
            guard y >= pinY - 2 else { return }
            let target = max(scrollMem.saved[t] ?? pinY, pinY)
            Task { @MainActor in
                await Task.yield()
                withAnimation(nil) { scrollPos.scrollTo(y: target - contentInsetTop) }
            }
        }
        .onChange(of: tabs) { _, ts in
            #if DEBUG
            if let t = UserDefaults.standard.string(forKey: "tab"), let dt = DetailTab(rawValue: t), ts.contains(dt), tab != dt { tab = dt; return }
            #endif
            if autoTab { setSummary(ts) } else if !ts.contains(tab) { setSummary(ts) }
        }

        .overlay(alignment: .top) {
            if let t = toast {
                EventToast(event: t, game: g)
                    .padding(.top, (topInset ?? 0) + 4)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .zIndex(2)
                    .onTapGesture { withAnimation(Theme.ease) { toast = nil } }
            }
        }
        .overlay(alignment: .top) {
            compactHeader
                .modifier(GameCompactFade(hs: hs, reduceMotion: reduceMotion))
                .ignoresSafeArea(edges: topInset == nil ? [] : .top)
        }
        .background(card ? Color.clear : Theme.base, ignoresSafeAreaEdges: .all)
        .offset(y: pullY)
        .scaleEffect(1 - min(pullY, 300) / 3000, anchor: .top)
        .toolbar(.hidden, for: .navigationBar)
        #if DEBUG
        .navigationDestination(item: $debugInfo) { InfoPage(ref: $0) }
        #endif
    }

    @ViewBuilder private var taskedPage: some View {
        framedPage
        .task(id: isCurrent) {
            guard isCurrent else {
                // Swiped away: coming back to this game lands on Summary again (build 11 rule).
                landed = false
                GamePageMemory.entries[game.id] = nil
                return
            }
            if !landed {
                landed = true
                if let m = GamePageMemory.entries[game.id], let t = m.tab, tabs.contains(t) {
                    // Item 6: the page was rebuilt while the card stayed open (e.g. under a pushed page): the same
                    // tab and scroll offset as before, never Summary at the top.
                    autoTab = false
                    if tab != t { tab = t }
                    if let y = m.y[t], y > 0 {
                        Task { @MainActor in
                            await Task.yield()
                            withAnimation(nil) { scrollPos.scrollTo(y: y - contentInsetTop) }
                        }
                    }
                } else {
                    // Opening a game or swiping to a neighbour lands on Summary (the strip reveals its first pill).
                    autoTab = true
                    setSummary(tabs)
                }
            }
            // A return from a pushed page keeps the tab, its scroll offset and the inner pickers as they were.
            #if DEBUG
            if let t = UserDefaults.standard.string(forKey: "tab"), let dt = DetailTab(rawValue: t), tabs.contains(dt) { tab = dt }
            #endif
            Task { try? await Task.sleep(for: .seconds(2.2)); gaveUp = true }
            async let mcLoad: Void = MatchCenterStore.shared.load(game)
            await store.loadDetail(game)
            // A first load that fails (slow TLS, flaky network) must not leave the page on skeletons:
            // retry with a short back-off until the summary arrives.
            var wait: Double = 1.5
            while store.details[game.id] == nil, isCurrent, !Task.isCancelled, wait <= 12 {
                try? await Task.sleep(for: .seconds(wait))
                await store.loadDetail(game, force: true)
                wait *= 2
            }
            await mcLoad
            #if DEBUG
            if let which = UserDefaults.standard.string(forKey: "info"), let m = mc {
                try? await Task.sleep(for: .seconds(1))
                switch which {
                case "referee": if let r = m.info?.referee { debugInfo = .referee(r, league: game.leagueKey) }
                case "venue": if let i = m.info { debugInfo = .venue(i, m.weather, home: g.home?.name) }
                default:
                    if let c = m.homeCoachInfo, let t = g.home { debugInfo = .coach(c, team: t.name, teamLogo: t.logoURL, colorHex: t.colorHex) }
                }
            }
            #endif
            await store.pollGame(game)
        }
        .task(id: "\(isCurrent)|\(g.state.rawValue)") {
            // b41 (owner: live tabs only updated when the game was already live at open): the summary poll starts when
            // the game turns live while the page is open, and the moment it ends every tab is reloaded once (final
            // score, stats, ratings, lineup marks). The store runs one poll per game, so this never doubles up.
            guard isCurrent else { return }
            if g.isLive {
                if store.details[game.id]?.game.isLive != true { await store.loadDetail(game, force: true) }
                await store.pollGame(game, startedLive: true)
            } else if g.state == .post, liveSeen {
                await store.loadDetail(game, force: true)
                MatchCenterStore.shared.forget(game.id)
                await MatchCenterStore.shared.load(g)
            }
        }
        .onChange(of: g.isLive, initial: true) { _, live in if live { liveSeen = true } }
        .task(id: isCurrent && g.isLive) {
            // Match-centre extras refresh on their own slower cadence (cached on the relay).
            while isCurrent && g.isLive && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10 * Heat.factor)); await DataStore.shared.waitForForeground()   // b41: 10 s (was 15)
                await MatchCenterStore.shared.load(game)
            }
        }
    }

    @ViewBuilder private var bodyCore: some View {
        taskedPage
        .onChange(of: store.scoreTick[game.id] ?? 0) { _, _ in
            if isCurrent && store.prefs.goalHaptics && !hidden { Haptics.goal() }
            // Build 9: a goal seen by polling (no relay event yet) also gets the flash + one-shot burst.
            if isCurrent, !hidden, g.isLive, g.sport == .soccer || g.sport == .hockey {
                let l = Int(g.leftSide?.score ?? "") ?? 0, r = Int(g.rightSide?.score ?? "") ?? 0
                let leftScored = l > lastLeft
                lastLeft = l; lastRight = r
                fx = GameFX(kind: .goal, color: leftScored ? leftColor : rightColor, seq: (fx?.seq ?? 0) + 1)
            }
        }
        .onChange(of: LiveEventBus.shared.last) { _, ev in
            guard let ev, isCurrent, ev.eventId == game.eventId, !hidden else { return }
            let color: Color = ev.isHome.map { $0 ? homeColor : awayColor } ?? Theme.brand
            fx = GameFX(kind: ev.kind, color: color, seq: (fx?.seq ?? 0) + 1)
            SoundFX.play(key: ev.key, prefs: store.prefs)
            if ev.kind == .red || ev.kind == .goal, store.prefs.goalHaptics { Haptics.goal() }
            UIAccessibility.post(notification: .announcement, argument: "\(NotifCatalog.event(ev.key)?.title ?? ev.kind.title). \(g.leftSide?.shortName ?? "") \(g.leftSide?.score ?? "") \(g.rightSide?.shortName ?? "") \(g.rightSide?.score ?? "")")
            withAnimation(Theme.ease) { toast = ev }
            Task {
                try? await Task.sleep(for: .seconds(3.5))
                if toast?.id == ev.id { withAnimation(Theme.ease) { toast = nil } }
            }
        }
        .onChange(of: isCurrent, initial: true) { _, cur in
            if cur {
                LiveEventBus.shared.openEventId = game.eventId
                if !RelayClient.shared.extraLeagues.contains(game.leagueKey) { RelayClient.shared.extraLeagues.insert(game.leagueKey) }
            } else if LiveEventBus.shared.openEventId == game.eventId { LiveEventBus.shared.openEventId = nil }
        }
        .onDisappear { if LiveEventBus.shared.openEventId == game.eventId { LiveEventBus.shared.openEventId = nil } }
        // b41 (owner: everything live): back in the foreground, a live game's page reloads at once (score, every tab,
        // clips) instead of waiting out its poll's sleep.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            guard isCurrent, g.isLive || g.state == .pre && g.date < Date() else { return }
            Task { @MainActor in
                await store.loadDetail(game, force: true)
                MatchCenterStore.shared.forget(game.id)
                await MatchCenterStore.shared.load(g)
                await ClipStore.shared.load(g, maxAge: 0)
            }
        }
        .onChange(of: rawDetail != nil, initial: true) { _, has in if has, isCurrent { PerfNav.content("game") } }
        .onAppear {
            if isCurrent { PerfNav.appeared("game") }
            lastLeft = Int(g.leftSide?.score ?? "") ?? 0; lastRight = Int(g.rightSide?.score ?? "") ?? 0
            #if DEBUG
            if isCurrent { PerfProbe.endAfterFrame("home_to_game_ms") }
            #endif
        }
        #if DEBUG
        .task(id: isCurrent) {
            // Build 17 profiling harness: `-tabcycle N` walks every tab N times (1.2 s apart) and prints how long each
            // switch takes to its next committed frame (`PERF tab_switch_<tab>_ms`).
            let rounds = UserDefaults.standard.integer(forKey: "tabcycle")
            guard isCurrent, rounds > 0 else { return }
            try? await Task.sleep(for: .seconds(14))
            for r in 0..<rounds {
                for t in tabs where t != tab {
                    let t0 = CACurrentMediaTime()
                    tab = t
                    await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                        DispatchQueue.main.async {
                            CATransaction.begin(); CATransaction.setCompletionBlock { c.resume() }; CATransaction.commit()
                        }
                    }
                    print("PERF tab_switch_\(t.rawValue)_r\(r)_ms=\(Int(((CACurrentMediaTime() - t0) * 1000).rounded()))"); fflush(stdout)
                    try? await Task.sleep(for: .milliseconds(1200))
                    if Task.isCancelled { return }
                }
            }
            print("PERF tabcycle_done=1"); fflush(stdout)
        }
        .task(id: isCurrent) {
            // Screenshot harness: `-fxgoal YES` plays the goal effect (flash + burst) on the open page.
            guard isCurrent, UserDefaults.standard.bool(forKey: "fxgoal") else { return }
            try? await Task.sleep(for: .seconds(6))
            fx = GameFX(kind: .goal, color: leftColor, seq: (fx?.seq ?? 0) + 1)
        }
        #endif
    }

    private func prefetchNews() async {
        for c in g.competitors { TeamSeeds.put(g.leagueKey, c) }
        try? await Task.sleep(for: .milliseconds(700))   // after the slide-in
        guard !Task.isCancelled else { return }
        let names = [g.home?.name, g.away?.name].compactMap { $0 }
        var q = ["league": g.leagueKey]
        for (i, n) in names.prefix(3).enumerated() { q[i == 0 ? "team" : i == 1 ? "team2" : "player"] = n }
        let key = NewsCard.key(g.leagueKey, names)
        await MediaStore.shared.loadNews(key: key, query: q, ttl: 600)
        NewsThumbs.warm((MediaStore.shared.news[key] ?? []).prefix(19).compactMap(\.thumb))
        // b35 (owner: team pages opened empty): both teams' pages (and US teams' stats hub) read ahead, low priority.
        guard g.sport.isTeamSport else { return }
        for c in g.competitors.prefix(2) {
            if Task.isCancelled { return }
            await store.loadTeamPage(g.leagueKey, teamId: c.id)
            if TeamHub.supports(g.leagueKey) { await TeamHubStore.shared.load(g.leagueKey, c.id) }
        }
    }

    // MARK: header

    private var header: some View {
        VStack(spacing: 10.5) {
            if card {
                // Grabber: pull the card down to close.
                Capsule().fill(Color.white.opacity(0.35)).frame(width: 36, height: 4.5).padding(.top, 2)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 9) {
                if card {
                    // Build 19: a visible close button beside the grabber's pull.
                    CircleIconButton(systemImage: "chevron.down", size: 36) { Haptics.select(); closeCard() }
                        .accessibilityLabel(L.s("Close"))
                    Button {
                        Haptics.select()
                        let k = g.leagueKey
                        closeCard()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { router.go(.league(k)) }
                    } label: {
                        HStack(spacing: 7.5) {
                            LeagueLogo(league: LeagueCatalog.league(g.leagueKey), size: 19.5)
                            Text(LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "").font(.system(size: TypeScale.snap(13.5), weight: .bold)).foregroundStyle(DS.pearl)
                                .lineLimit(1).minimumScaleFactor(0.75)
                        }
                        .padding(.leading, 7.5).padding(.trailing, 12.5).frame(height: 36)
                        .contentShape(Capsule())
                        .i20Glass(Capsule(), tint: Color.black.opacity(0.2), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L.s("Opens the league"))
                } else {
                    CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }
                        .accessibilityLabel(L.s("Back"))
                }
                Spacer()
                if AlertSubs.supports(g.leagueKey) {
                    NotifyBellButton(target: .game(g), disabled: g.state == .post || g.state == .postponed)
                }
                LiveActivityButton(game: g)
                ShareLink(item: ScoreCardImage(game: g), message: Text(ShareCard.text(g, hidden: hidden)), preview: SharePreview(ShareCard.text(g, hidden: hidden), image: Image("BrandMark"))) {
                    Glyph(name: "share", size: 19.5).foregroundStyle(DS.pearl)
                        .frame(width: 39.5, height: 39.5)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                        .overlay(Circle().strokeBorder(DS.hairline))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(hidden)
                .opacity(hidden ? 0.4 : 1)
                .accessibilityLabel(L.s("Share score"))
            }
            Text(([card ? nil : LeagueCatalog.league(g.leagueKey)?.name(L.language), GameText.note(g), g.venue].compactMap { $0 }.filter { !$0.isEmpty }).joined(separator: " · "))
                .font(.system(size: TypeScale.snap(12.5), weight: .medium)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 7.5)
            // Build 20 (owner 11:23): a great rivalry gets its name in champagne.
            if let r = Rivalry.of(g) { RivalryChip(rivalry: r).scaleEffect(1.2).padding(.vertical, 2) }
            if g.sport.isTeamSport, g.competitors.count == 2 {
                HStack(alignment: .top, spacing: 0) {
                    bigSide(g.leftSide)
                    VStack(spacing: 9) {
                        if g.state == .pre || g.state == .postponed {
                            Text(g.state == .pre ? GameText.time(g.date) : GameText.status(g))
                                .font(.num(30, .bold)).foregroundStyle(DS.pearl).multilineTextAlignment(.center)
                                .lineLimit(1).minimumScaleFactor(0.6)
                            if g.state == .pre {
                                Text(GameText.shortDate(g.date)).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.mist)
                            }
                        } else {
                            // Build 11: the score always fits BETWEEN the crests (the sides have a fixed width, the
                            // score shrinks with its digit count and can scale down further, never past the column).
                            let scoreLen = (g.leftSide?.score ?? "0").count + (g.rightSide?.score ?? "0").count
                            let scoreSize: CGFloat = scoreLen >= 6 ? 38 : (scoreLen == 5 ? 44 : (scoreLen == 4 ? 50 : 56))
                            HStack(spacing: 5.5) {
                                SpoilerScore(text: g.leftSide?.score ?? "0", hidden: hidden, size: scoreSize,
                                             tone: GameText.tone(g.leftSide, in: g), animated: true) { store.revealed.insert(g.id) }
                                    .overlay(alignment: .top) { if !hidden { RedCardMark(count: g.reds(g.leftSide), scale: 1.6).offset(y: -13.5) } }
                                Text("–").font(.num(30, .medium)).foregroundStyle(DS.slate)
                                SpoilerScore(text: g.rightSide?.score ?? "0", hidden: hidden, size: scoreSize,
                                             tone: GameText.tone(g.rightSide, in: g), animated: true) { store.revealed.insert(g.id) }
                                    .overlay(alignment: .top) { if !hidden { RedCardMark(count: g.reds(g.rightSide), scale: 1.6).offset(y: -13.5) } }
                            }
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 5.5)
                            if g.isLive {
                                // Build 10: the clock ticks mm:ss in front of you (45+1:12 in stoppage).
                                // Build 25 (owner IMG_9061/62): a break says so ("Halftime", "End of Q3") on a steady amber dot.
                                let paused = GameText.breakState(g) != nil
                                HStack(spacing: 5.5) {
                                    LiveDot(size: 5.5, breathing: !paused, paused: paused)
                                    LiveClockText(game: g, font: .num(14, .bold), color: DS.coralText)
                                    if let p = periodText {
                                        Text("· " + p).font(.num(14, .bold)).foregroundStyle(DS.coralText).lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                }
                                .padding(.horizontal, 9.5).padding(.vertical, 4.0)
                                .background(Capsule().fill((paused ? GameText.breakAmber : DS.coral).opacity(0.16)))
                                BreakInfoLines(game: g)
                                // Soccer gaps #17: a VAR review is running — say so while it runs, not after it lands.
                                if mc?.pendingVAR == true {
                                    HStack(spacing: 4.5) {
                                        EventGlyph(name: "var", size: 13.5)
                                        Text(L.s("VAR check")).font(.rounded(12, .heavy))
                                    }
                                    .foregroundStyle(Theme.gold)
                                    .padding(.horizontal, 8).padding(.vertical, 3.5)
                                    .background(Capsule().fill(Theme.gold.opacity(0.16)))
                                }
                            } else {
                                Text(GameText.status(g)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                // nba-gaps: a finished game keeps its timeouts line (only that line renders post-game).
                                if g.state == .post { BreakInfoLines(game: g) }
                            }
                        }
                        if let x = LiveExtrasStore.shared.of(g), CentreLiveLine.has(x, g) {
                            CentreLiveLine(game: g, x: x).scaleEffect(1.2)
                        } else if let sub = GameText.subStatus(g) {
                            Text(sub).font(.system(size: TypeScale.snap(12.0), weight: .medium)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        if g.isLive, g.sport == .baseball, let s = g.situation { BasesView(s: s) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16.5)
                    bigSide(g.rightSide)
                }
                .environment(\.layoutDirection, .leftToRight)
                // b39 (owner: "remove the effects, it jumps"): no entrance — crests, names and score draw in place at full
                // strength in the first frame (the build-9 scale/fade-in replayed on every swipe to a game).
                scorersLine
                // Build 24: the last play, one line (every sport), from the relay's live extras.
                if g.isLive { LastPlayLine(game: g).padding(.horizontal, 10.5) }
            } else {
                Text(g.eventName ?? g.name).font(.rounded(24, .heavy)).multilineTextAlignment(.center)
                Text(g.state == .pre ? GameText.dayTime(g.date) : GameText.status(g)).font(.rounded(17, .bold)).foregroundStyle(.white.opacity(0.8))
            }
        }
        .padding(.horizontal, 12.5)
        // Build 21 (owner IMG_9009): clear room under the status line ("Final", "Kick-off" date) before the tabs.
        .padding(.top, headerTopPad).padding(.bottom, 16)
        .background(alignment: .top) {
            // Build 20: champagne wash behind a rivalry's header (other games unchanged).
            if Rivalry.of(g) != nil {
                LinearGradient(colors: [Rivalry.gold.opacity(0.26), Rivalry.goldDeep.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom)
                    .padding(.top, -240)
                    .overlay(alignment: .bottom) { Rectangle().fill(LinearGradient(colors: [.clear, Rivalry.gold.opacity(0.5), .clear], startPoint: .leading, endPoint: .trailing)).frame(height: 0.75) }
                    .allowsHitTesting(false)
            }
        }
        .background(alignment: .top) {
            headerBackground.opacity(card ? 0 : 1).padding(.top, -240)
                // Build 9: parallax: the team-colour wash moves at ~60% of the scroll speed.
                .visualEffect { c, p in c.offset(y: max(0, -p.frame(in: .scrollView(axis: .vertical)).minY) * 0.4) }
                .overlay(GameFXOverlay(fx: fx).padding(.top, -240))
        }
        .contentShape(Rectangle())
    }

    /// Build 19 (owner recording: the card would not close — it pulled a little, snapped back and the page bounced):
    /// one pull-to-close gesture on the whole page (header or content, when scrolled to the top), read in GLOBAL
    /// coordinates (the bouncing scroll view carried the local frame along with the finger, so the pull never got
    /// past the threshold), closing at ~25% of the height or on a quick flick.
    private var pullGesture: PullToClose {
        PullToClose(enabled: topInset != nil, atTop: { [scrollMem] in scrollMem.y <= 2 }) { y in
            let m = card ? motion : nil
            // Audit 24: once the close has begun the card keeps its pulled offset and slides out from there (no
            // spring-back stacked on the cover's own slide-down).
            if let m, m.closing { return }
            if let m, (y > 0) != m.pulling {
                m.pulling = y > 0
                if y > 0 { YTPlayerModel.pauseActive() }   // item 3: the user started dismissing
            }
            if y == 0 {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { if let m { m.pull = 0 } else { pullY = 0 } }
            } else {
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { if let m { m.pull = y } else { pullY = y } }
            }
        } onEnd: { dy, vy in
            let threshold = min(220, max(120, viewH * 0.25))
            if scrollMem.y <= 4, dy > threshold || vy > 900 {
                Haptics.select()
                closeCard()
            }
        }
    }

    /// "1st Half" / "2nd Half" under a live soccer minute.
    private var periodText: String? {
        guard g.isLive, g.sport == .soccer, let p = g.period else { return nil }
        if GameText.breakState(g) != nil || GameText.status(g) == L.s("Half") { return nil }
        switch p {
        case 1: return L.s("1st Half")
        case 2: return L.s("2nd Half")
        case 3, 4: return L.s("Extra Time")
        default: return nil
        }
    }

    /// Team-colour wash: away colour on the left, home on the right, fading into black.
    /// Build 19 (review #1): drawn ONCE into a static image per colour pair (the two radial gradients + mask used to
    /// be recomposited on every scroll frame under the parallax); the parallax now moves that one flat layer.
    private var headerBackground: some View {
        StaticWash(left: leftColor, right: rightColor)
            .padding(.bottom, -60)
    }

    private func bigSide(_ c: Competitor?) -> some View {
        teamLink(c) { bigSideBody(c) }
    }

    private func bigSideBody(_ c: Competitor?) -> some View {
        VStack(spacing: 7.5) {
            if let c {
                let col = Color(hex: TeamColor.usable(c.colorHex, c.altColorHex))
                TeamLogo(url: c.logoURL, size: 45, fallbackText: c.abbreviation)
                    .frame(width: 70.5, height: 70.5)
                    .contentShape(Circle())
                    .crestMenu(c, leagueKey: g.leagueKey, sport: g.sport)
                    .background(Circle().fill(RadialGradient(colors: [col.opacity(0.35), DS.s1], center: .center, startRadius: 0, endRadius: 52)))
                    .overlay(Circle().strokeBorder(DS.hairline))
                // Build 11 (owner): full names on the card ("Crystal Palace", not "C Palace").
                let tone = hidden ? ResultTone.plain : GameText.tone(c, in: g)
                Text((c.seed.map { $0 + " " } ?? "") + c.displayName).font(.system(size: TypeScale.snap(14.5), weight: tone.weight(.semibold))).foregroundStyle(DS.pearl)
                    .opacity(tone.opacity)
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                if let r = c.record, !r.isEmpty {
                    Text(r).font(.num(12.5, .medium)).foregroundStyle(DS.slate).monospacedDigit()
                }
            }
        }
        .frame(width: Self.sideWidth)
    }

    /// Build 11: fixed width of each team column in the big header (78-pt crest + a little air), so the score
    /// column between them is known and a 3-digit score can never reach a crest.
    static let sideWidth: CGFloat = 97.5

    @ViewBuilder
    private var scorersLine: some View {
        if let d = detail, !hidden, !d.scorers.isEmpty {
            HStack(alignment: .top) {
                Text((d.scorers[g.leftSide?.id ?? ""] ?? []).joined(separator: "\n")).frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                Color.clear.frame(width: 122.5, height: 1)
                Text((d.scorers[g.rightSide?.id ?? ""] ?? []).joined(separator: "\n")).frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
            .font(.system(size: TypeScale.snap(12.0), weight: .medium)).foregroundStyle(DS.mist)
            .padding(.horizontal, 0)
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private var compactHeader: some View {
        HStack(spacing: 7.5) {
            teamLink(g.leftSide) {
                HStack(spacing: 5.5) {
                    TeamLogo(url: g.leftSide?.logoURL, size: 23.5, fallbackText: g.leftSide?.abbreviation ?? "")
                    Text(g.leftSide?.displayShort ?? "").font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .opacity(hidden ? 1 : GameText.tone(g.leftSide, in: g).opacity)
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 7.5) {
                if g.state != .pre { SpoilerScore(text: g.leftSide?.score ?? "0", hidden: hidden, size: 19.5, tone: GameText.tone(g.leftSide, in: g)) { store.revealed.insert(g.id) } }
                if g.isLive { LiveClockPill(game: g, size: 12.0) } else {
                    Text(g.state == .pre ? GameText.time(g.date) : GameText.status(g)).font(.rounded(13, .heavy)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                if g.state != .pre { SpoilerScore(text: g.rightSide?.score ?? "0", hidden: hidden, size: 19.5, tone: GameText.tone(g.rightSide, in: g)) { store.revealed.insert(g.id) } }
            }
            .fixedSize()
            Spacer(minLength: 4)
            teamLink(g.rightSide) {
                HStack(spacing: 5.5) {
                    Text(g.rightSide?.displayShort ?? "").font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .opacity(hidden ? 1 : GameText.tone(g.rightSide, in: g).opacity)
                    TeamLogo(url: g.rightSide?.logoURL, size: 23.5, fallbackText: g.rightSide?.abbreviation ?? "")
                }
            }
        }
        .padding(.horizontal, 12.5)
        .frame(height: 46.5)
        .padding(.top, topInset ?? 0)
        .frame(maxWidth: .infinity)
        // Build 21: same translucent team-tinted surface as the pinned tabs below it (no seam line between them).
        .background { GameBarSurface(left: leftColor, right: rightColor, hs: hs) }
        .environment(\.layoutDirection, .leftToRight)
    }

    /// A team's crest/name/record as one tap target to its page (44 pt minimum, pressed state).
    @ViewBuilder
    func teamLink<TL: View>(_ c: Competitor?, @ViewBuilder label: () -> TL) -> some View {
        let content = label()
        if let c, g.sport.isTeamSport {
            NavigationLink(value: TeamRef(leagueKey: g.leagueKey, teamId: c.id)) {
                content.frame(minHeight: 39.5).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
            .accessibilityLabel(c.name)
            .accessibilityHint(L.s("Opens the team page"))
        } else {
            content
        }
    }

    private var shareText: String {
        let a = g.leftSide?.shortName ?? "", h = g.rightSide?.shortName ?? ""
        if g.state == .pre || hidden { return "\(a) vs \(h) · \(GameText.dayTime(g.date)) — i24 Sports" }
        return "\(a) \(g.leftSide?.score ?? "") – \(g.rightSide?.score ?? "") \(h) · \(GameText.status(g)) — i24 Sports"
    }

    // MARK: tabs

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .preview: AnyView(Group {
            PreviewTab(game: g, mc: mc, detail: detail, gaveUp: gaveUp, homeColor: homeColor, awayColor: awayColor, offline: store.isOffline).equatable()
            if LegalData.on, (detail?.injuries ?? []).isEmpty { NotAvailableCard(title: L.legal("Injuries")).padding(.top, 12.5) }
            })
        case .facts: AnyView(factsTab)
        case .h2h where LegalData.on && mc == nil && !(detail.map { HeadToHeadCard.hasContent($0) } ?? false): AnyView(NotAvailableCard(title: L.legal("Head-to-head")))
        case .h2h: AnyView(Group {
            LazyVStack(spacing: 12.5) {   // build 17: cards build as they scroll in (tab switch)
                if g.state == .pre { KeyAngleCard(game: g, mc: mc, detail: detail) }
                // nba-gaps: the season-series line, on the H2H tab where it belongs (US sports).
                if g.sport != .soccer, let s = detail?.seriesSummary {
                    Text(s).font(.rounded(15.5, .heavy)).frame(maxWidth: .infinity).card()
                }
                if mc != nil || detail != nil { H2HV2(game: g, mc: mc, detail: detail, homeColor: DS.pearl.opacity(0.85), awayColor: DS.sky) }
                else if store.isOffline { OfflineCard { Task { await store.loadDetail(game, force: true) } }.card() }
                else if gaveUp { FirstMeetingCard(game: g) }
                else { SkeletonCard(lines: 4) }
                if mc == nil, let d = detail, !HeadToHeadCard.hasContent(d), g.state == .pre { FirstMeetingCard(game: g) }
                if g.sport == .soccer { TeamCompareCard(game: g, homeColor: homeColor, awayColor: awayColor) }
            }
            })
        case .stats: AnyView(Group {
            LazyVStack(spacing: 12.5) {   // build 17: cards build as they scroll in (tab switch)
                // Build 19: US sports open on Stats — official highlights first for a finished game.
                // Build 21: live too, with the "coming soon" slot until the upload is out.
                // b43 (owner IMG_9216/9217): no separate Highlights card — its recaps live in the clips card below.
                // nba-gaps: the summary's own clips fill the highlights slot when YouTube has none.
                // b41: the game's own clips (full highlight / latest clip + the rest, any length), played inline.
                if g.sport != .soccer, g.state != .pre, !hidden { GameClipsCard(game: g, fallback: detail?.videos, goals: hidden ? [] : (detail?.goals ?? [])) }
                // Build 14: US sports open on Stats (no Summary tab): the result facts sit on top.
                if g.sport != .soccer, g.state == .post, !hidden, g.sport.isTeamSport, g.competitors.count == 2 { ResultFactsCard(game: g, detail: detail, mc: mc) }
                if g.sport == .cricket, !hidden, let d = detail, d.potm != nil || d.chaseLine != nil || !(d.infoNotes ?? []).isEmpty { CricketInfoCard(detail: d) }
                if g.sport == .aussieRules, !hidden, let m = detail?.momentum, !m.isEmpty { MomentumCard(game: g, timeline: m) }
                // nfl-gaps: the feed's scoring summary, once the game has started.
                if g.sport != .soccer, g.state != .pre, !hidden, let ss = detail?.scoringSummary, !ss.isEmpty { ScoringSummaryCard(game: g, plays: ss) }
                // Build 18 (owner): win probability as one compact line inside Stats (was its own Win % tab).
                // nfl-gaps: the tie share rides along when the feed's points carry it.
                if g.sport != .soccer, let wp = detail?.winProbability, wp.count > 2, !hidden {
                    let ties = detail?.winProbPoints.flatMap { pts in pts.count == wp.count ? pts.map(\.tie) : nil }
                    WinProbLine(game: g, values: wp, awayColor: awayColor, homeColor: homeColor, tieValues: ties).equatable()
                }
                AnyView(Group {
                if let m = mc, !hidden, !m.topStats.isEmpty {
                    if !m.periodStats.isEmpty {
                        Segmented(items: [0, 1, 2], selection: $mcPeriod) { p in p == 1 ? L.s("1st half") : p == 2 ? L.s("2nd half") : L.s("Full match") }
                    }
                    MatchStatsCard(game: g, mc: m, homeColor: DS.pearl.opacity(0.85), awayColor: DS.sky, topStats: mcPeriod == 0 ? nil : m.periodStats[mcPeriod == 1 ? "fh" : "sh"]?.topStats)   // v3: pearl vs sky, team colour stays in the header halo
                    if !m.momentum.isEmpty { MomentumCanvasCard(points: m.momentum, homeColor: homeColor, awayColor: awayColor).equatable() }
                    if !m.shots.isEmpty, let hid = m.home?.id {
                        XGRaceCard(shots: m.shots, homeId: hid, homeName: g.home?.shortName ?? "", awayName: g.away?.shortName ?? "", homeColor: homeColor, awayColor: awayColor).equatable()
                        ShotMapCard(shots: m.shots, homeId: hid, homeName: g.home?.shortName ?? "", awayName: g.away?.shortName ?? "", homeColor: homeColor, awayColor: awayColor)
                    }
                    if !m.statGroups.isEmpty { StatGroupsCard(groups: mcPeriod == 0 ? m.statGroups : (m.periodStats[mcPeriod == 1 ? "fh" : "sh"]?.statGroups ?? m.statGroups), homeColor: homeColor, awayColor: awayColor) }
                    if let z = m.attackZones { AttackZonesCard(game: g, zones: z, period: mcPeriod, homeColor: homeColor, awayColor: awayColor) }
                    if !m.playerStats.isEmpty { PlayerStatsCard(game: g, mc: m, homeColor: homeColor, awayColor: awayColor) }
                } else {
                    StatsTab(game: g, detail: detail, awayColor: awayColor, homeColor: homeColor, offline: store.isOffline)
                    // Rest-gaps: the remaining sports' own surfaces, each only when its data arrived.
                    if let d = detail, !hidden {
                        if g.sport == .hockey {
                            if HockeyShotMapCard.hasShots(d.plays) { HockeyShotMapCard(game: g, plays: d.plays, homeColor: homeColor, awayColor: awayColor) }
                            if let ice = d.onIce, g.isLive { HockeyOnIceCard(game: g, onIce: ice) }
                            if !d.plays.isEmpty { ShotsByPeriodCard(game: g, plays: d.plays) }
                        }
                        if g.sport == .baseball {
                            if PitchZoneCard.hasPitches(d.plays) { PitchZoneCard(plays: d.plays) }
                            if let ls = d.liveSituation, g.isLive { LiveSituationCard(situation: ls) }
                        }
                        if RecordSplitsCard.hasContent(g) { RecordSplitsCard(game: g) }
                        // Rest-gaps (Category B): the official league feeds, NHL + MLB only.
                        if g.leagueKey == "hockey/nhl" { NHLExtrasSection(game: g) }
                        if g.leagueKey == "baseball/mlb" { MLBExtrasSection(game: g) }
                    }
                }
                })
                // b42 (owner IMG_9196): Match info + People & place merged into ONE card (venue once, tiles grid, people list).
                if let i = mc?.info { MatchInfoCard(info: i, weather: mc?.weather, broadcast: g.broadcast, officials: mc?.officials ?? [], game: g, mc: mc) }
                // nba-gaps: the shot chart from the plays' own coordinates (basketball, once the game starts).
                if g.sport == .basketball, g.state != .pre, !hidden, let d = detail {
                    BasketballShotChartCard(game: g, plays: d.plays, awayColor: awayColor, homeColor: homeColor)
                }
                // nba-gaps: game info from the summary (officials / attendance / venue) + the game's
                // leaders during and after the game (the same card Preview uses before it).
                if g.sport != .soccer, let d = detail, d.hasGameInfo { GameInfoCard(game: g, detail: d) }
                if g.sport != .soccer, g.state != .pre, !hidden, let d = detail, d.leaders?.isEmpty == false {
                    KeyPlayersCard(game: g, mc: nil, detail: d, homeColor: homeColor, awayColor: awayColor)
                }
                if let m = mc, m.info == nil { MatchPeopleCard(game: g, mc: m) }   // b42: only when there is no Match info card to hold them
                // nfl-gaps: every broadcast outlet the summary lists leads the news surface (the recap
                // itself is the basketball round's RecapCard in the News tab).
                if g.sport != .soccer, !hidden, let bs = detail?.broadcastNames, !bs.isEmpty { BroadcastCard(names: bs) }
                // Build 34 (owner IMG_9123): after the game the News tab carries the headlines; no second copy here.
                if !LegalData.on, g.sport != .soccer, g.state != .post { NewsCard(leagueKey: g.leagueKey, names: [g.home?.name, g.away?.name].compactMap { $0 }) }
            }
            .highlightsPoll(g)   // b25: videos asked for even while no card shows
            .clipsPoll(g)        // b41: the game's own clips (every 30 s while live and 3 h after full time)
            if LegalData.on, g.state != .pre, mc == nil, (detail?.leaders?.isEmpty ?? true), (detail?.boxScore ?? []).isEmpty {
                NotAvailableCard(title: L.legal("Player stats")).padding(.top, 12.5)
            }
            })
        case .plays where LegalData.on && (detail?.plays ?? []).isEmpty: AnyView(NotAvailableCard(title: L.legal("Plays and commentary")))
        case .plays: AnyView(PlaysTab(game: g, plays: detail?.plays ?? [], detail: detail, awayColor: awayColor, homeColor: homeColor, hidden: hidden, names: detail?.athleteNames))
        case .lineup where LegalData.on && mc == nil && (detail?.lineups ?? []).isEmpty && (detail?.battingOrders ?? []).isEmpty:
            AnyView(NotAvailableCard(title: L.legal("Line-ups")))
        case .lineup: AnyView(Group {
            if g.sport == .baseball {
                BattingOrderView(game: g, orders: detail?.battingOrders ?? [])
            } else if g.sport == .rugby || g.sport == .rugbyLeague {
                RugbyLineupCard(game: g, lineups: detail?.lineups ?? [])
            } else if let m = mc, let h = m.home, let a = m.away, h.starters.contains(where: { $0.x != nil }) {
                LineupTabV3(game: g, home: h, away: a, potm: m.potmName, homeColor: homeColor, awayColor: awayColor, mc: m, espnLineups: detail?.lineups ?? []).equatable()
            } else {
                LineupTab(game: g, lineups: detail?.lineups ?? [], awayColor: awayColor, homeColor: homeColor)
            }
            })
        case .box where LegalData.on && (detail?.boxScore ?? []).isEmpty: AnyView(NotAvailableCard(title: L.legal("Box score")))
        case .box: AnyView(Group {
            if g.leagueKey == "racing/f1", let t = detail?.boxScore.first {
                QualifyingCard(table: t)
            } else if g.sport == .basketball {
                BasketballBoxScore(game: g, tables: detail?.boxScore ?? [])   // b42: official NBA app layout, every basketball league
            } else {
                BoxScoreTab(game: g, tables: detail?.boxScore ?? [])
            }
            })
        case .table: AnyView(Group {
            StandingsSection(leagueKey: g.leagueKey, highlight: Set(g.competitors.map(\.id)),
                             tables: (detail?.standings.isEmpty == false) ? detail?.standings : nil, pushTeams: true,
                             teamColors: [g.home?.id ?? "-": homeColor, g.away?.id ?? "--": awayColor],
                             liveExtra: g.isLive ? [g] : [])
            })
        case .series: AnyView(SeriesTab(game: g, detail: detail))
        case .results: AnyView(ResultsTab(game: g, hidden: hidden))
        case .highlights: AnyView(Group {
            LazyVStack(spacing: 12.5) {
                if hidden { EmptyCard(title: L.s("Scores are hidden"), subtitle: L.s("Tap the score to reveal it first.")).card() }
                else {
                    // b43: one clips card (official recaps merged in).
                    // nba-gaps: the summary's own clips when YouTube has none for this game.
                    GameClipsCard(game: g, fallback: detail?.videos, goals: hidden ? [] : (detail?.goals ?? []))
                }
            }
            .clipsPoll(g)   // b41
            })
        case .news: AnyView(Group {
            LazyVStack(spacing: 12.5) {
                // nba-gaps: the game's own recap leads the News tab once the game is over.
                if g.state == .post, let r = detail?.recap { RecapCard(recap: r) }
                NewsCard(leagueKey: g.leagueKey, names: [g.home?.name, g.away?.name].compactMap { $0 }, limit: 15,
                         emptyText: L.s("No news about this game yet"))
            }
            })
        case .tracker: AnyView(Group {
            if hidden { EmptyCard(title: L.s("Scores are hidden"), subtitle: L.s("Tap the score to reveal it first.")).card() }
            else { PitchTrackerCard(game: g, mc: mc, homeColor: homeColor, awayColor: awayColor) }
            })
        }
    }
}

extension GameDetailView {
    @ViewBuilder
    var factsTab: some View {
        LazyVStack(spacing: 12.5) {   // build 17: cards build as they scroll in (tab switch)
            let hiddenNow = store.scoreHidden(g)
            // b35 (owner): no auto-written story card on Summary (it was cut as heavy).
            // Build 19 (owner, top priority): official highlight videos right at the top of a finished game's Summary.
            // Build 21: live and finished, with the shimmering "coming soon" slot until the upload is out.
            // Build 30 (owner): a small live 2D pitch first on live soccer games (pressure zone, shots, key events), only
            // from real match data; tap opens the Pitch tab.
            if !hiddenNow, let m = mc, LivePitchData.available(g, m) {
                LivePitchMini(game: g, mc: m, homeColor: homeColor, awayColor: awayColor) { tab = .tracker }
            }
            // b41 (owner): the game's own clips first — full highlight after full time, the latest clip while live.
            if g.state != .pre, !hiddenNow { GameClipsCard(game: g, fallback: detail?.videos, goals: hidden ? [] : (detail?.goals ?? [])) }
            // b43 (owner IMG_9216/9217): the separate Highlights card is gone; its recaps are in the clips card above.
            // b35 (owner: heavy cards): the auto-written "The story" card is gone from Summary.
            // Build 14 (owner item 3): "First win vs X since 2019", the winner's run.
            if g.state == .post, !hiddenNow, g.sport.isTeamSport, g.competitors.count == 2 { ResultFactsCard(game: g, detail: detail, mc: mc) }
            if g.state == .post, !hiddenNow, let m = mc { PlayerOfMatchCard(game: g, mc: m) }
            if !hiddenNow, let m = mc, !m.topPlayersHome.isEmpty || !m.topPlayersAway.isEmpty { TopPlayersCard(game: g, mc: m, homeColor: homeColor, awayColor: awayColor) }
            if !hiddenNow, let m = mc, !m.insights.isEmpty { InsightsCard(game: g, insights: m.insights) }
            // Build 18 (owner): the goal replay lives here (the Replay tab is gone).
            if !hiddenNow, g.state != .pre, let m = mc, let hid = m.home?.id {
                let goals = m.shots.filter { $0.isGoal }.sorted { ($0.minute, $0.added ?? 0) < ($1.minute, $1.added ?? 0) }
                if !goals.isEmpty { GoalReplayCard(game: g, goals: goals, homeId: hid, events: m.events, homeColor: homeColor, awayColor: awayColor) }
            }
            // Build 18 (owner): one events list (the separate match-flow strip is gone).
            if let m = mc, !hiddenNow, !m.events.isEmpty {
                EventsListCard(game: g, events: m.events, homeColor: homeColor, awayColor: awayColor)
                if !m.shootout.isEmpty { ShootoutCard(game: g, kicks: m.shootout) }
            } else if !hiddenNow, let d = detail { KeyMomentsCard(game: g, plays: d.plays, homeColor: homeColor, awayColor: awayColor) }
            // Build 15: never placeholders when the list already knows the game (goals, minute, venue).
            else if detail == nil { BoardFactsCard(game: g, hidden: hiddenNow) }
            if let m = mc, !hiddenNow { FanRatingsCard(game: g, mc: m, homeColor: homeColor, awayColor: awayColor) }
            // Build 45: cards, substitutions and the minute-by-minute need a licensed feed (not in the free sources).
            if LegalData.on, mc == nil, g.state != .pre { NotAvailableCard(title: L.legal("Cards and substitutions")) }
            // Build 34 (owner IMG_9123): injuries live in Lineups and headlines in the News tab (after the game),
            // so Summary no longer repeats them.
            if !LegalData.on, g.state != .post { NewsCard(leagueKey: g.leagueKey, names: [g.home?.name, g.away?.name].compactMap { $0 }) }
        }
        .highlightsPoll(g)   // b25: videos asked for even while no card shows
        .clipsPoll(g)        // b41
    }
}

/// Build 17: scroll-driven header values (see `GameDetailView.hs`).
@MainActor @Observable final class GameHeaderScroll {
    var collapse: CGFloat = 0
    var headerFade: CGFloat = 1
}
private struct GameHeaderFade: ViewModifier {
    let hs: GameHeaderScroll; let reduceMotion: Bool
    func body(content: Content) -> some View { content.opacity(reduceMotion ? (hs.collapse > 0 ? 0 : 1) : hs.headerFade) }
}
private struct GameTabsBackdrop: ViewModifier {
    let hs: GameHeaderScroll; let left: Color; let right: Color
    func body(content: Content) -> some View {
        content.background {
            GameBarSurface(left: left, right: right, hs: hs)
                // b35: reaches up under the compact bar too, so no strip of content shows between the bar and the tabs.
                .padding(.top, -12)
                .opacity(min(1, hs.collapse * 1.6))
                .animation(nil, value: hs.collapse)
                .allowsHitTesting(false)
        }
    }
}
/// Build 21: the compact bar and the pinned tabs share one translucent surface: ultra-thin material + a soft
/// wash of the two teams' colours (left team on the left), never an opaque fill.
struct GameBarSurface: View {
    let left: Color; let right: Color
    /// Item 5: with the header's scroll state the surface knows when it is invisible (collapse 0).
    var hs: GameHeaderScroll? = nil
    @Environment(\.i20CardMotion) private var motion
    var body: some View {
        // Item 5: the blur is drawn only while it can be seen and the card is still. At rest at the top (collapse 0,
        // the surface is fully transparent) and while the card slides or is pulled, a static fill stands in, so the
        // material is never re-sampled on every frame of a transition.
        // b35 (owner: summary text bled through between the score row and the tabs): an opaque night base under the
        // teams' wash — content scrolling under the compact bar and the pinned tabs is fully covered (no material, so
        // nothing is re-sampled per frame either).
        ZStack {
            Rectangle().fill(DS.night)
            LinearGradient(colors: [left.opacity(0.34), DS.night.opacity(0.18), right.opacity(0.34)], startPoint: .leading, endPoint: .trailing)
        }
        .environment(\.colorScheme, .dark)
    }
}
private struct GameCompactFade: ViewModifier {
    let hs: GameHeaderScroll; let reduceMotion: Bool
    func body(content: Content) -> some View {
        let c = hs.collapse
        content
            .opacity(c)
            .offset(y: reduceMotion ? 0 : (1 - c) * -8)
            .animation(nil, value: c)
            .allowsHitTesting(c > 0.6)
            .accessibilityHidden(c < 0.6)
    }
}

// MARK: - Live Activity button

struct LiveActivityButton: View {
    @Environment(DataStore.self) private var store
    let game: Game
    @State private var running = false
    var body: some View {
        if game.sport.isTeamSport {
            let over = game.state == .post || game.state == .postponed
            Button {
                Task {
                    if running { await LiveActivityManager.shared.end(game.id) }
                    else { LiveActivityManager.userStartedOnce = true; await LiveActivityManager.shared.start(game, store: store, userTap: true) }
                    running = LiveActivityManager.shared.isRunning(game.id)
                    Haptics.select()
                }
            } label: {
                Glyph(name: "pin", size: 19.5)
                    .foregroundStyle(running ? DS.mint : DS.pearl)
                    .frame(width: 39.5, height: 39.5)
                    .background(Circle().fill(running ? DS.emerald.opacity(0.16) : Color.white.opacity(0.07)))
                    .overlay(Circle().strokeBorder(running ? DS.mint.opacity(0.25) : DS.hairline))
            }
            .buttonStyle(.plain)
            .disabled(over)
            .opacity(over ? 0.4 : 1)
            .accessibilityLabel(running ? L.s("Unpin score from Lock Screen") : L.s("Pin score to Lock Screen"))
            .accessibilityHint(L.s("Live pin"))
            .onAppear { running = LiveActivityManager.shared.isRunning(game.id) }
            .onChange(of: running) { _, on in
                guard on else { return }
                ToastCenter.shared.show(L.s("Pinned to Lock Screen"), symbol: "checkmark.circle.fill")
            }
            .firstTimeTip(key: "tip.la", text: L.s("Pin score to Lock Screen"), symbol: "platter.filled.top.iphone", enabled: !over)
        }
    }
}

// MARK: - Stats tab

struct StatsTab: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let detail: GameDetail?
    let awayColor: Color
    let homeColor: Color
    var offline: Bool = false

    var body: some View {
        VStack(spacing: 12.5) {
            if game.state == .pre, let d = detail, !d.previousMeetings.isEmpty || d.form != nil { HeadToHeadCard(game: game, detail: d) }
            if game.sport == .baseball, game.competitors.contains(where: { !$0.linescores.isEmpty }), !store.scoreHidden(game) { BaseballLineCard(game: game) }
            else if game.sport != .soccer, game.competitors.contains(where: { !$0.linescores.isEmpty }), !store.scoreHidden(game) { linescore }
            if let groups = detail?.statGroups, !groups.isEmpty, !store.scoreHidden(game) {
                TeamStatGroupsCard(groups: groups, game: game, awayColor: awayColor, homeColor: homeColor)
            } else if let stats = detail?.teamStats, !stats.isEmpty, !store.scoreHidden(game) {
                VStack(spacing: 12.5) {
                    Text(L.s("Team Stats")).cardTitle()
                    // nba-gaps: every team stat the feed sends (25 in the NBA — the old 14 cap cut rushing /
                    // points off turnovers / fast-break / paint / team fouls / largest lead / lead changes).
                    ForEach(stats) { s in StatBar(stat: s, awayColor: awayColor, homeColor: homeColor, flip: game.homeFirst) }
                }
                .card()
            } else if detail != nil, LegalData.on, game.state != .pre {
                NotAvailableCard(title: L.legal("Team stats"))
            } else if detail != nil {
                EmptyCard(title: L.s("No stats yet"), subtitle: game.state == .pre ? L.s("Stats appear once the game starts.") : nil).card()
            } else if offline {
                OfflineCard { Task { await store.loadDetail(game, force: true) } }.card()
            } else {
                SkeletonCard(lines: 6)
            }
            // nba-gaps: what the running scores say — times tied + each side's biggest unanswered run.
            if game.sport == .basketball, game.state != .pre, let d = detail, !store.scoreHidden(game) {
                GameFlowCard(game: game, plays: d.plays, awayColor: awayColor, homeColor: homeColor)
            }
        }
    }

    /// "1 2 3 4", overtime as "OT" (then "2OT"…) for basketball, football and hockey.
    private func periodLabel(_ i: Int, of n: Int) -> String {
        let reg: Int? = switch game.sport { case .basketball: (game.leagueKey.contains("college") && !game.leagueKey.contains("women")) ? 2 : 4; case .football: 4; case .hockey: 3; default: nil }
        guard let r = reg, i >= r else { return "\(i + 1)" }
        return i == r ? "OT" : "\(i - r + 1)OT"
    }

    private var linescore: some View {
        let n = game.competitors.map(\.linescores.count).max() ?? 0
        return VStack(spacing: 5.5) {
            // Fixed, equal-width period columns, right-aligned, after a flexible team column.
            let col: CGFloat = n > 9 ? 26 : n > 5 ? 32 : 40
            HStack(spacing: 0) {
                Text("").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(0..<n, id: \.self) { i in Text(periodLabel(i, of: n)).frame(width: col, alignment: .trailing) }
                Text("T").frame(width: col + 6, alignment: .trailing)
            }
            .font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            ForEach([game.away, game.home].compactMap { $0 }) { c in
                HStack(spacing: 0) {
                    let tone = GameText.tone(c, in: game)
                    Text(c.abbreviation).font(.rounded(15, tone.weight(.semibold))).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        .opacity(tone.opacity)
                    ForEach(0..<n, id: \.self) { i in
                        Text(c.linescores[safe: i] ?? "").frame(width: col, alignment: .trailing)
                            .fontWeight(c.setWins?[safe: i] == true ? .bold : .regular)
                    }
                    Text(c.score ?? "").fontWeight(tone.scoreWeight(.bold)).frame(width: col + 6, alignment: .trailing)
                        .opacity(tone.opacity)
                }
                .font(.num(15, .regular)).monospacedDigit()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct StatBar: View {
    let stat: TeamStat
    let awayColor: Color
    let homeColor: Color
    /// Soccer: the home side is drawn on the left.
    var flip: Bool = false
    var body: some View {
        let lv = flip ? stat.homeValue : stat.awayValue, rv = flip ? stat.awayValue : stat.homeValue
        let lt = StatFormat.value(flip ? stat.home : stat.away, stat: stat)
        let rt = StatFormat.value(flip ? stat.away : stat.home, stat: stat)
        let lc = flip ? homeColor : awayColor, rc = flip ? awayColor : homeColor
        let sum = lv + rv
        let total = max(sum, 0.0001)
        VStack(spacing: 5.5) {
            HStack(alignment: .firstTextBaseline, spacing: 7.5) {
                Text(lt).font(.num(17, .semibold)).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(lv >= rv ? .white : .white.opacity(0.65))
                    .frame(minWidth: 39.5, alignment: .leading)
                Text(StatFormat.label(stat)).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
                Text(rt).font(.num(17, .semibold)).monospacedDigit().lineLimit(1).fixedSize()
                    .foregroundStyle(rv >= lv ? .white : .white.opacity(0.65))
                    .frame(minWidth: 39.5, alignment: .trailing)
            }
            GeometryReader { geo in
                if sum > 0, sum.isFinite {
                    let w = max(12, geo.size.width - 4)
                    // Both parts always add up to the row width (a 0 no longer pushes the other bar past the card).
                    let lw = min(w - 6, max(6, w * min(1, max(0, lv / total))))
                    HStack(spacing: 3.5) {
                        Capsule().fill(lc.opacity(lv >= rv ? 1 : 0.55)).frame(width: lw)
                        Capsule().fill(rc.opacity(rv >= lv ? 1 : 0.55)).frame(width: w - lw)
                    }
                    .animation(Theme.spring, value: lv)
                } else {
                    Capsule().fill(Color.white.opacity(0.08))
                }
            }
            .frame(height: 4.5)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .combine)
    }
}

/// One style for every stat label (title case, localized) and percentages shown as percentages.
enum StatFormat {
    static func isPercent(_ stat: TeamStat) -> Bool {
        let k = stat.key.lowercased(), l = stat.label.lowercased()
        return k.contains("pct") || k.contains("percent") || k.contains("possession") || l.contains("%") || l.contains("possession")
    }

    static func value(_ raw: String, stat: TeamStat) -> String {
        guard isPercent(stat) else { return raw }
        let t = raw.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        guard let v = Double(t), v.isFinite else { return raw }
        let pct = v <= 1 && !t.contains("-") && (t.contains(".") || v == 0) ? v * 100 : v
        return "\(Int(pct.rounded()))%"
    }

    static func label(_ stat: TeamStat) -> String {
        var l = stat.label.trimmingCharacters(in: .whitespaces)
        if l == l.uppercased(), l.count > 3 {           // "SHOTS", "ON GOAL" -> "Shots", "On Goal"
            l = l.lowercased().capitalized
        }
        l = l.replacingOccurrences(of: " %", with: "").replacingOccurrences(of: "%", with: "")
        let fixed: [String: String] = ["Possession": "Possession", "On Target": "Shot Accuracy", "On Goal": "Shots on Goal",
                                       "Shots": "Shots", "Penalty Kicks Taken": "Penalties Taken", "Penalty Goals": "Penalty Goals"]
        return L.s(fixed[l] ?? l)
    }
}

// MARK: - Play-by-play

struct PlaysTab: View {
    /// Build 14 (audit): rows keyed by the play's own id (a new play on top no longer rebuilds every row).
    static func keyed(_ ps: [Play]) -> [(String, Play)] {
        var seen: [String: Int] = [:]
        return ps.map { p in
            let n = seen[p.id, default: 0]; seen[p.id] = n + 1
            return (n == 0 ? p.id : p.id + "#\(n)", p)
        }
    }
    let game: Game
    let plays: [Play]
    /// nfl-gaps: the summary detail, for the drive chart that leads the tab (football).
    var detail: GameDetail? = nil
    let awayColor: Color
    let homeColor: Color
    let hidden: Bool
    /// nba-gaps: athlete id → name from the summary, for play tap-through.
    var names: [String: String]? = nil
    @State private var keyOnly = false
    @State private var teamFilter: String = ""
    @State private var playerFilter: String = ""
    @State private var showAll: Set<Int> = []

    /// nba-gaps: players who appear in the feed (as any participant), for the player filter.
    private var playerOptions: [(id: String, name: String)] {
        guard let names else { return [] }
        var seen = Set<String>()
        var out: [(id: String, name: String)] = []
        for p in plays {
            for id in p.participantIds ?? [] where seen.insert(id).inserted {
                if let n = names[id], !n.isEmpty { out.append((id, n)) }
            }
        }
        return out.sorted { $0.name < $1.name }
    }

    var body: some View {
        // Build 17 (device: game tab taps 150–270 ms): up to 120 play cards were built at once on every switch to
        // Plays; now only the ones on screen (lazy inside the page's lazy stack).
        LazyVStack(spacing: 9) {
            // nfl-gaps: the drive chart the plays belong to (and the drive in progress, live) leads the tab.
            if !hidden, let drives = detail?.drives, !drives.isEmpty {
                if game.state == .live, let cur = detail?.currentDrive { CurrentDriveCard(game: game, drive: cur, awayColor: awayColor, homeColor: homeColor) }
                DriveChartCard(game: game, drives: drives, awayColor: awayColor, homeColor: homeColor)
            }
            Segmented(items: [false, true], selection: $keyOnly) { $0 ? L.s("Key Plays") : L.s("All Plays") }
            // nba-gaps: filter the feed to one team (US sports; soccer keeps its single combined feed).
            if game.sport != .soccer, game.competitors.count == 2 {
                Segmented(items: [""] + game.competitors.map(\.id), selection: $teamFilter) { id in
                    id.isEmpty ? L.s("Both teams") : (game.competitors.first { $0.id == id }?.abbreviation ?? "")
                }
            }
            // nba-gaps: one player's plays only (any participant role), from the same menu row.
            if game.sport != .soccer, !playerOptions.isEmpty {
                Menu {
                    Button(L.s("All players")) { playerFilter = "" }
                    ForEach(Array(playerOptions.enumerated()), id: \.offset) { _, o in
                        Button(o.name) { playerFilter = o.id }
                    }
                } label: {
                    HStack(spacing: 5.5) {
                        Text(playerFilter.isEmpty ? L.s("All players") : (names?[playerFilter] ?? ""))
                            .font(.rounded(13.5, .semibold)).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(DS.pearl)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(DS.hairline))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            let base0 = game.sport == .soccer ? PlayText.fillPeriods(plays.filter { !PlayText.isNoise($0) }) : plays.filter { !PlayText.isNoise($0) }
            let baseP = playerFilter.isEmpty ? base0 : base0.filter { $0.participantIds?.contains(playerFilter) == true }
            let base = teamFilter.isEmpty ? baseP : baseP.filter { $0.teamId == teamFilter }
            // Key Plays keep half time / full time as anchors (with the score) between the goals and cards.
            let list = keyOnly ? base.filter { game.sport == .soccer ? (PlayText.isKeyMoment($0, subs: true) || [.halfTime, .fullTime].contains(PlayText.kind($0))) : $0.isKey } : base
            if hidden {
                EmptyCard(title: L.s("Score hidden"), subtitle: L.s("Tap to reveal")).card()
            } else if list.isEmpty {
                EmptyCard(title: L.s("No plays yet")).card()
            } else {
                let shown = game.sport == .soccer ? PlayText.dedupe(Self.clean(list), game: game) : Self.clean(list)
                let periods = Self.groups(shown)
                ForEach(periods, id: \.period) { grp in
                    let open = keyOnly || showAll.contains(grp.period)
                    let minor = grp.plays.filter { game.sport == .soccer && PlayText.isMinor($0) }.count
                    LazyVStack(alignment: .leading, spacing: 7.5) {
                        Text(Self.periodTitle(grp.period, game: game)).font(.rounded(15, .heavy)).foregroundStyle(Theme.secondary)
                            .padding(.top, 5.5).padding(.leading, 3.5)
                        ForEach(Self.keyed(grp.plays.filter { open || game.sport != .soccer || !PlayText.isMinor($0) }), id: \.0) { _, p in card(p) }
                        if minor > 0 {
                            Button {
                                withAnimation(Theme.ease) { if open { showAll.remove(grp.period) } else { showAll.insert(grp.period) } }
                            } label: {
                                Text(open ? L.s("Show less") : L.f("Show all (%d more)", minor))
                                    .font(.rounded(14, .bold)).foregroundStyle(Theme.secondary)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(Capsule().fill(Color.white.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        // Item 6: All / Key plays stays as picked across a pushed page or a tab switch.
        .onAppear { if let k = GamePageMemory.entries[game.id]?.keyPlays, k != keyOnly { keyOnly = k } }
        .onChange(of: keyOnly) { _, v in GamePageMemory.entries[game.id, default: .init()].keyPlays = v }
    }

    struct PeriodGroup { let period: Int; let plays: [Play] }

    /// Newest period first, plays keep the feed's order inside each period.
    static func groups(_ plays: [Play]) -> [PeriodGroup] {
        var order: [Int] = []
        var map: [Int: [Play]] = [:]
        for p in plays {
            let k = p.period ?? 0
            if map[k] == nil { order.append(k) }
            map[k, default: []].append(p)
        }
        return order.map { PeriodGroup(period: $0, plays: map[$0] ?? []) }
    }

    static func periodTitle(_ n: Int, game: Game) -> String {
        switch game.sport {
        case .soccer:
            switch n { case 1: return L.s("1st Half"); case 2: return L.s("2nd Half"); case 3, 4: return L.s("Extra Time"); case 5: return L.s("Penalties"); default: return L.s("Match") }
        case .basketball, .football: return n > 4 ? L.s("Overtime") : L.f("Quarter %d", n)
        case .hockey: return n >= 5 ? L.s("Shootout") : (n > 3 ? L.s("Overtime") : L.f("Period %d", n))
        case .baseball: return L.f("Inning %d", n)
        default:
            // Rest-gaps: the feed names the period ("Set" in volleyball/tennis-style formats) — use it.
            if let pn = game.periodName, !pn.isEmpty { return "\(pn) \(n)" }
            return L.f("Period %d", n)
        }
    }

    /// ESPN sometimes repeats a play and sends blank ones; show each once.
    /// nba-gaps: no count cap — a full NBA feed is 400+ plays and the list is lazy; the old 120 cap
    /// silently dropped the whole first half.
    static func clean(_ plays: [Play]) -> [Play] {
        var seen = Set<String>()
        return plays.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && seen.insert($0.id).inserted }
    }

    private func card(_ p: Play) -> some View {
        let isHome = p.teamId != nil && p.teamId == game.home?.id
        let isAway = p.teamId != nil && p.teamId == game.away?.id
        let team = isHome ? game.home : isAway ? game.away : nil
        let accent = isHome ? homeColor : isAway ? awayColor : Color.white.opacity(0.18)
        let k = PlayText.kind(p)
        let line = PlayText.line(p, game: game)
        let soccer = game.sport == .soccer
        // Every row has an icon and a type label (build 10: some rows showed only a score or a minute).
        let usTitle = p.kind.map { L.s($0) } ?? ""
        let title: String = soccer ? (line.title.isEmpty ? PlayText.fallbackTitle(p.text) : line.title)
            : (usTitle.isEmpty || usTitle == p.text ? L.s("Play event") : usTitle)   // body already shows the sentence
        let big = soccer && [PlayText.Kind.goal, .penaltyGoal, .ownGoal, .red, .yellow, .penaltyMissed].contains(k)
        // nba-gaps: the play's real-world time beside the game clock (US sports, when the feed sends it).
        let clockText = soccer ? p.clock : p.clock + (p.period.map { " · P\($0)" } ?? "") + (p.wallclock.map { " · " + Self.wallFmt.string(from: $0) } ?? "")
        let content = HStack(alignment: .top, spacing: 10.5) {
            Capsule().fill(accent).frame(width: 3.5)
            VStack(alignment: .leading, spacing: 3.0) {
                HStack(spacing: 5.5) {
                    if soccer { PlayGlyph(kind: k, text: p.text, size: 14.5) }
                    else { I20Icon(KeyMomentsCard.icon(p), size: 10.5, weight: .bold).foregroundStyle(KeyMomentsCard.tint(p)).frame(width: 14.5) }
                    if let team { TeamLogo(url: team.logoURL, size: 14.5, fallbackText: team.abbreviation) }
                    Text(title).font(.rounded(15, .bold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(clockText)
                        .font(.num(12, .semibold)).foregroundStyle(Theme.tertiary).monospacedDigit()
                }
                if soccer {
                    if let pl = line.player { Text(pl).font(.rounded(14, big ? .bold : .medium)).foregroundStyle(.white.opacity(0.9)) }
                    if let d = line.detail { Text(d).font(.rounded(13, .regular)).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true) }
                    if let sc = line.score { Text(sc).font(.num(15, .heavy)).monospacedDigit().foregroundStyle(Theme.brand) }
                } else {
                    Text(p.text).font(.rounded(14, p.isScoring ? .semibold : .regular))
                        .foregroundStyle(.white.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                    if p.isScoring, let a = p.awayScore, let h = p.homeScore {
                        Text(game.homeFirst ? "\(h) – \(a)" : "\(a) – \(h)").font(.num(13, .bold)).monospacedDigit()
                    }
                    // nba-gaps: how far out a located shot was taken from.
                    if p.shootingPlay == true, let d = p.shotDistanceFeet, d >= 1 {
                        Text(L.f("%d ft shot", Int(d.rounded()))).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary)
                    }
                    playMeta(p)
                    // Rest-gaps: the play's own details the feed carries (pitch + count + runners + win%,
                    // strength, penalty) — the rows were bare sentences before.
                    if let pitch = p.pitch {
                        HStack(spacing: 7) {
                            Text(pitch).font(.num(12.5, .semibold)).foregroundStyle(Theme.secondary)
                            if let cnt = p.count { Text("· " + cnt).font(.num(12.5, .semibold)).foregroundStyle(Theme.tertiary) }
                            if let r = p.runners { Text("· " + r).font(.rounded(12.5, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                            Spacer(minLength: 0)
                            if let wp = p.winPct { Text(L.f("Win %% %.0f", wp * 100)).font(.num(12, .semibold)).foregroundStyle(Theme.tertiary) }
                        }
                    }
                    if let st = p.strength, st != "EV" {
                        Text(st == "PP" ? L.s("Power play") : L.s("Short-handed")).font(.rounded(12, .bold)).foregroundStyle(Theme.gold)
                    }
                    if let pen = p.penalty { Text(pen).font(.rounded(12.5, .medium)).foregroundStyle(Theme.live) }
                    if let parts = p.parts, !parts.isEmpty, game.sport == .hockey {
                        Text(parts.map { part in
                            switch part.role {
                            case "scorer": return part.name
                            case "assister": return "A: " + part.name
                            case "saver", "goalie": return "Save: " + part.name
                            default: return part.name
                            }
                        }.joined(separator: " · ")).font(.rounded(12.5, .medium)).foregroundStyle(Theme.tertiary).lineLimit(2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10.5).padding(.horizontal, 10.5)
        .fixedSize(horizontal: false, vertical: true)
        .background(CardBackground(tint: big ? PlayText.tint(k) : nil, radius: 14.5))
        .environment(\.layoutDirection, .leftToRight)
        // nba-gaps: a play whose main actor is known opens his page, like a box-score row does.
        if let ref = tapRef(p) {
            return AnyView(NavigationLink(value: ref) { content }.buttonStyle(.plain))
        }
        return AnyView(content)
    }

    /// nfl-gaps: under a football play — the down & distance it started with and the yards it gained, a
    /// turnover badge, and the structured penalty line, all from fields the feed already carried.
    @ViewBuilder private func playMeta(_ p: Play) -> some View {
        if p.downText != nil || p.yards != nil || p.isTurnover == true {
            HStack(spacing: 5.5) {
                if let d = p.downText {
                    metaChip(d + (p.spotText.map { " at \($0)" } ?? ""), tint: .white.opacity(0.62))
                }
                if let y = p.yards, y != 0 { metaChip(y > 0 ? "+\(y) yds" : "\(y) yds", tint: .white.opacity(0.62)) }
                if p.isTurnover == true { metaChip(L.s("Turnover"), tint: Theme.live) }
            }
        }
        if let pn = p.penaltyName {
            HStack(spacing: 4.5) {
                I20Icon("flag.fill", size: 9.5, weight: .bold).foregroundStyle(Theme.gold)
                Text([pn, p.penaltyYards.map { "\($0) yds" }, p.penaltyStatus].compactMap { $0 }.joined(separator: " · "))
                    .font(.rounded(12, .semibold)).foregroundStyle(Theme.gold).lineLimit(2)
            }
        }
    }

    private func metaChip(_ t: String, tint: Color) -> some View {
        Text(t).font(.num(11.5, .bold)).monospacedDigit().foregroundStyle(tint)
            .padding(.horizontal, 6.5).padding(.vertical, 2.5)
            .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    /// nba-gaps: wall-clock format for play rows ("7:49 PM", phone locale).
    static let wallFmt: DateFormatter = { let f = DateFormatter(); f.timeStyle = .short; f.dateStyle = .none; return f }()

    private func tapRef(_ p: Play) -> PlayerRef? {
        guard game.sport != .soccer, let id = p.participantIds?.first, let n = names?[id], !n.isEmpty else { return nil }
        let team = game.competitors.first { $0.id == p.teamId }
        let photo = game.leagueKey == "basketball/nba" ? URL(string: "https://a.espncdn.com/i/headshots/nba/players/full/\(id).png") : nil
        return PlayerRef(leagueKey: game.leagueKey, athleteId: id, name: n, photo: photo,
                         tint: team.map { Color(hex: TeamColor.usable($0.colorHex, $0.altColorHex)) },
                         team: team?.displayName, teamLogo: team?.logoURL)
    }
}

// MARK: - Broadcasts (nfl-gaps)

/// Every broadcast outlet the summary lists for the game (name + station) — the scoreboard path
/// kept only the first name.
struct BroadcastCard: View {
    let names: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            V2CardHeader(symbol: "tv.fill", tint: DS.lilac, title: L.s("Broadcast"))
            ForEach(names, id: \.self) { b in
                Text(b).font(.rounded(14, .semibold)).foregroundStyle(.white.opacity(0.88))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - Scoring summary (nfl-gaps)

/// The scoring summary official game pages lead with — every score play in order, with the PAT / 2-pt
/// detail in the feed's own text and the score after it.
struct ScoringSummaryCard: View {
    let game: Game
    let plays: [ScoringPlayInfo]
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "list.number", tint: DS.amber, title: L.s("Scoring summary"))
            ForEach(plays) { p in
                let team = game.competitors.first { $0.id == p.teamId }
                HStack(alignment: .top, spacing: 9) {
                    VStack(spacing: 1) {
                        Text(p.clock).font(.num(12.5, .bold)).monospacedDigit().foregroundStyle(Theme.secondary)
                        if let n = p.period { Text(PlaysTab.periodTitle(n, game: game)).font(.rounded(10.5, .semibold)).foregroundStyle(Theme.tertiary) }
                    }
                    .frame(width: 44, alignment: .leading)
                    TeamLogo(url: team?.logoURL, size: 17, fallbackText: team?.abbreviation ?? "")
                    VStack(alignment: .leading, spacing: 1.5) {
                        if let t = p.typeText { Text(L.s(t)).font(.rounded(12, .bold)).foregroundStyle(Theme.secondary).lineLimit(1) }
                        Text(p.text).font(.rounded(13.5, .medium)).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if let a = p.awayScore, let h = p.homeScore {
                        Text(game.homeFirst ? "\(h) – \(a)" : "\(a) – \(h)")
                            .font(.num(13.5, .heavy)).monospacedDigit().foregroundStyle(Theme.brand)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

// MARK: - Drive chart (nfl-gaps)

/// One drive row shared by the chart and the live current-drive card: logo, the drive's own summary line
/// ("8 plays, 85 yards, 4:06"), where it started, and how it ended.
struct DriveRow: View {
    let game: Game
    let drive: DriveInfo
    let awayColor: Color
    let homeColor: Color

    private var team: Competitor? { game.competitors.first { $0.id == drive.teamId } }
    private var resultTint: Color {
        if drive.isScore { return DS.mint }
        switch (drive.result ?? "").uppercased() {
        case "INT", "FUM", "FUMBLE", "DOWNS": return Theme.live
        case "FG": return DS.amber
        default: return Theme.secondary
        }
    }

    var body: some View {
        HStack(spacing: 9) {
            TeamLogo(url: team?.logoURL, size: 19, fallbackText: team?.abbreviation ?? "")
            VStack(alignment: .leading, spacing: 1.5) {
                Text(drive.description.isEmpty ? composed : drive.description)
                    .font(.rounded(13.5, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                if let s = drive.startText {
                    Text(L.f("Started at %@", s)).font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let r = drive.displayResult ?? drive.result, !r.isEmpty {
                Text(r).font(.rounded(11.5, .heavy)).foregroundStyle(resultTint)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(resultTint.opacity(0.14)))
                    .lineLimit(1)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private var composed: String {
        [drive.playsCount.map { "\($0) plays" }, drive.yards.map { "\($0) yards" }, drive.timeElapsed].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The game's drives, newest first, with each side's average drive start worked out of the same data.
struct DriveChartCard: View {
    let game: Game
    let drives: [DriveInfo]
    let awayColor: Color
    let homeColor: Color

    /// Average start spot on the 0–100 own-yard-line scale, named off the side it belongs to.
    private func avgStart(_ teamId: String?) -> String? {
        guard let teamId, let team = game.competitors.first(where: { $0.id == teamId }) else { return nil }
        let ys = drives.filter { $0.teamId == teamId }.compactMap(\.startYardLine)
        guard !ys.isEmpty else { return nil }
        let own = 100 - ys.reduce(0, +) / ys.count
        if own > 50, let opp = game.competitors.first(where: { $0.id != teamId }) { return "\(opp.abbreviation) \(100 - own)" }
        return "\(team.abbreviation) \(own)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "chart.bar.fill", tint: DS.sky, title: L.s("Drives"))
            let avgs = [game.away, game.home].compactMap { c in avgStart(c?.id).map { "\(c?.abbreviation ?? "") \($0)" } }
            if !avgs.isEmpty {
                Text(L.s("Avg drive start") + ": " + avgs.joined(separator: " · "))
                    .font(.rounded(12.5, .semibold)).foregroundStyle(Theme.secondary)
            }
            ForEach(Array(drives.reversed())) { d in DriveRow(game: game, drive: d, awayColor: awayColor, homeColor: homeColor) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// The drive in progress on a live game: same row, under a live header, with the last play under it.
struct CurrentDriveCard: View {
    let game: Game
    let drive: DriveInfo
    let awayColor: Color
    let homeColor: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                OnCourtDot(size: 8)
                Text(L.s("Current drive")).font(.rounded(15, .heavy))
            }
            DriveRow(game: game, drive: drive, awayColor: awayColor, homeColor: homeColor)
            if let last = drive.lastPlayText, !last.isEmpty {
                Text(last).font(.rounded(13, .regular)).foregroundStyle(.white.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(tint: Theme.live.opacity(0.3))
    }
}

// MARK: - Box score

struct BoxScoreTab: View {
    let game: Game
    let tables: [BoxScoreTable]
    @State private var teamId: String = ""

    var body: some View {
        VStack(spacing: 10.5) {
            Segmented(items: [game.leftSide, game.rightSide].compactMap { $0?.id }, selection: $teamId) { id in
                game.competitors.first { $0.id == id }?.shortName ?? ""
            }
            let mine = ordered(tables.filter { $0.teamId == teamId }).map { BoxOrder.keyFirst($0, leagueKey: game.leagueKey) }
            if mine.isEmpty { EmptyCard(title: L.s("No stats yet")).card() }
            // Build 15 (owner IMG_8930): tables with the same columns (Starters / Bench) share one fixed layout, so
            // headers and values line up and both tables look the same.
            let layout = BoxLayout(mine)
            ForEach(mine) { t in
                VStack(alignment: .leading, spacing: 7.5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(L.s(t.title)).font(.rounded(18, .heavy))   // b42: every table title in the app language (incl. Did Not Play / Totals)
                        Spacer(minLength: 6)
                        // Build 25: the key for the red on-court dots (first table that has one).
                        if t.id == mine.first(where: { $0.rows.contains { $0.onCourt == true } })?.id {
                            HStack(spacing: 5) { OnCourtDot(size: 7.5); Text(L.s("On court")).font(.rounded(12.5, .semibold)).foregroundStyle(Theme.secondary) }
                        }
                    }
                    if t.isDNP == true {
                        // nba-gaps: did-not-play rows are a plain list (name, position, reason) — no stat grid.
                        let comp = game.competitors.first { $0.id == t.teamId }
                        let color = Color(hex: TeamColor.usable(comp?.colorHex, comp?.altColorHex))
                        VStack(spacing: 0) {
                            ForEach(t.rows) { r in
                                NavigationLink(value: PlayerRef(leagueKey: game.leagueKey, athleteId: r.id, name: r.name, photo: r.headshotURL,
                                                                tint: color, team: comp?.displayName, teamLogo: comp?.logoURL, shirt: r.jersey)) {
                                    HStack(spacing: 7.5) {
                                        BoxHeadshot(url: r.headshotURL, jersey: r.jersey, color: color)
                                        Text(r.name).font(.rounded(15, .medium)).lineLimit(1)
                                        if let pos = r.position { Text(pos).font(.rounded(11.5, .semibold)).foregroundStyle(Theme.tertiary) }
                                        Spacer(minLength: 6)
                                        Text(r.dnpReason ?? "").font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                                    }
                                    .frame(height: 37.5)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        BoxScoreGrid(game: game, table: t, layout: layout.cols(for: t))
                    }
                }
                .card()
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear {
            // Item 6: the team picked before a player page was pushed (or the tab switched) stays picked.
            if teamId.isEmpty { teamId = GamePageMemory.entries[game.id]?.boxTeam ?? game.leftSide?.id ?? "" }
        }
        .onChange(of: teamId) { _, v in if !v.isEmpty { GamePageMemory.entries[game.id, default: .init()].boxTeam = v } }
    }
}

extension BoxScoreTab {
    /// Debug: `-box Defenses` puts that table first for the screenshot run.
    func ordered(_ ts: [BoxScoreTable]) -> [BoxScoreTable] {
        #if DEBUG
        if let k = UserDefaults.standard.string(forKey: "box") {
            return ts.filter { $0.title.localizedCaseInsensitiveContains(k) } + ts.filter { !$0.title.localizedCaseInsensitiveContains(k) }
        }
        #endif
        return ts
    }
}

/// Box score table: the player column stays put; the stat columns (header + values in one Grid, so they
/// always line up) scroll sideways, with a fade at the right edge while more columns are hidden.
/// Build 15: one column layout per set of labels (Starters and Bench share it), from the longest text in each column.
struct BoxLayout {
    struct Cols: Equatable { var name: CGFloat; var cols: [CGFloat] }
    private var byLabels: [[String]: Cols] = [:]
    init(_ tables: [BoxScoreTable]) {
        for (labels, group) in Dictionary(grouping: tables, by: \.labels) {
            let longestName = group.flatMap(\.rows).map(\.name.count).max() ?? 8
            // Build 19 (owner: box scores too small, last columns and headers cut): a narrower sticky name column so
            // more stats show, values at 16 pt, and every column at least as wide as its full header.
            let name = min(138, max(96, CGFloat(longestName) * 7.6 + 36))
            let cols = labels.indices.map { i -> CGFloat in
                let v = group.flatMap(\.rows).map { i < $0.values.count ? $0.values[i].count : 0 }.max() ?? 1
                return max(30, max(CGFloat(labels[i].count) * 8.6, CGFloat(v) * 10.2) + 6)
            }
            byLabels[labels] = Cols(name: name, cols: cols)
        }
    }
    func cols(for t: BoxScoreTable) -> Cols { byLabels[t.labels] ?? Cols(name: 120, cols: t.labels.map { _ in 34 }) }
}

struct BoxScoreGrid: View {
    let game: Game
    let table: BoxScoreTable
    var layout: BoxLayout.Cols? = nil
    @State private var moreRight = true
    private let rowH: CGFloat = 37.5
    private let headH: CGFloat = 23.5
    private var teamComp: Competitor? { game.competitors.first { $0.id == table.teamId } }
    private var teamColor: Color {
        let c = game.competitors.first { $0.id == table.teamId }
        return Color(hex: TeamColor.usable(c?.colorHex, c?.altColorHex))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(height: headH)
                ForEach(table.rows) { r in
                    NavigationLink(value: PlayerRef(leagueKey: game.leagueKey, athleteId: r.id, name: r.name, photo: r.headshotURL,
                                                    tint: teamColor, team: teamComp?.displayName, teamLogo: teamComp?.logoURL, shirt: r.jersey)) {
                        HStack(spacing: 7.5) {
                            BoxHeadshot(url: r.headshotURL, jersey: r.jersey, color: teamColor)
                                .overlay(alignment: .bottomTrailing) { if r.onCourt == true { OnCourtDot().offset(x: 2, y: 1) } }
                                .animation(.easeOut(duration: 0.2), value: r.onCourt)
                            if layout != nil { Text(r.name).font(.rounded(15, .medium)).lineLimit(1).minimumScaleFactor(0.75) }
                            else { Text(r.name).font(.rounded(15, .medium)).lineLimit(1).fixedSize() }
                            // nba-gaps: position from the box score, and an ejection mark.
                            if let pos = r.position { Text(pos).font(.rounded(11.5, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                            if r.ejected == true { LiveTag(text: "EJ", tint: Theme.live).accessibilityLabel(L.s("Ejected")) }
                        }
                        .frame(width: layout?.name, height: rowH, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                // nba-gaps: the totals line's name cell.
                if table.totals != nil {
                    Text(L.s("Team")).font(.rounded(15, .bold)).frame(width: layout?.name, height: rowH, alignment: .leading)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.trailing, 5.5)
            ScrollView(.horizontal, showsIndicators: false) {
                if let layout { fixedColumns(layout).padding(.leading, 3.5).padding(.trailing, 16.5) } else {
                Grid(alignment: .trailing, horizontalSpacing: 12.5, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(table.labels.enumerated()), id: \.offset) { _, l in
                            Text(l).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).fixedSize()
                                .frame(height: headH)
                        }
                    }
                    ForEach(table.rows) { r in
                        GridRow {
                            ForEach(Array(r.values.enumerated()), id: \.offset) { _, v in
                                Text(v).font(.num(16, .medium)).monospacedDigit().lineLimit(1).fixedSize()
                                    .frame(height: rowH)
                            }
                        }
                    }
                    // nba-gaps: team totals under the rows.
                    if let totals = table.totals {
                        GridRow {
                            ForEach(Array(totals.enumerated()), id: \.offset) { _, v in
                                Text(v).font(.num(16, .bold)).monospacedDigit().lineLimit(1).fixedSize()
                                    .frame(height: rowH)
                            }
                        }
                    }
                }
                .padding(.leading, 3.5).padding(.trailing, 16.5)
                }
            }
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.x + g.containerSize.width < g.contentSize.width - 6
            } action: { _, v in moreRight = v }
            .overlay(alignment: .trailing) {
                LinearGradient(colors: [DS.s1.opacity(0), DS.s1.opacity(0.92)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 36)
                    .overlay(alignment: .topTrailing) {
                        Glyph(name: "chev", size: 12.0).foregroundStyle(DS.mist).frame(height: headH)
                    }
                    .allowsHitTesting(false)
                    .opacity(moreRight ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: moreRight)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    /// b42: the points column is the bold one (minutes now lead the row).
    private var ptsIndex: Int { table.labels.firstIndex { ["PTS", "G", "YDS", "H"].contains($0.uppercased()) } ?? 0 }

    /// Fixed column widths (shared with the team's other table of the same columns).
    private func fixedColumns(_ l: BoxLayout.Cols) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            HStack(spacing: 9) {
                ForEach(Array(table.labels.enumerated()), id: \.offset) { i, lab in
                    Text(lab).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).fixedSize()
                        .frame(width: l.cols[safe: i] ?? 34, height: headH, alignment: .trailing)
                }
            }
            ForEach(table.rows) { r in
                HStack(spacing: 9) {
                    ForEach(Array(r.values.enumerated()), id: \.offset) { i, v in
                        Text(v).font(.num(16, i == ptsIndex ? .bold : .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
                            .frame(width: l.cols[safe: i] ?? 34, height: rowH, alignment: .trailing)
                    }
                }
            }
            // nba-gaps: team totals, bold, under the player rows.
            if let totals = table.totals {
                HStack(spacing: 9) {
                    ForEach(Array(totals.enumerated()), id: \.offset) { i, v in
                        Text(v).font(.num(16, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
                            .frame(width: l.cols[safe: i] ?? 34, height: rowH, alignment: .trailing)
                    }
                }
            }
        }
    }
}

/// 28 pt round headshot; falls back to the jersey number on a team-colour dot.
struct BoxHeadshot: View {
    let url: URL?
    let jersey: String?
    let color: Color
    var body: some View {
        let dot = Circle().fill(color.opacity(0.85))
            .overlay(Text(jersey ?? "").font(.system(size: TypeScale.snap(12), weight: .heavy, design: .rounded)).foregroundStyle(.white).minimumScaleFactor(0.6).padding(2))
        Group {
            if let url {
                CachedImage(urls: [url], contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 25.5)) { dot }
                    .background(Circle().fill(Color.white.opacity(0.08)))
            } else { dot }
        }
        .frame(width: 25.5, height: 25.5)
        .clipShape(Circle())
    }
}

// MARK: - Series / previous meetings

struct SeriesTab: View {
    let game: Game
    let detail: GameDetail?
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let s = detail?.seriesSummary { Text(s).font(.rounded(18, .heavy)) }
            Text(L.s("Previous Matches")).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
            ForEach(detail?.previousMeetings ?? []) { m in
                NavigationLink(value: m) { GameRow(game: m).equatable() }.buttonStyle(.plain)
                Divider().overlay(Theme.hairline)
            }
            StandingsSection(leagueKey: game.leagueKey, highlight: Set(game.competitors.map(\.id)), pushTeams: true)
        }
        .card()
    }
}

// MARK: - Individual sports results (F1 sessions, UFC fights, tennis, golf)

struct ResultsTab: View {
    let game: Game
    let hidden: Bool
    var body: some View {
        if game.sport == .tennis, game.competitors.count == 2 {
            TennisScoreCard(game: game, hidden: hidden)
        } else if game.sport == .golf {
            // Rest-gaps (golf): real tied positions, round strokes, the hole-by-hole card on tap.
            GolfLeaderboard(game: game, hidden: hidden)
        } else if game.sport == .mma {
            mmaList
        } else {
            list
        }
    }

    /// Rest-gaps (MMA): the bout as the feed tells it — method + round/time under the winner,
    /// the judges' cards labelled, the fight log counted. The bare judge totals never render.
    private var mmaList: some View {
        VStack(spacing: 12.5) {
            VStack(spacing: 0) {
                ForEach(game.competitors) { c in
                    HStack(spacing: 9) {
                        TeamLogo(url: c.headshotURL ?? c.logoURL, size: 26, fallbackText: c.abbreviation)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 6) {
                                Text(c.displayName).font(.subheadline.weight(c.isWinner == true ? .bold : .regular))
                                if game.titleFight == true { Image(systemName: "medal.fill").font(.rounded(11, .regular)).foregroundStyle(Theme.gold) }
                            }
                            if let r = c.record { Text(r).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary) }
                            if c.isWinner == true, let m = game.finishMethod, !hidden {
                                Text(m + finishSuffix).font(.rounded(12.5, .semibold)).foregroundStyle(Theme.gold)
                            }
                        }
                        Spacer()
                        if c.isWinner == true, !hidden { Image(systemName: "trophy.fill").foregroundStyle(Theme.gold).font(.rounded(12, .regular)) }
                    }
                    .padding(.vertical, 7.5)
                    Divider().overlay(Theme.hairline)
                }
                if let m = game.finishMethod, m == "Decision", let rounds = game.scheduledRounds, !hidden {
                    Text(L.f("Went the full %d rounds", rounds)).font(.rounded(12.5, .medium)).foregroundStyle(Theme.tertiary).padding(.top, 6)
                }
            }
            .card()
            if !hidden, JudgesCard.hasCards(game) { JudgesCard(game: game) }
            if !hidden, let log = game.fightLog, !log.isEmpty { FightLogCard(log: log) }
        }
    }
    private var finishSuffix: String {
        var parts: [String] = []
        if let p = game.period { parts.append(L.f("Round %d", p)) }
        if let clk = game.clock, !clk.isEmpty { parts.append(clk) }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: " · ")
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(game.competitors.enumerated()), id: \.offset) { i, c in
                HStack(spacing: 9) {
                    Text("\(i + 1)").font(.rounded(15, .bold)).frame(width: 23.5).foregroundStyle(Theme.secondary)
                    TeamLogo(url: c.headshotURL ?? c.logoURL, size: 23.5, fallbackText: c.abbreviation)
                    VStack(alignment: .leading) {
                        let tone = hidden ? ResultTone.plain : GameText.tone(c, in: game)
                        Text(c.displayName).font(.subheadline.weight(tone.weight(.regular))).opacity(tone.opacity)
                        if let r = c.record { Text(r).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary) }
                    }
                    Spacer()
                    if !hidden { Text(c.linescores.isEmpty ? (c.score ?? "") : c.linescores.joined(separator: "  ")).monospacedDigit() }
                    if c.isWinner == true, !hidden { Image(systemName: "trophy.fill").foregroundStyle(Theme.gold).font(.rounded(12, .regular)) }
                }
                .padding(.vertical, 7.5)
                Divider().overlay(Theme.hairline)
            }
        }
        .card()
    }
}

/// Timeline fallback from the feed's own key plays (goals, cards, subs), oldest first, sides by team.
struct KeyMomentsCard: View {
    let game: Game
    let plays: [Play]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let cleaned = PlaysTab.clean(plays.filter { game.sport == .soccer ? PlayText.isKeyMoment($0) : (($0.isKey || $0.isScoring) && !PlayText.isNoise($0)) })
        let key = Array((game.sport == .soccer ? PlayText.dedupe(cleaned, game: game) : cleaned).reversed().prefix(40))
        VStack(alignment: .leading, spacing: 10.5) {
            Text(L.s("Key moments")).font(.rounded(17, .bold))
            if key.isEmpty {
                Text(L.s("Nothing yet")).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 14.5)
            }
            ForEach(Array(key.enumerated()), id: \.offset) { _, p in
                let isHome = p.teamId != nil && p.teamId == game.home?.id
                let team = isHome ? game.home : (p.teamId == game.away?.id ? game.away : nil)
                let k = PlayText.kind(p)
                let line = PlayText.line(p, game: game)
                HStack(alignment: .top, spacing: 9) {
                    Text(p.clock).font(.num(13, .bold)).monospacedDigit().foregroundStyle(Theme.secondary)
                        .frame(width: 39.5, alignment: .leading)
                    Group {
                        if game.sport == .soccer { PlayGlyph(kind: k, text: p.text, size: 14.5) }
                        else { I20Icon(Self.icon(p), size: 12.0, weight: .bold).foregroundStyle(Self.tint(p)) }
                    }
                    .frame(width: 16.5)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5.5) {
                            Text(line.title.isEmpty ? PlayText.fallbackTitle(p.text) : line.title).font(.rounded(14, .bold))
                            if let sc = line.score { Text(sc).font(.num(13, .heavy)).monospacedDigit().foregroundStyle(Theme.brand) }
                        }
                        if let pl = line.player { Text(pl).font(.rounded(14, .semibold)).foregroundStyle(.white.opacity(0.9)) }
                        if let d = line.detail { Text(d).font(.rounded(13, .regular)).foregroundStyle(.white.opacity(0.7)).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 0)
                    // b41: a scoring moment's clip (soccer / hockey goal), when it is out.
                    if p.isScoring, game.sport == .soccer || game.sport == .hockey { GoalClipButton(game: game, minute: Int(p.clock.prefix { $0.isNumber }), scorer: line.player) }
                    if let team { TeamLogo(url: team.logoURL, size: 16.5, fallbackText: team.abbreviation) }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    static func icon(_ p: Play) -> String {
        let k = (p.kind ?? "").lowercased()
        // nba-gaps: timeout / challenge / review / jump-ball plays get their own marks instead of the
        // generic dot (challenge outcome read from the play type: overturned = won, stands = lost).
        if let t = p.typeId {
            switch t {
            case "16": return "pause.circle.fill"
            case "213", "215": return "checkmark.circle.fill"
            case "216": return "xmark.circle.fill"
            case "278", "279": return "eye.fill"
            case "615": return "arrow.up.circle.fill"
            default: break
            }
        }
        if p.isScoring || k.contains("goal") { return "soccerball" }
        if k.contains("card") { return "rectangle.portrait.fill" }
        if k.contains("sub") { return "arrow.left.arrow.right" }
        if k.contains("timeout") { return "pause.circle.fill" }
        if k.contains("challenge") { return "flag.fill" }
        if k.contains("review") { return "eye.fill" }
        if k.contains("jump") { return "arrow.up.circle.fill" }
        if k.contains("half") || k.contains("kickoff") || k.contains("start") || k.contains("end") { return "clock.fill" }
        if k.contains("penalty") { return "scope" }
        return "smallcircle.filled.circle"
    }
    static func tint(_ p: Play) -> Color {
        let k = (p.kind ?? "").lowercased()
        if let t = p.typeId {
            switch t {
            case "215": return DS.mint
            case "216": return Theme.live
            case "16", "213", "278", "279", "615": return DS.champagne
            default: break
            }
        }
        if k.contains("red") { return Theme.live }
        if k.contains("yellow") { return Theme.gold }
        return .white.opacity(0.8)
    }
}


/// H2H with no previous meetings in the data: a small designed state instead of an endless skeleton.
struct FirstMeetingCard: View {
    let game: Game
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 16.5) {
                TeamLogo(url: game.leftSide?.logoURL, size: 36, fallbackText: game.leftSide?.abbreviation ?? "")
                I20Icon("sparkles", size: 16.5, weight: .bold).foregroundStyle(Theme.gold)
                TeamLogo(url: game.rightSide?.logoURL, size: 36, fallbackText: game.rightSide?.abbreviation ?? "")
            }
            .environment(\.layoutDirection, .leftToRight)
            Text(L.s("No recent meetings")).font(.rounded(17, .heavy))
            Text(L.s("Head-to-head appears here once these teams have played.")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 20)
    }
}


/// Build 20: pull-down-to-close as a UIKit pan that begins only for a downward drag while the page is at its top,
/// and recognises together with the scroll views (never blocks the sideways pager).
struct PullToClose: UIGestureRecognizerRepresentable {
    var enabled: Bool
    var atTop: () -> Bool
    var onChange: (CGFloat) -> Void
    var onEnd: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(self) }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let p = UIPanGestureRecognizer()
        p.maximumNumberOfTouches = 1
        p.cancelsTouchesInView = false
        p.delegate = context.coordinator
        return p
    }
    func updateUIGestureRecognizer(_ r: UIPanGestureRecognizer, context: Context) {
        context.coordinator.parent = self
        r.isEnabled = enabled
    }
    func handleUIGestureRecognizerAction(_ r: UIPanGestureRecognizer, context: Context) {
        let t = r.translation(in: r.view).y
        switch r.state {
        case .changed: onChange(max(0, t) * 0.6)
        case .ended: onEnd(t, r.velocity(in: r.view).y); onChange(0)
        case .cancelled, .failed: onChange(0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PullToClose
        init(_ p: PullToClose) { parent = p }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return false }
            let v = p.velocity(in: p.view)
            return v.y > 0 && v.y > abs(v.x) * 1.3 && parent.atTop()
        }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }
    }
}


/// Build 25 (owner IMG_9050): the red "on the court / on the pitch now" dot, live games only.
struct OnCourtDot: View {
    var size: CGFloat = 9
    var body: some View {
        Circle().fill(Color(red: 1.0, green: 0.23, blue: 0.19))
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.55), lineWidth: size > 8 ? 1.5 : 1))
            .accessibilityLabel(L.s("On court"))
    }
}


/// Build 25 (owner IMG_9061/62): under the live clock — a "Timeout · Pelicans" chip while the latest play is a timeout,
/// timeouts left per team when ESPN gives them, and at a break each team's top scorer so far. Real data only.
struct BreakInfoLines: View {
    let game: Game
    var body: some View {
        VStack(spacing: 6) {
            if let t = GameText.timeoutLabel(game) {
                HStack(spacing: 4) {
                    Image(systemName: "pause.fill").font(.system(size: 9, weight: .bold))
                    Text(t).font(.rounded(12, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(GameText.breakAmber))
            }
            if let l = game.leftSide?.timeoutsLeft, let r = game.rightSide?.timeoutsLeft, game.sport != .soccer {
                Text(L.f("Timeouts left %d – %d", l, r)).font(.rounded(13.5, .semibold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.top, 3)   // Build 34 (owner IMG_9129): bigger, and clear of the clock capsule
                // nba-gaps: the same count as dots, the pattern the live rows use.
                HStack(spacing: 18) {
                    TimeoutDots(left: l, max: max(l, TimeoutDots.count(for: game.leagueKey)), leading: true, dot: 5.5)
                    TimeoutDots(left: r, max: max(r, TimeoutDots.count(for: game.leagueKey)), leading: false, dot: 5.5)
                }
            }
            // nba-gaps: possession + BONUS on the game page (live extras when polling, else the
            // header's own possession flag the parser now keeps).
            if game.sport == .basketball, game.isLive {
                let x = LiveExtrasStore.shared.of(game)
                let poss = x?.poss ?? game.situation?.possessionTeamId
                let bonus = x?.bonus ?? []
                if poss != nil || !bonus.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(game.competitors) { c in
                            HStack(spacing: 3.5) {
                                if poss == c.id {
                                    Image(systemName: "circle.fill").font(.system(size: 5, weight: .bold)).foregroundStyle(DS.champagne)
                                        .accessibilityLabel(L.s("Possession"))
                                }
                                Text(c.abbreviation).font(.rounded(10.5, .bold)).foregroundStyle(DS.mist)
                                if bonus.contains(c.id) { LiveTag(text: L.s("BONUS"), tint: DS.champagne) }
                            }
                        }
                    }
                }
            }
            if GameText.breakState(game) != nil, let b = game.breakLeaders,
               let l = game.leftSide.flatMap({ b[$0.id] }), let r = game.rightSide.flatMap({ b[$0.id] }) {
                Text(l + "  ·  " + r).font(.rounded(15, .bold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(L.f("Top scorers so far: %@, %@", l, r))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// nba-gaps: game info from the summary's `gameInfo` — venue photo, attendance, officials — plus the
/// timeout tally counted from the play feed. Same tile language as the soccer MatchInfoCard.
struct GameInfoCard: View {
    let game: Game
    let detail: GameDetail
    /// nfl-gaps: venue-city weather for outdoor football, via the same Open-Meteo service the soccer
    /// match-info card uses (fetched by city; arenas in other sports never ask).
    @State private var wx: MatchWeather? = nil
    /// b37 (owner IMG_9167): the shared Match info card. Surface only for (American) football, where ESPN's
    /// `venue.grass` means something — arenas send grass = false, which read as "Artificial turf" on an NBA game.
    var body: some View {
        var chips: [InfoChip] = []
        if let a = detail.attendance { chips.append(InfoChip(icon: "person.3.fill", label: L.s("Attendance"), value: a.formatted())) }
        if let t = tally { chips.append(InfoChip(icon: "pause.fill", label: L.s("Timeouts called"), value: t)) }
        if game.sport == .football, let gr = detail.venueGrass { chips.append(InfoChip(icon: "leaf.fill", label: L.s("Surface"), value: gr ? L.s("Natural grass") : L.s("Artificial turf"))) }
        if let w = wx, !w.indoor { chips.append(InfoChip(icon: w.symbol, label: L.s("Weather"), value: [w.temp, w.text].compactMap { $0 }.joined(separator: " · "))) }
        return MatchInfoV3(photo: detail.venueImage, venue: detail.venueName ?? game.venue, city: detail.venueCity, chips: chips,
                           officials: (detail.officials ?? []).map { InfoOfficial(name: $0.name, role: $0.role) })
            .task(id: game.id) {
                guard wx == nil, game.leagueKey.hasPrefix("football/"), let city = detail.venueCity, !city.isEmpty else { return }
                wx = await WeatherService.shared.forecast(game, lat: nil, lon: nil, city: city)
            }
    }

    /// Timeouts called per side, counted from the typed plays ("HOU 5 · LAL 6" in header order).
    private var tally: String? {
        let tos = detail.plays.filter { $0.typeId == "16" || ($0.kind ?? "").lowercased().contains("timeout") }
        guard !tos.isEmpty, game.competitors.count == 2 else { return nil }
        let parts = game.competitors.map { c in "\(c.abbreviation) \(tos.filter { $0.teamId == c.id }.count)" }
        return parts.joined(separator: " · ")
    }

}

/// nba-gaps: the game's own post-game recap (the summary's article), leading the News tab.
struct RecapCard: View {
    let recap: GameRecap
    var body: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            V2CardHeader(symbol: "newspaper.fill", tint: DS.champagne, title: L.s("Recap"))
            Text(recap.headline).font(.rounded(16.5, .bold)).fixedSize(horizontal: false, vertical: true)
            if !recap.text.isEmpty {
                Text(recap.text).font(.rounded(14, .regular)).foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// cricket-gaps: player of the match, the live chase equation and the feed's own match notes
/// (toss first, then powerplay / DRS / milestone notes) — all payload text, nothing invented.
struct CricketInfoCard: View {
    let detail: GameDetail
    var body: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            Text(L.s("Match info")).font(.rounded(18, .heavy))
            if let potm = detail.potm {
                HStack(spacing: 7.5) {
                    I20Icon("star.fill", size: 13).foregroundStyle(Theme.gold)
                    Text(L.s("Player of the match")).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 6)
                    Text(potm).fontWeight(.semibold).multilineTextAlignment(.trailing)
                }.font(.rounded(14.5))
            }
            if let chase = detail.chaseLine {
                HStack(spacing: 7.5) {
                    I20Icon("target", size: 13).foregroundStyle(DS.coral)
                    Text(chase).fontWeight(.semibold)
                }.font(.rounded(14.5))
            }
            ForEach(detail.infoNotes ?? [], id: \.self) { n in
                Text(n).font(.rounded(13.5)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// nba-gaps: the shot chart, from the plays' own ESPN court coordinates — the soccer ShotMapCard's
/// language on a half court: filled = made, outline = missed, team colours, a Both / team toggle.
/// Coordinates are normalised per attack (hoop at (25, 1.5)); non-shots carry a sentinel the parser drops.
struct BasketballShotChartCard: View {
    let game: Game
    let plays: [Play]
    let awayColor: Color
    let homeColor: Color
    @State private var teamSel: String = ""

    private var shots: [Play] { plays.filter { $0.shootingPlay == true && $0.shotX != nil && $0.shotY != nil } }

    var body: some View {
        let all = shots
        if all.count >= 8 {
            let shown = teamSel.isEmpty ? all : all.filter { $0.teamId == teamSel }
            let made = shown.filter(\.isScoring).count
            VStack(alignment: .leading, spacing: 9) {
                V2CardHeader(symbol: "scope", tint: Theme.brand, title: L.s("Shot chart"),
                             trailing: L.f("%d shots · %d made", shown.count, made))
                if game.competitors.count == 2 {
                    Segmented(items: [""] + game.competitors.map(\.id), selection: $teamSel) { id in
                        id.isEmpty ? L.s("Both teams") : (game.competitors.first { $0.id == id }?.abbreviation ?? "")
                    }
                }
                Canvas { ctx, size in
                    let r = CGRect(origin: .zero, size: size)
                    ctx.fill(Path(roundedRect: r, cornerRadius: 10.5), with: .color(Color(red: 0.13, green: 0.09, blue: 0.05)))
                    // Plot space: x 0…50 across, y −4…50 up the court (hoop at (25, 1.5)).
                    func pt(_ x: Double, _ y: Double) -> CGPoint {
                        CGPoint(x: size.width * CGFloat(x / 50), y: size.height * CGFloat(1 - (y + 4) / 54))
                    }
                    var lines = Path()
                    lines.addRect(r.insetBy(dx: 0.5, dy: 0.5))
                    // Paint: 16 ft wide, baseline to the free-throw line.
                    let paint = CGRect(x: pt(17, 0).x, y: pt(0, 14).y, width: pt(33, 0).x - pt(17, 0).x, height: pt(0, -4).y - pt(0, 14).y)
                    lines.addRect(paint)
                    // Free-throw circle.
                    let ft = pt(25, 14)
                    lines.addEllipse(in: CGRect(x: ft.x - size.width * 6 / 50, y: ft.y - size.height * 6 / 54, width: size.width * 12 / 50, height: size.height * 12 / 54))
                    // Three-point line: corner segments + a sampled arc (23.75 ft from the hoop).
                    var arc = Path()
                    arc.move(to: pt(3, -4)); arc.addLine(to: pt(3, 10.4))
                    for i in 0...24 {
                        let a = Double(i) / 24.0
                        let ang = 2.76 + (0.38 - 2.76) * a   // corner to corner over the top, 23.75 ft out
                        arc.addLine(to: pt(25 + 23.75 * cos(ang), 1.5 + 23.75 * sin(ang)))
                    }
                    arc.addLine(to: pt(47, -4))
                    lines.addPath(arc)
                    ctx.stroke(lines, with: .color(.white.opacity(0.22)), lineWidth: 1)
                    // The hoop.
                    let h = pt(25, 1.5)
                    ctx.stroke(Path(ellipseIn: CGRect(x: h.x - 4.5, y: h.y - 4.5, width: 9, height: 9)), with: .color(.orange), lineWidth: 1.5)
                    for s in shown {
                        guard let x = s.shotX, let y = s.shotY else { continue }
                        let c = pt(x, min(max(y, -4), 50))
                        let d: CGFloat = 7
                        let rect = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
                        let color = s.teamId == game.home?.id ? homeColor : awayColor
                        if s.isScoring { ctx.fill(Path(ellipseIn: rect), with: .color(color)) }
                        else { ctx.stroke(Path(ellipseIn: rect), with: .color(color.opacity(0.9)), lineWidth: 1.3) }
                    }
                }
                .frame(height: 216)
                HStack(spacing: 10.5) {
                    Label(L.s("filled = made"), systemImage: "circle.fill")
                    Label(L.s("outline = missed"), systemImage: "circle")
                    Spacer()
                    Text([game.away?.abbreviation, game.home?.abbreviation].compactMap { $0 }.joined(separator: " · "))
                }
                .font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .environment(\.layoutDirection, .leftToRight)
            .card()
        }
    }
}

/// nba-gaps: derived from the plays' running scores — how often the game was tied, and each side's
/// biggest unanswered run. Nothing fetched; counted from what the feed already sent.
struct GameFlowCard: View {
    let game: Game
    let plays: [Play]
    let awayColor: Color
    let homeColor: Color

    private var flow: (tied: Int, best: [String: Int]) {
        let chrono = plays.reversed().filter { $0.awayScore != nil && $0.homeScore != nil }
        var tied = 0, wasTied = true   // the game starts tied at 0–0; that first tie is not counted
        var best: [String: Int] = [:]
        var runTeam: String? = nil, runPts = 0
        var pa = 0, ph = 0
        func closeRun() { if let t = runTeam, runPts > 0 { best[t] = max(best[t] ?? 0, runPts) }; runTeam = nil; runPts = 0 }
        for p in chrono {
            let a = p.awayScore!, h = p.homeScore!
            let nowTied = a == h
            if nowTied && !wasTied { tied += 1 }
            wasTied = nowTied
            let da = a - pa, dh = h - ph
            pa = a; ph = h
            let scorer = da > 0 ? game.away?.id : (dh > 0 ? game.home?.id : nil)
            let pts = max(da, dh)
            if let s = scorer {
                if runTeam == s { runPts += pts } else { closeRun(); runTeam = s; runPts = pts }
            }
        }
        closeRun()
        return (tied, best)
    }

    var body: some View {
        let f = flow
        let runs = game.competitors.compactMap { c -> (Competitor, Int)? in f.best[c.id].map { (c, $0) } }
        if f.tied > 0 || runs.contains(where: { $0.1 >= 6 }) {
            VStack(alignment: .leading, spacing: 9) {
                V2CardHeader(symbol: "arrow.left.arrow.right", tint: DS.champagne, title: L.s("Game flow"))
                if f.tied > 0 {
                    HStack {
                        Text(L.s("Times tied")).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                        Spacer()
                        Text("\(f.tied)").font(.num(16, .bold)).monospacedDigit()
                    }
                }
                ForEach(runs.filter { $0.1 >= 6 }, id: \.0.id) { c, pts in
                    HStack(spacing: 7.5) {
                        Circle().fill(c.id == game.home?.id ? homeColor : awayColor).frame(width: 8, height: 8)
                        Text(L.f("%@ run", c.abbreviation)).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                        Spacer()
                        Text("\(pts)–0").font(.num(16, .bold)).monospacedDigit()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }
}

/// rugby-gaps: the 23 / 19-man roster as a list — numbered starters (jersey order) and replacements.
/// Rugby has no formation string to lay a pitch out with, so this follows the bench-list pattern
/// instead of the soccer pitch.
struct RugbyLineupCard: View {
    let game: Game
    let lineups: [Lineup]
    @State private var teamId = ""
    var body: some View {
        VStack(spacing: 10.5) {
            if lineups.isEmpty {
                EmptyCard(title: L.s("No lineup yet")).card()
            } else {
                let order = [game.leftSide?.id, game.rightSide?.id].compactMap { $0 }
                let ids = lineups.map(\.teamId).sorted { (order.firstIndex(of: $0) ?? 9) < (order.firstIndex(of: $1) ?? 9) }
                let current = ids.contains(teamId) ? teamId : (ids.first ?? "")
                Segmented(items: ids, selection: Binding(get: { current }, set: { teamId = $0 })) { id in
                    game.competitors.first(where: { $0.id == id })?.abbreviation ?? ""
                }
                if let l = lineups.first(where: { $0.teamId == current }) ?? lineups.first {
                    let starters = l.players.filter(\.starter).sorted { $0.formationPlace < $1.formationPlace }
                    let bench = l.players.filter { !$0.starter }.sorted { ($0.formationPlace == 0 ? 99 : $0.formationPlace) < ($1.formationPlace == 0 ? 99 : $1.formationPlace) }
                    section(L.s("Starting XV"), starters)
                    if !bench.isEmpty { section(L.s("Replacements"), bench) }
                }
            }
        }
    }
    private func section(_ title: String, _ players: [LineupPlayer]) -> some View {
        VStack(alignment: .leading, spacing: 7.5) {
            Text(title).font(.rounded(17, .bold))
            VStack(spacing: 0) {
                ForEach(players) { p in
                    HStack(spacing: 9) {
                        Text(p.jersey.isEmpty ? "–" : p.jersey)
                            .font(.num(13, .bold)).monospacedDigit()
                            .frame(width: 30, height: 24)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
                        Text(p.name).font(.rounded(15, .medium)).lineLimit(1)
                        if p.subbedOut { I20Icon("arrow.down.circle.fill", size: 12).foregroundStyle(DS.coral) }
                        if p.subbedIn { I20Icon("arrow.up.circle.fill", size: 12).foregroundStyle(Color(red: 0.3, green: 0.85, blue: 0.5)) }
                        Spacer(minLength: 6)
                        if !p.position.isEmpty { Text(p.position).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary) }
                    }
                    .frame(height: 37.5)
                    .contentShape(Rectangle())
                    if p.id != players.last?.id { Divider().opacity(0.35) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// afl-gaps: the last-ten-scores momentum strip — one dot per score in order, in the scoring
/// team's colour, with the split counted from the same timeline.
struct MomentumCard: View {
    let game: Game
    let timeline: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L.s("Last 10 scores")).font(.rounded(18, .heavy))
            HStack(spacing: 5.5) {
                ForEach(Array(timeline.enumerated()), id: \.offset) { _, tid in
                    Circle().fill(tid == game.home?.id ? DS.coral : Color(red: 0.35, green: 0.62, blue: 0.98))
                        .frame(width: 15, height: 15)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 14) {
                ForEach(game.competitors, id: \.id) { c in
                    HStack(spacing: 5.5) {
                        Circle().fill(c.id == game.home?.id ? DS.coral : Color(red: 0.35, green: 0.62, blue: 0.98)).frame(width: 9, height: 9)
                        Text("\(c.abbreviation) \(timeline.filter { $0 == c.id }.count)").font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// racing-gaps: F1 qualifying — Q1/Q2/Q3 per driver in classification order (Jolpica via the relay).
struct QualifyingCard: View {
    let table: BoxScoreTable
    var body: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            Text(L.s("Qualifying")).font(.rounded(18, .heavy))
            HStack(spacing: 0) {
                Text("#").frame(width: 26, alignment: .leading)
                Text(L.s("Driver")).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(table.labels, id: \.self) { l in Text(l).frame(width: 74, alignment: .trailing) }
            }
            .font(.rounded(11.5, .semibold)).foregroundStyle(Theme.tertiary)
            ForEach(Array(table.rows.enumerated()), id: \.offset) { i, r in
                HStack(spacing: 0) {
                    Text("\(i + 1)").font(.num(13.5, .bold)).frame(width: 26, alignment: .leading)
                    Text(r.name).font(.rounded(14.5, .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(Array(r.values.enumerated()), id: \.offset) { _, v in
                        Text(v.isEmpty ? "–" : v).font(.num(13, .regular)).monospacedDigit().frame(width: 74, alignment: .trailing)
                    }
                }
                .frame(height: 30)
                if i != table.rows.count - 1 { Divider().opacity(0.35) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
