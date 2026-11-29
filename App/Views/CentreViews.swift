import SwiftUI

// League leaders and team overview cards (mockups 19, 37, 38, 39, 41). Each hides itself without data.

struct LeagueLeadersCard: View {
    let leagueKey: String
    @State private var assists = false
    private var centre: LeagueCentre? { CentreStore.shared.league(leagueKey) }

    var body: some View {
        Group {
            if let c = centre, !(c.scorers.isEmpty && c.assists.isEmpty) {
                let list = Array((assists ? c.assists : c.scorers).prefix(10))
                VStack(alignment: .leading, spacing: 10) {
                    V2CardHeader(symbol: "soccerball", tint: Theme.brand, title: L.s("Top players"))
                    Segmented(items: [false, true], selection: $assists) { $0 ? L.s("Assists") : L.s("Goals") }
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                        HStack(spacing: 10) {
                            Text("\(i + 1)").font(.rounded(15, .heavy)).foregroundStyle(i == 0 ? Theme.gold : Theme.secondary).frame(width: 24)
                            CachedImage(urls: CentrePhoto.url(p.id).map { [$0] } ?? []) {
                                Circle().fill(Color.white.opacity(0.1))
                                    .overlay(Text(p.name.prefix(1)).font(.rounded(14, .bold)).foregroundStyle(.white.opacity(0.7)))
                            }
                            .frame(width: 36, height: 36).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.name).font(.rounded(16, .bold)).lineLimit(1)
                                Text([p.team, p.matches.map { L.f("%d matches", $0) }].compactMap { $0 }.joined(separator: " · "))
                                    .font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text("\(Int(p.value))").font(.num(22, .heavy)).monospacedDigit()
                        }
                        .padding(.vertical, 4)
                    }
                }
                .card()
            } else {
                // Keeps the Group non-empty so .task below actually runs.
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
        }
        .task { await CentreStore.shared.loadLeague(leagueKey) }
    }
}

struct TeamOverviewCards: View {
    let leagueKey: String
    let teamName: String
    let color: Color
    private var c: TeamCentre? { CentreStore.shared.team(leagueKey, teamName) }

    var body: some View {
        VStack(spacing: 14) {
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
        return VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "chart.line.uptrend.xyaxis", tint: Theme.brand, title: L.s("Form & trends"), trailing: L.s("Last 10"))
            HStack(spacing: 5) {
                ForEach(c.last10) { f in
                    Text(L.s(f.result)).font(.rounded(13, .heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(f.result == "W" ? Color(red: 0.13, green: 0.62, blue: 0.36) : f.result == "L" ? Color(red: 0.86, green: 0.24, blue: 0.22) : Color.white.opacity(0.25)))
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 8) {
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
        VStack(alignment: .leading, spacing: 10) {
            V2CardHeader(symbol: "mountain.2.fill", tint: Color(red: 1, green: 0.62, blue: 0.2), title: L.s("Fixture difficulty"), trailing: L.s("By table position"))
            ForEach(c.upcoming.prefix(5)) { f in
                HStack(spacing: 10) {
                    Text(f.date.map { $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "").font(.rounded(13, .semibold))
                        .foregroundStyle(Theme.tertiary).frame(width: 60, alignment: .leading)
                    Text((f.home ? "" : "@ ") + f.opponent).font(.rounded(16, .bold)).lineLimit(1)
                    if let p = f.opponentPos { Text(L.f("#%d", p)).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary) }
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(1...5, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 2).fill(i <= f.difficulty ? Self.diffColor(f.difficulty) : Color.white.opacity(0.12)).frame(width: 7, height: 16)
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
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
        VStack(alignment: .leading, spacing: 10) {
            V2CardHeader(symbol: "cross.case.fill", tint: Theme.live, title: L.s("Injuries & suspensions"),
                         trailing: c.injured.isEmpty ? nil : L.f("%d out", c.injured.count))
            if c.injured.isEmpty {
                Text(L.s("Full squad available")).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
            }
            ForEach(c.injured) { p in
                HStack(spacing: 10) {
                    Image(systemName: p.type == "suspension" ? "rectangle.portrait.fill" : "cross.fill")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(p.type == "suspension" ? Theme.live : Color(red: 1, green: 0.45, blue: 0.4))
                        .frame(width: 26, height: 26).background(Circle().fill(Color.white.opacity(0.08)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text((p.number.map { "\($0) " } ?? "") + p.name).font(.rounded(15, .bold)).lineLimit(1)
                        Text(p.expectedReturn.map { L.returnText($0) } ?? (p.type == "suspension" ? L.s("Suspended") : L.s("Injured")))
                            .font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func topScorer(_ n: String, id: String?, goals: Int, assists: Int) -> some View {
        HStack(spacing: 12) {
            CachedImage(urls: CentrePhoto.url(id).map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top) { Circle().fill(color.opacity(0.4)) }
                .frame(width: 52, height: 52).clipShape(Circle())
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
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

/// Honours with our own trophy illustrations (never the real trophy designs).
struct TeamHonoursCard: View {
    let trophies: [TeamTrophy]
    let color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "trophy.fill", tint: Theme.gold, title: L.s("Honours"), trailing: L.f("%d titles", trophies.reduce(0) { $0 + $1.won }))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(trophies) { t in
                        VStack(spacing: 6) {
                            ZStack(alignment: .topTrailing) {
                                Image(TrophyArt.image(for: t.name, sport: "soccer")).resizable().scaledToFit().frame(height: 74)
                                    .shadow(color: Theme.gold.opacity(0.25), radius: 10)
                                    .frame(width: 96)
                                Text("×\(t.won)").font(.num(13, .black)).monospacedDigit().foregroundStyle(.black)
                                    .padding(.horizontal, 6).frame(height: 20)
                                    .background(Capsule().fill(Theme.gold))
                            }
                            Text(t.name).font(.rounded(13, .bold)).lineLimit(2).multilineTextAlignment(.center).frame(width: 104, height: 34, alignment: .top)
                            if let l = t.last { Text(L.f("Last %@", l)).font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.05)))
                    }
                }
            }
        }
        .card(tint: Theme.gold.opacity(0.35))
    }
}
