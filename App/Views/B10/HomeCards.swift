import SwiftUI

// MARK: - Home X1 (approved 2026-11-29, i20-play X1): Your Players + My Teams on top of the day card

/// Followed players: photo, club and today's game, a tap opens the profile; "+ Add" leads to My Players.
struct YourPlayersCard: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        let players = store.prefs.followedPlayers
        VStack(alignment: .leading, spacing: 12) {
            Button { router.go(.myPlayers) } label: {
                HStack(spacing: 8) {
                    Glyph(name: "follow", size: 18).foregroundStyle(DS.champagne)
                    Text(L.s("Your Players")).font(.system(size: 18, weight: .bold)).foregroundStyle(DS.pearl)
                    Text("\(players.count)").font(.num(12, .bold)).foregroundStyle(DS.champagne)
                        .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                        .background(Capsule().fill(DS.champagne.opacity(0.16)))
                    Spacer()
                    Glyph(name: "chev", size: 15).foregroundStyle(DS.slate)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(players) { p in card(p) }
                    Button { router.go(.myPlayers) } label: {
                        VStack(spacing: 8) {
                            Glyph(name: "plus", size: 22).foregroundStyle(DS.mint)
                                .frame(width: 58, height: 58)
                                .background(Circle().fill(DS.mint.opacity(0.12)))
                                .overlay(Circle().stroke(DS.mint.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])))
                            Text(L.s("Add")).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.mint)
                        }
                        .frame(width: 84)
                    }
                    .buttonStyle(PressableRowStyle())
                }
                .padding(.horizontal, 2)
            }
        }
        .padding(16)
        .background(CardBackground(tint: DS.champagne, radius: 26))
    }

    private func card(_ p: FollowedPlayer) -> some View {
        let g = store.todayGame(for: p)
        return Button { PlayerOpener.open(p, store: store, router: router) } label: {
            VStack(spacing: 6) {
                PlayerAvatar(player: p, size: 62, ring: g?.isLive == true ? DS.coral : DS.champagne.opacity(0.6))
                    .overlay(alignment: .bottomTrailing) {
                        if g?.isLive == true {
                            Circle().fill(DS.coral).frame(width: 13, height: 13).overlay(Circle().stroke(DS.night, lineWidth: 2))
                        }
                    }
                Text(p.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(DS.pearl)
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                    .frame(height: 34, alignment: .top)
                Text(line(p, g)).font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(g?.isLive == true ? DS.coralText : DS.slate)
                    .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
            }
            .frame(width: 104)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }

    private func line(_ p: FollowedPlayer, _ g: Game?) -> String {
        guard let g else { return p.team.map(TeamNames.display) ?? "" }
        if store.scoreHidden(g) { return g.isLive ? L.s("Live") : GameText.time(g.date) }
        if g.isLive || g.state == .post {
            return "\(g.leftSide?.score ?? "0")–\(g.rightSide?.score ?? "0") · " + (g.isLive ? (LiveClock.text(g, at: Date()) ?? GameText.status(g)) : L.s("FT"))
        }
        return L.s("Today") + " " + GameText.time(g.date)
    }
}

/// Followed teams: place in the table, the next game with a countdown, and the last five results.
struct MyTeamsSummaryCard: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    /// Build 10: inside the My Teams page on a day without games — no card chrome and no header, every followed team,
    /// each with its next game + countdown and its last result.
    var embedded = false

    var body: some View {
        let teams = Array(store.prefs.followedTeams.prefix(embedded ? 12 : 4))
        VStack(alignment: .leading, spacing: 4) {
            if embedded {
                Text(L.s("Next and last games")).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            } else {
            Button { router.go(.myTeams) } label: {
                HStack(spacing: 8) {
                    Glyph(name: "star_on", size: 18).foregroundStyle(DS.champagne)
                    Text(L.s("My Teams")).font(.system(size: 18, weight: .bold)).foregroundStyle(DS.pearl)
                    Text("\(store.prefs.followedTeams.count)").font(.num(12, .bold)).foregroundStyle(DS.champagne)
                        .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                        .background(Capsule().fill(DS.champagne.opacity(0.16)))
                    Spacer()
                    Glyph(name: "chev", size: 15).foregroundStyle(DS.slate)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.bottom, 6)
            }
            ForEach(Array(teams.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Rectangle().fill(DS.separator).frame(height: 1) }
                row(t)
            }
        }
        .padding(embedded ? EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16) : EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
        .background { if !embedded { CardBackground(tint: DS.champagne, radius: 26) } }
        .task(id: teams.map(\.id).joined()) {
            await withTaskGroup(of: Void.self) { group in
                for t in teams {
                    group.addTask { await store.loadTeamPage(t.leagueKey, teamId: t.teamId) }
                    group.addTask { await store.loadStandings(t.leagueKey) }
                }
            }
        }
    }

    private func row(_ t: FollowedTeam) -> some View {
        let page = store.teamPage(t.leagueKey, t.teamId)
        let now = Date()
        let next = page?.schedule.first { $0.state == .pre && $0.date > now } ?? page?.schedule.first { $0.isLive }
        let last = (page?.schedule.filter { $0.state == .post } ?? []).suffix(5)
        return Button { router.push(TeamRef(leagueKey: t.leagueKey, teamId: t.teamId)) } label: {
            HStack(alignment: .center, spacing: 12) {
                TeamLogo(url: t.logoURL, size: 40, fallbackText: t.abbreviation).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(t.displayName).font(.system(size: 16, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                        if let st = standing(t) { Text(st).font(.num(12, .medium)).foregroundStyle(DS.slate).lineLimit(1) }
                    }
                    if let next { Text(nextLine(t, next)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.8) }
                    if !last.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(Array(last), id: \.id) { g in formChip(result(t, g)) }
                            if let l = last.last { Text(lastLine(t, l)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(DS.slate).lineLimit(1).padding(.leading, 4) }
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }
                Spacer(minLength: 4)
                if let next { countdown(next) }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }

    private func standing(_ t: FollowedTeam) -> String? {
        guard let table = store.standings[t.leagueKey]?.first(where: { tb in tb.rows.contains { $0.teamId == t.teamId } }),
              let r = table.rows.first(where: { $0.teamId == t.teamId }) else { return nil }
        let pts = table.columns.firstIndex(of: "PTS").flatMap { r.values[safe: $0] }
        return pts.map { L.f("%@ · %@ pts", Ordinal.text(r.rank), $0) } ?? Ordinal.text(r.rank)
    }

    private func opponent(_ t: FollowedTeam, _ g: Game) -> Competitor? { g.competitors.first { $0.id != t.teamId } }

    private func nextLine(_ t: FollowedTeam, _ g: Game) -> String {
        let opp = opponent(t, g)
        let home = g.home?.id == t.teamId
        let vs = (home ? L.s("vs") : L.s("at")) + " " + (opp?.displayShort ?? "")
        let when = Calendar.current.isDateInToday(g.date) ? L.s("Today") + " " + GameText.time(g.date) : GameText.dayTime(g.date)
        return [vs, when, LeagueCatalog.league(g.leagueKey)?.name(L.language)].compactMap { $0 }.joined(separator: " · ")
    }

    enum Result { case w, d, l }

    private func result(_ t: FollowedTeam, _ g: Game) -> Result {
        guard let me = g.competitors.first(where: { $0.id == t.teamId }), let opp = opponent(t, g) else { return .d }
        if me.isWinner == true { return .w }
        if opp.isWinner == true { return .l }
        let a = Int(me.score ?? "") ?? 0, b = Int(opp.score ?? "") ?? 0
        return a > b ? .w : (a < b ? .l : .d)
    }

    private func formChip(_ r: Result) -> some View {
        let (txt, col): (String, Color) = {
            switch r {
            case .w: return (L.s("W"), DS.mint)
            case .d: return (L.s("D"), DS.mist)
            case .l: return (L.s("L"), DS.coralText)
            }
        }()
        return Text(txt).font(.system(size: 10.5, weight: .heavy)).foregroundStyle(col)
            .frame(width: 18, height: 18)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(col.opacity(0.16)))
    }

    private func lastLine(_ t: FollowedTeam, _ g: Game) -> String {
        guard let me = g.competitors.first(where: { $0.id == t.teamId }), let opp = opponent(t, g) else { return "" }
        let r = result(t, g)
        let letter = r == .w ? L.s("W") : (r == .l ? L.s("L") : L.s("D"))
        return L.s("Last:") + " " + letter + " \u{2066}\(me.score ?? "0")–\(opp.score ?? "0")\u{2069} " + opp.displayShort
    }

    private func countdown(_ g: Game) -> some View {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: g.date)).day ?? 0
        return VStack(spacing: 0) {
            if g.isLive {
                LiveCapsule(text: L.s("Live"), size: 12)
            } else if days <= 0 {
                // Kick-off today: a ticking countdown ("2:14:05"), refreshed every second while on screen.
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let left = max(0, Int(g.date.timeIntervalSince(ctx.date)))
                    Text(left > 0 ? String(format: "%d:%02d:%02d", left / 3600, left % 3600 / 60, left % 60) : GameText.time(g.date))
                        .font(.num(15, .bold)).foregroundStyle(DS.pearl).monospacedDigit()
                }
                Text(L.s("Today")).font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.slate)
            } else {
                Text("\(days)").font(.num(20, .bold)).foregroundStyle(DS.pearl)
                Text(days == 1 ? L.s("day") : L.s("days")).font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.slate)
            }
        }
        .frame(minWidth: 44)
    }
}

/// "1st", "2nd", "3rd" (English) / "الأول"-free plain number in Arabic ("3").
enum Ordinal {
    static func text(_ n: Int) -> String {
        if L.isArabic { return "#\(n)" }
        let suffix: String
        switch (n % 100, n % 10) {
        case (11...13, _): suffix = "th"
        case (_, 1): suffix = "st"
        case (_, 2): suffix = "nd"
        case (_, 3): suffix = "rd"
        default: suffix = "th"
        }
        return "\(n)\(suffix)"
    }
}
