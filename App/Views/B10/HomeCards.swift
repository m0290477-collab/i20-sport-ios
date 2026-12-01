import SwiftUI

// MARK: - My Teams page: followed teams' next and last games (Home cards removed in build 18)

/// Followed teams: place in the table, the next game with a countdown, and the last five results.
struct MyTeamsSummaryCard: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    /// Inside the My Teams page on a day without games: every followed team, each with its next game + countdown
    /// and its last results. Build 18: no longer a Home card (owner), so this is its only form.
    var body: some View {
        let teams = Array(store.prefs.followedTeams.prefix(12))
        VStack(alignment: .leading, spacing: 3.5) {
            Text(L.s("Next and last games")).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 3.5)
            ForEach(Array(teams.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Rectangle().fill(DS.separator).frame(height: 1) }
                row(t)
            }
        }
        .padding(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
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
            HStack(alignment: .center, spacing: 10.5) {
                TeamLogo(url: t.logoURL, size: 36, fallbackText: t.abbreviation).frame(width: 39.5, height: 39.5)
                VStack(alignment: .leading, spacing: 3.0) {
                    HStack(spacing: 5.5) {
                        Text(t.displayName).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                        if let st = standing(t) { Text(st).font(.num(12, .medium)).foregroundStyle(DS.slate).lineLimit(1) }
                    }
                    if let next { Text(nextLine(t, next)).font(.system(size: 11.0, weight: .medium)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.8) }
                    if !last.isEmpty {
                        HStack(spacing: 3.5) {
                            ForEach(Array(last), id: \.id) { g in formChip(result(t, g)) }
                            if let l = last.last { Text(lastLine(t, l)).font(.system(size: 10.0, weight: .medium)).foregroundStyle(DS.slate).lineLimit(1).padding(.leading, 3.5) }
                        }
                        .environment(\.layoutDirection, .leftToRight)
                    }
                }
                Spacer(minLength: 4)
                if let next { countdown(next) }
            }
            .padding(.vertical, 9)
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
            case .w: return (L.s("W"), ResultTone.winColor)
            case .d: return (L.s("D"), ResultTone.drawColor)
            case .l: return (L.s("L"), ResultTone.lossColor)
            }
        }()
        // Build 25 (owner IMG_9066): solid result chips in the app-wide W / L / D colours.
        return Text(txt).font(.system(size: 10, weight: .heavy)).foregroundStyle(DS.night)
            .frame(minWidth: 17, minHeight: 17)
            .background(RoundedRectangle(cornerRadius: 4.5, style: .continuous).fill(col))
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
                LiveCapsule(text: L.s("Live"), size: 10.5)
            } else if days <= 0 {
                // Kick-off today: a ticking countdown ("2:14:05"), refreshed every second while on screen.
                Ticking(every: 1) { tickDate in
                    let left = max(0, Int(g.date.timeIntervalSince(tickDate)))
                    Text(left > 0 ? String(format: "%d:%02d:%02d", left / 3600, left % 3600 / 60, left % 60) : GameText.time(g.date))
                        .font(.num(15, .bold)).foregroundStyle(DS.pearl).monospacedDigit()
                }
                Text(L.s("Today")).font(.system(size: 10, weight: .semibold)).foregroundStyle(DS.slate)
            } else {
                Text("\(days)").font(.num(20, .bold)).foregroundStyle(DS.pearl)
                Text(days == 1 ? L.s("day") : L.s("days")).font(.system(size: 10, weight: .semibold)).foregroundStyle(DS.slate)
            }
        }
        .frame(minWidth: 39.5)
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
