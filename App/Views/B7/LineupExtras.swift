import SwiftUI

/// Lineup header: formation, coach, starting XI average age and value, referee, venue and weather.
/// Each person/place row opens its page. Fields the data does not have are left out.
struct LineupHeaderCard: View {
    let game: Game
    let mc: MatchCenterData
    let isHome: Bool
    let color: Color

    var body: some View {
        let side = isHome ? mc.home : mc.away
        let team = isHome ? game.home : game.away
        let coach = (isHome ? mc.homeCoachInfo : mc.awayCoachInfo) ?? (isHome ? mc.homeCoach : mc.awayCoach).map { MCCoach(id: nil, name: $0, age: nil, country: nil) }
        let squad = isHome ? mc.homeSquad : mc.awaySquad
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let f = side?.formation { chip(f, symbol: "square.grid.3x3.fill") }
                if let a = squad?.avgAge { chip(L.f("Avg age %@", String(format: "%.1f", a)), symbol: "person.2.fill") }
                if let v = squad?.value, v > 0 { chip(L.f("XI value %@", Money.short(v)), symbol: "eurosign.circle.fill") }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            if let c = coach {
                InfoLinkRow(ref: .coach(c, team: team?.name ?? "", teamLogo: team?.logoURL, colorHex: team?.colorHex),
                            symbol: "person.crop.square.fill", title: L.s("Head coach"), value: c.name, tint: color)
            }
            if let r = mc.info?.referee {
                InfoLinkRow(ref: .referee(r, league: game.leagueKey), symbol: "flag.fill", title: L.s("Referee"),
                            value: r.name + (r.country.map { " · " + L.s($0) } ?? ""), tint: Theme.gold)
            }
            if let i = mc.info, let v = i.venue {
                InfoLinkRow(ref: .venue(i, mc.weather, home: game.home?.name), symbol: "building.columns.fill", title: L.s("Venue"),
                            value: v + (mc.weather.map { " · \(Int($0.temp.rounded()))°C" } ?? ""), tint: Theme.brand)
            }
        }
        .card(padding: 14, tint: color)
    }

    private func chip(_ t: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            Text(t).font(.rounded(13, .heavy)).monospacedDigit()
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

enum Money {
    /// 1_234_000_000 → "€1.23bn", 45_600_000 → "€45.6m", 800_000 → "€800k".
    static func short(_ v: Double) -> String {
        if v >= 1e9 { return "€" + String(format: "%.2fbn", v / 1e9) }
        if v >= 1e6 { return "€" + String(format: v >= 1e8 ? "%.0fm" : "%.1fm", v / 1e6) }
        if v >= 1e3 { return "€" + String(format: "%.0fk", v / 1e3) }
        return "€" + String(Int(v))
    }
}

/// Finds the ESPN athlete for a lineup player of the match centre (same team, then shirt number, then surname).
enum PlayerMatch {
    static func espn(_ p: MCPlayer, in lineups: [Lineup], teamId: String?) -> LineupPlayer? {
        let pool = lineups.filter { teamId == nil || $0.teamId == teamId }.flatMap(\.players)
        let all = pool.isEmpty ? lineups.flatMap(\.players) : pool
        let last = fold(p.name.split(separator: " ").last.map(String.init) ?? p.name)
        if let byNum = all.first(where: { !$0.jersey.isEmpty && $0.jersey == p.number && fold($0.name).contains(last) }) { return byNum }
        if let byName = all.first(where: { fold($0.name) == fold(p.name) }) { return byName }
        return all.first { fold($0.name).hasSuffix(last) && last.count > 3 }
    }
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
}
