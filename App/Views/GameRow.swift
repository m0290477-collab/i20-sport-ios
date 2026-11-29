import SwiftUI

/// The core three-column game row: team · score | status | score · team.
struct GameRow: View {
    @Environment(DataStore.self) private var store
    let game: Game
    var showLeagueLabel: Bool = false
    /// The section header already shows this note (round/stage shared by every game in the league).
    var hideNote: Bool = false

    var body: some View {
        if game.sport.isTeamSport, game.competitors.count == 2 {
            teamRow
        } else if game.sport == .tennis, game.competitors.count == 2 {
            TennisRow(game: game)
        } else {
            eventRow
        }
    }

    private var hidden: Bool { store.scoreHidden(game) }

    private var teamRow: some View {
        VStack(spacing: 4) {
            if showLeagueLabel || (GameText.note(game) != nil && !hideNote) {
                Text([showLeagueLabel ? LeagueCatalog.league(game.leagueKey)?.name(L.language) : nil, hideNote ? nil : GameText.note(game)]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            HStack(spacing: 0) {
                team(game.leftSide)
                scoreOrRecord(game.leftSide).frame(maxWidth: .infinity)
                center.frame(width: 92)
                scoreOrRecord(game.rightSide).frame(maxWidth: .infinity)
                team(game.rightSide)
            }
            .environment(\.layoutDirection, .leftToRight)   // left · score | status | score · right (soccer: home first), same in Arabic
        }
        .padding(.vertical, 11)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func team(_ c: Competitor?) -> some View {
        if let c {
            let followed = store.prefs.isFollowing(teamId: c.id, leagueKey: game.leagueKey)
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    TeamLogo(url: c.logoURL, size: 30, fallbackText: c.abbreviation)
                    if followed {
                        Image(systemName: "star.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.gold).offset(x: 7, y: -2)
                    }
                }
                Text((c.seed.map { $0 + " " } ?? "") + c.shortName)
                    .font(.rounded(15, .semibold)).lineLimit(1).minimumScaleFactor(0.72)
                    .foregroundStyle(.white.opacity(0.88))
            }
            .frame(width: 92)
        } else {
            Color.clear.frame(width: 92, height: 1)
        }
    }

    @ViewBuilder
    private func scoreOrRecord(_ c: Competitor?) -> some View {
        if let c {
            if game.state == .pre || game.state == .postponed {
                Text(c.record ?? "")
                    .font(.rounded(14, .medium)).foregroundStyle(Theme.secondary).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else {
                SpoilerScore(text: c.score ?? "0", hidden: hidden, size: 30, dim: GameText.isLoser(c, in: game)) {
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
                MinuteBadge(game: game)
            } else {
                Text(GameText.status(game))
                    .font(.rounded(game.state == .pre ? 16 : 14, game.state == .pre ? .bold : .semibold))
                    .foregroundStyle(game.state == .pre ? .white : Theme.secondary)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            if game.isLive, game.sport == .baseball, let s = game.situation { BasesView(s: s) }
            if let sub = GameText.subStatus(game, showOdds: store.prefs.showOdds, format: store.prefs.oddsFormat) {
                Text(sub).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.7)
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
                        .font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary)
                }
            }
            let shown = game.competitors.count <= 2 ? game.competitors : Array(game.competitors.prefix(3))
            ForEach(Array(shown.enumerated()), id: \.offset) { idx, c in
                HStack(spacing: 8) {
                    if game.competitors.count > 2 { Text("\(idx + 1)").font(.rounded(12, .bold)).foregroundStyle(Theme.tertiary).frame(width: 16) }
                    TeamLogo(url: c.headshotURL ?? c.logoURL, size: 26, fallbackText: c.abbreviation)
                    Text(c.shortName).font(.rounded(16, c.isWinner == true ? .bold : .medium)).lineLimit(1)
                    if let r = c.record { Text(r).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary) }
                    Spacer()
                    if !hidden, game.state != .pre {
                        Text(c.linescores.isEmpty ? (c.score ?? "") : c.linescores.joined(separator: " "))
                            .font(.rounded(16, .bold)).monospacedDigit()
                    } else if hidden, game.state != .pre {
                        Image(systemName: "eye.slash").font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
                    }
                    if c.isWinner == true, !hidden { Image(systemName: "arrowtriangle.left.fill").font(.system(size: 8)) }
                }
            }
            if game.competitors.count > 3 {
                Text("+\(game.competitors.count - 3)").font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { if hidden { store.revealed.insert(game.id) } }
    }
}

/// Live minute on a game row: red-tinted capsule, and for soccer a thin bar showing how far into the match we are.
/// Drawn once per score update (no looping animation).
struct MinuteBadge: View {
    let game: Game
    var body: some View {
        VStack(spacing: 4) {
            LivePill(text: GameText.status(game), size: 14)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(Theme.live.opacity(0.16)))
                .overlay(Capsule().strokeBorder(Theme.live.opacity(0.35), lineWidth: 1))
            if game.sport == .soccer, let s = game.clockSeconds, s > 0 {
                let f = min(1, s / (game.period ?? 1 > 2 ? 7200 : 5400))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(Theme.live).frame(width: 52 * f)
                }
                .frame(width: 52, height: 3)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityHidden(true)
            }
        }
    }
}
