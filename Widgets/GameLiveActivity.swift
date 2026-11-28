import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen Live Activity + Dynamic Island for one game.
struct GameLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GameActivityAttributes.self) { context in
            LockScreenGame(attrs: context.attributes, state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(url(context.attributes))
        } dynamicIsland: { context in
            let a = context.attributes, s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        laLogo(a.awayLogoFile, 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(a.awayAbbr).font(.caption.weight(.semibold))
                            laScore(s.awayScore, s.hidden).font(.system(size: 28, weight: .heavy)).fontWidth(.condensed)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 6) {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(a.homeAbbr).font(.caption.weight(.semibold))
                            laScore(s.homeScore, s.hidden).font(.system(size: 28, weight: .heavy)).fontWidth(.condensed)
                        }
                        laLogo(a.homeLogoFile, 28)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(a.leagueName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        Text(s.status).font(.caption.weight(.bold)).foregroundStyle(s.isLive ? .red : .white)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let p = s.lastPlay, !s.hidden {
                        HStack(spacing: 6) {
                            Capsule().fill(Color(hex: s.lastPlayTeamIsHome == true ? a.homeColorHex : a.awayColorHex)).frame(width: 3, height: 26)
                            Text(p).font(.caption2).lineLimit(2)
                        }
                    }
                }
            } compactLeading: {
                HStack(spacing: 3) { laLogo(a.awayLogoFile, 18); laScore(s.awayScore, s.hidden).font(.caption.weight(.heavy)).monospacedDigit() }
            } compactTrailing: {
                HStack(spacing: 3) { laScore(s.homeScore, s.hidden).font(.caption.weight(.heavy)).monospacedDigit(); laLogo(a.homeLogoFile, 18) }
            } minimal: {
                Text(s.hidden ? "–" : "\(s.awayScore)-\(s.homeScore)").font(.caption2.weight(.heavy)).monospacedDigit()
            }
            .widgetURL(url(a))
            .keylineTint(Color(hex: a.homeColorHex))
        }
    }

    private func url(_ a: GameActivityAttributes) -> URL? {
        var c = URLComponents(); c.scheme = "i20sport"; c.host = "game"
        c.queryItems = [URLQueryItem(name: "league", value: a.leagueKey), URLQueryItem(name: "event", value: a.eventId)]
        return c.url
    }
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

struct LockScreenGame: View {
    let attrs: GameActivityAttributes
    let state: GameActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Image("BrandMark").resizable().frame(width: 12, height: 12).clipShape(RoundedRectangle(cornerRadius: 3))
                Text(attrs.leagueName).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack {
                team(attrs.awayAbbr, attrs.awayLogoFile)
                Spacer()
                laScore(state.awayScore, state.hidden).font(.system(size: 40, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                VStack(spacing: 2) {
                    if state.isLive { Circle().fill(.red).frame(width: 6, height: 6) }
                    Text(state.status).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: 84)
                laScore(state.homeScore, state.hidden).font(.system(size: 40, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                Spacer()
                team(attrs.homeAbbr, attrs.homeLogoFile)
            }
            if let p = state.lastPlay, !state.hidden {
                HStack(spacing: 6) {
                    Capsule().fill(Color(hex: state.lastPlayTeamIsHome == true ? attrs.homeColorHex : attrs.awayColorHex)).frame(width: 3)
                    Text(p).font(.caption).lineLimit(2)
                    Spacer(minLength: 0)
                }
                .frame(height: 30)
            }
        }
        .padding(14)
        .background(
            LinearGradient(colors: [Color(hex: attrs.awayColorHex).opacity(0.55), Color(hex: attrs.homeColorHex).opacity(0.55)],
                           startPoint: .leading, endPoint: .trailing)
        )
        .environment(\.layoutDirection, .leftToRight)
    }

    private func team(_ abbr: String, _ file: String?) -> some View {
        VStack(spacing: 3) { laLogo(file, 34); Text(abbr).font(.caption.weight(.bold)) }
    }
}

@main
struct I20WidgetsBundle: WidgetBundle {
    var body: some Widget {
        ScoresWidget()
        CountdownWidget()
        StandByScoreWidget()
        GameLiveActivity()
        ScoreControl()
    }
}
