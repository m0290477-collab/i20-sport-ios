import SwiftUI

/// The core three-column game row: team · score | status | score · team.
struct GameRow: View, Equatable {
    // Narrowing step B (mirrors H3GameRow's gate): == covers every VALUE input — the game itself and the two
    // display flags. Everything else the body reads is an @Observable read taken inside the body (store's
    // scoreHidden/revealed, prefs' follow state, LiveExtrasStore's extras), which invalidates this row's own
    // node directly when it changes, so a parent-driven skip can never serve it stale.
    nonisolated static func == (a: GameRow, b: GameRow) -> Bool {
        MainActor.assumeIsolated { a.game == b.game && a.showLeagueLabel == b.showLeagueLabel && a.hideNote == b.hideNote }
    }
    @Environment(DataStore.self) private var store
    let game: Game
    var showLeagueLabel: Bool = false
    /// The section header already shows this note (round/stage shared by every game in the league).
    var hideNote: Bool = false

    var body: some View { PerfHooks.body("row") { bodyCore } }

    @ViewBuilder private var bodyCore: some View {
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
        VStack(spacing: 3.5) {
            if showLeagueLabel || (GameText.note(game) != nil && !hideNote) {
                Text([showLeagueLabel ? LeagueCatalog.league(game.leagueKey)?.name(L.language) : nil, hideNote ? nil : GameText.note(game)]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(Theme.tertiary).lineLimit(1)
            }
            HStack(spacing: 7.5) {
                team(game.leftSide, leading: true)
                center.frame(width: 93.5)
                team(game.rightSide, leading: false)
            }
            .environment(\.layoutDirection, .leftToRight)   // left · score | status | score · right (soccer: home first), same in Arabic
        }
        .padding(.vertical, 9)
        .frame(minHeight: 55.5)
        // Build 25 (owner IMG_9060): a live game breathes in its two team colours.
        .background { if game.isLive { LiveGlowBorder(left: Self.color(game.leftSide), right: Self.color(game.rightSide), radius: 14, width: 1.2, paused: GameText.breakState(game) != nil).id(GameText.breakState(game) != nil).padding(.horizontal, -8.5).padding(.vertical, 2) } }
        .goalFlash(game, left: Self.color(game.leftSide), right: Self.color(game.rightSide))
        .contentShape(Rectangle())
        // Build 24 (accessibility): one VoiceOver sentence per row in the app language.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GameRow.voice(game, hidden: hidden))
        .accessibilityAddTraits(.isButton)
        .task(id: game.state == .live ? game.leagueKey : "") {
            if game.state == .live { await LiveExtrasStore.shared.watch([game.leagueKey]) }
        }
    }

    private var liveX: LiveX? { game.state == .live ? LiveExtrasStore.shared.of(game) : nil }

    /// "Arsenal 2, Chelsea 1, 76'" · "Lakers vs Celtics, 7:30 PM" · score hidden in spoiler mode.
    static func voice(_ g: Game, hidden: Bool) -> String {
        let l = g.leftSide, r = g.rightSide
        let ln = l?.displayName ?? "", rn = r?.displayName ?? ""
        if g.state == .pre || g.state == .postponed {
            return L.f("%@ vs %@, %@", ln, rn, g.state == .pre ? GameText.dayTime(g.date) : GameText.status(g))
        }
        if hidden { return L.f("%@ vs %@, %@", ln, rn, L.s("Score hidden")) }
        return L.f("%@ %@, %@ %@, %@", ln, l?.score ?? "0", rn, r?.score ?? "0", GameText.status(g))
    }

    static func color(_ c: Competitor?) -> Color { Color(hex: TeamColor.usable(c?.colorHex, c?.altColorHex)) }

    private var followsAny: Bool {
        game.competitors.contains { store.prefs.isFollowing(teamId: $0.id, leagueKey: game.leagueKey) }
    }

    @ViewBuilder
    private func team(_ c: Competitor?, leading: Bool) -> some View {
        if let c {
            let tone = hidden ? ResultTone.plain : GameText.tone(c, in: game)
            let name = Text((c.seed.map { $0 + " " } ?? "") + c.shortName)
                .font(.system(size: TypeScale.snap(14.0), weight: tone.weight(.medium)))
                .foregroundStyle(DS.pearl).opacity(tone.opacity)
                .lineLimit(1).truncationMode(.tail)   // b42 (owner IMG_9194): one name size on every row, no auto-shrink
            let record = (game.state == .pre || game.state == .postponed) ? c.record : nil
            // Build 9: a followed team gets a small mint ★ on its crest's corner (never touches the name).
            let mine = store.prefs.isFollowing(teamId: c.id, leagueKey: game.leagueKey)
            let crest = TeamLogo(url: c.logoURL, size: 25.5, fallbackText: c.abbreviation)
                .crestMenu(c, leagueKey: game.leagueKey, sport: game.sport)
                .overlay(alignment: leading ? .topTrailing : .topLeading) {   // the corner facing the score, away from the name
                    if mine {
                        Glyph(name: "star_on", size: 9).foregroundStyle(DS.mint)
                            .padding(2).background(Circle().fill(DS.night))
                            .offset(x: leading ? 6 : -6, y: -5)
                            .accessibilityLabel(L.s("Following"))
                    }
                }
            HStack(spacing: 8) {
                if leading { Spacer(minLength: 0) }
                if !leading { crest }
                VStack(alignment: leading ? .trailing : .leading, spacing: 1) {
                    name
                    // Build 24: live extras (possession, timeouts, bonus, red cards, PP) in the room under the name.
                    if let x = liveX, TeamLiveExtras.has(x, game, c) {
                        TeamLiveExtras(game: game, team: c, x: x, leading: leading)
                    }
                    if let record, !record.isEmpty {
                        Text(record).font(.num(11.5, .medium)).foregroundStyle(DS.slate).monospacedDigit().lineLimit(1)
                    }
                }
                if leading { crest }
                if !leading { Spacer(minLength: 0) }
            }
            .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }

    private var center: some View {
        VStack(spacing: 3.0) {
            if game.state == .pre || game.state == .postponed {
                Text(game.state == .pre ? GameText.time(game.date) : GameText.status(game))
                    .font(.num(17, .bold)).foregroundStyle(game.state == .pre ? DS.pearl : DS.mist)
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack(spacing: 5.5) {
                    SpoilerScore(text: game.leftSide?.score ?? "0", hidden: hidden, size: 19.5, tone: GameText.tone(game.leftSide, in: game), animated: true) {
                        store.revealed.insert(game.id)
                    }
                    Text("–").font(.num(16, .medium)).foregroundStyle(DS.slate)
                    SpoilerScore(text: game.rightSide?.score ?? "0", hidden: hidden, size: 19.5, tone: GameText.tone(game.rightSide, in: game), animated: true) {
                        store.revealed.insert(game.id)
                    }
                }
                .fixedSize()
                if game.isLive {
                    MinuteBadge(game: game).pulseOnChange(game.competitors.map { $0.score ?? "" })
                } else {
                    Text(GameText.status(game)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            if game.isLive, game.sport == .baseball, let s = game.situation { BasesView(s: s) }
            if let x = liveX, CentreLiveLine.has(x, game) {
                CentreLiveLine(game: game, x: x)
            } else if let sub = GameText.subStatus(game) {
                Text(sub).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    /// UFC fights, F1 sessions, tennis matches, golf events.
    private var eventRow: some View {
        VStack(alignment: .leading, spacing: 5.5) {
            HStack {
                Text(game.note ?? game.eventName ?? game.name).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                Spacer()
                HStack(spacing: 3.5) {
                    if game.isLive { Circle().fill(Theme.live).frame(width: 5.5, height: 5.5) }
                    Text(game.state == .pre ? GameText.dayTime(game.date) : GameText.status(game))
                        .font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary)
                }
            }
            let shown = game.competitors.count <= 2 ? game.competitors : Array(game.competitors.prefix(3))
            ForEach(Array(shown.enumerated()), id: \.offset) { idx, c in
                let tone = hidden ? ResultTone.plain : GameText.tone(c, in: game)
                HStack(spacing: 7.5) {
                    if game.competitors.count > 2 { Text("\(idx + 1)").font(.rounded(12, .bold)).foregroundStyle(Theme.tertiary).frame(width: 14.5) }
                    TeamLogo(url: c.headshotURL ?? c.logoURL, size: 23.5, fallbackText: c.abbreviation)
                    Text(c.displayShort).font(.rounded(16, tone.weight(.medium))).lineLimit(1).opacity(tone.opacity)
                    if let r = c.record { Text(r).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary) }
                    Spacer()
                    if !hidden, game.state != .pre {
                        Text(c.linescores.isEmpty ? (c.score ?? "") : c.linescores.joined(separator: " "))
                            .font(.num(16, tone.scoreWeight(.bold))).monospacedDigit().opacity(tone.opacity)
                    } else if hidden, game.state != .pre {
                        I20Icon("eye.slash", size: 10.5, weight: .regular).foregroundStyle(Theme.tertiary)
                    }
                    if c.isWinner == true, !hidden { I20Icon("arrowtriangle.left.fill", size: 7.5) }
                }
            }
            if game.competitors.count > 3 {
                Text("+\(game.competitors.count - 3)").font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture { if hidden { store.revealed.insert(game.id) } }
    }
}

/// Live minute on a game row: red-tinted capsule, and for soccer a thin bar showing how far into the match we are.
/// Drawn once per score update (no looping animation).
struct MinuteBadge: View {
    let game: Game
    var body: some View {
        VStack(spacing: 3.0) {
            LiveClockPill(game: game, size: 10.5)
            if game.sport == .soccer, let s = game.clockSeconds, s > 0 {
                let f = min(1, s / (game.period ?? 1 > 2 ? 7200 : 5400))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(LinearGradient(colors: [DS.coral.opacity(0.15), DS.coral], startPoint: .leading, endPoint: .trailing)).frame(width: 41.5 * f)
                }
                .frame(width: 41.5, height: 2)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityHidden(true)
            }
        }
    }
}
