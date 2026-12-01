import SwiftUI

/// Every alert the relay can send, per sport. Only kinds the free scoreboard reports reliably are listed;
/// the relay (server/relay.js → KINDS) has the same list.
struct NotifEvent: Identifiable, Hashable {
    let key: String          // "soccer.goal"
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    /// Fixed signature sound for this event.
    let defaultSound: String
    var id: String { key }
    var kind: String { String(key.split(separator: ".").last ?? "") }
}

struct NotifSport: Identifiable, Hashable {
    let id: String           // sport raw value
    let title: String
    let badge: String
    let tint: Color
    let events: [NotifEvent]
    var symbol: String? {
        switch id {
        case "soccer": return "soccerball"
        case "tennis": return "tennisball.fill"
        case "boxing": return "figure.boxing"
        default: return nil
        }
    }
    var isIndividual: Bool { ["tennis", "racing", "mma", "boxing"].contains(id) }
}

enum NotifCatalog {
    private static func e(_ key: String, _ t: String, _ sub: String, _ sym: String, _ tint: Color, _ snd: String) -> NotifEvent {
        NotifEvent(key: key, title: L.s(t), subtitle: L.s(sub), symbol: sym, tint: tint, defaultSound: snd)
    }

    static var sports: [NotifSport] {
        let green = Theme.brand, red = Theme.live, gold = Theme.gold
        let blue = Color(red: 0.3, green: 0.55, blue: 1.0), orange = Color(red: 1.0, green: 0.62, blue: 0.2), grey = Color.white.opacity(0.7)
        return [
            NotifSport(id: "soccer", title: L.s("Soccer"), badge: "⚽︎", tint: green, events: [
                e("soccer.goal", "Goal", "Scorer, minute, score", "soccerball", green, "i20_goal.caf"),
                e("soccer.red", "Red card", "Player and minute", "rectangle.portrait.fill", red, "i20_red.caf"),
                e("soccer.var", "VAR · offside", "Goal disallowed, offside, review", "display", orange, "i20_var.caf"),
                e("soccer.kickoff", "Kick-off", "When the match starts", "flag.fill", grey, "i20_kickoff.caf"),
                e("soccer.halftime", "Half-time", "Score at the break", "pause.circle.fill", grey, "i20_half.caf"),
                e("soccer.secondhalf", "Second half", "When the second half kicks off", "play.circle.fill", grey, "whistle.caf"),
                e("soccer.fulltime", "Full-time", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "cricket", title: L.s("Cricket"), badge: "BBL", tint: orange, events: [
                e("cricket.start", "Match start", "First ball", "play.circle.fill", orange, "i20_kickoff.caf"),
                e("cricket.wicket", "Wicket", "A batter is out", "xmark.circle.fill", red, "i20_chime.caf"),
                e("cricket.milestone", "Milestone", "Every 50 team runs", "chart.bar.fill", gold, "i20_chime.caf"),
                e("cricket.final", "Final", "Result and final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "basketball", title: L.s("Basketball"), badge: "NBA", tint: red, events: [
                e("basketball.start", "Game start", "Tip-off", "play.circle.fill", red, "i20_kickoff.caf"),
                e("basketball.lead", "Lead change", "Every time the lead flips", "arrow.left.arrow.right", orange, "i20_swish.caf"),
                e("basketball.close", "Close game", "Within 5 pts · last 5 min", "flame.fill", red, "i20_swish.caf"),
                e("basketball.final", "Final", "Final score", "flag.checkered", grey, "i20_buzzer.caf"),
            ]),
            NotifSport(id: "tennis", title: L.s("Tennis"), badge: "🎾︎", tint: gold, events: [
                e("tennis.set", "Set won", "A set is decided", "square.stack.fill", gold, "i20_pop.caf"),
                e("tennis.match", "Match won", "Winner and score", "trophy.fill", gold, "i20_pop.caf"),
            ]),
            NotifSport(id: "volleyball", title: L.s("Volleyball"), badge: "NCAA", tint: gold, events: [
                e("volleyball.start", "Match start", "First serve", "play.circle.fill", gold, "i20_kickoff.caf"),
                e("volleyball.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "baseball", title: L.s("Baseball"), badge: "MLB", tint: blue, events: [
                e("baseball.hr", "Home run", "Batter and score", "baseball.fill", green, "i20_bat.caf"),
                e("baseball.close", "Close late", "8th inning or later, within 1 run", "flame.fill", red, "i20_crowd.caf"),
                e("baseball.final", "Final", "Final score", "flag.checkered", grey, "i20_crowd.caf"),
            ]),
            NotifSport(id: "rugby", title: L.s("Rugby Union"), badge: "6N", tint: green, events: [
                e("rugby.start", "Match start", "Kick-off", "play.circle.fill", green, "i20_kickoff.caf"),
                e("rugby.try", "Try", "Scorer and score", "figure.rugby", green, "i20_chime.caf"),
                e("rugby.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "golf", title: L.s("Golf"), badge: "PGA", tint: green, events: [
                e("golf.start", "Tournament start", "First tee time", "flag.fill", green, "i20_kickoff.caf"),
                e("golf.finish", "Finish", "Winner", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "football", title: L.s("Football"), badge: "NFL", tint: blue, events: [
                e("football.td", "Touchdown", "Scoring play and score", "football.fill", green, "i20_crowd.caf"),
                e("football.fg", "Field goal", "Kick and score", "scope", blue, "i20_kick.caf"),
                e("football.turnover", "Turnover", "Interception or lost fumble", "arrow.uturn.backward.circle.fill", red, "i20_kickoff.caf"),
                e("football.final", "Final", "Final score", "flag.checkered", grey, "i20_buzzer.caf"),
            ]),
            NotifSport(id: "hockey", title: L.s("Hockey"), badge: "NHL", tint: grey, events: [
                e("hockey.goal", "Goal", "Score after the goal", "hockey.puck.fill", green, "i20_puck.caf"),
                e("hockey.final", "Final", "Final score", "flag.checkered", grey, "i20_buzzer.caf"),
            ]),
            NotifSport(id: "racing", title: L.s("Formula 1"), badge: "F1", tint: red, events: [
                e("racing.start", "Session start", "Lights out", "flag.fill", red, "i20_engine.caf"),
                e("racing.finish", "Finish", "Winner", "flag.checkered", grey, "i20_engine.caf"),
            ]),
            NotifSport(id: "mma", title: L.s("UFC"), badge: "UFC", tint: red, events: [
                e("mma.start", "Fight start", "Walkouts are done", "figure.boxing", red, "i20_bell.caf"),
                e("mma.result", "Result", "Winner", "trophy.fill", gold, "i20_bell.caf"),
            ]),
            NotifSport(id: "rugby-league", title: L.s("Rugby League"), badge: "NRL", tint: blue, events: [
                e("rugby-league.start", "Match start", "Kick-off", "play.circle.fill", blue, "i20_kickoff.caf"),
                e("rugby-league.try", "Try", "Scorer and score", "figure.rugby", green, "i20_chime.caf"),
                e("rugby-league.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "australian-football", title: L.s("Aussie Rules"), badge: "AFL", tint: orange, events: [
                e("australian-football.start", "Match start", "First bounce", "play.circle.fill", orange, "i20_kickoff.caf"),
                e("australian-football.goal", "Goal", "Six points, scorer when known", "figure.australian.football", green, "i20_chime.caf"),
                e("australian-football.behind", "Behind", "One point", "arrow.up.forward.circle.fill", grey, "i20_chime.caf"),
                e("australian-football.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "lacrosse", title: L.s("Lacrosse"), badge: "PLL", tint: blue, events: [
                e("lacrosse.start", "Game start", "Face-off", "play.circle.fill", blue, "i20_kickoff.caf"),
                e("lacrosse.goal", "Goal", "Score after the goal", "target", green, "i20_chime.caf"),
                e("lacrosse.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "boxing", title: L.s("Boxing"), badge: "🥊︎", tint: red, events: [
                e("boxing.start", "Fight start", "Opening bell", "figure.boxing", red, "i20_bell.caf"),
                e("boxing.result", "Result", "Winner", "trophy.fill", gold, "i20_bell.caf"),
            ]),
        ]
    }

    static func event(_ key: String) -> NotifEvent? { sports.lazy.flatMap(\.events).first { $0.key == key } }

    /// The event's own fixed sound (real CC0 recordings, quiet; see App/Resources/Sounds/CREDITS.md).
    /// The relay uses the same table (server/relay.js → EVENT_SOUND). There is no per-event sound choice.
    static func soundFile(_ key: String) -> String { event(key)?.defaultSound ?? "i20_chime.caf" }
}
