import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen Live Activity + Dynamic Island for one game.
struct GameLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GameActivityAttributes.self) { context in
            LockScreenGame(attrs: context.attributes, state: context.state)
                .activityBackgroundTint(Color(red: 0.075, green: 0.094, blue: 0.11))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(url(context.attributes))
        } dynamicIsland: { context in
            let a = context.attributes, s = context.state
            let sides = laSides(a, s)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    LAGameBody(attrs: a, state: s, crest: 34, scoreSize: 34)
                        .padding(.horizontal, 4).padding(.bottom, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) { laLogo(sides.left, 18); laScore(sides.left.score, s.hidden).font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit() }
            } compactTrailing: {
                HStack(spacing: 4) { laScore(sides.right.score, s.hidden).font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit(); laLogo(sides.right, 18) }
            } minimal: {
                Text(s.hidden ? "–" : "\(sides.left.score)-\(sides.right.score)").font(.caption2.weight(.heavy)).monospacedDigit()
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

@main
struct I20WidgetsBundle: WidgetBundle {
    var body: some Widget {
        ScoresWidget()
        CountdownWidget()
        StandByScoreWidget()
        GameLiveActivity()
        ScoreControl()
        MyTeamWidget()
        TodayWidget()
        TableWidget()
    }
}
