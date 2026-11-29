import SwiftUI
import UIKit

// MARK: - Theme

enum Theme {
    static let base = Color.black
    static let card = Color(white: 0.11).opacity(0.78)
    static let cardStroke = Color.white.opacity(0.07)
    static let hairline = Color.white.opacity(0.09)
    static let secondary = Color.white.opacity(0.60)
    static let tertiary = Color.white.opacity(0.38)
    static let gold = Color(red: 1.0, green: 0.80, blue: 0.20)
    static let brand = Color(red: 0.0, green: 0.816, blue: 0.518)  // emerald #00D084
    static let live = Color(red: 1.0, green: 0.231, blue: 0.188)   // live red #FF3B30
    /// The only motion curve in the app: a short, calm ease (no springs, no bounce).
    /// With Reduce Motion on it becomes an instant change.
    static var spring: Animation {
        UIAccessibility.isReduceMotionEnabled ? .linear(duration: 0.01) : .easeInOut(duration: 0.22)
    }
    static var ease: Animation { spring }
}

extension Font {
    /// Rounded system face used everywhere (heavy weights for numbers and titles).
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

struct ScoreFont: ViewModifier {
    var size: CGFloat
    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .heavy, design: .rounded)).monospacedDigit()
    }
}

/// Translucent dark card with an optional soft tint wash from the top.
struct CardBackground: View {
    var tint: Color? = nil
    var radius: CGFloat = 26
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Opaque fill, no blur: dozens of cards on a page would otherwise each run a live blur pass (GPU heat).
        ZStack {
            shape.fill(Color(white: 0.105))
            if let tint {
                shape.fill(LinearGradient(colors: [tint.opacity(0.30), tint.opacity(0.08), .clear],
                                          startPoint: .top, endPoint: .bottom))
            }
        }
        .overlay(shape.strokeBorder(Theme.cardStroke, lineWidth: 1))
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
        self.font(.rounded(19, .bold)).frame(maxWidth: .infinity, alignment: .center)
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
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(filled ? Color.black : Color.white)
                .frame(width: size, height: size)
                .background(Circle().fill(filled ? AnyShapeStyle(Color.white) : AnyShapeStyle(.ultraThinMaterial)))
                .overlay(Circle().strokeBorder(Color.white.opacity(filled ? 0 : 0.14)))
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
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Text(title).font(.rounded(22, .heavy)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 56)
                HStack {
                    if let leading { leading }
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
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Theme.live).frame(width: size * 0.42, height: size * 0.42)
            Text(text).font(.rounded(size, .bold)).foregroundStyle(Theme.live).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Logos

struct TeamLogo: View {
    let url: URL?
    var size: CGFloat = 36
    var fallbackText: String = ""
    var body: some View {
        CachedImage(urls: TeamLogo.candidates(url)) {
            Circle().fill(fallbackColor.map { AnyShapeStyle(LinearGradient(colors: [$0, $0.opacity(0.7)], startPoint: .top, endPoint: .bottom)) } ?? AnyShapeStyle(Color.white.opacity(0.12)))
                .overlay(Text(fallbackText.prefix(3)).font(.system(size: size * 0.3, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.9)).minimumScaleFactor(0.5).padding(2))
        }
        .frame(width: size, height: size)
    }
    var fallbackColor: Color? = nil

    /// ESPN publishes a "-dark" variant of most crests (light ink for dark backgrounds). Try it first.
    static func candidates(_ url: URL?) -> [URL] {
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
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                Button {
                    withAnimation(Theme.spring) { selection = item }
                    Haptics.select()
                } label: {
                    Text(title(item))
                        .font(.rounded(16, item == selection ? .bold : .semibold))
                        .foregroundStyle(item == selection ? .white : Theme.tertiary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Pill tabs used on the game page (selected = white capsule, black text).
/// Fits the row in one line when it can (equal spacing, no scrolling); otherwise scrolls and keeps the
/// selected pill in view.
struct PillTabs<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    /// 15 pt at the default text size, growing with Dynamic Type (capped in body so the row stays one line).
    @ScaledMetric(relativeTo: .subheadline) private var pillFont: CGFloat = 15

    var body: some View {
        ViewThatFits(in: .horizontal) {
            pills(stretch: true)
                .padding(4)
                .background(Capsule().fill(.ultraThinMaterial))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
                .padding(.horizontal, 12)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    pills(stretch: false)
                        .padding(4)
                        .background(Capsule().fill(.ultraThinMaterial))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
                }
                .contentMargins(.horizontal, 12, for: .scrollContent)
                // The scroll view takes the pills' full height (a proposed shorter height used to clip the labels).
                .fixedSize(horizontal: false, vertical: true)
                .onChange(of: selection) { _, new in withAnimation(Theme.spring) { proxy.scrollTo(new, anchor: .center) } }
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func pills(stretch: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                Button {
                    guard item != selection else { return }
                    withAnimation(Theme.ease) { selection = item }
                    Haptics.select()
                } label: {
                    Text(title(item))
                        .font(.system(size: min(pillFont, 22), weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, stretch ? 9 : 14).padding(.vertical, 8)
                        // Never shorter than the text: the white pill always holds the whole label, at any text size.
                        .frame(minHeight: max(36, min(pillFont, 22) * 2.3))
                        .frame(maxWidth: stretch ? .infinity : nil)
                        .foregroundStyle(item == selection ? .black : .white.opacity(0.8))
                        .background(Capsule().fill(Color.white).opacity(item == selection ? 1 : 0))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .id(item)
            }
        }
    }
}

/// Two- or three-way segmented control in the app's style (white thumb, black label).
struct Segmented<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                Button {
                    guard item != selection else { return }
                    withAnimation(Theme.ease) { selection = item }
                    Haptics.select()
                } label: {
                    Text(title(item))
                        .font(.rounded(14, item == selection ? .bold : .semibold))
                        .foregroundStyle(item == selection ? Color.black : Color.white.opacity(0.75))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white).opacity(item == selection ? 1 : 0))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.09)))
    }
}

/// Row press feedback: a quiet dim, no scaling.
struct PressableRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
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
            .onAppear { withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1.1 } }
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
            Image(systemName: offline ? "wifi.slash" : "arrow.clockwise").font(.system(size: 30, weight: .bold)).foregroundStyle(Theme.secondary)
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
                if let systemImage { Image(systemName: systemImage).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.gold) }
                if let logo { TeamLogo(url: logo, size: 22) }
                Text(title).font(.rounded(18, .bold)).lineLimit(1)
                if action != nil { Image(systemName: "chevron.forward").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.tertiary) }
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
    var animated: Bool = false
    var reveal: () -> Void
    var body: some View {
        if hidden {
            Button(action: { withAnimation(Theme.ease) { reveal() } }) {
                RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.white.opacity(0.14))
                    .frame(width: size * 0.9, height: size * 0.95)
                    .overlay(Image(systemName: "eye.slash.fill").font(.system(size: size * 0.34, weight: .bold)).foregroundStyle(.white.opacity(0.7)))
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
            .font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(dim ? Color.white.opacity(0.5) : .white)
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
            .fontDesign(.rounded)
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
        var logo = TeamLogo(url: league?.logoURL, size: size, fallbackText: league?.initials ?? "")
        logo.fallbackColor = league.map { Color(hex: $0.colorHex) }
        return logo
    }
}
