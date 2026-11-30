import SwiftUI
import UIKit

// MARK: - Theme

enum Theme {
    // v3 "Soft Night": these names stay (used everywhere) but now read the design-system tokens.
    static let base = DS.night
    static let card = DS.s1
    static let cardStroke = DS.hairline
    static let hairline = DS.separator
    static let secondary = DS.mist
    static let tertiary = DS.slate
    static let gold = DS.champagne
    static let brand = DS.emerald                 // emerald #00D084
    static let mint = DS.mint                     // text & icons on dark #4BE3A8
    static let live = DS.coral                    // live coral #FF5247
    /// The only motion curve in the app: 240 ms smooth move (no bounce). Reduce Motion = instant.
    static var spring: Animation { DS.Motion.move }
    static var ease: Animation { spring }
}

extension Font {
    /// Text face. Since v3 this is SF Pro (numbers use `.num`, rounded); weights are one step softer than the
    /// old heavy look so screens read calm.
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let w: Font.Weight
        switch weight {
        case .black, .heavy: w = .bold
        case .bold: w = .semibold
        default: w = weight
        }
        return .system(size: size, weight: w, design: .default)
    }
}

struct ScoreFont: ViewModifier {
    var size: CGFloat
    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
    }
}

/// Translucent dark card with an optional soft tint wash from the top.
struct CardBackground: View {
    var tint: Color? = nil
    var radius: CGFloat = DS.R.card
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Build 10 "glass look" without a live blur: a translucent night fill over the section backdrop, a soft
        // top sheen and a light edge (dozens of real blur passes in a scrolling list would heat the phone; the
        // real Liquid Glass is kept for controls, the menu and the one big card per screen).
        ZStack {
            shape.fill(Color(hex: "0C1216").opacity(0.62))
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.07), Color.white.opacity(0.0)], startPoint: .top, endPoint: .center))
            if let tint {
                // Team / league colour only as a quiet halo from the top.
                shape.fill(RadialGradient(colors: [tint.opacity(0.22), tint.opacity(0.06), .clear],
                                          center: .init(x: 0.15, y: 0), startRadius: 0, endRadius: 360))
            }
        }
        // Build 17: solid edge. A gradient-filled stroke is drawn by SwiftUI on the CPU (PaintShapeLayer ->
        // CGContextDrawLinearGradient) for every card as it appears; ~25% of main-thread time while switching game tabs.
        // A solid colour stroke stays a GPU shape layer. 0.10 sits between the old 0.16 top / 0.05 bottom.
        .overlay(shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    }
}

extension View {
    func scoreFont(_ size: CGFloat) -> some View { modifier(ScoreFont(size: size)) }

    func card(padding: CGFloat = 16, tint: Color? = nil) -> some View {
        self.padding(padding)
            .background(CardBackground(tint: tint))
    }

    /// Small uppercase-free section caption used inside cards.
    func cardTitle() -> some View {
        self.font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Round glass icon button used in custom headers (close, back, share, settings).
struct CircleIconButton: View {
    let systemImage: String
    var filled: Bool = false
    var size: CGFloat = 40
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            I20Icon(systemImage, size: size * 0.38, weight: .semibold)
                .foregroundStyle(filled ? DS.night : DS.pearl)
                .frame(width: size, height: size)
                .background(Circle().fill(filled ? AnyShapeStyle(DS.pearl) : AnyShapeStyle(Color.white.opacity(0.07))))
                .overlay(Circle().strokeBorder(filled ? Color.clear : DS.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// Custom sheet header: big centred title with a round close button (no default nav bar).
struct SheetHeader: View {
    let title: String
    var subtitle: String? = nil
    var leading: AnyView? = nil
    var trailing: AnyView? = nil
    /// Build 9: the feature's "?" (re-opens its intro), drawn on the leading side.
    var info: FeatureTip? = nil
    @Environment(\.i20Main) private var isMain
    @Environment(Router.self) private var router
    var body: some View {
        if isMain {
            // Build 10: as a main screen there is no X / back; the section title with its icon and "?" instead.
            MainTitle(title: router.main.title, glyph: router.main.glyph, tint: Color(hex: router.main.tintHex),
                      subtitle: subtitle, tip: info ?? router.main.tip)
                .padding(.horizontal, 4)
        } else {
            sheetBody
        }
    }

    private var sheetBody: some View {
        VStack(spacing: 6) {
            ZStack {
                Text(title).font(.system(size: 20, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 56)
                HStack {
                    if let leading { leading }
                    if let info { IntroInfoButton(tip: info) }
                    Spacer()
                    if let trailing { trailing }
                }
            }
            if let subtitle {
                Text(subtitle).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center).padding(.horizontal, 24)
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
    }
}

/// Red live pill: dot + minute / period. Static on purpose: a looping animation would keep the display
/// pipeline busy for as long as a live game is on screen (battery + heat).
struct LivePill: View {
    let text: String
    var size: CGFloat = 17
    var breathing: Bool = false
    var body: some View {
        HStack(spacing: 5) {
            LiveDot(size: size * 0.42, breathing: breathing)
            Text(text).font(.num(size, .bold)).foregroundStyle(DS.coralText).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Logos

struct TeamLogo: View {
    let url: URL?
    var size: CGFloat = 36
    var fallbackText: String = ""
    /// When set and there is no text, the fallback is the sport's icon badge (never bare initials for leagues).
    var sport: Sport? = nil
    /// Build 13 (league-page scroll): crests are decoded at the size they are drawn (≤ 48 pt → 160 px),
    /// not at 480 px; fewer bytes to decode, scale and keep in memory while rows scroll in.
    private var decodePx: Int { B13Legacy.on ? 480 : (size <= 48 ? 160 : 480) }
    var body: some View {
        if RowExp.noCrests, size <= 48 { Circle().fill(Color.white.opacity(0.12)).frame(width: size, height: size) } else {
        CachedImage(urls: TeamLogo.candidates(url), maxPixel: decodePx) {
            if fallbackText.isEmpty, let sport {
                SportBadge(sport: sport, color: fallbackColor ?? DS.s3, size: size)
            } else {
                Circle().fill(fallbackFill)
                    .overlay(Text(fallbackText.prefix(3)).font(.system(size: size * 0.3, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.9)).minimumScaleFactor(0.5).padding(2))
            }
        }
        .frame(width: size, height: size)
        }
    }
    var fallbackColor: Color? = nil
    private var fallbackFill: AnyShapeStyle {
        guard let c = fallbackColor else { return AnyShapeStyle(Color.white.opacity(0.12)) }
        return AnyShapeStyle(LinearGradient(colors: [c, c.opacity(0.7)], startPoint: .top, endPoint: .bottom))
    }

    /// ESPN publishes a "-dark" variant of most crests (light ink for dark backgrounds). Try it first.
    nonisolated static func candidates(_ url: URL?) -> [URL] {
        guard let url else { return [] }
        let s = url.absoluteString
        if s.contains("combiner/i?img=") { return [url] }     // already the sized (and dark) variant
        if s.contains("espncdn.com/i/"), s.contains("/500/"),
           let dark = URL(string: s.replacingOccurrences(of: "/500/", with: "/500-dark/")) {
            return [dark, url]
        }
        return [url]
    }
}

/// Circular player photo with fallback to a numbered dot (shirt number).
struct PlayerDot: View {
    let urls: [URL]
    let number: String
    var color: Color = .gray
    var size: CGFloat = 38
    var name: String = ""
    private var initials: String {
        let parts = name.split(separator: " ").filter { !$0.isEmpty }
        return String((parts.first?.prefix(1) ?? "") + (parts.count > 1 ? parts.last!.prefix(1) : "")).uppercased()
    }
    var body: some View {
        CachedImage(urls: urls, contentMode: .fill, fillAlignment: .top) {
            // Designed fallback: team-colour disc, shirt number, initials.
            ZStack {
                Circle().fill(LinearGradient(colors: [color, color.opacity(0.65)], startPoint: .top, endPoint: .bottom))
                VStack(spacing: -1) {
                    Text(number.isEmpty ? initials : number).font(.system(size: size * 0.38, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    if !number.isEmpty, !initials.isEmpty, size >= 30 {
                        Text(initials).font(.system(size: size * 0.2, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                    }
                }
                .minimumScaleFactor(0.6)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
    }
}

// MARK: - Segmented text control (Yesterday | Today | Upcoming)

struct TextSegments<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                Button {
                    withAnimation(Theme.spring) { selection = item }
                    Haptics.select()
                } label: {
                    Text(title(item))
                        .font(.system(size: 15, weight: item == selection ? .semibold : .medium))
                        .foregroundStyle(item == selection ? DS.pearl : DS.mist)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(item == selection ? DS.s3 : .clear)
                            .shadow(color: .black.opacity(item == selection ? 0.3 : 0), radius: 7, y: 3))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
    }
}

/// Pill tabs used on the game page (selected = white capsule, black text).
/// Fits the row in one line when it can (equal spacing, no scrolling); otherwise scrolls and keeps the
/// selected pill in view.
struct PillTabs<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    var body: some View {
        UnderlineTabs(items: items, selection: $selection, title: title)
    }
}

/// Two- or three-way segmented control in the app's style (white thumb, black label).
struct Segmented<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    /// Build 10: one segmented control app-wide, the glass one.
    var body: some View {
        GlassSegmented(items: items, selection: $selection, tint: DS.emerald, title: title)
    }
}

/// Row press feedback (build 9): scale 0.97 + a light haptic on touch-down; Reduce Motion keeps only a dim.
struct PressableRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration)
    }
    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduce
        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduce ? 0.97 : 1)
                .opacity(configuration.isPressed ? (reduce ? 0.6 : 0.88) : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
                .onChange(of: configuration.isPressed) { _, down in if down { Haptics.tap() } }
        }
    }
}

// MARK: - Loading skeletons (no spinners)

/// Soft shimmering placeholder block.
struct SkeletonBlock: View {
    var width: CGFloat? = nil
    var height: CGFloat = 14
    var radius: CGFloat = 7
    @State private var phase: CGFloat = -1
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.white.opacity(0.08))
            .overlay {
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, Color.white.opacity(0.10), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.6)
                        .offset(x: phase * geo.size.width * 1.3)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
            .frame(width: width, height: height)
            // Build 14 (heat): no endless shimmer; the placeholder is a still block.
            .onAppear { phase = -1 }
            .accessibilityHidden(true)
    }
}

/// Placeholder in the exact shape of a GameRow, so the first paint never jumps.
struct SkeletonGameRow: View {
    var body: some View {
        HStack(spacing: 0) {
            side
            Spacer(minLength: 0)
            VStack(spacing: 6) { SkeletonBlock(width: 64, height: 18); SkeletonBlock(width: 44, height: 11) }
            Spacer(minLength: 0)
            side
        }
        .padding(.vertical, 18)
        .environment(\.layoutDirection, .leftToRight)
    }
    private var side: some View {
        VStack(spacing: 8) {
            SkeletonBlock(width: 44, height: 44, radius: 22)
            SkeletonBlock(width: 58, height: 11)
        }
        .frame(width: 78)
    }
}

/// Generic card skeleton: a title bar and a few lines.
struct SkeletonCard: View {
    var lines: Int = 5
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SkeletonBlock(width: 140, height: 18)
            ForEach(0..<lines, id: \.self) { i in
                HStack {
                    SkeletonBlock(width: 28, height: 14)
                    Spacer()
                    SkeletonBlock(width: i % 2 == 0 ? 110 : 80, height: 12)
                    Spacer()
                    SkeletonBlock(width: 28, height: 14)
                }
            }
        }
        .card()
    }
}

/// Shown when nothing is cached and the network is unreachable.
/// Says "offline" only when the system reports no network (NWPathMonitor); a failed load while online
/// is a "couldn't load" state with a retry.
struct OfflineCard: View {
    var retry: (() -> Void)? = nil
    private var offline: Bool { Connectivity.shared.isOffline }
    var body: some View {
        VStack(spacing: 12) {
            I20Icon(offline ? "wifi.slash" : "arrow.clockwise", size: 30, weight: .bold).foregroundStyle(Theme.secondary)
            Text(offline ? L.s("You're offline") : L.s("Couldn't load games")).font(.rounded(20, .heavy))
            Text(offline ? L.s("Scores will appear as soon as you're back online.") : L.s("Something went wrong. Try again in a moment.")).font(.rounded(15, .medium))
                .foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            if let retry {
                Button(L.s("Try Again"), action: retry)
                    .font(.rounded(17, .bold)).foregroundStyle(.black)
                    .padding(.horizontal, 26).padding(.vertical, 11)
                    .background(Capsule().fill(.white))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30).padding(.horizontal, 16)
    }
}

struct EmptyCard: View {
    let title: String
    var subtitle: String? = nil
    var buttonTitle: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.rounded(20, .bold)).multilineTextAlignment(.center)
            if let subtitle { Text(subtitle).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center) }
            if let buttonTitle, let action {
                Button(buttonTitle, action: action)
                    .font(.rounded(17, .bold)).foregroundStyle(.black)
                    .padding(.horizontal, 26).padding(.vertical, 12)
                    .background(Capsule().fill(.white))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

struct SectionHeader: View {
    let title: String
    var logo: URL? = nil
    var systemImage: String? = nil
    var action: (() -> Void)? = nil
    var body: some View {
        Button { action?() } label: {
            HStack(spacing: 10) {
                if let systemImage { I20Icon(systemImage, size: 15, weight: .bold).foregroundStyle(Theme.gold) }
                if let logo { TeamLogo(url: logo, size: 22) }
                Text(title).font(.rounded(18, .bold)).lineLimit(1)
                if action != nil { I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary) }
                Spacer()
            }
            .padding(.top, 14).padding(.bottom, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }
}

/// Spoiler-mode score: shows a soft dash until tapped. Values change with a gentle numeric crossfade
/// (only when `animated`; list rows stay static so recycled rows never show half-drawn digits).
struct SpoilerScore: View {
    let text: String
    let hidden: Bool
    var size: CGFloat = 30
    var dim: Bool = false
    /// Build 13: winner heavy + bright, loser semibold at 45 %.
    var tone: ResultTone = .plain
    var animated: Bool = false
    var reveal: () -> Void
    private var t: ResultTone { dim && tone == .plain ? .loss : tone }
    var body: some View {
        if hidden {
            Button(action: { withAnimation(Theme.ease) { reveal() } }) {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.white.opacity(0.14))
                    .frame(width: size * 0.9, height: size * 0.95)
                    .overlay(I20Icon("eye.slash.fill", size: size * 0.34, weight: .bold).foregroundStyle(.white.opacity(0.7)))
                    .accessibilityLabel(L.s("Tap to reveal"))
            }
            .buttonStyle(.plain)
        } else if animated {
            label
                .contentTransition(.numericText())
                .animation(Theme.ease, value: text)
        } else {
            label
        }
    }
    private var label: some View {
        Text(text)
            .font(.system(size: size, weight: t.scoreWeight(.bold), design: .rounded)).monospacedDigit()
            .foregroundStyle(DS.pearl).opacity(t.opacity)
            .lineLimit(1).minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// MLB base diamond + outs.
struct BasesView: View {
    let s: Situation
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                base(s.onSecond == true).offset(y: -6)
                base(s.onThird == true).offset(x: -8, y: 2)
                base(s.onFirst == true).offset(x: 8, y: 2)
            }
            .frame(width: 28, height: 22)
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in Circle().fill(i < (s.outs ?? 0) ? Color.white : Color.white.opacity(0.25)).frame(width: 4, height: 4) }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
    func base(_ on: Bool) -> some View {
        Rectangle().fill(on ? Color.yellow : Color.white.opacity(0.25)).frame(width: 8, height: 8).rotationEffect(.degrees(45))
    }
}

/// Hides the default navigation bar and adds a round back / close button instead.
struct PageChrome: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    var icon: String = "chevron.backward"
    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .topLeading) {
                CircleIconButton(systemImage: icon, size: 44) { dismiss() }
                    .padding(.leading, 14).padding(.top, 6)
            }
    }
}

extension View {
    func pageChrome(icon: String = "chevron.backward") -> some View { modifier(PageChrome(icon: icon)) }
}


/// A league's logo: the small dark variant, and while it loads (or if it never does) the league's initials on
/// its own colour, never an empty grey disc.
struct LeagueLogo: View {
    let league: LeagueDef?
    var size: CGFloat = 28
    var body: some View {
        if let l = league, LeagueCatalog.sportBadge.contains(l.key) || l.logoURL == nil {
            SportBadge(sport: l.sport, color: Color(hex: l.colorHex), size: size)
        } else if let l = league, LeagueCatalog.lightPlate.contains(l.key) {
            TeamLogo(url: l.logoURL, size: size * 0.8, fallbackText: "")
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(0.92)).frame(width: size * 1.12, height: size * 1.12))
        } else {
            TeamLogo(url: league?.logoURL, size: size, fallbackText: "", sport: league?.sport ?? .soccer,
                     fallbackColor: league.map { Color(hex: $0.colorHex) })
        }
    }
}

/// Designed fallback for a league or club without a free logo: the sport's own icon on a disc in its colour.
struct SportBadge: View {
    let sport: Sport
    var color: Color
    var size: CGFloat = 28
    static func glyph(_ s: Sport) -> String {
        switch s {
        case .soccer: "soccer"; case .basketball: "basketball"; case .football: "football"; case .hockey: "hockey"
        case .baseball: "baseball"; case .mma: "mma"; case .racing: "motorsport"; case .tennis: "tennis"; case .golf: "golf"
        case .cricket: "cricket"; case .rugby, .rugbyLeague, .aussieRules: "rugby"; case .lacrosse: "lacrosse"; case .volleyball: "volleyball"
        }
    }
    var body: some View {
        Circle().fill(LinearGradient(colors: [color, color.opacity(0.65)], startPoint: .top, endPoint: .bottom))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.14)))
            .overlay(Glyph(name: SportBadge.glyph(sport), size: size * 0.56).foregroundStyle(.white.opacity(0.92)))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Build 13: a text score ("2–1", "2 - 1", "1–1 (4–3)") drawn as two numbers, winner heavy + bright,
/// loser semibold at 45 %, draw both normal. `tones` overrides the score comparison (feed winner flag).
struct ToneScore: View {
    let text: String
    var size: CGFloat = 17
    var tones: (ResultTone, ResultTone)? = nil
    var body: some View {
        let parts = Self.split(text)
        if let parts {
            let t = tones ?? ResultTone.pair(text: text)
            HStack(spacing: 0) {
                Text(parts.0).font(.num(size, t.0.scoreWeight(.heavy))).foregroundStyle(DS.pearl).opacity(t.0.opacity)
                Text("–").font(.num(size, .medium)).foregroundStyle(DS.slate).padding(.horizontal, 2)
                Text(parts.1).font(.num(size, t.1.scoreWeight(.heavy))).foregroundStyle(DS.pearl).opacity(t.1.opacity)
                if let extra = parts.2 { Text(" " + extra).font(.num(size * 0.7, .semibold)).foregroundStyle(DS.mist) }
            }
            .monospacedDigit().lineLimit(1).fixedSize()
            .environment(\.layoutDirection, .leftToRight)
        } else {
            Text(text).font(.num(size, .heavy)).monospacedDigit()
        }
    }
    /// ("2", "1", "(4–3)")
    static func split(_ s: String) -> (String, String, String?)? {
        let t = s.trimmingCharacters(in: .whitespaces)
        let main: Substring, rest: String?
        if let p = t.firstIndex(of: "(") { main = t[..<p]; rest = String(t[p...]).replacingOccurrences(of: "-", with: "–") } else { main = Substring(t); rest = nil }
        let n = main.split(whereSeparator: { $0 == "-" || $0 == "–" || $0 == ":" || $0 == " " }).map(String.init).filter { !$0.isEmpty }
        guard n.count == 2, Int(n[0]) != nil, Int(n[1]) != nil else { return nil }
        return (n[0], n[1], rest)
    }
}
