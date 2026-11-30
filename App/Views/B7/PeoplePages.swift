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
            VStack(spacing: 12.5) {
                switch ref {
                case .referee(let r, let league): RefereePage(ref: r, league: league)
                case .venue(let v, let w, let home): VenuePage(info: v, weather: w, home: home)
                case .coach(let c, let team, let logo, let hex): CoachPage(coach: c, team: team, logo: logo, color: Color(hex: hex ?? "00D084"))
                }
            }
            .padding(.horizontal, 10.5)
            .padding(.top, 54)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .pageChrome()
    }
}

struct Fact { let title: String; let value: String; var sub: String? = nil }

/// Tappable row used on the game page for referee / venue / coach.
struct InfoLinkRow: View {
    let ref: InfoRef
    let symbol: String
    let title: String
    let value: String
    var tint: Color = Theme.secondary
    var body: some View {
        NavigationLink(value: ref) {
            HStack(spacing: 10.5) {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tint.opacity(0.18)).frame(width: 32.5, height: 32.5)
                    .overlay(I20Icon(symbol, size: 13.5, weight: .bold).foregroundStyle(tint))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(value).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                I20Icon("chevron.forward", size: 12.0, weight: .heavy).foregroundStyle(Theme.tertiary)
            }
            .frame(minHeight: 43.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }
}
