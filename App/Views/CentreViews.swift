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
                            TeamLogo(url: first.teamId.flatMap { FMCrest.url($0) }, size: 21.5, fallbackText: "")
                                .padding(3.5).background(Circle().fill(Color.black.opacity(0.75)))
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
                                TeamLogo(url: p.teamId.flatMap { FMCrest.url($0) }, size: 14.5, fallbackText: "")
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
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    private var c: TeamCentre? { CentreStore.shared.team(leagueKey, teamName) }

    var body: some View {
        VStack(spacing: 12.5) {
            if let c {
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
                // Build 19 (P0): the injury list's id is the roster id; fall back to the squad by name or shirt when it is missing.
                let rid = p.id.isEmpty ? (c.players.first(where: { $0.name == p.name || ($0.number != nil && $0.number == p.number) })?.id ?? "") : p.id
                let photo = CentrePhoto.url(rid)
                Button { router.push(PlayerRef(leagueKey: leagueKey, athleteId: "fm" + rid, name: p.name, fmId: rid.isEmpty ? nil : rid, photo: photo)) } label: {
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
                .buttonStyle(PressableRowStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func topScorer(_ n: String, id: String?, goals: Int, assists: Int) -> some View {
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
