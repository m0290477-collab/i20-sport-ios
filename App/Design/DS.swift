import SwiftUI
import UIKit

// MARK: - Design system v3 "Soft Night"
//
// One source of truth for colours, radii, spacing, type and motion. Every screen reads these (directly or
// through `Theme`, which now maps onto them), so the whole app moves together.

enum DS {
    /// Build 20: app-wide "zoomed out" scale (owner: everything ~80%, design unchanged). Font helpers multiply by it.
    static let k: CGFloat = 1.0   // build 34: real Apple sizes (was 0.9)
    // Neutrals
    static let ink = Color(hex: "07090B")        // Lock Screen / OLED
    static let night = Color(hex: "0C1013")      // app background
    static let s1 = Color(hex: "13181C")         // cards
    static let s2 = Color(hex: "1A2126")         // raised / sheets
    static let s3 = Color(hex: "232C32")         // selected segment
    static let pearl = Color(hex: "F3F6F5")      // primary text
    static let mist = Color(hex: "A9B3B7")       // secondary text
    static let slate = Color(hex: "7C878D")      // tertiary text
    static let hairline = Color.white.opacity(0.07)
    static let separator = Color.white.opacity(0.06)

    // Brand & live
    static let emerald = Color(hex: "00D084")    // brand, fills, toggles
    static let mint = Color(hex: "4BE3A8")       // text & icons on dark
    static let deepEmerald = Color(hex: "0B5E43")// pitch, tints
    static let coral = Color(hex: "FF5247")      // live signal
    static let coralText = Color(hex: "FF8A80")  // minute text in pills

    // Accents
    static let champagne = Color(hex: "E9CF95")  // Awards, followed star
    static let sky = Color(hex: "7CC4FF")        // info, away data
    static let amber = Color(hex: "FFCF4A")      // yellow card
    static let lilac = Color(hex: "B8A9FF")      // Moments, Play

    /// Radii (continuous corners).
    enum R {
        static let badge: CGFloat = 9
        static let control: CGFloat = 12.5
        static let card: CGFloat = 19.5
        static let sheet: CGFloat = 27
    }

    /// 4-pt grid. Screen margin 20, card padding 16.
    enum S {
        static let x1: CGFloat = 3.5, x2: CGFloat = 7.5, x3: CGFloat = 10.5, x4: CGFloat = 14.5
        static let x5: CGFloat = 18, x6: CGFloat = 21.5, x8: CGFloat = 28.5, x10: CGFloat = 36
        static let margin: CGFloat = 18
        static let cardPad: CGFloat = 14.5
        /// Space the floating tab bar takes at the bottom of every section.
        static let tabBarClearance: CGFloat = 25.5     // build 9: no tab bar any more, just end-of-list breathing room
    }

    /// Motion: soft and minimal. Tap 160 ms, move 240 ms. Reduce Motion = an instant change / cross-fade.
    enum Motion {
        static var tap: Animation { UIAccessibility.isReduceMotionEnabled ? .linear(duration: 0.01) : .easeOut(duration: 0.16) }
        static var move: Animation { UIAccessibility.isReduceMotionEnabled ? .linear(duration: 0.01) : .smooth(duration: 0.24) }
        static var score: Animation { UIAccessibility.isReduceMotionEnabled ? .linear(duration: 0.01) : .easeOut(duration: 0.6) }
    }
}

extension Font {
    /// Numbers: SF Pro Rounded (scores, minutes, tables, counts).
    static func num(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: TypeScale.snap(size) * DS.k, weight: (weight == .black || weight == .heavy) ? .bold : weight, design: .rounded)
    }
    /// Serif display, used only in Awards (b34; was Legends).
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: TypeScale.snap(size) * DS.k, weight: weight, design: .serif)
    }
    /// Overline: semibold caps with a little tracking (apply `.tracking(L.isArabic ? 0 : 0.8)` + uppercase text).
    static let overline = Font.system(size: 13, weight: .semibold)
}

// MARK: - Surfaces

/// E1 card: Surface 1 + hairline. Optional soft halo of a colour from the top (team / league colour).
struct DSCard: ViewModifier {
    var padding: CGFloat = DS.S.cardPad
    var radius: CGFloat = DS.R.card
    var halo: Color? = nil
    func body(content: Content) -> some View {
        content.padding(padding).background(CardBackground(tint: halo, radius: radius))
    }
}

extension View {
    func dsCard(padding: CGFloat = DS.S.cardPad, radius: CGFloat = DS.R.card, halo: Color? = nil) -> some View {
        modifier(DSCard(padding: padding, radius: radius, halo: halo))
    }

    /// Overline caption: "SATURDAY 28 NOVEMBER".
    func overlineStyle(_ color: Color = DS.slate) -> some View {
        self.font(.overline).tracking(L.isArabic ? 0 : 0.8).textCase(.uppercase).foregroundStyle(color)
    }
}

/// Screen background: night with a faint emerald glow from the top (the "soft night").
struct NightBackground: View {
    var glow: Color = DS.emerald
    /// Build 10: a main screen sits on the shell's section backdrop, so its own background steps aside.
    @Environment(\.i20Main) private var isMain
    var body: some View {
        if isMain {
            Color.clear
        } else {
            night
        }
    }
    private var night: some View {
        ZStack {
            DS.night
            RadialGradient(colors: [glow.opacity(0.16), .clear], center: .init(x: 0.2, y: -0.05), startRadius: 0, endRadius: 520)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Icons (our own set, vector PDFs in Assets "Icons")

/// One of our line icons (24-pt grid, 1.8 stroke). `on` = duotone selected state where it exists.
struct Glyph: View {
    let name: String
    var size: CGFloat = 19.5
    var on: Bool = false
    var body: some View {
        // Build 22: "sf:<symbol>" draws an SF Symbol in the same box (News = newspaper.fill, never the old cross glyph).
        if name.hasPrefix("sf:") {
            Image(systemName: String(name.dropFirst(3)))
                .resizable()
                .scaledToFit()
                .fontWeight(.semibold)
                .frame(width: size * 0.92, height: size * 0.92)
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            asset
        }
    }
    private var asset: some View {
        Image(on && Glyph.hasOn.contains(name) ? "ic.\(name).duo" : "ic.\(name)")
            .renderingMode(.template)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .flipsForRightToLeftLayoutDirection(Glyph.directional.contains(name))   // back / forward arrows point the reading way
            .accessibilityHidden(true)
    }
    static let directional: Set<String> = ["back", "chev"]
    static let hasOn: Set<String> = ["scores", "moments", "play", "star", "bell"]
}

/// A colour-coded match-event icon (goal, cards, sub, VAR …), drawn in its own colours.
struct EventGlyph: View {
    let name: String
    var size: CGFloat = 19.5
    var body: some View {
        // Build 15 (owner IMG_8933): every goal mark is our own realistic football.
        // Build 41 (owner IMG_9185): the shared realistic set (MatchEventIcon) for every timeline / player-row mark.
        switch name {
        case "goal": MatchEventIcon(kind: .goal, size: size)
        case "assist": MatchEventIcon(kind: .assist, size: size)
        case "own_goal": MatchEventIcon(kind: .ownGoal, size: size * 0.9).frame(width: size, height: size)
        case "pen_miss": MatchEventIcon(kind: .missedPenalty, size: size * 0.92).frame(width: size, height: size)
        case "pen_saved", "saved": MatchEventIcon(kind: .savedPenalty, size: size)
        case "sub": MatchEventIcon(kind: .sub, size: size * 0.9).frame(width: size, height: size)
        case "yellow": MatchEventIcon(kind: .yellow, size: size)
        case "red": MatchEventIcon(kind: .red, size: size)
        case "second_yellow": MatchEventIcon(kind: .secondYellow, size: size)
        case "injured": MatchEventIcon(kind: .injured, size: size * 0.9).frame(width: size, height: size)
        case "pen_goal":
            FootballMark(size: size * 0.9).frame(width: size, height: size)
                .overlay(alignment: .bottomTrailing) {
                    Text("P").font(.system(size: size * 0.34, weight: .heavy, design: .rounded)).foregroundStyle(DS.night)
                        .frame(width: size * 0.42, height: size * 0.42).background(Circle().fill(DS.mint))
                }
        default:
            Image("ev.\(name)").renderingMode(.original).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

/// Drop-in for `Image(systemName:)` sized with a point size: draws our icon when the set has one, otherwise
/// the system symbol (so nothing is ever blank).
struct I20Icon: View {
    let systemName: String
    var size: CGFloat = 15.0
    var weight: Font.Weight = .semibold
    init(_ systemName: String, size: CGFloat = 17, weight: Font.Weight = .semibold) {
        self.systemName = systemName
        self.size = size
        self.weight = weight
    }
    var body: some View {
        if systemName == "goal.ball" {
            FootballMark(size: size * 1.2)
        } else if let ev = GlyphMap.event(systemName) {
            EventGlyph(name: ev, size: size * 1.3)
        } else if let g = GlyphMap.line(systemName) {
            Glyph(name: g.name, size: size * 1.3, on: g.on)
        } else {
            Image(systemName: systemName).font(.system(size: size, weight: weight))
        }
    }
}

enum GlyphMap {
    /// System symbol name → our line icon (name, duotone).
    static func line(_ s: String) -> (name: String, on: Bool)? {
        switch s {
        case "chevron.forward", "chevron.right": return ("chev", false)
        case "chevron.backward", "chevron.left": return ("back", false)
        case "chevron.down": return ("down", false)
        case "xmark": return ("close", false)
        case "magnifyingglass": return ("search", false)
        case "star": return ("star", false)
        case "star.fill": return ("star_on", false)
        case "gearshape", "gearshape.fill": return ("settings", false)
        case "bell": return ("bell", false)
        case "bell.fill": return ("bell", true)
        case "bell.badge.fill", "bell.badge": return ("bell_on", false)
        case "bell.slash", "bell.slash.fill": return ("bell_off", false)
        case "square.and.arrow.up": return ("share", false)
        case "calendar", "calendar.badge.clock", "calendar.badge.plus": return ("calendar", false)
        case "line.3.horizontal", "list.bullet": return ("leagues", false)
        case "house", "house.fill": return ("home", false)
        case "trophy", "trophy.fill", "medal.fill": return ("trophy", false)
        case "flame", "flame.fill": return ("flame", false)
        case "heart", "heart.fill": return ("heart", false)
        case "eye": return ("eye", false)
        case "eye.slash", "eye.slash.fill": return ("spoiler", false)
        case "plus": return ("plus", false)
        case "checkmark": return ("check", false)
        case "clock", "clock.fill", "stopwatch", "timer": return ("clock", false)
        case "arrow.left.arrow.right": return ("transfer", false)
        case "target", "scope": return ("predict", false)
        case "square.grid.3x3.square", "square.grid.3x3.fill": return ("builder", false)
        case "gamecontroller.fill", "gamecontroller": return ("play", false)
        case "sparkles", "sparkle": return ("moments", false)
        case "soccerball", "soccerball.inverse": return ("soccer", false)
        case "basketball.fill", "basketball": return ("basketball", false)
        case "football.fill", "football": return ("football", false)
        case "tennisball.fill", "tennisball": return ("tennis", false)
        case "baseball.fill", "baseball": return ("baseball", false)
        case "hockey.puck.fill": return ("hockey", false)
        case "figure.boxing": return ("boxing", false)
        case "figure.martial.arts": return ("mma", false)
        case "figure.golf": return ("golf", false)
        case "figure.run": return ("athletics", false)
        case "figure.pool.swim": return ("swimming", false)
        case "figure.gymnastics": return ("gymnastics", false)
        case "cricket.ball.fill": return ("cricket", false)
        case "flag.checkered": return ("motorsport", false)
        case "chart.bar.fill", "chart.bar.doc.horizontal": return ("stats", false)
        case "speaker.wave.2.fill", "speaker.wave.2": return ("sound", false)
        case "speaker.slash.fill", "speaker.slash": return ("mute", false)
        case "globe": return ("globe", false)
        case "moon.fill": return ("theme", false)
        case "arrow.counterclockwise", "clock.arrow.circlepath": return ("replay", false)
        case "bolt.fill": return ("bolt", false)
        case "person.badge.plus": return ("follow", false)
        case "person.crop.circle.badge.checkmark", "person.fill.checkmark": return ("following", false)
        case "platter.filled.top.iphone", "rectangle.inset.filled", "iphone.radiowaves.left.and.right": return ("pin", false)
        case "dot.radiowaves.left.and.right", "waveform.path.ecg": return ("scores", false)
        case "building.columns.fill", "sportscourt.fill": return ("stadium", false)
        case "list.bullet.rectangle": return ("timeline", false)
        case "equal": return ("drag", false)
        default: return nil
        }
    }
    /// System symbol name → our colour-coded event icon.
    static func event(_ s: String) -> String? {
        switch s {
        case "rectangle.portrait.fill": return nil   // card colour is set by the caller; keep the plain shape
        case "cross.case.fill": return "injury"
        case "hand.raised.fill": return "save"
        default: return nil
        }
    }
}

// MARK: - Live signal

/// The live dot: coral, breathing gently (opacity 1 → .55 → 1 over 2.4 s). Static with Reduce Motion, and static
/// unless `breathing` is set (only the few prominent places breathe, so long lists never animate).
struct LiveDot: View {
    var size: CGFloat = 6.0
    var breathing: Bool = false
    /// Build 25: live but at a break (halftime, end of a period): a steady amber dot, never breathing.
    var paused: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var low = false
    var body: some View {
        Circle().fill(paused ? GameText.breakAmber : DS.coral)
            .frame(width: size, height: size)
            .opacity(low && !paused ? 0.55 : 1)
            .onAppear {
                // Owner decision: the dot breathes in Release too — the build-14 `-legacyheat` DEBUG switch no
                // longer gates it. The heat gate stays: no endless animation while hot or in Low Power (the same
                // gate MatchDayCard's breathing edge uses).
                guard breathing, !paused, !reduceMotion, !Heat.constrained else { return }
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { low = true }
            }
    }
}

/// Coral live pill: dot + minute on a soft coral wash ("● 74′ · 2nd half").
struct LiveCapsule: View {
    let text: String
    var size: CGFloat = 12.5
    var breathing: Bool = false
    var body: some View {
        HStack(spacing: size * 0.4) {
            LiveDot(size: size * 0.45, breathing: breathing)
            Text(text).font(.num(size / DS.k, .bold)).foregroundStyle(DS.coralText).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, size * 0.75).padding(.vertical, size * 0.32)
        .background(Capsule().fill(DS.coral.opacity(0.16)))
    }
}

// MARK: - Underline tabs (game page, Moments filters)

/// Text tabs with a mint underline under the selected one. Scrolls when they don't fit.
struct UnderlineTabs<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    var live: (T) -> Bool = { _ in false }
    @Namespace private var ns
    @Environment(\.layoutDirection) private var dir

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 19.5) {
                    ForEach(items, id: \.self) { item in
                        Button {
                            guard item != selection else { return }
                            // Build 11: the content behind switches at once (no cross-fade); only the underline slides.
                            selection = item
                            Haptics.select()
                        } label: {
                            VStack(spacing: 8) {
                                HStack(spacing: 4) {
                                    Text(title(item))
                                        .font(.system(size: 14.5, weight: item == selection ? .semibold : .medium))
                                        .foregroundStyle(item == selection ? DS.pearl : DS.slate)
                                        .lineLimit(1).fixedSize()
                                    if live(item) { LiveTabDot() }
                                }
                                .transaction { $0.animation = nil }
                                ZStack {
                                    Capsule().fill(Color.clear).frame(height: 3.0)
                                    if item == selection {
                                        Capsule().fill(DS.mint).frame(height: 3.0).matchedGeometryEffect(id: "ul", in: ns)
                                    }
                                }
                            }
                            .padding(.top, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(item)
                    }
                }
                .animation(DS.Motion.move, value: selection)
                .padding(.horizontal, DS.S.margin)
                .background(alignment: .leading) { Color.clear.frame(width: 1).id(TabEdge.start) }
                .background(alignment: .trailing) { Color.clear.frame(width: 1).id(TabEdge.end) }
            }
            // Soft fade at both edges so a row that scrolls never shows a word cut by the screen edge.
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.025),
                                         .init(color: .black, location: 0.95), .init(color: .clear, location: 1)],
                                 startPoint: dir == .rightToLeft ? .trailing : .leading, endPoint: dir == .rightToLeft ? .leading : .trailing))
            .overlay(alignment: .bottom) { Rectangle().fill(DS.separator).frame(height: 1) }
            // Minimal scroll (no centring): the first tabs stay in view whenever the selected one fits.
            // The first / last tab also brings the row's edge margin into view, so the selected word is never cut.
            .onChange(of: selection) { _, new in withAnimation(DS.Motion.move) { reveal(new, proxy) } }
            .onChange(of: items) { _, _ in reveal(selection, proxy) }
            .task { try? await Task.sleep(for: .milliseconds(60)); reveal(selection, proxy) }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private enum TabEdge: Hashable { case start, end }

    private func reveal(_ item: T, _ proxy: ScrollViewProxy) {
        guard let i = items.firstIndex(of: item) else { return }
        if i == 0 { proxy.scrollTo(TabEdge.start) }
        else if i == items.count - 1 { proxy.scrollTo(TabEdge.end) }
        else { proxy.scrollTo(item) }
    }
}

// MARK: - Layout direction in presentations

extension View {
    /// Sheets and full-screen covers are hosted in their own UIKit controller, which takes the layout direction
    /// from the system language, not from the app's in-app language. Re-apply ours (Arabic = right to left).
    func appDirection() -> some View {
        environment(\.layoutDirection, L.language.layoutDirection)
            .environment(\.locale, L.language.locale)
            // A presentation starts a new layer: not a main screen, not inside the shell's stack (inner values win,
            // so `detailScreen()` still marks pushed pages as in-stack).
            .environment(\.i20Main, false)
            .environment(\.i20InStack, false)
    }
}

// MARK: - Pinned bars over scrolling content

extension View {
    /// Backdrop for a header pinned above a scrolling list (safeAreaInset top): night #0C1013 over a blur, fading out
    /// just below the bar, so rows passing underneath never show through the header text.
    func pinnedTopBar() -> some View {
        background(alignment: .top) {
            DS.night   // build 9: solid (no live blur pass over scrolling content)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .padding(.bottom, -18)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
    }

    /// Build 24 (owner IMG_9038 "annoying bar"): a pinned section-header bar with a solid backdrop and a hairline,
    /// no fade-out tail over the rows below; the status-bar strip above it is covered by `StatusBarShield`.
    func pinnedTopBarSolid() -> some View {
        background {
            DS.night.opacity(0.97)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
                .allowsHitTesting(false)
        }
    }

    /// Backdrop for controls pinned under a scrolling list (safeAreaInset bottom): fades in above the controls and is
    /// solid behind them, so the last row never sits under the search field or button.
    func pinnedBottomBar() -> some View {
        background(alignment: .bottom) {
            DS.night
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .padding(.top, -26)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }
}

/// Build 24: covers the status-bar strip of a scrolling page once content scrolls under it (nothing shows above a
/// pinned bar). A 1-pt strip at the safe-area top that extends into the status bar.
struct StatusBarShield: View {
    var on: Bool
    var body: some View {
        // A zero-height anchor at the top edge of the scroll view with the strip hanging ABOVE it (overlays are not
        // clipped), so it covers the status-bar area whatever the parent's safe-area handling (b24 QA: the 1-pt
        // frame + ignoresSafeArea version never grew and rows still showed under the clock).
        Color.clear.frame(height: 0).frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                DS.night.opacity(on ? 0.97 : 0).frame(height: 90).frame(maxWidth: .infinity)
            }
            .allowsHitTesting(false)
            .animation(.easeOut(duration: 0.15), value: on)
    }
}

/// Build 24: Safari / LiveScore-style pinned bar — hides while scrolling down, comes back on any scroll up.
struct HideOnScrollDown: ViewModifier {
    @Binding var hidden: Bool
    var active: Bool
    /// b36 (owner recording 22:13, World Cup groups: the page jumped back near the bottom and the day bar flickered
    /// on and off): hiding the bar makes the scroll view taller, which near the end of the content moves the offset by
    /// itself — that read as a scroll up, the bar came back, the view shrank, and so on (a layout feedback loop).
    /// Now only the finger moves the bar: changes count only while the user drags or the list glides, never in the
    /// last ~140 pt above the bottom (where the resize clamps the offset), and not for 0.45 s after a toggle (the
    /// bar's own animation resizes the view).
    private struct Geo: Equatable { var y: CGFloat; var toBottom: CGFloat }
    @State private var phase: ScrollPhase = .idle
    @State private var lastToggle = Date.distantPast
    /// b37 (owner recording 00:31: bars jumping between states on every page): one behaviour everywhere — a pinned
    /// bar stays pinned and never hides. The modifier stays so callers keep compiling; it only clears `hidden`.
    func body(content: Content) -> some View {
        content.onAppear { if hidden { hidden = false } }
    }
}

/// Build 24 QA (debug only): `-scrolly N` scrolls the page down by N points 9 s after it opens (sticky-bar shots).
struct DebugScrollY: ViewModifier {
    #if DEBUG
    @State private var pos = ScrollPosition(edge: .top)
    func body(content: Content) -> some View {
        content
            .scrollPosition($pos)
            .task {
                let y = UserDefaults.standard.integer(forKey: "scrolly")
                guard y > 0 else { return }
                try? await Task.sleep(for: .seconds(9))
                withAnimation(.easeOut(duration: 0.5)) { pos.scrollTo(y: CGFloat(y)) }
            }
    }
    #else
    func body(content: Content) -> some View { content }
    #endif
}
