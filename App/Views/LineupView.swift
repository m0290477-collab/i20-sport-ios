import SwiftUI

/// Soccer lineup on a pitch, positioned by formation, with bench and substitutions.
struct LineupTab: View {
    let game: Game
    let lineups: [Lineup]
    let awayColor: Color
    let homeColor: Color
    @State private var teamId = ""

    var body: some View {
        VStack(spacing: 10.5) {
            if lineups.isEmpty {
                EmptyCard(title: L.s("No lineup yet")).card()
            } else {
                let order = [game.leftSide?.id, game.rightSide?.id].compactMap { $0 }
                let ids = lineups.map(\.teamId).sorted { (order.firstIndex(of: $0) ?? 9) < (order.firstIndex(of: $1) ?? 9) }
                let current = ids.contains(teamId) ? teamId : (ids.first ?? "")
                Segmented(items: ids, selection: Binding(get: { current }, set: { teamId = $0 })) { id in
                    let c = game.competitors.first(where: { $0.id == id })
                    return "\(c?.abbreviation ?? "") \(lineups.first(where: { $0.teamId == id })?.formation ?? "")"
                }
                if let l = lineups.first(where: { $0.teamId == current }) ?? lineups.first {
                    let color = l.teamId == game.home?.id ? homeColor : awayColor
                    // Build 38: the same edge-to-edge pitch, team row and bench as the match-centre lineup; one height
                    // for both teams so switching never jumps.
                    let team = game.competitors.first(where: { $0.id == l.teamId })
                    PitchView(lineup: l, color: color, leagueKey: game.leagueKey,
                              lines: lineups.map { PitchView.lineCount($0) }.max() ?? 5,
                              teamRow: LineupTeamRow(team: team, fallbackName: team?.name ?? "", formation: l.formation))
                    BenchList(lineup: l, color: color, leagueKey: game.leagueKey)
                }
            }
        }
    }
}

/// Lays out starters line by line: GK at the bottom, forwards at the top.
/// ESPN gives each starter a position code (G, CD-L, LB, DM, CM-R, AM, LW, CF…); we sort by depth
/// then side, and cut the lines with the formation string (4-2-3-1 → [1,4,2,3,1]).
struct PitchView: View {
    let lineup: Lineup
    let color: Color
    var leagueKey: String = ""
    /// Build 38: formation lines the pitch is sized for, and the team row on its top band.
    var lines: Int = 5
    var teamRow: LineupTeamRow? = nil

    /// Lines of a lineup (keeper + formation parts), the same cut the pitch uses.
    static func lineCount(_ l: Lineup) -> Int {
        let counts = (l.formation ?? "").split(separator: "-").compactMap { Int($0) }
        if !counts.isEmpty, counts.reduce(0, +) == l.starters.count - 1 { return counts.count + 1 }
        return Set(l.starters.map { depth($0.position) }).count
    }

    static func depth(_ p: String) -> Int {
        let s = p.uppercased()
        if s == "G" || s == "GK" { return 0 }
        if s.hasPrefix("DM") { return 2 }
        if s.hasPrefix("CD") || s.hasPrefix("CB") || s == "LB" || s == "RB" || s.hasPrefix("D") || s.hasSuffix("WB") { return 1 }
        if s.hasPrefix("CM") || s == "LM" || s == "RM" || s.hasPrefix("M") { return 3 }
        if s.hasPrefix("AM") { return 4 }
        return 5 // F, CF, LW, RW, ST, SS
    }
    /// 0 wide left (LB, LM, LW) · 1 left-centre (CD-L) · 2 centre · 3 right-centre · 4 wide right.
    static func side(_ p: String) -> Int {
        let s = p.uppercased()
        if s.hasSuffix("-L") { return 1 }
        if s.hasSuffix("-R") { return 3 }
        if s.hasPrefix("L") { return 0 }
        if s.hasPrefix("R") { return 4 }
        return 2
    }

    private var rowsByLine: [[LineupPlayer]] {
        let starters = lineup.starters.sorted {
            (Self.depth($0.position), Self.side($0.position), $0.formationPlace) < (Self.depth($1.position), Self.side($1.position), $1.formationPlace)
        }
        var counts = (lineup.formation ?? "").split(separator: "-").compactMap { Int($0) }
        if counts.reduce(0, +) != starters.count - 1 { counts = [] }
        guard !starters.isEmpty else { return [] }
        if counts.isEmpty {
            return Dictionary(grouping: starters, by: { Self.depth($0.position) }).sorted { $0.key < $1.key }.map(\.value)
        }
        var out: [[LineupPlayer]] = [[starters[0]]]
        var i = 1
        for n in counts where i < starters.count {
            out.append(Array(starters[i..<min(i + n, starters.count)]))
            i += n
        }
        return out
    }

    var body: some View {
        let ls = rowsByLine
        let widest = ls.map(\.count).max() ?? 4
        LineupPitchSurface(height: LineupKit.pitchHeight(lines: self.lines), teamRow: teamRow) {
            GeometryReader { geo in
                let nameW = LineupKit.nameWidth(total: geo.size.width, widest: widest)
                let usable = geo.size.height - 2 * LineupKit.edge
                let rows = Array(ls.reversed().enumerated())
                ForEach(rows, id: \.offset) { i, line in
                    let y = rows.count > 1 ? LineupKit.edge + usable * CGFloat(i) / CGFloat(rows.count - 1) : geo.size.height / 2
                    ForEach(Array(line.enumerated()), id: \.element.id) { j, p in
                        PlayerLink(ref: p.id.isEmpty ? nil : PlayerRef(leagueKey: leagueKey, athleteId: p.id, name: p.name, tint: color, shirt: p.jersey.isEmpty ? nil : p.jersey)) {
                            PlayerOnPitch(player: p, color: color, nameWidth: nameW)
                        }
                        .position(x: geo.size.width * (CGFloat(j) + 0.5) / CGFloat(line.count), y: y)
                    }
                }
            }
        }
    }
}

struct PlayerOnPitch: View {
    let player: LineupPlayer
    let color: Color
    var nameWidth: CGFloat = 84
    @State private var urls: [URL] = []

    var body: some View {
        VStack(spacing: 2) {
            PlayerDot(urls: urls.isEmpty ? PlayerPhotos.knownURLs(name: player.name, espn: player.headshotURL) : urls, number: player.jersey, color: color, size: LineupKit.face)   // b29: known photo in the first frame
                .overlay(alignment: .topLeading) {
                    if player.yellowCard || player.redCard {
                        RoundedRectangle(cornerRadius: 1.5).fill(player.redCard ? Color.red : Color.yellow)
                            .frame(width: 9, height: 12).overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.black.opacity(0.35), lineWidth: 0.6))
                            .offset(x: -3, y: -2)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if player.subbedOut {
                        HStack(spacing: 1) {
                            I20Icon("arrow.down", size: 6.5, weight: .heavy).foregroundStyle(DS.coral)
                            if let m = player.subMinute { Text(m).font(.system(size: 9.5, weight: .heavy)).monospacedDigit().foregroundStyle(DS.pearl) }
                        }
                        .padding(.horizontal, 3.5).frame(height: 13).background(Capsule().fill(Color.black.opacity(0.7)))
                        .offset(x: -12, y: 4)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if player.goals > 0 {
                        HStack(spacing: 1) {
                            I20Icon(EventIcon.goal.symbol, size: 8, weight: .bold).foregroundStyle(.white)
                            if player.goals > 1 { Text("\(player.goals)").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white) }
                        }
                        .padding(2.5).background(Capsule().fill(Color.black.opacity(0.7))).offset(x: 9, y: 4)
                    } else {
                        NewBadge(name: player.name, size: 6.0).offset(x: 14.5, y: 2)   // build 18
                    }
                }
            HStack(spacing: 2.5) {
                Text(player.jersey.isEmpty ? LineupKit.surname(player.name) : "\(player.jersey) \(LineupKit.surname(player.name))")
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.65).allowsTightening(true)
            }
            .frame(width: nameWidth)
        }
        .task(id: player.id) { urls = await PlayerPhotos.shared.urls(name: player.name, espn: player.headshotURL) }
    }
}

struct PitchMarkings: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let inset = r.insetBy(dx: 10, dy: 10)
        p.addRoundedRect(in: inset, cornerSize: CGSize(width: 5.5, height: 5.5))
        p.move(to: CGPoint(x: inset.minX, y: inset.midY)); p.addLine(to: CGPoint(x: inset.maxX, y: inset.midY))
        p.addEllipse(in: CGRect(x: inset.midX - 40, y: inset.midY - 40, width: 72, height: 72))
        let boxW = inset.width * 0.55, boxH = inset.height * 0.13
        p.addRect(CGRect(x: inset.midX - boxW / 2, y: inset.minY, width: boxW, height: boxH))
        p.addRect(CGRect(x: inset.midX - boxW / 2, y: inset.maxY - boxH, width: boxW, height: boxH))
        return p
    }
}

/// Build 38: the ESPN bench on the shared two-line bench card (came on first, with the minute).
struct BenchList: View {
    let lineup: Lineup
    let color: Color
    var leagueKey: String = ""
    var body: some View {
        let came = lineup.bench.filter(\.subbedIn)
        let rest = lineup.bench.filter { !$0.subbedIn }
        BenchCard(entries: (came + rest).map { p in
            let pos = p.position.uppercased()
            return BenchEntry(id: p.id, name: p.name, number: p.jersey, photoId: nil, espn: p.headshotURL, rating: nil,
                              position: (pos.isEmpty || pos == "SUB") ? nil : (pos.hasPrefix("G") ? L.s("Keeper") : p.position),
                              subIn: p.subbedIn ? p.subMinute.map { $0.hasSuffix("'") ? $0 : $0 + "'" } : nil,
                              onNow: false, team: nil,
                              ref: p.id.isEmpty ? nil : PlayerRef(leagueKey: leagueKey, athleteId: p.id, name: p.name, tint: color, shirt: p.jersey.isEmpty ? nil : p.jersey))
        }, color: color)
    }
}
