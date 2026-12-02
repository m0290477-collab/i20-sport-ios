import SwiftUI

/// Build 13 (owner addition 4): player of the match on finished games — the feed's own pick, else the highest
/// rating; photo, name, team crest and rating. Taps through to the player's profile.
struct PlayerOfMatchCard: View {
    let game: Game
    let mc: MatchCenterData
    var body: some View {
        if let pick = Self.pick(mc) {
            let (p, side) = pick
            let isHome = side?.id == mc.home?.id
            let team = isHome ? game.home : game.away
            let tint = Color(hex: TeamColor.usable(team?.colorHex, team?.altColorHex))
            PlayerLink(ref: PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + p.id, name: p.name, fmId: p.id)) {
                HStack(spacing: 12.5) {
                    PlayerFaceAsync(name: p.name, number: p.number, color: tint, size: 57.5, photoId: p.id)
                        .overlay(alignment: .bottomTrailing) {
                            TeamLogo(url: team?.logoURL, size: 19.5, fallbackText: team?.abbreviation ?? "")
                                .padding(3.0).background(Circle().fill(DS.night))
                                .offset(x: 3.5, y: 3.5)
                        }
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text(L.s("Player of the match")).font(.system(size: TypeScale.snap(12), weight: .bold)).foregroundStyle(Theme.gold)
                            .textCase(.uppercase)
                        Text(p.name).font(.rounded(19, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
                        Text(team?.displayName ?? side?.name ?? "").font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if let r = p.rating { RatingBadge(rating: r, star: true).scaleEffect(1.25) }
                }
                .padding(14.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CardBackground(tint: Theme.gold, radius: DS.R.card))
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
        }
    }

    static func pick(_ mc: MatchCenterData) -> (MCPlayer, MCSide?)? {
        let all: [(MCPlayer, MCSide?)] = [mc.home, mc.away].flatMap { s in ((s?.starters ?? []) + (s?.subs ?? [])).map { ($0, s) } }
        if let n = mc.potmName, let hit = all.first(where: { $0.0.name == n }) { return hit }
        return all.filter { $0.0.rating != nil }.max { ($0.0.rating ?? 0) < ($1.0.rating ?? 0) }
    }
}
