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

    /// v3 row: name · crest | score / status | crest · name. Loser softens; followed team gets a champagne dot.
    private var teamRow: some View {
        VStack(spacing: 4) {
            if showLeagueLabel || (GameText.note(game) != nil && !hideNote) {
                Text([showLeagueLabel ? LeagueCatalog.league(game.leagueKey)?.name(L.language) : nil, hideNote ? nil : GameText.note(game)]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            HStack(spacing: 8) {
                team(game.leftSide, leading: true)
                center.frame(width: 104)
                team(game.rightSide, leading: false)
            }
            .environment(\.layoutDirection, .leftToRight)   // left · score | status | score · right (soccer: home first), same in Arabic
            .overlay(alignment: .leading) {
                if followsAny { Circle().fill(DS.champagne).frame(width: 5, height: 5).offset(x: -8) }
            }
        }
        .padding(.vertical, 10)
        .frame(minHeight: 62)
        .contentShape(Rectangle())
    }

    private var followsAny: Bool {
        game.competitors.contains { store.prefs.isFollowing(teamId: $0.id, leagueKey: game.leagueKey) }
    }

    @ViewBuilder
    private func team(_ c: Competitor?, leading: Bool) -> some View {
        if let c {
            let loser = game.state == .post && GameText.isLoser(c, in: game) && !hidden
            let name = Text((c.seed.map { $0 + " " } ?? "") + c.shortName)
                .font(.system(size: 15.5, weight: loser ? .regular : .medium))
                .foregroundStyle(loser ? DS.mist : DS.pearl)
                .lineLimit(1).minimumScaleFactor(0.72)
            let record = (game.state == .pre || game.state == .postponed) ? c.record : nil
            HStack(spacing: 9) {
                if leading { Spacer(minLength: 0) }
                if !leading { TeamLogo(url: c.logoURL, size: 28, fallbackText: c.abbreviation) }
                VStack(alignment: leading ? .trailing : .leading, spacing: 1) {
                    name
                    if let record, !record.isEmpty {
                        Text(record).font(.num(11.5, .medium)).foregroundStyle(DS.slate).monospacedDigit().lineLimit(1)
                    }
                }
                if leading { TeamLogo(url: c.logoURL, size: 28, fallbackText: c.abbreviation) }
                if !leading { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }

    private var center: some View {
        VStack(spacing: 3) {
            if game.state == .pre || game.state == .postponed {
                Text(game.state == .pre ? GameText.time(game.date) : GameText.status(game))
                    .font(.num(17, .bold)).foregroundStyle(game.state == .pre ? DS.pearl : DS.mist)
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack(spacing: 6) {
                    SpoilerScore(text: game.leftSide?.score ?? "0", hidden: hidden, size: 22, dim: game.state == .post && game.leftSide.map { GameText.isLoser($0, in: game) } == true) {
                        store.revealed.insert(game.id)
                    }
                    Text("–").font(.num(16, .medium)).foregroundStyle(DS.slate)
                    SpoilerScore(text: game.rightSide?.score ?? "0", hidden: hidden, size: 22, dim: game.state == .post && game.rightSide.map { GameText.isLoser($0, in: game) } == true) {
                        store.revealed.insert(game.id)
                    }
                }
                .fixedSize()
                if game.isLive {
                    MinuteBadge(game: game)
                } else {
                    Text(GameText.status(game)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DS.slate)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            if game.isLive, game.sport == .baseball, let s = game.situation { BasesView(s: s) }
            if let sub = GameText.subStatus(game, showOdds: store.prefs.showOdds, format: store.prefs.oddsFormat) {
                Text(sub).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.7)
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
                            .font(.num(16, .bold)).monospacedDigit()
                    } else if hidden, game.state != .pre {
                        I20Icon("eye.slash", size: 12, weight: .regular).foregroundStyle(Theme.tertiary)
                    }
                    if c.isWinner == true, !hidden { I20Icon("arrowtriangle.left.fill", size: 8) }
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
        VStack(spacing: 3) {
            LivePill(text: GameText.status(game), size: 12)
            if game.sport == .soccer, let s = game.clockSeconds, s > 0 {
                let f = min(1, s / (game.period ?? 1 > 2 ? 7200 : 5400))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(LinearGradient(colors: [DS.coral.opacity(0.15), DS.coral], startPoint: .leading, endPoint: .trailing)).frame(width: 46 * f)
                }
                .frame(width: 46, height: 2)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityHidden(true)
            }
        }
    }
}
