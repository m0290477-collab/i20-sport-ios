import SwiftUI

// MARK: - Build 14: streak chips, what's at stake (game page Preview, match-day card, team page)

struct StreakChip: View {
    let fact: StreakFact
    /// b41 (owner IMG_9187): the team the fact is about, as a small crest at the chip's start (cards that show both
    /// teams and no per-team header).
    var team: Competitor? = nil
    var body: some View {
        let c: Color = fact.tone == .good ? DS.mint : (fact.tone == .bad ? DS.coralText : DS.mist)
        HStack(spacing: 5.5) {
            if let t = team { TeamLogo(url: t.logoURL, size: 14.5, fallbackText: t.abbreviation) }
            I20Icon(fact.symbol, size: 10, weight: .bold)
            // b41 (owner IMG_9187: "(4–0)" ran past the pill's edge): the pill sizes to its text and, when the line is
            // narrower than the text, the text wraps inside the pill instead of being cut.
            Text(fact.text).font(.system(size: TypeScale.snap(12.0), weight: .semibold))
                .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(c)
        .padding(.horizontal, 9).padding(.vertical, 4.5).frame(minHeight: 25.5)
        .background(RoundedRectangle(cornerRadius: 12.75, style: .continuous).fill(c.opacity(0.13)))
        .overlay(RoundedRectangle(cornerRadius: 12.75, style: .continuous).stroke(c.opacity(0.26), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(team.map { $0.displayShort + ": " + fact.text } ?? fact.text)
    }
}

/// Chips that wrap onto a second line instead of being cut off.
struct StreakChips: View {
    let facts: [StreakFact]
    var team: Competitor? = nil
    /// The screen edge the chips start from (the team's side of the card); nil = reading start.
    var edge: HorizontalEdge? = nil
    var body: some View {
        FlowRow(spacing: 7.5, edge: edge) { ForEach(facts) { StreakChip(fact: $0, team: team) } }
    }
}

/// One team's streak chips, from its season schedule (loaded once, cached by the store).
struct TeamStreakChips: View {
    @Environment(DataStore.self) private var store
    let leagueKey: String
    let teamId: String
    let sport: Sport
    var max: Int = 3
    /// b41 (owner IMG_9187): on a card showing both teams, the chips carry this team's crest and sit on its side.
    var team: Competitor? = nil
    var edge: HorizontalEdge? = nil
    /// The game on the card: its result counts in the run even before the team's schedule has it.
    var game: Game? = nil
    var body: some View {
        let facts = store.teamPage(leagueKey, teamId).map { p -> [StreakFact] in
            var s = p.schedule
            if let g = game, g.state == .post, g.competitors.contains(where: { $0.id == teamId }) {
                if let i = s.firstIndex(where: { $0.id == g.id }) { s[i] = g } else { s.append(g) }
            }
            return StreakFacts.facts(teamId: teamId, schedule: s, sport: sport, max: max)
        } ?? []
        Group {
            if !facts.isEmpty {
                StreakChips(facts: facts, team: team, edge: edge)
            }
        }
            .task(id: leagueKey + teamId) { await store.loadTeamPage(leagueKey, teamId: teamId) }
    }
}

/// "Win → 3rd · Draw → 5th · Loss → 7th" for one team, each result on its own pill, a zone change named.
struct StakesLine: View {
    let stakes: Stakes
    var compact = false
    var body: some View {
        if stakes.settled {
            Text(L.f("Stays %@ whatever the result", Ordinal.text(stakes.rank)))
                .font(.system(size: TypeScale.snap(12.5), weight: .semibold)).foregroundStyle(DS.mist)
        } else {
            FlowRow(spacing: 5.5) {
                ForEach(stakes.outcomes) { o in
                    let c: Color = o.result == .w ? DS.mint : (o.result == .l ? DS.coralText : DS.mist)
                    HStack(spacing: 4.5) {
                        Text(Stakes.label(o.result)).font(.system(size: compact ? 12 : 13, weight: .heavy)).foregroundStyle(c)
                        Text(L.isArabic ? "←" : "→").font(.system(size: compact ? 12 : 13, weight: .bold)).foregroundStyle(DS.slate)
                        Text(Ordinal.text(o.rank)).font(.num(compact ? 13 : 14, .heavy)).foregroundStyle(DS.pearl)
                        if o.zoneChanged, let z = o.zone {
                            Circle().fill(Color(hex: o.zoneHex ?? "7C878D")).frame(width: 5.5, height: 5.5)
                            Text(z).font(.system(size: compact ? 11.5 : 12.5, weight: .semibold)).foregroundStyle(DS.mist).fixedSize()
                        }
                    }
                    .padding(.horizontal, 8).frame(height: compact ? 26 : 28)
                    .background(Capsule().fill(c.opacity(0.10)))
                    .fixedSize()
                }
            }
            .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
        }
    }
}

/// Preview tab: what each side plays for, and the runs both bring into the game.
struct StakesCard: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let detail: GameDetail?

    /// The table the Table card above shows (the game page's own standings) when it has the numbers; else the league's.
    private func stakesFor(_ c: Competitor) -> Stakes? {
        if let d = detail?.standings, !d.isEmpty, let s = Stakes.compute(game: game, teamId: c.id, tables: d) { return s }
        return Stakes.compute(game: game, teamId: c.id, tables: store.standings[game.leagueKey] ?? [])
    }

    var body: some View {
        let sides = [game.leftSide, game.rightSide].compactMap { $0 }
        // Build 42 (owner IMG_9193b): a side whose place can't change ("stays 5th whatever the result") says nothing —
        // only real scenarios are shown, and the card hides when no side has one (and no runs to show).
        let stakes: [(Competitor, Stakes)] = sides.compactMap { c -> (Competitor, Stakes)? in
            guard let st = stakesFor(c), !st.settled else { return nil }
            return (c, st)
        }
        let facts = sides.map { c in (c, store.teamPage(game.leagueKey, c.id).map { StreakFacts.facts(teamId: c.id, schedule: $0.schedule, sport: game.sport, max: 3) } ?? []) }
        Group {
            if !stakes.isEmpty || facts.contains(where: { !$0.1.isEmpty }) {
                VStack(alignment: .leading, spacing: 12.5) {
                    VStack(alignment: .leading, spacing: 3) {
                        V2CardHeader(symbol: "scalemass.fill", tint: DS.champagne, title: L.s("What's at stake"))
                        // b42: the condition on its own line, in full (it was cut to "If other results stay the...").
                        if !stakes.isEmpty {
                            Text(L.s("If other results stay the same")).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(sides) { c in
                        let st = stakes.first { $0.0.id == c.id }?.1
                        let fs = facts.first { $0.0.id == c.id }?.1 ?? []
                        if st != nil || !fs.isEmpty {
                            VStack(alignment: .leading, spacing: 7.5) {
                                HStack(spacing: 7.5) {
                                    TeamLogo(url: c.logoURL, size: 21.5, fallbackText: c.abbreviation)
                                    Text(c.displayShort).font(.system(size: TypeScale.snap(14.5), weight: .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                                    if let st { Text(L.f("now %@", Ordinal.text(st.rank))).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate) }
                                    Spacer(minLength: 0)
                                }
                                if let st { StakesLine(stakes: st) }
                                if !fs.isEmpty { StreakChips(facts: fs) }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(tint: DS.champagne.opacity(0.30))
            }
        }
        .task(id: game.id) {
            // Rest first (a swipe through the day's games builds nothing), then the two schedules and the table.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            async let st: Void = store.loadStandings(game.leagueKey)
            for c in sides { await store.loadTeamPage(game.leagueKey, teamId: c.id) }
            await st
        }
    }
}

/// Summary of a finished game: "First win vs Arsenal since 2019" and the winner's run (both sides' runs after a
/// draw), when there is something to say.
struct ResultFactsCard: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let detail: GameDetail?
    let mc: MatchCenterData?

    private var subjects: [Competitor] {
        if let w = game.competitors.first(where: { B14.result(game, teamId: $0.id) == .w }) { return [w] }
        return game.competitors.count == 2 ? game.competitors : []
    }

    private func runs(_ c: Competitor, max: Int) -> [StreakFact] {
        guard let p = store.teamPage(game.leagueKey, c.id) else { return [] }
        // The schedule may not have this result yet: put it in so the run counts it.
        var s = p.schedule
        if let i = s.firstIndex(where: { $0.id == game.id }) { s[i] = game } else { s.append(game) }
        return StreakFacts.facts(teamId: c.id, schedule: s, sport: game.sport, max: max)
    }

    var body: some View {
        let list = subjects
        let rows: [(Competitor, [StreakFact])] = list.map { c in
            let first = StreakFacts.firstWin(teamId: c.id, game: game, meetings: detail?.previousMeetings ?? [], mc: mc?.h2hMatches ?? [])
            return (c, [first].compactMap { $0 } + runs(c, max: list.count == 1 ? 2 : 2))
        }.filter { !$0.1.isEmpty }
        Group {
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 10.5) {
                    if list.count == 1, let w = list.first {
                        HStack(spacing: 7.5) {
                            TeamLogo(url: w.logoURL, size: 19.5, fallbackText: w.abbreviation)
                            Text(L.f("%@ by the numbers", w.displayShort)).font(.rounded(17, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        StreakChips(facts: rows[0].1)
                    } else {
                        Text(L.s("By the numbers")).font(.rounded(17, .heavy)).foregroundStyle(DS.pearl)
                        ForEach(rows, id: \.0.id) { r in
                            VStack(alignment: .leading, spacing: 5.5) {
                                HStack(spacing: 7.5) {
                                    TeamLogo(url: r.0.logoURL, size: 18, fallbackText: r.0.abbreviation)
                                    Text(r.0.displayShort).font(.system(size: TypeScale.snap(13.0), weight: .bold)).foregroundStyle(DS.mist).lineLimit(1)
                                }
                                StreakChips(facts: r.1)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(tint: DS.mint.opacity(0.25))
            }
        }
        .task(id: game.id) {
            guard game.state == .post else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            for c in subjects { await store.loadTeamPage(game.leagueKey, teamId: c.id) }
        }
    }
}
