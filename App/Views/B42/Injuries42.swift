import SwiftUI

// Build 42 (owner IMG_9191 + 14:34: "Questionable" / "Injured Reserve" pills were confusing, the section untidy):
// ONE injuries look for every sport and every page (game Preview, US team page, football team page, football
// lineups tab). Each player is one tidy row — photo · name (position) · what it is — with a status pill coloured
// by severity on the trailing side and, when the source gives one, the return date in plain words under it
// ("Back ~Dec 14"). Statuses are translated in all five languages; a small legend explains the colours that appear.
// "Not Specified" and repeated body parts are dropped.

enum InjuryStatus: String, CaseIterable {
    case out, injuredReserve, outForSeason, doubtful, questionable, dayToDay, probable, suspended, injured, unknown

    /// The feed's status text ("Questionable", "Injured Reserve", "Day-To-Day", "O", "IR") → one known status.
    static func from(_ raw: String, suspension: Bool = false) -> InjuryStatus {
        if suspension { return .suspended }
        let s = raw.lowercased().trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return .unknown }
        if s.contains("susp") { return .suspended }
        if s.contains("reserve") || s == "ir" || s.hasPrefix("ir-") || s.contains("physically unable") || s == "pup" { return .injuredReserve }
        if s.contains("season") { return .outForSeason }
        if s.contains("doubt") { return .doubtful }
        if s.contains("question") || s == "q" || s == "gtd" || s.contains("game-time") || s.contains("game time") { return .questionable }
        if s.contains("day-to-day") || s.contains("day to day") || s == "dtd" { return .dayToDay }
        if s.contains("probable") || s == "p" { return .probable }
        if s == "out" || s == "o" || s.hasPrefix("out") { return .out }
        if s.contains("injur") { return .injured }
        return .unknown
    }

    /// Plain-words label in the app language.
    var label: String {
        switch self {
        case .out: L.s("Out")
        case .injuredReserve: L.s("Injured reserve")
        case .outForSeason: L.s("Out for season")
        case .doubtful: L.s("Doubtful")
        case .questionable: L.s("Questionable")
        case .dayToDay: L.s("Day-to-day")
        case .probable: L.s("Probable")
        case .suspended: L.s("Suspended")
        case .injured, .unknown: L.s("Injured")
        }
    }

    /// What the status means, for the legend.
    var meaning: String {
        switch self {
        case .out: L.s("Will miss this game")
        case .injuredReserve: L.s("Long-term list, misses several games")
        case .outForSeason: L.s("Misses the rest of the season")
        case .doubtful: L.s("Unlikely to play")
        case .questionable: L.s("May or may not play")
        case .dayToDay: L.s("Checked day by day")
        case .probable: L.s("Likely to play")
        case .suspended: L.s("Banned for this game")
        case .injured, .unknown: L.s("Injured")
        }
    }

    /// Severity colour: Out / IR red, Doubtful orange, Questionable amber, Day-to-day yellow, Probable green.
    var color: Color {
        switch self {
        case .out, .injuredReserve, .outForSeason, .suspended: Color(red: 0.94, green: 0.27, blue: 0.27)
        case .doubtful: Color(red: 0.98, green: 0.45, blue: 0.09)
        case .questionable: Color(red: 0.96, green: 0.62, blue: 0.04)
        case .dayToDay: Color(red: 0.92, green: 0.80, blue: 0.10)
        case .probable: Color(red: 0.13, green: 0.77, blue: 0.37)
        case .injured, .unknown: Color(white: 0.55)
        }
    }

    var severity: Int {
        switch self {
        case .outForSeason: 0
        case .injuredReserve: 1
        case .out, .suspended: 2
        case .injured, .unknown: 3
        case .doubtful: 4
        case .questionable: 5
        case .dayToDay: 6
        case .probable: 7
        }
    }
}

enum InjuryText {
    private static let noise: Set<String> = ["not specified", "unspecified", "other", "n/a", "na", "-", "unknown"]

    /// "Hamstring · Not Specified · Leg" → "Hamstring"; drops repeats and the body region when the injury names a part.
    static func what(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var seen = Set<String>(); var out: [String] = []
        for p in raw.components(separatedBy: " · ").flatMap({ $0.components(separatedBy: ", ") }) {
            let t = p.trimmingCharacters(in: .whitespaces)
            let k = t.lowercased()
            guard !t.isEmpty, !noise.contains(k), seen.insert(k).inserted else { continue }
            out.append(t)
        }
        // The broad region ("Leg", "Arm") adds nothing once a part is named ("Hamstring · Leg").
        let regions: Set<String> = ["leg", "arm", "upper body", "lower body", "torso", "head", "trunk"]
        if out.count > 1 { out.removeAll { regions.contains($0.lowercased()) } }
        let s = out.prefix(2).map { L.prefixed("inj.", $0) }.joined(separator: " · ")
        return s.isEmpty ? nil : s
    }

    private static let iso: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    /// "2026-12-13" → "Back ~Dec 13"; a phrase from the match centre ("Late December 2026") → "Back: late December".
    static func back(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let d = iso.date(from: String(raw.prefix(10))) {
            let year = Calendar.current.component(.year, from: d) != Calendar.current.component(.year, from: Date())
            let style = year ? d.formatted(.dateTime.month(.abbreviated).day().year().locale(L.language.locale))
                             : d.formatted(.dateTime.month(.abbreviated).day().locale(L.language.locale))
            return L.f("Back ~%@", style)
        }
        if raw.lowercased() == "unknown" { return nil }
        return L.f("Back: %@", L.returnText(raw))
    }
}

/// The status pill (shared).
struct InjuryStatusPill: View {
    let status: InjuryStatus
    var body: some View {
        Text(status.label)
            .font(.system(size: TypeScale.snap(11.5), weight: .bold))
            .foregroundStyle(status.color)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 8).frame(height: 21)
            .background(Capsule().fill(status.color.opacity(0.16)))
            .overlay(Capsule().strokeBorder(status.color.opacity(0.35), lineWidth: 0.8))
            .accessibilityLabel(status.label + ", " + status.meaning)
    }
}

/// One injured / suspended player (shared by every injuries list in the app).
struct InjuryRow42<Photo: View>: View {
    let name: String
    var position: String? = nil
    let status: InjuryStatus
    var what: String? = nil
    var back: String? = nil
    @ViewBuilder var photo: () -> Photo

    var body: some View {
        HStack(spacing: 10) {
            photo().frame(width: 34, height: 34).clipShape(Circle())
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(status.color).frame(width: 10, height: 10)
                        .overlay(Circle().stroke(DS.night, lineWidth: 1.5)).offset(x: 1.5, y: 1.5)
                }
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    Text(name).font(.system(size: TypeScale.snap(14.5), weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1)
                    if let position, !position.isEmpty {
                        Text(position).font(.system(size: TypeScale.snap(11.5), weight: .semibold)).foregroundStyle(DS.slate).lineLimit(1).fixedSize()
                    }
                }
                if let what { Text(what).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.mist).lineLimit(1) }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                InjuryStatusPill(status: status)
                if let back {
                    Text(back).font(.system(size: TypeScale.snap(11.5), weight: .semibold)).foregroundStyle(DS.pearl.opacity(0.8))
                        .monospacedDigit().lineLimit(1).fixedSize()
                }
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Small legend under an injuries list: only the statuses that appear, each with its colour and meaning.
struct InjuryLegend: View {
    let statuses: [InjuryStatus]
    var body: some View {
        let list = Array(Set(statuses)).sorted { $0.severity < $1.severity }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(list, id: \.self) { s in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle().fill(s.color).frame(width: 7, height: 7)
                        Text(s.label).font(.system(size: TypeScale.snap(11.5), weight: .bold)).foregroundStyle(DS.pearl.opacity(0.85))
                        Text(s.meaning).font(.system(size: TypeScale.snap(11.5), weight: .regular)).foregroundStyle(DS.slate)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Team heading of an injuries group: crest · name · count.
struct InjuryTeamHeader: View {
    let logo: URL?
    let abbreviation: String
    let name: String
    let count: Int
    var body: some View {
        HStack(spacing: 7.5) {
            TeamLogo(url: logo, size: 18, fallbackText: abbreviation)
            Text(name).font(.system(size: TypeScale.snap(14.5), weight: .heavy)).foregroundStyle(DS.pearl).lineLimit(1)
            Text("\(count)").font(.num(12, .bold)).foregroundStyle(DS.slate)
                .padding(.horizontal, 6).frame(height: 18).background(Capsule().fill(Color.white.opacity(0.08)))
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }
}
