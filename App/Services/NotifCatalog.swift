import SwiftUI

/// Every alert the relay can send, per sport. Only kinds the free scoreboard reports reliably are listed;
/// the relay (server/relay.js → KINDS) has the same list.
struct NotifEvent: Identifiable, Hashable {
    let key: String          // "soccer.goal"
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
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

/// The six i20 sounds (bundled .caf, also used by pushes).
struct I20Sound: Identifiable, Hashable {
    let file: String         // "i20_goal.caf", "default", "none"
    let title: String
    let subtitle: String?
    var id: String { file }
    var resource: String? { file.hasSuffix(".caf") ? String(file.dropLast(4)) : nil }
}

enum NotifCatalog {
    static let sounds: [I20Sound] = [
        I20Sound(file: "i20_goal.caf", title: L.s("i20 Goal"), subtitle: L.s("Goal horn")),
        I20Sound(file: "i20_red.caf", title: L.s("Red Card"), subtitle: L.s("Sharp whistle")),
        I20Sound(file: "i20_var.caf", title: L.s("VAR Check"), subtitle: L.s("Double beep")),
        I20Sound(file: "i20_kickoff.caf", title: L.s("Kick-off Whistle"), subtitle: L.s("Rising whistle")),
        I20Sound(file: "i20_half.caf", title: L.s("Whistle"), subtitle: L.s("Two short whistles")),
        I20Sound(file: "i20_full.caf", title: L.s("Final Whistle"), subtitle: L.s("Three whistles")),
        I20Sound(file: "i20_chime.caf", title: L.s("Chime"), subtitle: L.s("Two bright notes")),
        I20Sound(file: "i20_bell.caf", title: L.s("Stadium Bell"), subtitle: L.s("One ringing bell")),
        I20Sound(file: "i20_ping.caf", title: L.s("Ping"), subtitle: L.s("Short high ping")),
        I20Sound(file: "i20_pop.caf", title: L.s("Pop"), subtitle: L.s("Soft double pop")),
        I20Sound(file: "i20_rise.caf", title: L.s("Rise"), subtitle: L.s("Rising sweep")),
        I20Sound(file: "i20_crowd.caf", title: L.s("Crowd Roar"), subtitle: L.s("Short crowd swell")),
        I20Sound(file: "i20_drum.caf", title: L.s("Drums"), subtitle: L.s("Three stadium drums")),
        I20Sound(file: "i20_airhorn.caf", title: L.s("Air Horn"), subtitle: L.s("Fan horn blast")),
        I20Sound(file: "i20_swish.caf", title: L.s("Swish"), subtitle: L.s("Net swish")),
        I20Sound(file: "i20_alert.caf", title: L.s("Alert"), subtitle: L.s("Three quick tones")),
        I20Sound(file: "default", title: L.s("Default"), subtitle: L.s("System sound")),
        I20Sound(file: "none", title: L.s("Silent"), subtitle: L.s("Banner only, no sound")),
    ]

    static func sound(_ file: String) -> I20Sound { sounds.first { $0.file == file } ?? sounds[0] }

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
                e("soccer.fulltime", "Full-time", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "basketball", title: L.s("Basketball"), badge: "NBA", tint: red, events: [
                e("basketball.start", "Game start", "Tip-off", "play.circle.fill", red, "i20_kickoff.caf"),
                e("basketball.lead", "Lead change", "Every time the lead flips", "arrow.left.arrow.right", orange, "i20_var.caf"),
                e("basketball.close", "Close game", "Within 5 pts · last 5 min", "flame.fill", red, "i20_red.caf"),
                e("basketball.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "football", title: L.s("Football"), badge: "NFL", tint: blue, events: [
                e("football.td", "Touchdown", "Scoring play and score", "football.fill", green, "i20_goal.caf"),
                e("football.fg", "Field goal", "Kick and score", "scope", blue, "i20_var.caf"),
                e("football.turnover", "Turnover", "Interception or lost fumble", "arrow.uturn.backward.circle.fill", red, "i20_red.caf"),
                e("football.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "hockey", title: L.s("Hockey"), badge: "NHL", tint: grey, events: [
                e("hockey.goal", "Goal", "Score after the goal", "hockey.puck.fill", green, "i20_goal.caf"),
                e("hockey.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "baseball", title: L.s("Baseball"), badge: "MLB", tint: blue, events: [
                e("baseball.hr", "Home run", "Batter and score", "baseball.fill", green, "i20_goal.caf"),
                e("baseball.close", "Close late", "8th inning or later, within 1 run", "flame.fill", red, "i20_red.caf"),
                e("baseball.final", "Final", "Final score", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "tennis", title: L.s("Tennis"), badge: "🎾︎", tint: gold, events: [
                e("tennis.match", "Match won", "Winner and score", "trophy.fill", gold, "i20_full.caf"),
            ]),
            NotifSport(id: "racing", title: L.s("Formula 1"), badge: "F1", tint: red, events: [
                e("racing.start", "Session start", "Lights out", "flag.fill", red, "i20_kickoff.caf"),
                e("racing.finish", "Finish", "Winner", "flag.checkered", grey, "i20_full.caf"),
            ]),
            NotifSport(id: "mma", title: L.s("UFC"), badge: "UFC", tint: red, events: [
                e("mma.start", "Fight start", "Walkouts are done", "figure.boxing", red, "i20_kickoff.caf"),
                e("mma.result", "Result", "Winner", "trophy.fill", gold, "i20_full.caf"),
            ]),
            NotifSport(id: "boxing", title: L.s("Boxing"), badge: "🥊︎", tint: red, events: [
                e("boxing.start", "Fight start", "Opening bell", "figure.boxing", red, "i20_kickoff.caf"),
                e("boxing.result", "Result", "Winner", "trophy.fill", gold, "i20_full.caf"),
            ]),
        ]
    }

    static func event(_ key: String) -> NotifEvent? { sports.lazy.flatMap(\.events).first { $0.key == key } }

    /// The sound file an event plays (user choice, else its default).
    static func soundFile(_ key: String, prefs: UserPrefs) -> String {
        prefs.alertSounds[key] ?? event(key)?.defaultSound ?? "i20_goal.caf"
    }
}
