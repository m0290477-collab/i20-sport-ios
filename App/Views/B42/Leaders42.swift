import SwiftUI

// Build 42 (owner IMG_9192: "Game leaders" sheet jumbled — "250/368, 3,029 YDS, 21 TD, 5 INT" wrapping): ONE leaders
// look for every sport (NFL / NBA / NHL / MLB …), on a PUSHED page (standing rule: no sheets). Category rows compare
// both teams side by side in header order — left leader | category | right leader — each with one big headline number
// and small labelled chips under it that never wrap. Abbreviations are translated in all five languages.

/// The pushed "Game leaders" page.
struct GameLeadersRoute: Hashable {
    let game: Game
    let leaders: [String: [KeyLeader]]
}

/// One leader's line split into a headline and chips: "264/395, 2,763 YDS, 19 TD, 11 INT" →
/// headline "2,763" + unit "yds", chips ["19 TD", "11 INT", "264/395 comp"].
struct LeaderLine: Hashable {
    let headline: String
    let unit: String?
    let chips: [String]

    private static let units: [String: String] = [
        "YDS": "yds", "YD": "yds", "TD": "TD", "INT": "INT", "CAR": "car", "REC": "rec", "PTS": "pts", "REB": "reb",
        "AST": "ast", "STL": "stl", "BLK": "blk", "G": "G", "A": "A", "SV": "SV", "HR": "HR", "RBI": "RBI", "AVG": "AVG",
        "ERA": "ERA", "K": "K", "SO": "K", "H": "H", "R": "R", "W": "W", "L": "L", "SACK": "sacks", "SACKS": "sacks",
        "TKL": "tkl", "FG": "FG", "3PT": "3PT", "FT": "FT", "MIN": "min", "+/-": "+/-", "SV%": "SV%", "GAA": "GAA",
    ]

    static func label(_ unit: String) -> String { L.prefixed("unit.", units[unit.uppercased()] ?? unit) }

    static func parse(_ raw: String, title: String) -> LeaderLine {
        let tokens = raw.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return LeaderLine(headline: "–", unit: nil, chips: []) }
        func split(_ t: String) -> (String, String?) {
            let parts = t.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[0].contains(where: \.isNumber) { return (parts[0], parts[1]) }
            return (t, nil)
        }
        // The headline is the yards figure when there is one (passing / rushing / receiving), else the first token.
        let hi = tokens.firstIndex { $0.uppercased().hasSuffix(" YDS") } ?? 0
        let (h, u) = split(tokens[hi])
        var chips: [String] = []
        for (i, t) in tokens.enumerated() where i != hi {
            let (n, unit) = split(t)
            if let unit { chips.append(n + " " + label(unit)) }
            else if t.contains("/") { chips.append(t + " " + L.prefixed("unit.", "comp")) }   // "250/368" completions / attempts
            else { chips.append(t) }
        }
        return LeaderLine(headline: h, unit: u.map(label), chips: chips)
    }
}

struct GameLeadersPage: View {
    let route: GameLeadersRoute
    private var game: Game { route.game }

    /// Categories in the order the left team lists them, then any the right team adds.
    private var categories: [String] {
        var seen = Set<String>(); var out: [String] = []
        for c in [game.leftSide, game.rightSide].compactMap({ $0 }) {
            for l in route.leaders[c.id] ?? [] where seen.insert(l.title).inserted { out.append(l.title) }
        }
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(L.s("Game leaders")).font(.rounded(24, .heavy)).foregroundStyle(DS.pearl).padding(.horizontal, 4)
                teamsHeader
                VStack(spacing: 0) {
                    ForEach(Array(categories.enumerated()), id: \.element) { i, cat in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        LeaderCategoryRow(game: game, title: cat,
                                          left: game.leftSide.flatMap { route.leaders[$0.id] }?.first { $0.title == cat },
                                          right: game.rightSide.flatMap { route.leaders[$0.id] }?.first { $0.title == cat })
                    }
                }
                .card()
            }
            .padding(.horizontal, 10.5)
            .padding(.top, 54)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .pageChrome(title: L.s("Game leaders"))
    }

    private var teamsHeader: some View {
        HStack {
            team(game.leftSide, leading: true)
            Spacer(minLength: 8)
            team(game.rightSide, leading: false)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 6)
    }

    private func team(_ c: Competitor?, leading: Bool) -> some View {
        HStack(spacing: 7) {
            if !leading { Text(c?.displayShort ?? "").font(.rounded(15, .heavy)).lineLimit(1) }
            TeamLogo(url: c?.logoURL, size: 26, fallbackText: c?.abbreviation ?? "")
            if leading { Text(c?.displayShort ?? "").font(.rounded(15, .heavy)).lineLimit(1) }
        }
    }
}

/// left leader | category | right leader, one row.
private struct LeaderCategoryRow: View {
    let game: Game
    let title: String
    let left: KeyLeader?
    let right: KeyLeader?
    var body: some View {
        VStack(spacing: 8) {
            Text(L.s(title)).font(.system(size: TypeScale.snap(12), weight: .heavy)).foregroundStyle(DS.slate)
                .textCase(.uppercase).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
            HStack(alignment: .top, spacing: 10) {
                LeaderCell(game: game, leader: left, title: title, leading: true)
                Rectangle().fill(Theme.hairline).frame(width: 1).frame(maxHeight: .infinity)
                LeaderCell(game: game, leader: right, title: title, leading: false)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 11)
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct LeaderCell: View {
    let game: Game
    let leader: KeyLeader?
    let title: String
    let leading: Bool
    var body: some View {
        Group {
            if let l = leader {
                let line = LeaderLine.parse(l.value, title: title)
                let ref = l.athleteId.map { PlayerRef(leagueKey: game.leagueKey, athleteId: $0, name: l.name, photo: l.headshot) }
                PlayerLink(ref: ref) {
                    VStack(alignment: leading ? .leading : .trailing, spacing: 4) {
                        HStack(spacing: 7) {
                            if !leading { name(l) }
                            CachedImage(urls: l.headshot.map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 32)) {
                                Text(String(l.name.prefix(1))).font(.rounded(13, .heavy)).foregroundStyle(DS.pearl.opacity(0.6))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white.opacity(0.08))
                            }
                            .frame(width: 32, height: 32).clipShape(Circle())
                            if leading { name(l) }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(line.headline).font(.num(22, .heavy)).monospacedDigit().foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.7)
                            if let u = line.unit { Text(u).font(.system(size: TypeScale.snap(12), weight: .bold)).foregroundStyle(DS.mist).lineLimit(1) }
                        }
                        if !line.chips.isEmpty {
                            // Never wraps: as many chips as fit on one line (ViewThatFits tries 3, 2, 1).
                            ViewThatFits(in: .horizontal) {
                                chips(Array(line.chips.prefix(3)))
                                chips(Array(line.chips.prefix(2)))
                                chips(Array(line.chips.prefix(1)))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
                    .contentShape(Rectangle())
                }
            } else {
                Text("–").font(.num(18, .bold)).foregroundStyle(DS.slate)
                    .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
            }
        }
    }

    private func name(_ l: KeyLeader) -> some View {
        Text(l.name).font(.system(size: TypeScale.snap(13), weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
    }

    private func chips(_ cs: [String]) -> some View {
        HStack(spacing: 4) {
            ForEach(cs, id: \.self) { c in
                Text(c).font(.system(size: TypeScale.snap(11), weight: .semibold)).monospacedDigit().foregroundStyle(DS.mist)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 6).frame(height: 19)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
        }
        .fixedSize()
    }
}
