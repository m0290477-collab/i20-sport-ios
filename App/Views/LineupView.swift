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
                    VStack(alignment: .leading, spacing: 7.5) {
                        Text(L.s("Starting Lineup")).font(.rounded(17, .bold))
                        PitchView(lineup: l, color: color, leagueKey: game.leagueKey)
                    }
                    .card()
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

    private var lines: [[LineupPlayer]] {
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
        ZStack {
            RoundedRectangle(cornerRadius: 14.5).fill(LinearGradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.07, green: 0.28, blue: 0.16)], startPoint: .top, endPoint: .bottom))
            PitchMarkings().stroke(Color.white.opacity(0.22), lineWidth: 1.2)
            VStack(spacing: 0) {
                ForEach(Array(lines.reversed().enumerated()), id: \.offset) { _, line in
                    HStack(spacing: 0) {
                        ForEach(line) { p in
                            NavigationLink(value: PlayerRef(leagueKey: leagueKey, athleteId: p.id, name: p.name, tint: color, shirt: p.jersey.isEmpty ? nil : p.jersey)) { PlayerOnPitch(player: p, color: color) }
                                .buttonStyle(.plain).frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .padding(.vertical, 9)
        }
        .frame(height: 423)
        .environment(\.layoutDirection, .leftToRight) // a left-back stays on the left in Arabic too
    }
}

struct PlayerOnPitch: View {
    let player: LineupPlayer
    let color: Color
    @State private var urls: [URL] = []

    var body: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                PlayerDot(urls: urls.isEmpty ? PlayerPhotos.knownURLs(name: player.name, espn: player.headshotURL) : urls, number: player.jersey, color: color, size: 36)   // b29: known photo in the first frame
                HStack(spacing: 1) {
                    if player.yellowCard { RoundedRectangle(cornerRadius: 1).fill(.yellow).frame(width: 5.5, height: 8) }
                    if player.redCard { RoundedRectangle(cornerRadius: 1).fill(.red).frame(width: 5.5, height: 8) }
                }
                .offset(x: 3.5, y: -2)
            }
            .overlay(alignment: .bottomTrailing) {
                if player.subbedOut { I20Icon("arrow.down", size: 8, weight: .heavy).foregroundStyle(.red).padding(2).background(Circle().fill(.black.opacity(0.6))) }
            }
            .overlay(alignment: .bottomLeading) {
                if player.goals > 0 { Text(String(repeating: "⚽", count: min(player.goals, 3))).font(.system(size: 8)) }
            }
            .overlay(alignment: .topLeading) { NewBadge(name: player.name, size: 6.0).offset(x: -9, y: -3.5) }   // build 18
            Text("\(player.jersey) \(player.shortName.split(separator: " ").last.map(String.init) ?? player.shortName)")
                .font(.system(size: 9, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            if player.position.uppercased().hasPrefix("G") {
                Text("GK").font(.system(size: 7.5, weight: .bold)).foregroundStyle(.white.opacity(0.7))
            }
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

struct BenchList: View {
    let lineup: Lineup
    let color: Color
    var leagueKey: String = ""
    var body: some View {
        let subsIn = lineup.bench.filter(\.subbedIn)
        let unused = lineup.bench.filter { !$0.subbedIn }
        VStack(alignment: .leading, spacing: 7.5) {
            if !subsIn.isEmpty {
                Text(L.s("Subs")).font(.rounded(18, .heavy))
                ForEach(subsIn) { p in row(p) }
                Divider().overlay(Theme.hairline)
            }
            Text(L.s("Bench")).font(.rounded(18, .heavy))
            ForEach(unused) { p in row(p) }
        }
        .card()
    }
    private func row(_ p: LineupPlayer) -> some View {
        NavigationLink(value: PlayerRef(leagueKey: leagueKey, athleteId: p.id, name: p.name, tint: color, shirt: p.jersey.isEmpty ? nil : p.jersey)) { rowContent(p) }.buttonStyle(.plain)
    }
    private func rowContent(_ p: LineupPlayer) -> some View {
        HStack(spacing: 9) {
            PlayerFaceAsync(name: p.name, number: p.jersey, color: color, size: 25.5, espn: p.headshotURL)
            Text(p.jersey).font(.rounded(15, .bold)).frame(width: 23.5).foregroundStyle(Theme.secondary)
            Text(p.shortName).font(.rounded(15, .regular))
            NewBadge(name: p.name, size: 8)   // build 18
            if let r = p.replacedName { Text("↔ \(r)").font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary).lineLimit(1) }
            Spacer()
            if p.subbedIn, let m = p.subMinute {
                Label(m, systemImage: "arrow.up").font(.rounded(12, .semibold)).foregroundStyle(.green)
            }
        }
    }
}
