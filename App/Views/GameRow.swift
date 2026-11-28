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
        VStack(spacing: 6) {
            if showLeagueLabel || game.note != nil {
                Text([showLeagueLabel ? LeagueCatalog.league(game.leagueKey)?.name(L.language) : nil, game.note]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption2.weight(.semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            HStack(spacing: 8) {
                side(game.away, leading: true)
                center.frame(width: 92)
                side(game.home, leading: false)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func side(_ c: Competitor?, leading: Bool) -> some View {
        if let c {
            let followed = store.prefs.isFollowing(teamId: c.id, leagueKey: game.leagueKey)
            HStack(spacing: 10) {
                if !leading {
                    scoreOrRecord(c)
                    Spacer(minLength: 0)
                }
                VStack(spacing: 3) {
                    ZStack(alignment: .topTrailing) {
                        TeamLogo(url: c.logoURL, size: 34, fallbackText: c.abbreviation)
                            .background(followed ? Circle().fill(Color(hex: TeamColor.usable(c.colorHex, c.altColorHex)).opacity(0.45)).blur(radius: 10) : nil)
                        if followed { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.gold).offset(x: 4, y: -2) }
                    }
                    Text((c.seed.map { $0 + " " } ?? "") + c.shortName)
                        .font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(Theme.secondary)
                }
                .frame(width: 64)
                if leading {
                    Spacer(minLength: 0)
                    scoreOrRecord(c)
                }
            }
        } else { Spacer() }
    }

    @ViewBuilder
    private func scoreOrRecord(_ c: Competitor) -> some View {
        if game.state == .pre || game.state == .postponed {
            Text(c.record ?? "").font(.footnote.weight(.medium)).foregroundStyle(Theme.secondary).monospacedDigit()
        } else {
            SpoilerScore(text: c.score ?? "0", hidden: hidden, size: 32, dim: GameText.isLoser(c, in: game)) {
                store.revealed.insert(game.id)
            }
        }
    }

    private var center: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                if game.isLive { Circle().fill(Theme.live).frame(width: 6, height: 6) }
                Text(GameText.status(game))
                    .font(.system(size: 15, weight: game.state == .pre ? .bold : .semibold))
                    .foregroundStyle(game.isLive ? .white : (game.state == .pre ? .white : Theme.secondary))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            if game.isLive, game.sport == .baseball, let s = game.situation { BasesView(s: s) }
            if let sub = GameText.subStatus(game, showOdds: store.prefs.showOdds, format: store.prefs.oddsFormat) {
                Text(sub).font(.caption2).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    /// UFC fights, F1 sessions, tennis matches, golf events.
    private var eventRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(game.note ?? game.eventName ?? game.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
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
                    TeamLogo(url: c.headshotURL ?? c.logoURL, size: 20, fallbackText: c.abbreviation)
                    Text(c.shortName).font(.subheadline.weight(c.isWinner == true ? .bold : .regular)).lineLimit(1)
                    if let r = c.record { Text(r).font(.caption).foregroundStyle(Theme.tertiary) }
                    Spacer()
                    if !hidden, game.state != .pre {
                        Text(c.linescores.isEmpty ? (c.score ?? "") : c.linescores.joined(separator: " "))
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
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
