import SwiftUI

// Referee, venue and coach pages (pushed inside the game page's navigation stack).
// Only fields the free data actually has are shown; a missing photo becomes our own monogram badge.

enum InfoRef: Hashable {
    case referee(MCReferee, league: String)
    case venue(MCInfo, MCWeather?, home: String?)
    case coach(MCCoach, team: String, teamLogo: URL?, colorHex: String?)
}

struct InfoPage: View {
    let ref: InfoRef
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                switch ref {
                case .referee(let r, let league): RefereePage(ref: r, league: league)
                case .venue(let v, let w, let home): VenuePage(info: v, weather: w, home: home)
                case .coach(let c, let team, let logo, let hex): CoachPage(coach: c, team: team, logo: logo, color: Color(hex: hex ?? "00D084"))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 60)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .pageChrome()
    }
}

/// Our monogram badge (used where the data has no photo).
struct Monogram: View {
    let name: String
    var size: CGFloat = 96
    var tint: Color = Theme.brand
    var symbol: String? = nil
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(tint.opacity(0.7), lineWidth: 2)
            if let symbol {
                I20Icon(symbol, size: size * 0.38, weight: .bold).foregroundStyle(.white)
            } else {
                Text(name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined())
                    .font(.rounded(size * 0.36, .heavy)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct HeroBlock<Art: View>: View {
    let title: String
    let subtitle: String
    let tint: Color
    @ViewBuilder var art: () -> Art
    var body: some View {
        VStack(spacing: 12) {
            art()
            Text(title).font(.rounded(28, .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            if !subtitle.isEmpty {
                Text(subtitle).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(CardBackground(tint: tint, radius: 30))
    }
}

struct Fact { let title: String; let value: String; var sub: String? = nil }

struct FactGrid: View {
    let facts: [Fact]
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.title).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(f.value).font(.num(20, .heavy)).monospacedDigit().lineLimit(2).minimumScaleFactor(0.6)
                    if let s = f.sub, !s.isEmpty { Text(s).font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
            }
        }
    }
}

/// Tappable row used on the game page for referee / venue / coach.
struct InfoLinkRow: View {
    let ref: InfoRef
    let symbol: String
    let title: String
    let value: String
    var tint: Color = Theme.secondary
    var body: some View {
        NavigationLink(value: ref) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.18)).frame(width: 36, height: 36)
                    .overlay(I20Icon(symbol, size: 15, weight: .bold).foregroundStyle(tint))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(value).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                I20Icon("chevron.forward", size: 13, weight: .heavy).foregroundStyle(Theme.tertiary)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }
}
