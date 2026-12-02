import SwiftUI

// League leaders and team overview cards (mockups 19, 37, 38, 39, 41). Each hides itself without data.

struct LeagueLeadersCard: View {
    let leagueKey: String
    @State private var tried = false
    @State private var showAssists = false
    private var centre: LeagueCentre? { CentreStore.shared.league(leagueKey) }

    // b35 (owner: heavy, and "why last? should be first"): one compact card at the top of the league's Today tab —
    // goals / assists behind a small toggle, the top 5 as identical rows (no big #1 hero). While the first load runs
    // the card keeps its final height (placeholder rows), so the games below never jump when it fills in.
    var body: some View {
        Group {
            if let c = centre, !(c.scorers.isEmpty && c.assists.isEmpty) {
                LeadersCompactCard(leagueKey: leagueKey, scorers: c.scorers, assists: c.assists, showAssists: $showAssists)
                    .padding(.bottom, 12.5)
            } else if !tried {
                LeadersPlaceholder().padding(.bottom, 12.5)
            } else {
                // Keeps the view non-empty so .task below actually runs.
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
        }
        .task {
            // b39: both lists' faces are decoded ahead (Goals ⇄ Assists switches draw at once), then a silent refresh.
            if let c = centre { Self.warmFaces(c) }
            await CentreStore.shared.loadLeague(leagueKey); tried = true
            if let c = centre { Self.warmFaces(c) }
        }
    }

    static func warmFaces(_ c: LeagueCentre) {
        let urls = (c.scorers.prefix(LeadersMetrics.rows) + c.assists.prefix(LeadersMetrics.rows)).compactMap { CentrePhoto.url($0.id) }
        let px = ImageCache.pixels(forSide: LeadersMetrics.avatar)
        let todo = urls.filter { ImageCache.shared.cached($0, maxPixel: px) == nil }
        guard !todo.isEmpty else { return }
        Task.detached(priority: .utility) { for u in todo { _ = await ImageCache.shared.image(u, maxPixel: px) } }
    }
}

/// Fixed row height shared by the real rows and the placeholder (same card height before and after the load).
private enum LeadersMetrics {
    static let row: CGFloat = 40
    static let avatar: CGFloat = 28
    static let rows = 5
    /// b39: the Goals / Assists toggle row, same in the placeholder.
    static let toggle: CGFloat = 28
}

private struct LeadersCompactCard: View {
    let leagueKey: String
    let scorers: [CentrePlayer]
    let assists: [CentrePlayer]
    @Binding var showAssists: Bool
    @Environment(DataStore.self) private var store

    private var assistsOn: Bool { scorers.isEmpty || (showAssists && !assists.isEmpty) }
    private var list: [CentrePlayer] { assistsOn ? assists : scorers }

    var body: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            header
            // b39: the toggle row keeps its place (and the card its height) whatever the lists hold.
            Group { if !scorers.isEmpty && !assists.isEmpty { toggle } else { Color.clear } }
                .frame(height: LeadersMetrics.toggle)
            rows
        }
        .card()
        .transaction { $0.animation = nil }
        .task { if store.teams[leagueKey] == nil { await store.loadTeams(leagueKey) } }
    }

    private var header: some View {
        HStack(spacing: 7.5) {
            I20Icon(assistsOn ? "arrow.turn.up.right" : "soccerball", size: 12.5, weight: .bold).foregroundStyle(Theme.brand)
            Text(L.s(assistsOn ? "Top assists" : "Top scorers")).font(.rounded(17, .bold)).lineLimit(1)
            Spacer(minLength: 6)
            if let n = LeagueCatalog.league(leagueKey)?.name(L.language) {
                Text(n).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .frame(height: 22)
    }

    private var toggle: some View {
        Picker("", selection: $showAssists) {
            Text(L.s("Goals")).tag(false)
            Text(L.s("Assists")).tag(true)
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
        .labelsHidden()
    }

    private var rows: some View {
        let top = Array(list.prefix(LeadersMetrics.rows))
        let ranks = LeaderRanks.of(top)
        let teams = store.teamsNow(leagueKey) ?? []
        return VStack(spacing: 0) {
            ForEach(Array(top.enumerated()), id: \.element.id) { i, p in
                LeaderRow(leagueKey: leagueKey, player: p, rank: ranks[i], crests: LeaderCrest.urls(p, teams))
            }
            // b39: always five rows tall (a shorter list never shrinks the card).
            if top.count < LeadersMetrics.rows { Color.clear.frame(height: CGFloat(LeadersMetrics.rows - top.count) * LeadersMetrics.row) }
        }
        .transaction { $0.animation = nil }
    }
}

/// Competition ranking over the shown list: ties share a rank and the next rank skips (1, 1, 1, 4, 4).
enum LeaderRanks {
    static func of(_ list: [CentrePlayer]) -> [Int] {
        var out: [Int] = []
        for (i, p) in list.enumerated() {
            if i > 0, list[i - 1].value == p.value { out.append(out[i - 1]) } else { out.append(i + 1) }
        }
        return out
    }
}

/// Build 27: the club's crest from the league's team list (the same ESPN crests the fixtures draw), matched by name,
/// then FotMob's crest for the club id the leaders feed gives.
enum LeaderCrest {
    static func urls(_ p: CentrePlayer, _ teams: [TeamInfo]) -> [URL] {
        var out: [URL] = []
        if let name = p.team, let t = match(name, teams), let u = t.logoURL { out += TeamLogo.candidates(u) }
        if let id = p.teamId, let u = FMCrest.url(id) { out.append(u) }
        return out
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
}

/// One compact leader row. Opens the player's page by his source id; a row without one is plain text.
private struct LeaderRow: View {
    let leagueKey: String
    let player: CentrePlayer
    let rank: Int
    let crests: [URL]
    @Environment(Router.self) private var router

    private var hasId: Bool { TeamOverviewCards.isSourceId(player.id) }

    var body: some View {
        if hasId {
            Button { open() } label: { content }.buttonStyle(PressableRowStyle())
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 9) {
            Text("\(rank)").font(.rounded(13, .bold)).monospacedDigit().foregroundStyle(Theme.secondary).frame(width: 19.5)
            avatar
            VStack(alignment: .leading, spacing: 0) {
                Text(player.name).font(.rounded(15, .semibold)).lineLimit(1)
                if let t = player.team { Text(t).font(.rounded(13, .regular)).foregroundStyle(Theme.secondary).lineLimit(1) }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(Int(player.value))").font(.num(17, .bold)).monospacedDigit()
                if let m = player.matches { Text(L.f("in %d games", m)).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary).lineLimit(1) }
            }
        }
        .frame(height: LeadersMetrics.row)
        .contentShape(Rectangle())
    }

    private var avatar: some View {
        PPFace(urls: CentrePhoto.url(player.id).map { [$0] } ?? [], name: player.name, size: LeadersMetrics.avatar)
            .overlay(alignment: .bottomTrailing) {
                if !crests.isEmpty {
                    CachedImage(urls: crests, maxPixel: 48) { Color.clear }
                        .frame(width: 13, height: 13)
                        .offset(x: 3, y: 3)
                }
            }
    }

    private func open() {
        Haptics.tap()
        router.push(PlayerRef(leagueKey: leagueKey, athleteId: "fm" + player.id, name: player.name, fmId: player.id))
    }
}

/// Same height as the loaded card (header, toggle, five rows) so nothing below moves when it fills in.
private struct LeadersPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 7.5) {
            SkeletonBlock(width: 126, height: 16.5).frame(height: 22, alignment: .leading)
            SkeletonBlock(width: 200, height: 24).frame(maxWidth: .infinity).frame(height: LeadersMetrics.toggle)
            VStack(spacing: 0) {
                ForEach(0..<LeadersMetrics.rows, id: \.self) { i in
                    HStack(spacing: 9) {
                        SkeletonBlock(width: 12, height: 11).frame(width: 19.5)
                        Circle().fill(Color.white.opacity(0.08)).frame(width: LeadersMetrics.avatar, height: LeadersMetrics.avatar)
                        SkeletonBlock(width: i % 2 == 0 ? 120 : 90, height: 11)
                        Spacer()
                        SkeletonBlock(width: 18, height: 13)
                    }
                    .frame(height: LeadersMetrics.row)
                }
            }
        }
        .card()
        .accessibilityHidden(true)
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
    @State private var gaveUp = false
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
                // b34 (owner: no repeats): honours live in the Trophies tab only.
            } else if CentreStore.supports(leagueKey), !gaveUp {
                // b37 (owner recording 00:31, Monterrey): a skeleton at most ~6 s; no answer (the source has no
                // centre for this club) leaves nothing, never a grey card that never fills.
                SkeletonCard(lines: 3)
            }
        }
        .task { await CentreStore.shared.loadTeam(leagueKey, name: teamName) }
        .task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled, c == nil { gaveUp = true }
        }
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
            V2CardHeader(symbol: "chart.line.uptrend.xyaxis", tint: Theme.brand, title: L.s("Form & trends"), trailing: L.s("newest → oldest"))
            // b38 (owner style B): the club's last five as tiles, newest first, own score first; each opens its game.
            FormTeamTiles(name: TeamNames.display(teamName), logo: teamLogo, lines: FormLines.make(team: c.last10), showPoints: true) { l in
                let g = FormLines.newest(team: c.last10)
                if l.id < g.count { Links.game(date: g[l.id].date, team: teamName, opponent: g[l.id].opponent, leagueKey: leagueKey, store: store, router: router) }
            }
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
                    CachedImage(urls: photo.map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 32.5)) { Circle().fill(Color.white.opacity(0.08)) }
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
            CachedImage(urls: CentrePhoto.url(id).map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 46.5)) { Circle().fill(color.opacity(0.4)) }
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
