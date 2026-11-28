import SwiftUI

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
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.78)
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
        ZStack {
            shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
            shape.fill(Theme.card)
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

/// Pulsing red live pill: dot + minute / period.
struct LivePill: View {
    let text: String
    var size: CGFloat = 17
    @State private var pulse = false
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Theme.live).frame(width: size * 0.45, height: size * 0.45)
                .shadow(color: Theme.live.opacity(0.9), radius: pulse ? 5 : 1)
                .opacity(pulse ? 1 : 0.65)
            Text(text).font(.rounded(size, .heavy)).foregroundStyle(Theme.live).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } }
    }
}

// MARK: - Logos

struct TeamLogo: View {
    let url: URL?
    var size: CGFloat = 36
    var fallbackText: String = ""
    var body: some View {
        CachedImage(urls: TeamLogo.candidates(url)) {
            Circle().fill(Color.white.opacity(0.12))
                .overlay(Text(fallbackText.prefix(3)).font(.system(size: size * 0.3, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.8)))
        }
        .frame(width: size, height: size)
    }

    /// ESPN publishes a "-dark" variant of most crests (light ink for dark backgrounds). Try it first.
    static func candidates(_ url: URL?) -> [URL] {
        guard let url else { return [] }
        let s = url.absoluteString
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
    var body: some View {
        CachedImage(urls: urls, contentMode: .fill) {
            Circle().fill(color).overlay(Text(number).font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white))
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
                        .font(.rounded(18, item == selection ? .heavy : .semibold))
                        .foregroundStyle(item == selection ? .white : Theme.tertiary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Pill tabs used on the game page (selected = white capsule, black text).
struct PillTabs<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    @Namespace private var ns
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(items, id: \.self) { item in
                    Button {
                        withAnimation(Theme.spring) { selection = item }
                        Haptics.select()
                    } label: {
                        Text(title(item))
                            .font(.rounded(16, .bold))
                            .padding(.horizontal, 18).padding(.vertical, 10)
                            .foregroundStyle(item == selection ? .black : .white.opacity(0.8))
                            .background {
                                if item == selection {
                                    Capsule().fill(Color.white).matchedGeometryEffect(id: "pill", in: ns)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
            .padding(.horizontal, 16)
        }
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
                if let systemImage { Image(systemName: systemImage).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.gold) }
                if let logo { TeamLogo(url: logo, size: 28) }
                Text(title).font(.rounded(21, .heavy)).lineLimit(1)
                if action != nil { Image(systemName: "chevron.forward").font(.system(size: 15, weight: .heavy)).foregroundStyle(Theme.tertiary) }
                Spacer()
            }
            .padding(.top, 14).padding(.bottom, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
    }
}

/// Spoiler-mode score: shows a soft dash until tapped.
struct SpoilerScore: View {
    let text: String
    let hidden: Bool
    var size: CGFloat = 30
    var dim: Bool = false
    var reveal: () -> Void
    @State private var bump = false
    var body: some View {
        if hidden {
            Button(action: { withAnimation(Theme.spring) { reveal() } }) {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(Color.white.opacity(0.14))
                    .frame(width: size * 0.95, height: size * 0.9)
                    .overlay(Image(systemName: "eye.slash.fill").font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(.white.opacity(0.7)))
                    .accessibilityLabel(L.s("Tap to reveal"))
            }
            .buttonStyle(.plain)
        } else {
            Text(text)
                .scoreFont(size)
                .foregroundStyle(dim ? Color.white.opacity(0.42) : .white)
                .lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText())
                .scaleEffect(bump ? 1.22 : 1)
                .animation(Theme.spring, value: text)
                .onChange(of: text) { _, _ in
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) { bump = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { bump = false }
                    }
                }
        }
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
