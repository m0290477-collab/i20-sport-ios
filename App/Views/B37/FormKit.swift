import SwiftUI

/// b37 (owner IMG_9170 + rule "fix every place that uses the same kind of card"): one W / D / L chip and one chip
/// strip for every form display (game Preview / H2H "Form going in", the Head to Head card's form line, team
/// comparison, the team Overview "Form & trends"). Strips are always drawn newest first (callers order them).
enum FormTone {
    static func color(_ r: String) -> Color {
        switch r.uppercased() {
        case "W": return Color(red: 0.13, green: 0.62, blue: 0.36)
        case "L": return Color(red: 0.86, green: 0.24, blue: 0.22)
        default: return Color.white.opacity(0.25)
        }
    }
}

struct FormChip: View {
    let result: String
    var size: CGFloat = 21
    /// Stretch to share a row equally (team pages' strips); fixed square otherwise.
    var fill: Bool = false
    var body: some View {
        Text(L.s(result.uppercased())).font(.rounded(size * 0.55, .heavy)).foregroundStyle(.white)
            .frame(width: fill ? nil : size, height: size)
            .frame(maxWidth: fill ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(FormTone.color(result)))
    }
}

struct FormStrip: View {
    let results: [String]
    var size: CGFloat = 21
    var spacing: CGFloat = 3.5
    var fill: Bool = false
    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Array(results.enumerated()), id: \.offset) { _, r in FormChip(result: r, size: size, fill: fill) }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(results.map { L.s($0.uppercased()) }.joined(separator: " "))
    }
}

/// One recent game of a side, newest first, from any source: result, opponent, home / away, the side's OWN score
/// first ("3–1" for an away win) and the short date.
struct FormLine: Identifiable, Hashable {
    let id: Int
    let result: String
    let opp: String
    let home: Bool
    let score: String
    let date: String
}

enum FormLines {
    private static func day(_ d: Date?) -> String {
        d.map { $0.formatted(.dateTime.month(.abbreviated).day().locale(L.language.locale)) } ?? ""
    }
    private static func newestFirst<T>(_ xs: [T], _ date: (T) -> Date?) -> [T] {
        xs.allSatisfy({ date($0) != nil }) ? xs.sorted { (date($0) ?? .distantPast) > (date($1) ?? .distantPast) } : xs.reversed()
    }

    /// Match-centre entries (football): the source sends them oldest first.
    static func make(_ entries: [MCFormEntry]) -> [FormLine] {
        newestFirst(entries, \.date).prefix(5).enumerated().map { i, e in
            var score = e.score.replacingOccurrences(of: " - ", with: "–")
            if let p = ToneScore.split(e.score) {
                score = e.home ? p.0 + "–" + p.1 : p.1 + "–" + p.0
            }
            return FormLine(id: i, result: e.result.uppercased(), opp: TeamNames.display(e.opp), home: e.home, score: score, date: day(e.date))
        }
    }

    /// Summary `lastFiveGames` (every sport): the source sends them oldest first; scores already split own / opp.
    static func make(espn rows: [FormResult]) -> [FormLine] {
        newestFirst(rows, \.date).prefix(5).enumerated().map { i, r in
            let score = (r.own != nil && r.opp != nil) ? "\(r.own!)–\(r.opp!)" : ""
            return FormLine(id: i, result: r.result, opp: TeamNames.display(r.opponent), home: r.home, score: score, date: day(r.date))
        }
    }

    /// A club's last five from the team centre, newest first (the source sends them oldest first).
    static func newest(team games: [FormGame]) -> [FormGame] { Array(newestFirst(games, \.date).prefix(5)) }

    /// A club's recent games from the team centre (team page); line `id` = index in `newest(team:)`.
    static func make(team games: [FormGame]) -> [FormLine] {
        newest(team: games).enumerated().map { i, g in
            FormLine(id: i, result: g.result.uppercased(), opp: TeamNames.display(g.opponent), home: g.home, score: "\(g.gf)–\(g.ga)", date: day(g.date))
        }
    }

    static func points(_ ls: [FormLine]) -> Int { ls.reduce(0) { $0 + ($1.result == "W" ? 3 : $1.result == "D" ? 1 : 0) } }
    /// "2W 1D 2L" in the app language's letters; the draw count only where draws happen (`draws`) or occurred.
    static func tally(_ ls: [FormLine], draws: Bool = true) -> String {
        let w = ls.filter { $0.result == "W" }.count, d = ls.filter { $0.result == "D" }.count, l = ls.filter { $0.result == "L" }.count
        var parts = ["\(w)\(L.s("W"))"]
        if draws || d > 0 { parts.append("\(d)\(L.s("D"))") }
        parts.append("\(l)\(L.s("L"))")
        return parts.joined(separator: "  ")
    }
    /// Home / away letter + date: "H · Oct 18".
    static func venue(_ l: FormLine) -> String {
        let ha = l.home ? L.s("H") : L.s("A")
        return l.date.isEmpty ? ha : ha + " · " + l.date
    }
    /// A score kept left-to-right inside any paragraph ("3–1" never flips to "1–3" in Arabic).
    static func ltr(_ s: String) -> String { "\u{2066}" + s + "\u{2069}" }
}

extension FormTone {
    /// b38 (owner style B / C): brighter result colours for dots, scores and tile bars on the dark card.
    static func accent(_ r: String) -> Color {
        switch r.uppercased() {
        case "W": return Color(red: 34 / 255, green: 197 / 255, blue: 94 / 255)
        case "L": return Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)
        default: return Color(red: 107 / 255, green: 114 / 255, blue: 128 / 255)
        }
    }
}

/// b38 style C (owner pick): the two-team form view for the game page, every sport. Title + "Last 5 · newest at
/// top", both crests with name, points (football) and the W / D / L tally, a points bar in the team colours (the H2H
/// bar's clash rule), then five rows side by side: left side (dot, opponent, H/A · date, own score in result colour)
/// | divider | right side mirrored. Follows the reading direction: in Arabic the home side sits on the right.
struct FormGoingInCard: View {
    let game: Game
    let home: [FormLine]
    let away: [FormLine]
    private var showPoints: Bool { game.sport == .soccer || (home + away).contains { $0.result == "D" } }

    var body: some View {
        let cols = PreviousMeetingsCard.teamColors(game)
        VStack(spacing: 0) {
            VStack(spacing: 3) {
                Text(L.s("Form going in")).font(.rounded(19, .heavy)).lineLimit(1)
                Text(L.s("Last 5 · newest at top")).font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 14)
            HStack(alignment: .center, spacing: 8) {
                teamHead(game.home, home, trailing: false)
                Spacer(minLength: 4)
                teamHead(game.away, away, trailing: true)
            }
            .padding(.bottom, 12)
            bar(cols.0, cols.1).padding(.bottom, 12)
            ForEach(0..<max(home.count, away.count), id: \.self) { i in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                HStack(spacing: 0) {
                    cell(i < home.count ? home[i] : nil, trailing: false)
                    Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 28).padding(.horizontal, 6)
                    cell(i < away.count ? away[i] : nil, trailing: true)
                }
                .frame(height: 46)
            }
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private func headLine(_ ls: [FormLine]) -> String {
        showPoints ? L.f("%d pts", FormLines.points(ls)) + " · " + FormLines.tally(ls) : FormLines.tally(ls, draws: false)
    }

    @ViewBuilder private func teamHead(_ c: Competitor?, _ ls: [FormLine], trailing: Bool) -> some View {
        let row = HStack(spacing: 8) {
            if !trailing { TeamLogo(url: c?.logoURL, size: 30, fallbackText: c?.abbreviation ?? "", sport: game.sport) }
            VStack(alignment: trailing ? .trailing : .leading, spacing: 1) {
                Text(c?.displayShort ?? "").font(.rounded(15, .heavy)).lineLimit(1).truncationMode(.tail)
                Text(headLine(ls)).font(.rounded(10.5, .medium)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            if trailing { TeamLogo(url: c?.logoURL, size: 30, fallbackText: c?.abbreviation ?? "", sport: game.sport) }
        }
        if let c {
            NavigationLink(value: TeamRef(leagueKey: game.leagueKey, teamId: c.id)) { row.contentShape(Rectangle()) }
                .buttonStyle(PressableRowStyle())
        } else { row }
    }

    /// Points share (football) or wins share (other sports); even split when neither side has any.
    private func bar(_ hc: Color, _ ac: Color) -> some View {
        let hp = Double(showPoints ? FormLines.points(home) : home.filter { $0.result == "W" }.count)
        let ap = Double(showPoints ? FormLines.points(away) : away.filter { $0.result == "W" }.count)
        let share = hp + ap > 0 ? hp / (hp + ap) : 0.5
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(ac)
                Capsule().fill(hc).frame(width: max(6, g.size.width * share))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }

    /// One side's game. Non-trailing (home): dot | name + H/A · date | score next to the divider; trailing mirrored.
    @ViewBuilder private func cell(_ l: FormLine?, trailing: Bool) -> some View {
        if let l {
            let tone = FormTone.accent(l.result)
            let dot = Circle().fill(tone).frame(width: 8, height: 8)
            let text = VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
                Text(l.opp).font(.rounded(13, .bold)).lineLimit(1).truncationMode(.tail)
                Text(FormLines.venue(l)).font(.rounded(10.5, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.8)
            }
            let score = Text(FormLines.ltr(l.score)).font(.num(14, .heavy)).monospacedDigit().foregroundStyle(tone)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 42, alignment: trailing ? .leading : .trailing)
            HStack(spacing: 6) {
                if trailing {
                    score
                    Spacer(minLength: 2)
                    text
                    dot
                } else {
                    dot
                    text
                    Spacer(minLength: 2)
                    score
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }
}

/// b38 style B (owner pick): one team's form — crest + name + tally · pts, then five tiles newest → oldest, each
/// with the result colour bar on top, the big score (own first), the opponent and H/A · date. Used on the team page
/// Overview and anywhere one team's form is shown. Tiles open the game when `open` is given.
struct FormTeamTiles: View {
    let name: String
    let logo: URL?
    let lines: [FormLine]
    var showPoints = true
    var onOpen: ((FormLine) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TeamLogo(url: logo, size: 26, fallbackText: String(name.prefix(3)).uppercased())
                Text(name).font(.rounded(16, .heavy)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                Text(showPoints ? FormLines.tally(lines) + "  ·  " + L.f("%d pts", FormLines.points(lines)) : FormLines.tally(lines, draws: false))
                    .font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
            HStack(spacing: 6) {
                ForEach(lines) { l in
                    if let onOpen {
                        Button { onOpen(l) } label: { tile(l) }.buttonStyle(PressableRowStyle())
                    } else { tile(l) }
                }
                // Fewer than five games: keep the tiles their normal width.
                ForEach(0..<max(0, 5 - lines.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        }
    }

    private func tile(_ l: FormLine) -> some View {
        VStack(spacing: 3) {
            Text(FormLines.ltr(l.score.isEmpty ? L.s(l.result) : l.score)).font(.num(18, .heavy)).monospacedDigit().foregroundStyle(DS.pearl)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(l.opp).font(.rounded(10.5, .bold)).foregroundStyle(Color(red: 207 / 255, green: 211 / 255, blue: 224 / 255))
                .lineLimit(1).truncationMode(.tail)
            Text(FormLines.venue(l)).font(.rounded(9.5, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 4).padding(.top, 13).padding(.bottom, 9)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(red: 31 / 255, green: 35 / 255, blue: 51 / 255)))
        .overlay(alignment: .top) { Capsule().fill(FormTone.accent(l.result)).frame(height: 5) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L.s(l.result) + " " + l.score + " " + l.opp)
    }
}
