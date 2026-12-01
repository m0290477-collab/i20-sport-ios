import SwiftUI

// League leaders and team overview cards (mockups 19, 37, 38, 39, 41). Each hides itself without data.

struct LeagueLeadersCard: View {
    let leagueKey: String
    private var centre: LeagueCentre? { CentreStore.shared.league(leagueKey) }

    // Build 10 (approved G2): top scorers and top assists, each with the leader in a big photo and the next four
    // below; every photo/name opens the player, every crest the team.
    var body: some View {
        VStack(spacing: 12.5) {
            if let c = centre, !(c.scorers.isEmpty && c.assists.isEmpty) {
                if !c.scorers.isEmpty { LeadersList(title: L.s("Top scorers"), symbol: "soccerball", unit: L.s("goals"), list: c.scorers, leagueKey: leagueKey) }
                if !c.assists.isEmpty { LeadersList(title: L.s("Top assists"), symbol: "arrow.turn.up.right", unit: L.s("assists"), list: c.assists, leagueKey: leagueKey) }
            } else {
                // Keeps the stack non-empty so .task below actually runs.
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
        }
        .task { await CentreStore.shared.loadLeague(leagueKey) }
    }
}

private struct LeadersList: View {
    let title: String
    let symbol: String
    let unit: String
    let list: [CentrePlayer]
    let leagueKey: String
    @Environment(Router.self) private var router
    @Environment(DataStore.self) private var store

    var body: some View {
        let league = LeagueCatalog.league(leagueKey)?.name(L.language)
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: symbol, tint: Theme.brand, title: title, trailing: league)
            if let first = list.first {
                Button { open(first) } label: {
                    HStack(spacing: 12.5) {
                        ZStack(alignment: .bottomTrailing) {
                            PPFace(urls: CentrePhoto.url(first.id).map { [$0] } ?? [], name: first.name, size: 86.5, ring: Theme.gold)
                            // Build 27 (owner IMG_9076): the fixtures' own crest (ESPN) first, FotMob's second, nothing at all
                            // when neither loads (no empty dark dot).
                            let fc = crestURLs(first)
                            if !fc.isEmpty {
                                CachedImage(urls: fc, maxPixel: 96) { Color.clear }
                                    .frame(width: 21.5, height: 21.5)
                                    .padding(3.5)
                                    // the dark disc only behind a crest we know exists (the league's own crest list)
                                    .background(Circle().fill(Color.black.opacity(hasESPN(first) ? 0.75 : 0)))
                            }
                        }
                        VStack(alignment: .leading, spacing: 3.0) {
                            Text("#1").font(.rounded(14, .heavy)).foregroundStyle(Theme.gold)
                            Text(first.name).font(.rounded(22, .heavy)).lineLimit(2).minimumScaleFactor(0.7)
                            Text(first.team ?? "").font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(Int(first.value))").font(.num(44, .heavy)).monospacedDigit()
                            Text(unit).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary)
                            if let m = first.matches { Text(L.f("in %d games", m)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary) }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
            }
            ForEach(Array(list.dropFirst().prefix(4).enumerated()), id: \.element.id) { i, p in
                Button { open(p) } label: {
                    HStack(spacing: 9) {
                        Text("\(rank(of: p, at: i + 1))").font(.rounded(15, .heavy)).foregroundStyle(Theme.secondary).frame(width: 19.5)
                        PPFace(urls: CentrePhoto.url(p.id).map { [$0] } ?? [], name: p.name, size: 41.5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).font(.rounded(16, .bold)).lineLimit(1)
                            HStack(spacing: 4.5) {
                                let pc = crestURLs(p)
                                if !pc.isEmpty { CachedImage(urls: pc, maxPixel: 96) { Color.clear }.frame(width: 14.5, height: 14.5) }
                                Text(p.team ?? "").font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(Int(p.value))").font(.num(22, .heavy)).monospacedDigit()
                            if let m = p.matches { Text(L.f("in %d games", m)).font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary) }
                        }
                    }
                    .padding(.vertical, 3.5).contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
            }
        }
        .card()
        .task { if store.teams[leagueKey] == nil { await store.loadTeams(leagueKey) } }
    }

    /// Build 27: the club's crest from the league's team list (the same ESPN crests the fixtures draw), matched by name,
    /// then FotMob's crest for the club id the leaders feed gives.
    private func crestURLs(_ p: CentrePlayer) -> [URL] {
        var out: [URL] = []
        if let name = p.team, let t = Self.match(name, store.teams[leagueKey] ?? []), let u = t.logoURL { out += TeamLogo.candidates(u) }
        if let id = p.teamId, let u = FMCrest.url(id) { out.append(u) }
        return out
    }
    private func hasESPN(_ p: CentrePlayer) -> Bool {
        guard let name = p.team, let t = Self.match(name, store.teams[leagueKey] ?? []) else { return false }
        return t.logoURL != nil
    }
    static func fold(_ s: String) -> String {
        let f = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).replacingOccurrences(of: "&", with: "and")
        return f.split { !$0.isLetter && !$0.isNumber }.filter { !["fc", "afc", "cf", "sc", "the"].contains($0) }.joined(separator: " ")
    }
    static func match(_ name: String, _ teams: [TeamInfo]) -> TeamInfo? {
        let n = fold(name); guard !n.isEmpty else { return nil }
        if let t = teams.first(where: { fold($0.name) == n || fold($0.shortName) == n }) { return t }
        return teams.first { let a = fold($0.name), b = fold($0.shortName); return a.hasPrefix(n + " ") || n.hasPrefix(a + " ") || b.hasPrefix(n + " ") || n.hasPrefix(b + " ") }
    }

    /// Ties share a rank (6, 6, 6 → 3, 3, 3).
    private func rank(of p: CentrePlayer, at i: Int) -> Int {
        (list.firstIndex { $0.value == p.value } ?? i) + 1
    }

    private func open(_ p: CentrePlayer) {
        Haptics.tap()
        router.push(PlayerRef(leagueKey: leagueKey, athleteId: "fm" + p.id, name: p.name, fmId: p.id))
    }
}

struct TeamOverviewCards: View {
    let leagueKey: String
    let teamName: String
    let color: Color
    /// Build 30: for the coach row (coach page header).
    var teamLogo: URL? = nil
    var colorHex: String? = nil
    @State private var coach: TeamCoachStore.Coach?
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    private var c: TeamCentre? { CentreStore.shared.team(leagueKey, teamName) }

    var body: some View {
        VStack(spacing: 12.5) {
            if let c {
                // Build 30 (owner rule): the head coach, opening the coach page by source id.
                if let coach { TeamCoachRow(coach: coach, teamName: teamName, teamLogo: teamLogo, colorHex: colorHex) }
                if !c.last10.isEmpty { form(c) }
                if !c.upcoming.isEmpty { difficulty(c) }
                news(c)
                if let n = c.topScorerName, let goals = c.topScorerGoals, goals > 0 { topScorer(n, id: c.topScorerId, goals: goals, assists: c.topScorerAssists ?? 0) }
                if let t = c.trophies, !t.isEmpty { TeamHonoursCard(trophies: t, color: color) }
            } else if CentreStore.supports(leagueKey) {
                SkeletonCard(lines: 3)
            }
        }
        .task { await CentreStore.shared.loadTeam(leagueKey, name: teamName) }
        // Build 30 (speed): the Overview's top scorer and injured / suspended players are read ahead like the squad
        // (bounded, one at a time, after the tab settles, cancelled when the Overview leaves), so a tap opens with content.
        .task(id: c?.fmTeamId ?? "") {
            guard let id = c?.fmTeamId else { return }
            if let known = TeamCoachStore.cache[id] { coach = known; return }
            coach = await TeamCoachStore.coach(teamId: id)
        }
        .task(id: readAheadKey) {
            guard let c, !readAheadKey.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            var refs: [PlayerRef] = []
            if let id = c.topScorerId, let n = c.topScorerName, Self.isSourceId(id) { refs.append(playerRef(id: id, name: n, number: nil)) }
            for p in c.injured {
                if let id = rosterId(p, c), Self.isSourceId(id) { refs.append(playerRef(id: id, name: p.name, number: p.number)) }
            }
            await PlayerLoader.warm(refs, limit: 8)
        }
    }

    private var readAheadKey: String {
        guard let c else { return "" }
        return (c.topScorerId ?? "") + "|" + c.injured.map(\.id).joined(separator: ",")
    }

    /// A free-data player id (digits only). Anything else is not an id a page can open.
    static func isSourceId(_ id: String) -> Bool { !id.isEmpty && id.allSatisfy(\.isNumber) }

    /// Build 19 (P0): the injury list's id is the roster id; fall back to the squad by name or shirt when it is missing.
    private func rosterId(_ p: TeamNewsPlayer, _ c: TeamCentre) -> String? {
        let rid = p.id.isEmpty ? (c.players.first(where: { $0.name == p.name || ($0.number != nil && $0.number == p.number) })?.id ?? "") : p.id
        return rid.isEmpty ? nil : rid
    }

    private func playerRef(id: String, name: String, number: Int?) -> PlayerRef {
        PlayerRef(leagueKey: leagueKey, athleteId: "fm" + id, name: name, fmId: id, photo: CentrePhoto.url(id), tint: color,
                  team: teamName, shirt: number.map(String.init))
    }

    private func form(_ c: TeamCentre) -> some View {
        let last5 = c.last10.suffix(5)
        let wins5 = last5.filter { $0.result == "W" }.count
        let unbeaten = c.last10.reversed().prefix { $0.result != "L" }.count
        return VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "chart.line.uptrend.xyaxis", tint: Theme.brand, title: L.s("Form & trends"), trailing: L.s("Last 10"))
            HStack(spacing: 4.5) {
                ForEach(c.last10) { f in
                    Button { Links.game(date: f.date, team: teamName, opponent: f.opponent, leagueKey: leagueKey, store: store, router: router) } label: {
                        Text(L.s(f.result)).font(.rounded(13, .heavy)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 27)
                            .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .fill(f.result == "W" ? Color(red: 0.13, green: 0.62, blue: 0.36) : f.result == "L" ? Color(red: 0.86, green: 0.24, blue: 0.22) : Color.white.opacity(0.25)))
                    }
                    .buttonStyle(PressableRowStyle())
                    .accessibilityLabel(L.s(f.result) + " " + f.opponent)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 7.5) {
                tile("\(c.goalsFor)", L.s("Goals for"))
                tile("\(c.goalsAgainst)", L.s("Goals against"))
                tile("\(c.cleanSheets)", L.s("Clean sheets"))
            }
            Text(unbeaten >= 3 ? L.f("Unbeaten in %d", unbeaten) : L.f("Won %d of the last 5", wins5))
                .font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
        }
        .card()
    }

    private func difficulty(_ c: TeamCentre) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "mountain.2.fill", tint: Color(red: 1, green: 0.62, blue: 0.2), title: L.s("Fixture difficulty"), trailing: L.s("By table position"))
            ForEach(c.upcoming.prefix(5)) { f in
                Button { Links.game(date: f.date, team: teamName, opponent: f.opponent, leagueKey: leagueKey, store: store, router: router) } label: {
                HStack(spacing: 9) {
                    Text(f.date.map { $0.formatted(.dateTime.month(.abbreviated).day().locale(L.language.locale)) } ?? "").font(.rounded(13, .semibold))
                        .foregroundStyle(Theme.tertiary).frame(width: 54, alignment: .leading)
                    Text((f.home ? "" : "@ ") + TeamNames.display(f.opponent)).font(.rounded(16, .bold)).lineLimit(1)
                    if let p = f.opponentPos { Text(L.f("#%d", p)).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary) }
                    Spacer()
                    HStack(spacing: 3.0) {
                        ForEach(1...5, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2).fill(i <= f.difficulty ? Self.diffColor(f.difficulty) : Color.white.opacity(0.12)).frame(width: 6.0, height: 14.5)
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
                .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
            }
        }
        .card()
    }

    static func diffColor(_ d: Int) -> Color {
        switch d {
        case ...2: return Color(red: 0.13, green: 0.62, blue: 0.36)
        case 3: return Theme.gold
        default: return Color(red: 0.86, green: 0.24, blue: 0.22)
        }
    }

    @ViewBuilder private func news(_ c: TeamCentre) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            V2CardHeader(symbol: "cross.case.fill", tint: Theme.live, title: L.s("Injuries & suspensions"),
                         trailing: c.injured.isEmpty ? nil : L.f("%d out", c.injured.count))
            if c.injured.isEmpty {
                Text(L.s("Full squad available")).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
            }
            ForEach(c.injured) { p in
                // Build 30 (owner rule): a row opens the player's page by source id; a row without one is plain text.
                let rid = rosterId(p, c) ?? ""
                let photo = CentrePhoto.url(rid)
                if Self.isSourceId(rid) {
                    Button { router.push(playerRef(id: rid, name: p.name, number: p.number)) } label: { injuredRow(p, photo: photo) }
                        .buttonStyle(PressableRowStyle())
                } else {
                    injuredRow(p, photo: photo)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func injuredRow(_ p: TeamNewsPlayer, photo: URL?) -> some View {
                HStack(spacing: 9) {
                    CachedImage(urls: photo.map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top) { Circle().fill(Color.white.opacity(0.08)) }
                        .frame(width: 32.5, height: 32.5).clipShape(Circle())
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: p.type == "suspension" ? "rectangle.portrait.fill" : "cross.fill")
                                .font(.system(size: 6.0, weight: .black)).foregroundStyle(.white)
                                .frame(width: 13.5, height: 13.5)
                                .background(Circle().fill(p.type == "suspension" ? Theme.live : Color(red: 0.86, green: 0.3, blue: 0.27)))
                                .overlay(Circle().stroke(Color.black.opacity(0.6), lineWidth: 1.5))
                                .offset(x: 3.0, y: 3.0)
                        }
                    VStack(alignment: .leading, spacing: 1) {
                        Text((p.number.map { "\($0) " } ?? "") + p.name).font(.rounded(15, .bold)).lineLimit(1)
                        Text(p.expectedReturn.map { L.returnText($0) } ?? (p.type == "suspension" ? L.s("Suspended") : L.s("Injured")))
                            .font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
    }

    /// Build 30: the top scorer opens his page by source id (plain card when the data has no id).
    @ViewBuilder private func topScorer(_ n: String, id: String?, goals: Int, assists: Int) -> some View {
        if let id, Self.isSourceId(id) {
            Button { router.push(playerRef(id: id, name: n, number: nil)) } label: { topScorerCard(n, id: id, goals: goals, assists: assists) }
                .buttonStyle(PressableRowStyle())
        } else {
            topScorerCard(n, id: id, goals: goals, assists: assists)
        }
    }

    private func topScorerCard(_ n: String, id: String?, goals: Int, assists: Int) -> some View {
        HStack(spacing: 10.5) {
            CachedImage(urls: CentrePhoto.url(id).map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top) { Circle().fill(color.opacity(0.4)) }
                .frame(width: 46.5, height: 46.5).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(L.s("Top scorer")).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary)
                Text(n).font(.rounded(18, .heavy)).lineLimit(1)
            }
            Spacer()
            VStack(spacing: 0) { Text("\(goals)").font(.rounded(26, .heavy)); Text(L.s("Goals")).font(.rounded(11, .semibold)).foregroundStyle(Theme.secondary) }
            VStack(spacing: 0) { Text("\(assists)").font(.rounded(26, .heavy)); Text(L.s("Assists")).font(.rounded(11, .semibold)).foregroundStyle(Theme.secondary) }
        }
        .monospacedDigit()
        .contentShape(Rectangle())
        .card(tint: color)
    }

    private func tile(_ v: String, _ t: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.num(24, .heavy)).monospacedDigit()
            Text(t).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

/// Honours with our own trophy illustrations (never the real trophy designs).
struct TeamHonoursCard: View {
    let trophies: [TeamTrophy]
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "trophy.fill", tint: Theme.gold, title: L.s("Honours"), trailing: L.f("%d titles", trophies.reduce(0) { $0 + $1.won }))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(trophies) { t in
                        VStack(spacing: 5.5) {
                            ZStack(alignment: .topTrailing) {
                                Image(TrophyArt.image(for: t.name, sport: "soccer")).resizable().scaledToFit().frame(height: 66.5)
                                    .shadow(color: Theme.gold.opacity(0.25), radius: 9)
                                    .frame(width: 86.5)
                                Text("×\(t.won)").font(.num(13, .black)).monospacedDigit().foregroundStyle(.black)
                                    .padding(.horizontal, 5.5).frame(height: 18)
                                    .background(Capsule().fill(Theme.gold))
                            }
                            Text(t.name).font(.rounded(13, .bold)).lineLimit(2).multilineTextAlignment(.center).frame(width: 93.5, height: 30.5, alignment: .top)
                            if let l = t.last { Text(L.f("Last %@", l)).font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                        }
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 16.5, style: .continuous).fill(Color.white.opacity(0.05)))
                    }
                }
            }
        }
        .card(tint: Theme.gold.opacity(0.35))
    }
}
