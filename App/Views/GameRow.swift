import SwiftUI

/// The core three-column game row: team · score | status | score · team.
struct GameRow: View {
    @Environment(DataStore.self) private var store
    let game: Game
    var showLeagueLabel: Bool = false

    var body: some View {
        if game.sport.isTeamSport, game.competitors.count == 2 {
            teamRow
        } else {
            eventRow
        }
    }

    private var hidden: Bool { store.scoreHidden(game) }

    private var teamRow: some View {
        VStack(spacing: 4) {
            if showLeagueLabel || GameText.note(game) != nil {
                Text([showLeagueLabel ? LeagueCatalog.league(game.leagueKey)?.name(L.language) : nil, GameText.note(game)]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            HStack(spacing: 0) {
                team(game.away)
                scoreOrRecord(game.away).frame(maxWidth: .infinity)
                center.frame(width: 98)
                scoreOrRecord(game.home).frame(maxWidth: .infinity)
                team(game.home)
            }
            .environment(\.layoutDirection, .leftToRight)   // away · score | status | score · home, same in Arabic
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .animation(Theme.spring, value: game.state)
    }

    @ViewBuilder
    private func team(_ c: Competitor?) -> some View {
        if let c {
            let followed = store.prefs.isFollowing(teamId: c.id, leagueKey: game.leagueKey)
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    TeamLogo(url: c.logoURL, size: 44, fallbackText: c.abbreviation)
                        .background(followed ? Circle().fill(Color(hex: TeamColor.usable(c.colorHex, c.altColorHex)).opacity(0.55)).blur(radius: 14) : nil)
                    if followed {
                        Image(systemName: "star.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.gold).offset(x: 8, y: -3)
                    }
                }
                Text((c.seed.map { $0 + " " } ?? "") + c.shortName)
                    .font(.rounded(15, .semibold)).lineLimit(1).minimumScaleFactor(0.65)
                    .foregroundStyle(.white.opacity(0.88))
            }
            .frame(width: 78)
        } else {
            Color.clear.frame(width: 78, height: 1)
        }
    }

    @ViewBuilder
    private func scoreOrRecord(_ c: Competitor?) -> some View {
        if let c {
            if game.state == .pre || game.state == .postponed {
                Text(c.record ?? "")
                    .font(.rounded(17, .semibold)).foregroundStyle(Theme.secondary).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else {
                SpoilerScore(text: c.score ?? "0", hidden: hidden, size: 46, dim: GameText.isLoser(c, in: game)) {
                    store.revealed.insert(game.id)
                }
            }
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private var center: some View {
        VStack(spacing: 3) {
            if game.isLive {
                LivePill(text: GameText.status(game), size: 18)
            } else {
                Text(GameText.status(game))
                    .font(.rounded(game.state == .pre ? 19 : 16, game.state == .pre ? .heavy : .bold))
                    .foregroundStyle(game.state == .pre ? .white : Theme.secondary)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            if game.isLive, game.sport == .baseball, let s = game.situation { BasesView(s: s) }
            if let sub = GameText.subStatus(game, showOdds: store.prefs.showOdds, format: store.prefs.oddsFormat) {
                Text(sub).font(.rounded(14, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
    }

    /// UFC fights, F1 sessions, tennis matches, golf events.
    private var eventRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(game.note ?? game.eventName ?? game.name).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                Spacer()
                HStack(spacing: 4) {
                    if game.isLive { Circle().fill(Theme.live).frame(width: 6, height: 6) }
                    Text(game.state == .pre ? GameText.dayTime(game.date) : GameText.status(game))
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.secondary)
                }
            }
            let shown = game.competitors.count <= 2 ? game.competitors : Array(game.competitors.prefix(3))
            ForEach(Array(shown.enumerated()), id: \.offset) { idx, c in
                HStack(spacing: 8) {
                    if game.competitors.count > 2 { Text("\(idx + 1)").font(.caption.weight(.bold)).foregroundStyle(Theme.tertiary).frame(width: 16) }
                    TeamLogo(url: c.headshotURL ?? c.logoURL, size: 26, fallbackText: c.abbreviation)
                    Text(c.shortName).font(.rounded(16, c.isWinner == true ? .bold : .medium)).lineLimit(1)
                    if let r = c.record { Text(r).font(.caption).foregroundStyle(Theme.tertiary) }
                    Spacer()
                    if !hidden, game.state != .pre {
                        Text(c.linescores.isEmpty ? (c.score ?? "") : c.linescores.joined(separator: " "))
                            .font(.rounded(16, .bold)).monospacedDigit()
                    } else if hidden, game.state != .pre {
                        Image(systemName: "eye.slash").font(.caption).foregroundStyle(Theme.tertiary)
                    }
                    if c.isWinner == true, !hidden { Image(systemName: "arrowtriangle.left.fill").font(.system(size: 8)) }
                }
            }
            if game.competitors.count > 3 {
                Text("+\(game.competitors.count - 3)").font(.caption2).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { if hidden { store.revealed.insert(game.id) } }
    }
}
