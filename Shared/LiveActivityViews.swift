#if canImport(ActivityKit) && canImport(UIKit)
import ActivityKit
import SwiftUI
import UIKit

/// One side of a Live Activity, already in display order (soccer: home on the left).
struct LASide {
    let abbr: String
    let logoFile: String?
    let colorHex: String
    let score: String
    let isHome: Bool
    let followed: Bool
}

/// Left and right side for a Live Activity. The payload always carries away/home (the relay sends
/// the same JSON), so the order is decided here, where it is drawn.
func laSides(_ a: GameActivityAttributes, _ s: GameActivityAttributes.ContentState) -> (left: LASide, right: LASide) {
    let away = LASide(abbr: a.awayAbbr, logoFile: a.awayLogoFile, colorHex: a.awayColorHex, score: s.awayScore, isHome: false, followed: a.awayFollowed == true)
    let home = LASide(abbr: a.homeAbbr, logoFile: a.homeLogoFile, colorHex: a.homeColorHex, score: s.homeScore, isHome: true, followed: a.homeFollowed == true)
    return a.leagueKey.hasPrefix("soccer") ? (home, away) : (away, home)
}

@ViewBuilder
func laLogo(_ file: String?, _ size: CGFloat) -> some View {
    if let img = LogoStore.image(named: file) {
        Image(uiImage: img).resizable().scaledToFit().frame(width: size, height: size)
    } else {
        Circle().fill(.white.opacity(0.2)).frame(width: size, height: size)
    }
}

func laScore(_ s: String, _ hidden: Bool) -> Text { Text(hidden ? "–" : (s.isEmpty ? " " : s)) }

/// Running clock between updates: ticks from the anchor (soccer), otherwise the status text.
struct LAClock: View {
    let state: GameActivityAttributes.ContentState
    var size: CGFloat = 20
    var body: some View {
        Group {
            if let anchor = state.clockAnchor, state.isLive, !state.hidden {
                Text(timerInterval: anchor...anchor.addingTimeInterval(4 * 3600), countsDown: false, showsHours: false)
            } else {
                Text(state.status)
            }
        }
        .font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .lineLimit(1).minimumScaleFactor(0.6)
    }
}

/// The game body shared by the Lock Screen and the expanded Dynamic Island:
///            League
///  ★ [crest]  0      50:18      1  [crest]
///     RMA                             ALA
///  ▍ last play
struct LAGameBody: View {
    let attrs: GameActivityAttributes
    let state: GameActivityAttributes.ContentState
    var crest: CGFloat = 40
    var scoreSize: CGFloat = 40

    var body: some View {
        let sides = laSides(attrs, state)
        VStack(spacing: 6) {
            Text(attrs.leagueName).font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.7)).lineLimit(1)
            HStack(alignment: .center, spacing: 10) {
                team(sides.left, star: .leading)
                score(sides.left.score)
                Spacer(minLength: 4)
                LAClock(state: state)
                    .frame(minWidth: 70)
                Spacer(minLength: 4)
                score(sides.right.score)
                team(sides.right, star: .trailing)
            }
            if let p = state.lastPlay, !state.hidden, !p.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Capsule().fill(Color.white.opacity(0.45)).frame(width: 3)
                    Text(p).font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(.white)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)   // accent bar as tall as the text, no taller
                .padding(.top, 2)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func score(_ s: String) -> some View {
        laScore(s, state.hidden).font(.system(size: scoreSize, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
    }

    private func team(_ s: LASide, star: HorizontalEdge) -> some View {
        VStack(spacing: 3) {
            laLogo(s.logoFile, crest)
            Text(s.abbr).font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.8))
        }
        .overlay(alignment: star == .leading ? .topLeading : .topTrailing) {
            if s.followed {
                Image(systemName: "star.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .offset(x: star == .leading ? -12 : 12, y: 12)
            }
        }
        .frame(width: crest + 14)
    }
}

/// Lock Screen / banner presentation. Background: the home side's colour as a deep gradient.
struct LockScreenGame: View {
    let attrs: GameActivityAttributes
    let state: GameActivityAttributes.ContentState

    var body: some View {
        let home = Color(hex: attrs.homeColorHex)
        LAGameBody(attrs: attrs, state: state)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(
                ZStack {
                    LinearGradient(colors: [home, home.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    LinearGradient(colors: [Color.black.opacity(0.25), Color.black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                }
            )
    }
}
#endif
