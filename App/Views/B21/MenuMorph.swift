import SwiftUI

// MARK: - Build 21 menu morph (owner 14:16, TOP PRIORITY: Apple Sports recording 14-15-02)
//
// The Home pill and the menu panel are ONE piece of glass. Closed it is the pill; tapping it, the glass blob grows
// out of the pill down and toward the leading edge into the panel (top edge level with the pill, ~56 % of the
// screen wide, ~14 pt side margin, 26-pt continuous corners) and the rows fade in; closing runs the same morph back
// into the pill. iOS 26: GlassEffectContainer + glassEffect + glassEffectID. Older iOS: ultra-thin material +
// matchedGeometryEffect. Snappy ~0.24 s spring, no overshoot. The glass is very light (content behind stays
// visible, softly blurred, tinted by the section colour); no dark fill, no border beyond the glass edge.

/// Where the header pill sits (the header keeps an invisible copy for layout; the real pill is drawn by the layer).
struct PillAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

enum MenuPanel {
    static let radius: CGFloat = 26
    /// Build 22 (owner IMG_9017): fixed 0.69 × screen width (left edge ≈ 30 % from the left, right edge under the
    /// pill as before) — never measured from the text. ≈ 304 pt on a 440-pt screen.
    static func width(_ screen: CGFloat) -> CGFloat { (screen * 0.69).rounded() }
    /// The header pill never takes more than ~55 % of the screen; past that its label truncates.
    static func pillCap(_ screen: CGFloat) -> CGFloat { (screen * 0.55).rounded() }
}

/// Drawn over the whole main shell. Only the pill (closed) or the panel + a tap-to-close catcher (open) take touches.
struct MenuMorphLayer: View {
    @Environment(Router.self) private var router
    @Environment(DataStore.self) private var store
    @State private var coach = PillCoach.shared
    let rect: CGRect
    let size: CGSize
    @Namespace private var ns

    var body: some View {
        let open = router.showMenu
        // Build 22: the panel hugs its rows; it scrolls inside only past ~80 % of the screen height.
        let maxH = max(260, min(size.height * 0.8, size.height - rect.minY - 40))
        ZStack(alignment: .topTrailing) {
            if open {
                Color.black.opacity(0.06)
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(MenuMotion.close) { router.showMenu = false } }
                    .transition(.opacity)
            }
            morph(open: open, maxH: maxH)
                .padding(.top, rect.minY)
                .padding(.trailing, MainHeader.sidePad)
            // Build 22: one-time coach mark under the pill (first Home view after onboarding).
            if !open && coach.visible && router.main == .home && !router.showOnboarding {
                PillCoachBubble(arrowInset: rect.width / 2) { coach.dismiss() }
                    .frame(width: min(size.width - 2 * MainHeader.sidePad, 340))
                    .padding(.top, rect.maxY + 4)
                    .padding(.trailing, MainHeader.sidePad)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topTrailing)
        .onChange(of: coachReady, initial: true) { _, ready in if ready { coach.homeShown() } }
    }

    private var tint: Color { router.main.palette.glowColor }
    private var coachReady: Bool { router.main == .home && !router.showOnboarding && store.prefs.onboarded && store.prefs.notifOnboarded && router.gameSheet == nil }

    @ViewBuilder private func morph(open: Bool, maxH: CGFloat) -> some View {
        if B24Legacy.on { legacyMorph(open: open, maxH: maxH) } else { b24Menu(open: open, maxH: maxH) }
    }

    /// Build 24 (owner rec 16:59): the pill is ONE persistent view (never removed / re-inserted, no glass morph), so
    /// its label is always the screen on show and nothing detaches or flies; the panel opens over it from the top
    /// trailing corner with a short scale + fade and closes with a fade.
    @ViewBuilder private func b24Menu(open: Bool, maxH: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: MenuPanel.radius, style: .continuous)
        ZStack(alignment: .topTrailing) {
            pillB24
                .opacity(open ? 0 : 1)
                .allowsHitTesting(!open)
            if open {
                Group {
                    if #available(iOS 26.0, *) {
                        C5Menu(maxHeight: maxH)
                            .frame(width: MenuPanel.width(size.width))
                            .clipShape(shape)
                            .glassEffect(.regular.tint(tint.opacity(0.12)), in: shape)
                    } else {
                        C5Menu(maxHeight: maxH)
                            .frame(width: MenuPanel.width(size.width))
                            .background(shape.fill(tint.opacity(0.08)))
                            .background(shape.fill(.ultraThinMaterial))
                            .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5).allowsHitTesting(false))
                            .clipShape(shape)
                    }
                }
                .transition(.asymmetric(insertion: .scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity),
                                        removal: .opacity))
            }
        }
    }

    /// The live pill: sized by its own label (hugging, capped at ~55 % of the screen), section passed in explicitly so
    /// the text and the width change in the same frame as the screen.
    private var pillB24: some View {
        let s = router.main
        return Button {
            coach.dismiss()
            withAnimation(router.showMenu ? MenuMotion.close : MenuMotion.open) { router.showMenu.toggle() }
        } label: {
            HugCapLayout(cap: MenuPanel.pillCap(size.width)) { SectionPillLabel(section: s) }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(PillGlass(tint: tint))
        .animation(.spring(response: 0.3, dampingFraction: 0.9), value: s)
        .accessibilityLabel(L.f("Menu, %@", SectionPillLabel.title(s)))
    }

    @ViewBuilder private func legacyMorph(open: Bool, maxH: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: MenuPanel.radius, style: .continuous)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 24) {
                if open {
                    C5Menu(maxHeight: maxH)
                        .frame(width: MenuPanel.width(size.width))
                        .clipShape(shape)
                        .glassEffect(.regular.tint(tint.opacity(0.16)), in: shape)
                        .glassEffectID("i24.menu", in: ns)
                } else {
                    pill
                        .glassEffect(.regular.tint(tint.opacity(0.55)).interactive(), in: Capsule())
                        .glassEffectID("i24.menu", in: ns)
                }
            }
        } else {
            ZStack(alignment: .topTrailing) {
                if open {
                    C5Menu(maxHeight: maxH)
                        .frame(width: MenuPanel.width(size.width))
                        .background(shape.fill(tint.opacity(0.10)))
                        .background(shape.fill(.ultraThinMaterial))
                        .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5).allowsHitTesting(false))
                        .clipShape(shape)
                        .matchedGeometryEffect(id: "i24.menu", in: ns, anchor: .topTrailing)
                        .transition(.opacity)
                } else {
                    pill
                        .background(Capsule().fill(tint.opacity(0.22)))
                        .background(Capsule().fill(.ultraThinMaterial))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                        .matchedGeometryEffect(id: "i24.menu", in: ns, anchor: .topTrailing)
                        .transition(.opacity)
                }
            }
        }
    }

    private var pill: some View {
        Button {
            coach.dismiss()   // build 22: tapping the pill also retires its coach mark
            withAnimation(router.showMenu ? MenuMotion.close : MenuMotion.open) { router.showMenu.toggle() }
        } label: {
            SectionPillLabel()
                .frame(width: rect.width, height: rect.height)
                .contentShape(Capsule())
                // Build 22 (owner IMG_9012): the pill grows / shrinks with its label on a spring.
                .animation(.spring(response: 0.34, dampingFraction: 0.86), value: rect.width)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.f("Menu, %@", SectionPillLabel.title(router.main)))
    }
}

/// Pill glass (build 24): iOS 26 glass capsule, older systems material; no glassEffectID morph.
struct PillGlass: ViewModifier {
    let tint: Color
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(tint.opacity(0.45)).interactive(), in: Capsule())
        } else {
            content.background(Capsule().fill(tint.opacity(0.22))).background(Capsule().fill(.ultraThinMaterial))
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
    }
}

/// The pill's face: section icon + name + chevron (same in the header placeholder and the live pill).
struct SectionPillLabel: View {
    @Environment(Router.self) private var router
    var section: MainSection? = nil
    var body: some View {
        let s = section ?? router.main
        HStack(spacing: 7.5) {
            Group {
                if case .league(let k) = s {
                    LeagueLogo(league: LeagueCatalog.league(k), size: 19.5)
                        .frame(width: 25.5, height: 25.5)
                        .background(Circle().fill(Color.black.opacity(0.22)))
                } else {
                    Glyph(name: s.glyph, size: 18, on: true)
                }
            }
            .fixedSize()
            // Build 22: full name when it fits under the pill's cap, else the short name, then "…".
            // Build 24 (owner): the pill always shows the short name (PL, LaLiga, UCL, NBA …), never a truncated long one.
            Text(Self.title(s)).font(.system(size: TypeScale.snap(14.5), weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                .layoutPriority(1)
            Glyph(name: "down", size: 12.5).opacity(0.8).fixedSize()
        }
        .foregroundStyle(DS.pearl)
        .padding(.leading, 10.5).padding(.trailing, 12.5)
        .frame(height: 41.5)
    }

    /// The short name of what is on screen (fallback when the full name does not fit the pill's cap).
    static func title(_ s: MainSection) -> String {
        if case .league(let k) = s, let d = LeagueCatalog.league(k) { return d.pillName(L.language) }
        return s.title
    }
}

// MARK: - Build 21 (b20 audit: highlights on Home)
/// Newest official highlight uploads of the leagues on this screen (Home: the user's leagues; a league page: that
/// league), from /x/videos?league=… on our relay — every league and sport the relay has channels for. Only uploads
/// whose title reads as a highlight / recap. Hidden when there are none (never a stuck placeholder at list end).
struct HomeHighlightsCard: View {
    let leagues: [String]
    @State private var media = MediaStore.shared
    private static let words = ["highlight", "resumen", "résumé", "resume", "sintesi", "zusammenfassung", "melhores momentos",
                                "recap", "extended", "all goals", "goals", "ملخص", "أهداف"]
    static func isHighlight(_ t: String) -> Bool { let l = t.lowercased(); return words.contains { l.contains($0) } }
    /// b35b: newest first, then the shared list rule (playable in the app, one copy per clip — the same title from
    /// two channels or with a different suffix is one clip); hero + up to 4.
    @MainActor static func merged(_ ls: [String], _ media: MediaStore, excluding games: [Game] = []) -> [MediaVideo] {
        var all = ls.flatMap { media.videos["l|" + $0] ?? [] }
            .filter { isHighlight($0.title) }
            .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
        if !games.isEmpty { all = withoutListed(all, games) }
        return VideoCuration.curate(all, scope: .league, media: media, cap: 5)
    }
    /// b36 (owner IMG_9158 "مكرر"): on a league page the card sat right under the score rows and repeated them — its
    /// hero (CLIPPERS at SUNS) and most of its list were the recaps of the very games listed above it, which each open
    /// their own highlights. A clip naming both teams of a game already on the page is left out here (it stays on that
    /// game's page). Memoised by input, so a redraw never re-runs the matching.
    @MainActor private static var listedMemo: [Int: [MediaVideo]] = [:]
    @MainActor static func withoutListed(_ clips: [MediaVideo], _ games: [Game]) -> [MediaVideo] {
        var h = Hasher()
        for v in clips { h.combine(v.id) }
        for g in games { h.combine(g.id) }
        let k = h.finalize()
        if let hit = listedMemo[k] { return hit }
        let pairs: [(String, String)] = games.compactMap { g in
            guard let a = g.home?.name, let b = g.away?.name, !a.isEmpty, !b.isEmpty else { return nil }
            return (a, b)
        }
        let out = clips.filter { v in !pairs.contains { VideoCuration.mentions($0.0, v) && VideoCuration.mentions($0.1, v) } }
        if listedMemo.count > 32 { listedMemo.removeAll() }
        listedMemo[k] = out
        return out
    }
    /// Games drawn as rows on the same page (their recaps are not repeated here).
    var listed: [Game] = []
    var body: some View {
        let ls = Array(leagues.prefix(6))
        let list = Self.merged(ls, media, excluding: listed)
        VStack(spacing: 0) {   // b25: a real view, so .task runs even while empty (an empty Group never runs it)
            if !list.isEmpty { VideoListCard(title: L.s("Highlights"), videos: list, qaSeq: false).padding(.top, 10.5) }
        }
        .task(id: ls.joined(separator: ",")) {
            while !Task.isCancelled {
                for l in ls { await media.loadVideos(key: "l|" + l, query: ["league": l], ttl: 120) }
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}
