import SwiftUI

// MARK: - Build 14: streak chips, what's at stake (game page Preview, match-day card, team page)

struct StreakChip: View {
    let fact: StreakFact
    var body: some View {
        let c: Color = fact.tone == .good ? DS.mint : (fact.tone == .bad ? DS.coralText : DS.mist)
        HStack(spacing: 6) {
            I20Icon(fact.symbol, size: 11, weight: .bold)
            Text(fact.text).font(.system(size: 13, weight: .semibold)).fixedSize()
        }
        .foregroundStyle(c)
        .padding(.horizontal, 10).frame(height: 28)
        .background(Capsule().fill(c.opacity(0.13)))
        .overlay(Capsule().stroke(c.opacity(0.26), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Chips that wrap onto a second line instead of being cut off.
struct StreakChips: View {
    let facts: [StreakFact]
    var body: some View {
        FlowRow(spacing: 8) { ForEach(facts) { StreakChip(fact: $0) } }
    }
}

/// One team's streak chips, from its season schedule (loaded once, cached by the store).
struct TeamStreakChips: View {
    @Environment(DataStore.self) private var store
    let leagueKey: String
    let teamId: String
    let sport: Sport
    var max: Int = 3
    var body: some View {
        let facts = store.teamPage(leagueKey, teamId).map { StreakFacts.facts(teamId: teamId, schedule: $0.schedule, sport: sport, max: max) } ?? []
        Group { if !facts.isEmpty { StreakChips(facts: facts) } }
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
                .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(DS.mist)
        } else {
            FlowRow(spacing: 6) {
                ForEach(stakes.outcomes) { o in
                    let c: Color = o.result == .w ? DS.mint : (o.result == .l ? DS.coralText : DS.mist)
                    HStack(spacing: 5) {
                        Text(Stakes.label(o.result)).font(.system(size: compact ? 12 : 13, weight: .heavy)).foregroundStyle(c)
                        Text("→").font(.system(size: compact ? 12 : 13, weight: .bold)).foregroundStyle(DS.slate)
                        Text(Ordinal.text(o.rank)).font(.num(compact ? 13 : 14, .heavy)).foregroundStyle(DS.pearl)
                        if o.zoneChanged, let z = o.zone {
                            Circle().fill(Color(hex: o.zoneHex ?? "7C878D")).frame(width: 6, height: 6)
                            Text(z).font(.system(size: compact ? 11.5 : 12.5, weight: .semibold)).foregroundStyle(DS.mist).fixedSize()
                        }
                    }
                    .padding(.horizontal, 9).frame(height: compact ? 26 : 28)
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

    private var tables: [StandingsTable] {
        if let s = store.standings[game.leagueKey], !s.isEmpty { return s }
        return detail?.standings ?? []
    }

    var body: some View {
        let sides = [game.leftSide, game.rightSide].compactMap { $0 }
        let stakes = sides.compactMap { c in Stakes.compute(game: game, teamId: c.id, tables: tables).map { (c, $0) } }
        let facts = sides.map { c in (c, store.teamPage(game.leagueKey, c.id).map { StreakFacts.facts(teamId: c.id, schedule: $0.schedule, sport: game.sport, max: 3) } ?? []) }
        Group {
            if !stakes.isEmpty || facts.contains(where: { !$0.1.isEmpty }) {
                VStack(alignment: .leading, spacing: 14) {
                    V2CardHeader(symbol: "scalemass.fill", tint: DS.champagne, title: L.s("What's at stake"),
                                 trailing: stakes.isEmpty ? nil : L.s("If other results stay the same"))
                    ForEach(sides) { c in
                        let st = stakes.first { $0.0.id == c.id }?.1
                        let fs = facts.first { $0.0.id == c.id }?.1 ?? []
                        if st != nil || !fs.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    TeamLogo(url: c.logoURL, size: 24, fallbackText: c.abbreviation)
                                    Text(c.displayShort).font(.system(size: 16, weight: .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                                    if let st { Text(L.f("now %@", Ordinal.text(st.rank))).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DS.slate) }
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

/// Summary of a finished game: "First win vs Arsenal since 2019" and the winner's run, when there is something to say.
struct ResultFactsCard: View {
    @Environment(DataStore.self) private var store
    let game: Game
    let detail: GameDetail?
    let mc: MatchCenterData?

    var body: some View {
        let winner = game.competitors.first { B14.result(game, teamId: $0.id) == .w }
        let first = winner.flatMap { w in StreakFacts.firstWin(teamId: w.id, game: game, meetings: detail?.previousMeetings ?? [], mc: mc?.h2hMatches ?? []) }
        let runs: [StreakFact] = winner.flatMap { w in
            store.teamPage(game.leagueKey, w.id).map { p in
                // The schedule may not have this game yet: put it in so the run counts it.
                var s = p.schedule
                if !s.contains(where: { $0.id == game.id }) { s.append(game) } else if let i = s.firstIndex(where: { $0.id == game.id }) { s[i] = game }
                return StreakFacts.facts(teamId: w.id, schedule: s, sport: game.sport, max: 2)
            }
        } ?? []
        let all = ([first].compactMap { $0 } + runs)
        Group {
            if let w = winner, !all.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TeamLogo(url: w.logoURL, size: 22, fallbackText: w.abbreviation)
                        Text(L.f("%@ by the numbers", w.displayShort)).font(.rounded(17, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    StreakChips(facts: all)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(tint: DS.mint.opacity(0.25))
            }
        }
        .task(id: game.id) {
            guard game.state == .post, let w = game.competitors.first(where: { B14.result(game, teamId: $0.id) == .w }) else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await store.loadTeamPage(game.leagueKey, teamId: w.id)
        }
    }
}
