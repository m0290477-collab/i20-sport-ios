import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen Live Activity + Dynamic Island for one game.
struct GameLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GameActivityAttributes.self) { context in
            LockScreenGame(attrs: context.attributes, state: context.state)
                .activityBackgroundTint(Color(red: 0.043, green: 0.071, blue: 0.086))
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
                // Build 24 (owner IMG_9043): score on the left, the period + clock in full on the right.
                HStack(spacing: 4) {
                    // Build 24 QA: one crest only, so a three-digit NBA score fits the narrow leading slot.
                    laLogo(sides.left, 16)
                    (laScore(sides.left.score, s.hidden) + Text("-") + laScore(sides.right.score, s.hidden))
                        .font(.system(size: 14, weight: .heavy, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .fixedSize()
                }
            } compactTrailing: {
                if s.isLive && !s.hidden {
                    LAClock(state: s, size: 13, league: a.leagueKey).foregroundStyle(LAGameBody.mint).frame(maxWidth: 64)
                } else {
                    Text(s.isFinal ? "FT" : LAClock.compact(s.status, league: a.leagueKey))
                        .font(.system(size: 13, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: 64)
                }
            } minimal: {
                Text(s.hidden ? "–" : "\(sides.left.score)-\(sides.right.score)").font(.caption2.weight(.heavy)).monospacedDigit()
            }
            .widgetURL(url(a))
            .keylineTint(laRivalry(a) != nil ? Rivalry.gold : LAGameBody.emerald)   // build 20: gold keyline for a rivalry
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
        MyTeamLiveControl()
        MyTeamWidget()
        TodayWidget()
        TableWidget()
    }
}
