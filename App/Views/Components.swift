import SwiftUI

// MARK: - Theme

enum Theme {
    static let base = Color(red: 0.04, green: 0.04, blue: 0.05)
    static let card = Color.white.opacity(0.07)
    static let hairline = Color.white.opacity(0.10)
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.35)
    static let gold = Color(red: 0.95, green: 0.77, blue: 0.29)
    static let brand = Color(red: 0.0, green: 0.816, blue: 0.518)  // emerald #00D084
    static let live = Color(red: 1.0, green: 0.231, blue: 0.188)   // live red #FF3B30
}

struct ScoreFont: ViewModifier {
    var size: CGFloat
    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
    }
}

extension View {
    func scoreFont(_ size: CGFloat) -> some View { modifier(ScoreFont(size: size)) }

    func card(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
    }
}

// MARK: - Logos

struct TeamLogo: View {
    let url: URL?
    var size: CGFloat = 36
    var fallbackText: String = ""
    var body: some View {
        CachedImage(url) {
            Circle().fill(Color.white.opacity(0.12))
                .overlay(Text(fallbackText.prefix(3)).font(.system(size: size * 0.3, weight: .bold)).foregroundStyle(.white.opacity(0.8)))
        }
        .frame(width: size, height: size)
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
        HStack(spacing: 18) {
            ForEach(items, id: \.self) { item in
                Button {
                    withAnimation(.snappy) { selection = item }
                    Haptics.select()
                } label: {
                    Text(title(item))
                        .font(.system(size: 17, weight: item == selection ? .bold : .medium))
                        .foregroundStyle(item == selection ? .white : Theme.tertiary)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Pill tabs used on the game page (selected = white capsule, black text).
struct PillTabs<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    Button {
                        withAnimation(.snappy) { selection = item }
                        Haptics.select()
                    } label: {
                        Text(title(item))
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(item == selection ? .black : .white)
                            .background(Capsule().fill(item == selection ? Color.white : Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }
            }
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
            Text(title).font(.title3.weight(.bold))
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondary).multilineTextAlignment(.center) }
            if let buttonTitle, let action {
                Button(buttonTitle, action: action)
                    .font(.headline).foregroundStyle(.black)
                    .padding(.horizontal, 22).padding(.vertical, 10)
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
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).foregroundStyle(Theme.gold) }
                if let logo { TeamLogo(url: logo, size: 20) }
                Text(title).font(.headline)
                if action != nil { Image(systemName: "chevron.forward").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary) }
                Spacer()
            }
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
    var body: some View {
        if hidden {
            Button(action: { withAnimation(.snappy) { reveal() } }) {
                RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.16))
                    .frame(width: size * 0.9, height: size * 0.85)
                    .overlay(Image(systemName: "eye.slash").font(.system(size: size * 0.35)).foregroundStyle(.white.opacity(0.7)))
                    .accessibilityLabel(L.s("Tap to reveal"))
            }
            .buttonStyle(.plain)
        } else {
            Text(text)
                .scoreFont(size)
                .foregroundStyle(dim ? Color.white.opacity(0.4) : .white)
                .contentTransition(.numericText())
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
