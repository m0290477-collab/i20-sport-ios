import SwiftUI

// MARK: - Preview tab (build 12)
//
// Every upcoming game (all sports) opens on Preview, inline on one tab: kick-off countdown + venue, form (last 5)
// and the head-to-head summary, the table positions of both sides, key players and, for football, the predicted or
// confirmed lineups. Every card is built from data already on the page; a card with nothing to show is left out.

/// Build 19 (review #2): Equatable, so a poll that brings the same data never rebuilds the tab. The countdown
/// ticks inside its own `Ticking` label.
struct PreviewTab: View, Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.game.id == b.game.id && a.game.state == b.game.state && a.game.date == b.game.date && a.game.competitors == b.game.competitors
            && a.mc == b.mc && a.detail == b.detail && a.gaveUp == b.gaveUp && a.offline == b.offline
            && a.homeColor == b.homeColor && a.awayColor == b.awayColor
    }
    let game: Game
    let mc: MatchCenterData?
    let detail: GameDetail?
    let gaveUp: Bool
    let homeColor: Color
    let awayColor: Color
    let offline: Bool

    var body: some View {
        VStack(spacing: 12.5) {
            KickoffCard(game: game, info: mc?.info)
            // Rest-gaps (baseball): the probable starting pitchers, from the summary's own probables.
            if game.sport == .baseball, let probs = detail?.probables, !probs.isEmpty {
                ProbablesCard(game: game, probables: probs)
            }
            // b34 (owner: no repeats): head-to-head lives only in the H2H tab and the table only in the Table tab.
            // Build 14 (owner items 2 + 3): what each side plays for + the runs they bring in.
            if game.sport.isTeamSport, game.competitors.count == 2 { StakesCard(game: game, detail: detail) }
            KeyPlayersCard(game: game, mc: mc, detail: detail, homeColor: homeColor, awayColor: awayColor)
            if let m = mc, !m.insights.isEmpty { InsightsCard(game: game, insights: m.insights) }
            if game.sport == .soccer, let p = detail?.oddsProbs, p.count == 3 {
                WinProb1X2Card(game: game, probs: p, homeColor: homeColor, awayColor: awayColor)
            }
            // nba-gaps: the summary's injury lists (US sports — soccer uses the match centre's grids).
            if game.sport != .soccer, let injuries = detail?.injuries, !injuries.isEmpty {
                InjuryListCard(game: game, injuries: injuries)
            }
            // nba-gaps odds: the feed's pickcenter line — only when the summary carries one, never invented.
            // b40 (audit): off — spread / money lines with the bookmaker's name break the owner's standing rules
            // (no betting odds, 2026-11-29; no source names in the UI). The card is kept, not shown.
            if OddsCard.enabled, game.sport != .soccer, let odds = detail?.odds {
                OddsCard(game: game, odds: odds)
            }
            // b34 (owner: no repeats): predicted / confirmed lineups live only in the Lineups tab.
        }
    }
}

// MARK: kick-off countdown + venue

struct KickoffCard: View {
    let game: Game
    let info: MCInfo?

    private var venue: String? { info?.venue ?? game.venue }
    private var place: String? {
        [info?.city, info?.country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ").nilIfEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            // Build 20 (owner 11:00): title, then the date on its own line; a live Days · Hours · Minutes · Seconds
            // countdown that ticks every second (digits roll).
            HStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.amber.opacity(0.2)).frame(width: 28.5, height: 28.5)
                    .overlay(I20Icon("clock", size: 12.5, weight: .bold).foregroundStyle(DS.amber))
                VStack(alignment: .leading, spacing: 1) {
                    Text(game.sport == .soccer ? L.s("Kick-off") : L.s("Starts")).font(.rounded(20, .heavy)).lineLimit(1)
                    Text(GameText.dayTime(game.date)).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                CountdownBlocks(target: game.date, now: ctx.date)
            }
            // Build 24 (owner): match reminders, 15 minutes / 1 hour before.
            if game.state == .pre { MatchReminderRow(game: game) }
            if let venue, !venue.isEmpty {
                HStack(spacing: 9) {
                    I20Icon("mappin.and.ellipse", size: 13.5, weight: .bold).foregroundStyle(DS.mint)
                        .frame(width: 27, height: 27).background(Circle().fill(DS.mint.opacity(0.16)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(venue).font(.rounded(16, .bold)).foregroundStyle(DS.pearl).lineLimit(2).minimumScaleFactor(0.8)
                        let sub = [place, info?.capacity.map { L.f("%@ seats", KickoffCard.grouped($0)) }].compactMap { $0 }.joined(separator: " · ")
                        if !sub.isEmpty { Text(sub).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8) }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(tint: DS.amber.opacity(0.35))
    }

    static func grouped(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = L.language.locale
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    /// ("2d", "04:12:09") / (nil, "04:12:09") / (nil, "Starting now").
    static func parts(to d: Date, now: Date) -> (days: String?, clock: String) {
        let s = Int(d.timeIntervalSince(now))
        guard s > 0 else { return (nil, L.s("Starting now")) }
        let days = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60, sec = s % 60
        return (days > 0 ? L.f("%dd", days) : nil, String(format: "%02d:%02d:%02d", h, m, sec))
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

// MARK: table positions

struct TablePositionsCard: View {
    let game: Game
    let detail: GameDetail?
    let homeColor: Color
    let awayColor: Color

    private struct Row: Identifiable { let id: String; let rank: Int; let name: String; let logo: URL?; let played: String?; let points: String?; let color: Color; let pointsLabel: String }

    private var rows: (String, [Row])? {
        let ids = game.competitors.map(\.id)
        guard let t = detail?.standings.first(where: { tb in ids.allSatisfy { id in tb.rows.contains { $0.teamId == id } } })
                ?? detail?.standings.first(where: { tb in tb.rows.contains { ids.contains($0.teamId) } }) else { return nil }
        func col(_ names: [String]) -> Int? { t.columns.firstIndex { names.contains($0.uppercased()) } }
        let gp = col(["GP", "P", "PL", "MP"]), pts = col(["PTS", "P TS", "PCT", "W-L"])
        let out: [Row] = game.competitors.compactMap { c in
            guard let r = t.rows.first(where: { $0.teamId == c.id }) else { return nil }
            let color = c.id == game.home?.id ? homeColor : awayColor
            return Row(id: c.id, rank: r.rank, name: c.displayShort, logo: c.logoURL,
                       played: gp.flatMap { $0 < r.values.count ? r.values[$0] : nil },
                       points: pts.flatMap { $0 < r.values.count ? r.values[$0] : nil }, color: color,
                       pointsLabel: pts.map { L.s(t.columns[$0].uppercased()) } ?? L.s("PTS"))
        }.sorted { $0.rank < $1.rank }
        // Build 19: the data's own table title can name another competition (a Championship game titled
        // "English Premier League Standings"): show the game's own competition; keep group/conference names.
        let own = LeagueCatalog.league(game.leagueKey)?.name(L.language)
        let sub = ["group", "conference", "division", "pool"].contains { t.name.lowercased().contains($0) }
        let title = sub ? t.name.replacingOccurrences(of: " Standings", with: "") : (own ?? t.name.replacingOccurrences(of: " Standings", with: ""))
        return out.isEmpty ? nil : (title, out)
    }

    var body: some View {
        if let r = rows {
            let name = r.0, rs = r.1
            VStack(alignment: .leading, spacing: 9) {
                V2CardHeader(symbol: "list.number", tint: DS.sky, title: L.s("Table"), trailing: name)
                ForEach(rs) { r in
                    NavigationLink(value: TeamRef(leagueKey: game.leagueKey, teamId: r.id)) {
                    HStack(spacing: 10.5) {
                        Text("\(r.rank)").font(.num(22, .heavy)).foregroundStyle(DS.pearl).frame(width: 36, alignment: .leading)
                        TeamLogo(url: r.logo, size: 27, sport: game.sport)
                        Text(r.name).font(.rounded(16, .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 6)
                        if let p = r.played { stat(p, L.s("GP")) }
                        if let p = r.points { stat(p, r.pointsLabel) }
                    }
                    .padding(.vertical, 5.5).padding(.horizontal, 9)
                    .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(r.color.opacity(0.14)))
                    .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack(spacing: 0) {
            Text(v).font(.num(16, .bold)).foregroundStyle(DS.pearl).monospacedDigit()
            Text(t).font(.rounded(10.5, .semibold)).foregroundStyle(Theme.tertiary)
        }
        .frame(minWidth: 32.5)
    }
}

// MARK: key players

struct KeyPlayersCard: View {
    let game: Game
    let mc: MatchCenterData?
    let detail: GameDetail?
    let homeColor: Color
    let awayColor: Color
    @State private var showAll = false
    struct Pick: Identifiable, Hashable { var id: String { name + line }; let name: String; let line: String; let photo: URL?; let team: String; var ref: PlayerRef? = nil }

    /// Build 42 (owner IMG_9193a: 1 pick vs 2, different stats per side): US sports show the SAME categories for both
    /// sides — the ones both teams list, in the left team's order (Points, Rebounds, Assists …), at most three.
    private var sharedCategories: [String] {
        guard game.sport != .soccer, let ls = detail?.leaders, let l = game.leftSide, let r = game.rightSide else { return [] }
        let lt = (ls[l.id] ?? []).map(\.title), rt = Set((ls[r.id] ?? []).map(\.title))
        var seen = Set<String>()
        return Array(lt.filter { rt.contains($0) && seen.insert($0).inserted }.prefix(3))
    }

    private func picks(_ c: Competitor?, side: MCSide?) -> [Pick] {
        guard let c else { return [] }
        var out: [Pick] = []
        if game.sport != .soccer, let ls = detail?.leaders?[c.id] {
            let cats = sharedCategories
            let chosen: [KeyLeader] = cats.isEmpty ? Array(ls.prefix(2)) : cats.compactMap { t in ls.first { $0.title == t } }
            for l in chosen {
                let line = LeaderLine.parse(l.value, title: l.title)
                let shown = [line.headline, line.unit].compactMap { $0 }.joined(separator: " ")
                out.append(Pick(name: l.name, line: [L.s(l.title), shown].filter { !$0.isEmpty }.joined(separator: " · "), photo: l.headshot, team: c.id,
                                ref: l.athleteId.map { PlayerRef(leagueKey: game.leagueKey, athleteId: $0, name: l.name, photo: l.headshot) }))
            }
            return out
        }
        if game.sport == .soccer {
            if let t = CentreStore.shared.team(game.leagueKey, c.name), let n = t.topScorerName, let g = t.topScorerGoals, g > 0 {
                out.append(Pick(name: n, line: Plural.goals(g) + (t.topScorerAssists.map { $0 > 0 ? " · " + Plural.assists($0) : "" } ?? ""),
                                photo: CentrePhoto.url(t.topScorerId), team: c.id,
                                ref: t.topScorerId.flatMap { $0.isEmpty ? nil : PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + $0, name: n, fmId: $0, photo: CentrePhoto.url($0)) }))
            }
            // Then the most valuable starter of the predicted / confirmed lineup.
            if let s = side?.starters.filter({ p in !out.contains { $0.name == p.name } }).max(by: { ($0.value ?? 0) < ($1.value ?? 0) }), (s.value ?? 0) > 0 {
                out.append(Pick(name: s.name, line: s.pos.map { L.s($0) } ?? L.s("Key player"), photo: CentrePhoto.url(s.id), team: c.id,
                                ref: s.id.hasPrefix("n|") ? nil : PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + s.id, name: s.name, fmId: s.id, photo: CentrePhoto.url(s.id))))
            }
        }
        var seen = Set<String>()
        return Array(out.filter { seen.insert($0.name).inserted }.prefix(2))
    }

    var body: some View {
        // Build 42 (owner IMG_9193a): left / right follow the game header (home first in football, away first in US sports).
        let leftIsHome = game.homeFirst
        let h = picks(game.leftSide, side: leftIsHome ? mc?.home : mc?.away), a = picks(game.rightSide, side: leftIsHome ? mc?.away : mc?.home)
        if !h.isEmpty || !a.isEmpty {
            VStack(alignment: .leading, spacing: 10.5) {
                V2CardHeader(symbol: "star.fill", tint: DS.champagne, title: L.s("Key players"))
                HStack(alignment: .top, spacing: 9) {
                    column(game.leftSide, h, leftIsHome ? homeColor : awayColor)
                    column(game.rightSide, a, leftIsHome ? awayColor : homeColor)
                }
                .environment(\.layoutDirection, .leftToRight)
                // nfl-gaps: the card stays a two-pick glance; every category and athlete the feed listed
                // is one tap away in the full leaders sheet.
                if game.sport != .soccer, let leaders = detail?.leaders, leaders.values.reduce(0, { $0 + $1.count }) > h.count + a.count {
                    // Build 42 (standing rule: no sheets): the full leaders open as a pushed page.
                    NavigationLink(value: GameLeadersRoute(game: game, leaders: leaders)) {
                        HStack(spacing: 5) {
                            Text(L.s("All leaders")).font(.rounded(13.5, .bold)).foregroundStyle(Theme.brand)
                            I20Icon("chevron.right", size: 10, weight: .bold).foregroundStyle(Theme.brand).flipsForRightToLeftLayoutDirection(true)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(tint: DS.champagne.opacity(0.25))
            .task {
                guard game.sport == .soccer, let hn = game.home?.name, let an = game.away?.name else { return }
                async let x: Void = CentreStore.shared.loadTeam(game.leagueKey, name: hn)
                async let y: Void = CentreStore.shared.loadTeam(game.leagueKey, name: an)
                _ = await (x, y)
            }
        }
    }

    private func column(_ c: Competitor?, _ ps: [Pick], _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5.5) {
                TeamLogo(url: c?.logoURL, size: 18, fallbackText: c?.abbreviation ?? "", sport: game.sport)
                Text(c?.displayShort ?? "").font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            ForEach(ps) { p in
                PlayerLink(ref: p.ref) {
                HStack(spacing: 9) {
                    CachedImage(urls: p.photo.map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 39.5)) {
                        Text(String(p.name.prefix(1))).font(.rounded(16, .heavy)).foregroundStyle(DS.pearl.opacity(0.6))
                            .frame(maxWidth: .infinity, maxHeight: .infinity).background(color.opacity(0.25))
                    }
                    .frame(width: 39.5, height: 39.5).clipShape(Circle())
                    .overlay(Circle().strokeBorder(color.opacity(0.7), lineWidth: 1.2))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.name).font(.rounded(14, .bold)).foregroundStyle(DS.pearl).lineLimit(2).minimumScaleFactor(0.75)
                        Text(p.line).font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(2).minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}


/// Build 20: D · H · M · S blocks with labels; digits roll as they change. Past kick-off: "Starting now".
struct CountdownBlocks: View {
    let target: Date
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let t = max(0, Int(target.timeIntervalSince(now)))
        if t == 0 {
            Text(L.s("Starting now")).font(.num(26, .heavy)).foregroundStyle(DS.pearl)
        } else {
            let d = t / 86400, h = (t % 86400) / 3600, m = (t % 3600) / 60, sec = t % 60
            HStack(spacing: 7) {
                block(d, L.s("Days"), accent: true)
                block(h, L.s("Hours"))
                block(m, L.s("Minutes"))
                block(sec, L.s("Seconds"))
            }
            .environment(\.layoutDirection, .leftToRight)
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: t)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L.f("Starts in %d days %d hours %d minutes", d, h, m))
        }
    }
    private func block(_ v: Int, _ label: String, accent: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(String(format: "%02d", v)).font(.num(30, .heavy)).monospacedDigit()
                .foregroundStyle(accent ? DS.amber : DS.pearl)
                .contentTransition(.numericText(countsDown: true))
            Text(label).font(.rounded(11, .semibold)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

/// nba-gaps: the summary's own injury lists (US sports), per team.
/// Build 42 (owner IMG_9191 / 14:34): redesigned on the shared injuries look (Injuries42.swift) — teams in header
/// order, worst status first, translated severity pills, "Back ~Dec 14" when the source gives a date, a small legend.
struct InjuryListCard: View {
    let game: Game
    let injuries: [TeamInjuries]

    var body: some View {
        let ordered = [game.leftSide, game.rightSide].compactMap { c in c.flatMap { t in injuries.first { $0.teamId == t.id } } }
            + injuries.filter { t in !game.competitors.contains { $0.id == t.teamId } }
        let all = ordered.flatMap { $0.entries.map { InjuryStatus.from($0.status) } }
        VStack(alignment: .leading, spacing: 8) {
            V2CardHeader(symbol: "cross.case.fill", tint: Theme.live, title: L.s("Injuries"))
            ForEach(ordered) { t in
                let team = game.competitors.first { $0.id == t.teamId }
                let color = Color(hex: TeamColor.usable(team?.colorHex, team?.altColorHex))
                VStack(alignment: .leading, spacing: 2) {
                    InjuryTeamHeader(logo: team?.logoURL, abbreviation: team?.abbreviation ?? "", name: team?.displayShort ?? "", count: t.entries.count)
                    ForEach(t.entries.sorted { InjuryStatus.from($0.status).severity < InjuryStatus.from($1.status).severity }) { e in
                        let row = InjuryRow42(name: e.name, status: InjuryStatus.from(e.status), what: InjuryText.what(e.detail), back: InjuryText.back(e.returnDate)) {
                            BoxHeadshot(url: e.headshot, jersey: nil, color: color)
                        }
                        // Owner rule: a player opens his page by source id; a row without one stays plain text.
                        if e.id.allSatisfy(\.isNumber), !e.id.isEmpty {
                            PlayerLink(ref: PlayerRef(leagueKey: game.leagueKey, athleteId: e.id, name: e.name, photo: e.headshot)) { row }
                        } else { row }
                    }
                }
                if t.id != ordered.last?.id { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 2) }
            }
            InjuryLegend(statuses: all)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// nba-gaps odds: the one pickcenter line from the summary (spread, total, money lines) with its
/// provider named. Absent entirely when the feed carries no line for the game.
struct OddsCard: View {
    /// b40: betting lines stay hidden (owner rule: no betting odds anywhere).
    static let enabled = false
    let game: Game
    let odds: GameOdds

    private func ml(_ v: Int?) -> String? { v.map { $0 > 0 ? "+\($0)" : "\($0)" } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "chart.line.uptrend.xyaxis", tint: DS.champagne, title: L.s("Odds"), trailing: odds.provider)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7.5), GridItem(.flexible(), spacing: 7.5)], spacing: 7.5) {
                if let d = odds.details { tile(L.s("Spread"), d) }
                if let ou = odds.overUnder { tile(L.s("Total"), ou.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(ou))" : "\(ou)") }
                if let a = ml(odds.awayMoneyLine), let h = ml(odds.homeMoneyLine) {
                    tile(L.s("Moneyline"), "\(game.away?.abbreviation ?? "") \(a) · \(game.home?.abbreviation ?? "") \(h)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func tile(_ t: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 3.0) {
            Text(t).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            Text(v).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
        .padding(10.5)
        .background(RoundedRectangle(cornerRadius: 14.5, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

// MARK: - All leaders (nfl-gaps)

/// Every leader category and athlete the summary carried, grouped by team then category — the full list
/// behind the Preview card's two-pick glance.
struct LeadersSheet: View {
    let game: Game
    let detail: GameDetail?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(game.competitors) { c in
                        if let ls = detail?.leaders?[c.id], !ls.isEmpty {
                            LeadersTeamCard(game: game, team: c, leaders: ls)
                        }
                    }
                }
                .padding(14)
            }
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle(L.s("Game leaders"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.s("Done")) { dismiss() }
                }
            }
        }
        .presentationBackground(DS.s2)
    }
}

/// One team's block in the All-leaders sheet: grouped by category, its own view for the type checker.
private struct LeadersTeamCard: View {
    let game: Game
    let team: Competitor
    let leaders: [KeyLeader]
    private var cats: [String] {
        var seen = Set<String>(); var out: [String] = []
        for l in leaders where !seen.contains(l.title) { seen.insert(l.title); out.append(l.title) }
        return out
    }
    private func rows(_ cat: String) -> [KeyLeader] { leaders.filter { $0.title == cat } }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                TeamLogo(url: team.logoURL, size: 21, fallbackText: team.abbreviation, sport: game.sport)
                Text(team.displayName).font(.rounded(16.5, .heavy)).lineLimit(1)
            }
            ForEach(cats, id: \.self) { cat in
                LeadersCategory(title: cat, rows: rows(cat), refFor: leaderRef)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
    func leaderRef(_ l: KeyLeader) -> PlayerRef? {
        guard let a = l.athleteId else { return nil }
        return PlayerRef(leagueKey: game.leagueKey, athleteId: a, name: l.name, photo: l.headshot)
    }
}

/// One leader line in the All-leaders sheet, its own view so the sheet's builder stays type-checkable.
private struct LeaderSheetRow: View {
    let leader: KeyLeader
    let ref: PlayerRef?
    var body: some View {
        PlayerLink(ref: ref) { row }
    }
    private var initial: some View {
        let t: Text = Text(String(leader.name.prefix(1)))
        return t.font(.rounded(13, .heavy)).foregroundStyle(DS.pearl.opacity(0.6))
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white.opacity(0.08))
    }
    private var photoURLs: [URL] { leader.headshot.map { [$0] } ?? [] }
    private var row: some View {
        HStack(spacing: 9) {
            CachedImage(urls: photoURLs, contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 30)) { initial }
                .frame(width: 30, height: 30).clipShape(Circle())
            Text(leader.name).font(.rounded(14, .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            Text(leader.value).font(.num(13.5, .bold)).monospacedDigit().foregroundStyle(Theme.brand)
        }
        .contentShape(Rectangle())
    }
}

private struct LeadersCategory: View {
    let title: String
    let rows: [KeyLeader]
    let refFor: (KeyLeader) -> PlayerRef?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L.s(title)).font(.rounded(12.5, .heavy)).foregroundStyle(Theme.secondary)
            ForEach(rows) { (l: KeyLeader) in
                LeaderSheetRow(leader: l, ref: refFor(l))
            }
        }
    }
}
