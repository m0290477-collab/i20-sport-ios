import SwiftUI

// Build 42 (owner 16:30, official NBA app layout — replaces the 16:19 spec): ONE basketball box score for every
// basketball league. Team switch on top (one team at a time); STARTERS (the five, "N. Jokić C"), then BENCH (every other
// player of the game roster, played or not); the header row repeats on each section; then TOTALS. Columns exactly:
// MIN PTS REB AST STL BLK FGM FGA FG% 3PM 3PA 3P% FTM FTA FT% OREB DREB TOV PF +/-. Sticky name column, the numbers
// scroll sideways, fixed widths, monospaced digits, thin row lines. The red dot after a name only for players the
// source flags as on the court right now.

enum BBCol: String, CaseIterable {
    case min = "MIN", pts = "PTS", reb = "REB", ast = "AST", stl = "STL", blk = "BLK", fgm = "FGM", fga = "FGA", fgp = "FG%",
         tpm = "3PM", tpa = "3PA", tpp = "3P%", ftm = "FTM", fta = "FTA", ftp = "FT%", oreb = "OREB", dreb = "DREB", tov = "TOV", pf = "PF", pm = "+/-"
    var width: CGFloat {
        switch self {
        case .min: 54
        case .fgp, .tpp, .ftp: 48
        case .oreb, .dreb: 44
        case .pm: 40
        default: 36
        }
    }
    var header: String { L.prefixed("bx.", rawValue) }
}

/// The feed's values for one player (or the totals line), read by label.
struct BBLine {
    let byLabel: [String: String]
    let played: Bool

    init(labels: [String], values: [String]) {
        var m: [String: String] = [:]
        for (i, l) in labels.enumerated() where i < values.count { m[l.uppercased()] = values[i] }
        byLabel = m
        played = !values.isEmpty
    }

    private func pair(_ key: String) -> (Int, Int) {
        let parts = (byLabel[key] ?? "").split(separator: "-").map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
        return (parts.first ?? 0, parts.count > 1 ? parts[1] : 0)
    }
    private func pct(_ m: Int, _ a: Int) -> String { a == 0 ? "0.0" : String(format: "%.1f", Double(m) / Double(a) * 100) }
    private func num(_ key: String) -> String {
        let v = (byLabel[key] ?? "").trimmingCharacters(in: .whitespaces)
        return v.isEmpty || v == "--" || v == "-" ? "0" : v
    }

    /// Minutes: "07:25" when the source gives seconds, else the whole minutes the source gives ("07");
    /// a player who hasn't played shows "00:00". Seconds are never invented.
    private var minutes: String {
        let raw = (byLabel["MIN"] ?? "").trimmingCharacters(in: .whitespaces)
        if !played || raw.isEmpty || raw == "0" || raw == "--" { return "00:00" }
        if raw.contains(":") {
            let p = raw.split(separator: ":"); let m = Int(p[0]) ?? 0
            return String(format: "%02d:", m) + (p.count > 1 ? String(p[1]).padding(toLength: 2, withPad: "0", startingAt: 0) : "00")
        }
        if let m = Int(raw) { return String(format: "%02d", m) }
        return raw
    }

    func value(_ c: BBCol, totals: Bool = false) -> String {
        switch c {
        case .min: return totals ? "" : minutes
        case .pts: return num("PTS")
        case .reb: return num("REB")
        case .ast: return num("AST")
        case .stl: return num("STL")
        case .blk: return num("BLK")
        case .fgm: return "\(pair("FG").0)"
        case .fga: return "\(pair("FG").1)"
        case .fgp: let p = pair("FG"); return pct(p.0, p.1)
        case .tpm: return "\(pair("3PT").0)"
        case .tpa: return "\(pair("3PT").1)"
        case .tpp: let p = pair("3PT"); return pct(p.0, p.1)
        case .ftm: return "\(pair("FT").0)"
        case .fta: return "\(pair("FT").1)"
        case .ftp: let p = pair("FT"); return pct(p.0, p.1)
        case .oreb: return num("OREB")
        case .dreb: return num("DREB")
        case .tov: return byLabel["TO"].map { _ in num("TO") } ?? num("TOV")
        case .pf: return num("PF")
        case .pm: return totals ? "-" : num("+/-")
        }
    }
}

struct BasketballBoxScore: View {
    let game: Game
    let tables: [BoxScoreTable]
    @State private var teamId: String = ""

    private let rowH: CGFloat = 36
    private let headH: CGFloat = 30
    private let nameW: CGFloat = 132

    var body: some View {
        let mine = tables.filter { $0.teamId == teamId }
        let starters = mine.first { $0.title == "Starters" }
        let bench = mine.first { $0.title == "Bench" }
        let totals = mine.first { $0.title == "Totals" }?.totals ?? mine.compactMap(\.totals).first
        let labels = starters?.labels ?? bench?.labels ?? []
        VStack(spacing: 10) {
            Segmented(items: [game.leftSide, game.rightSide].compactMap { $0?.id }, selection: $teamId) { id in
                game.competitors.first { $0.id == id }?.displayShort ?? ""
            }
            if starters == nil && bench == nil {
                EmptyCard(title: L.s("No stats yet")).card()
            } else {
                grid(starters: starters?.rows ?? [], bench: bench?.rows ?? [], labels: labels, totals: totals)
                    .card(padding: 0)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .onAppear { if teamId.isEmpty { teamId = GamePageMemory.entries[game.id]?.boxTeam ?? game.leftSide?.id ?? "" } }
        .onChange(of: teamId) { _, v in if !v.isEmpty { GamePageMemory.entries[game.id, default: .init()].boxTeam = v } }
    }

    private var team: Competitor? { game.competitors.first { $0.id == teamId } }
    private var color: Color { Color(hex: TeamColor.usable(team?.colorHex, team?.altColorHex)) }

    private func grid(starters: [BoxScoreRow], bench: [BoxScoreRow], labels: [String], totals: [String]?) -> some View {
        HStack(alignment: .top, spacing: 0) {
            // Sticky name column.
            VStack(alignment: .leading, spacing: 0) {
                sectionTitle(L.s("Starters"))
                ForEach(starters) { r in nameCell(r, starter: true) }
                sectionTitle(L.s("Bench"))
                ForEach(bench) { r in nameCell(r, starter: false) }
                if totals != nil {
                    Text(L.s("Totals").uppercased()).font(.rounded(12.5, .heavy)).foregroundStyle(Theme.secondary)
                        .frame(width: nameW, height: rowH, alignment: .leading).padding(.leading, 12)
                        .background(Color.white.opacity(0.04))
                }
            }
            .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1) }
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    headerRow
                    ForEach(starters) { r in numbers(BBLine(labels: labels, values: r.values), dnp: nil) }
                    headerRow
                    ForEach(bench) { r in numbers(BBLine(labels: labels, values: r.values), dnp: r.dnpReason) }
                    if let t = totals { numbers(BBLine(labels: labels, values: t), dnp: nil, totals: true).background(Color.white.opacity(0.04)) }
                }
                .padding(.trailing, 10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased()).font(.rounded(12.5, .heavy)).foregroundStyle(Theme.secondary)
            .frame(width: nameW, height: headH, alignment: .leading).padding(.leading, 12)
            .background(Color.white.opacity(0.06))
    }

    private var headerRow: some View {
        HStack(spacing: 0) {
            ForEach(BBCol.allCases, id: \.self) { c in
                Text(c.header).font(.rounded(11.5, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: c.width, height: headH, alignment: .trailing)
            }
        }
        .background(Color.white.opacity(0.06))
    }

    private func nameCell(_ r: BoxScoreRow, starter: Bool) -> some View {
        let label = HStack(spacing: 5) {
            Text(r.name).font(.rounded(14, .medium)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
            if starter, let pos = r.position, !pos.isEmpty {
                Text(pos).font(.rounded(11.5, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize()
            }
            if r.onCourt == true { OnCourtDot(size: 6.5) }
            if r.ejected == true { LiveTag(text: "EJ", tint: Theme.live).accessibilityLabel(L.s("Ejected")) }
            Spacer(minLength: 0)
        }
        .frame(width: nameW, height: rowH, alignment: .leading).padding(.leading, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
        .contentShape(Rectangle())
        return NavigationLink(value: PlayerRef(leagueKey: game.leagueKey, athleteId: r.id, name: r.name, tint: color,
                                               team: team?.displayName, teamLogo: team?.logoURL, shirt: r.jersey, position: r.position)) { label }
            .buttonStyle(.plain)
    }

    @ViewBuilder private func numbers(_ line: BBLine, dnp: String?, totals: Bool = false) -> some View {
        HStack(spacing: 0) {
            if let dnp, !line.played {
                // After the final: the player's reason across the row ("DNP · Coach's decision").
                Text("DNP · " + dnp.capitalized).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                    .frame(width: BBCol.allCases.prefix(6).reduce(0) { $0 + $1.width }, height: rowH, alignment: .leading).padding(.leading, 12)
                Spacer(minLength: 0)
            } else {
                ForEach(BBCol.allCases, id: \.self) { c in
                    Text(line.value(c, totals: totals))
                        .font(.num(14, c == .pts || totals ? .bold : .regular)).monospacedDigit().foregroundStyle(DS.pearl)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: c.width, height: rowH, alignment: .trailing)
                }
            }
        }
        .frame(width: BBCol.allCases.reduce(0) { $0 + $1.width }, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
    }
}
