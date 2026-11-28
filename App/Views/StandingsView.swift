import SwiftUI

/// League standings cards (one per conference / group) with zone markers and a legend.
struct StandingsSection: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let leagueKey: String
    let highlight: Set<String>
    var tables: [StandingsTable]? = nil   // pass to render embedded (game page) tables
    var pushTeams = false                 // inside a sheet NavigationStack: push the team page

    var body: some View {
        let list = tables ?? store.standings[leagueKey] ?? []
        VStack(spacing: 14) {
            let live = store.games(leagueKey, .today).filter(\.isLive)
            ForEach(list) { t in
                StandingsCard(table: titled(LiveTable.adjust(t, live: live, leagueKey: leagueKey), single: list.count == 1), leagueKey: leagueKey, highlight: highlight,
                              pushTeams: pushTeams, isLive: !live.isEmpty && leagueKey.hasPrefix("soccer"))
            }
        }
        .task(id: leagueKey) { if tables == nil { await store.loadStandings(leagueKey) } }
    }

    /// One-table leagues get our own title ("LaLiga Table") instead of the feed's long name.
    private func titled(_ t: StandingsTable, single: Bool) -> StandingsTable {
        guard single, let n = LeagueCatalog.league(leagueKey)?.name(L.language) else { return t }
        var c = t; c.name = L.f("%@ Table", n); return c
    }
}

struct StandingsCard: View {
    @Environment(Router.self) private var router
    let table: StandingsTable
    let leagueKey: String
    let highlight: Set<String>
    var pushTeams = false
    var isLive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(table.name).font(.rounded(17, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                if isLive {
                    Text(L.s("LIVE")).font(.caption2.weight(.heavy)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.live)).foregroundStyle(.white)
                }
            }
            .padding(.bottom, 10)
            header
            ForEach(Array(table.rows.enumerated()), id: \.element.id) { i, r in
                // Dashed divider where the zone changes (e.g. after 4th: Champions League).
                if i > 0, table.rows[i - 1].zoneName != r.zoneName {
                    Line().stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(Theme.hairline).frame(height: 1)
                }
                if pushTeams {
                    NavigationLink(value: TeamRef(leagueKey: leagueKey, teamId: r.teamId)) { row(r) }.buttonStyle(.plain)
                } else {
                    Button { router.teamSheet = TeamRef(leagueKey: leagueKey, teamId: r.teamId) } label: { row(r) }
                        .buttonStyle(.plain)
                }
            }
            if !table.zones.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(table.zones, id: \.name) { z in
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: z.colorHex)).frame(width: 7, height: 7)
                            Text(z.label).font(.caption2).foregroundStyle(Theme.secondary)
                        }
                    }
                }
                .padding(.top, 10)
            }
        }
        .card()
    }

    /// Narrow numeric columns so the team name gets the room; PCT/GD/GB a little wider. Never wraps.
    static func width(_ column: String) -> CGFloat {
        switch column {
        case "PCT": return 42
        case "GD", "GB": return 34
        case "PTS", "P": return 30
        default: return 28
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(L.s("Teams")).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(table.columns, id: \.self) { c in
                Text(c).lineLimit(1).fixedSize().frame(width: Self.width(c))
            }
        }
        .font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
        .padding(.bottom, 6)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func row(_ r: StandingsRow) -> some View {
        let hl = highlight.contains(r.teamId)
        return HStack(spacing: 0) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1).fill(r.zoneColorHex.map { Color(hex: $0) } ?? .clear).frame(width: 3, height: 16)
                Text("\(r.rank)").frame(width: 18, alignment: .leading).foregroundStyle(Theme.secondary)
                TeamLogo(url: r.logoURL, size: 18, fallbackText: r.abbreviation)
                ViewThatFits(in: .horizontal) {
                    Text(r.name).lineLimit(1).fixedSize()
                    Text(r.abbreviation).lineLimit(1).fixedSize()
                }
                if hl { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.gold) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(r.values.enumerated()), id: \.offset) { i, v in
                let col = table.columns[safe: i] ?? ""
                Text(Self.format(v, column: col)).lineLimit(1).fixedSize()
                    .frame(width: Self.width(col))
                    .fontWeight(i == r.values.count - 1 ? .bold : .regular)
            }
        }
        .font(.rounded(14, hl ? .bold : .regular)).monospacedDigit()
        .environment(\.layoutDirection, .leftToRight)
        .padding(.vertical, 6)
        .background(hl ? RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)).padding(.horizontal, -6) : nil)
        .contentShape(Rectangle())
    }
}

extension StandingsCard {
    /// ".909" style win percentage; "-" placeholders become an en dash.
    static func format(_ v: String, column: String) -> String {
        if v == "-" || v.isEmpty { return "–" }
        if column == "PCT", let d = Double(v), d <= 1 {
            let s = String(format: "%.3f", d)
            return s.hasPrefix("0") ? String(s.dropFirst()) : s
        }
        return v
    }
}

struct Line: Shape {
    func path(in rect: CGRect) -> Path { Path { p in p.move(to: .init(x: 0, y: rect.midY)); p.addLine(to: .init(x: rect.maxX, y: rect.midY)) } }
}

// MARK: - Bracket

/// Knockout view built from the league's own match notes (round labels) over the season window.
/// ESPN has no public bracket endpoint, so rounds are grouped from scoreboard data; placeholder
/// slots ("TBD") appear when a pairing is not decided yet.
struct BracketView: View {
    @Environment(\.dismiss) private var dismiss
    let leagueKey: String
    @State private var rounds: [(String, [Game])] = []
    @State private var selected = 0
    @State private var loading = true
    @State private var sheet: GameSheetContext?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if loading { ProgressView().padding(.top, 60) }
                else if rounds.isEmpty {
                    EmptyCard(title: L.s("Bracket"), subtitle: L.s("No Upcoming Events"))
                } else {
                    PillTabs(items: Array(rounds.indices), selection: $selected) { rounds[$0].0 }
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(rounds[selected].1) { g in
                                Button { sheet = GameSheetContext(games: rounds[selected].1, index: rounds[selected].1.firstIndex(of: g) ?? 0) } label: { GameRow(game: g).card(padding: 10) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }
                Spacer(minLength: 0)
            }
            .background(Theme.base.ignoresSafeArea())
            .navigationTitle(LeagueCatalog.league(leagueKey)?.name(L.language) ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button { dismiss() } label: { Image(systemName: "xmark") } } }
        }
        .fullScreenCover(item: $sheet) { GameSheet(context: $0) }
        .task { await load() }
    }

    private func load() async {
        let cal = Calendar.current
        let from = ESPNDate.dayKey(cal.date(byAdding: .day, value: -120, to: Date())!)
        let to = ESPNDate.dayKey(cal.date(byAdding: .day, value: 60, to: Date())!)
        let games = (try? await ESPNClient.shared.scoreboard(leagueKey, dates: "\(from)-\(to)").games) ?? []
        let keywords = ["round", "final", "quarter", "semi", "play-off", "playoff", "knockout", "rd", "match", "series", "1/8", "last 16"]
        let knockout = games.filter { g in
            guard let n = g.note?.lowercased() else { return false }
            return keywords.contains { n.contains($0) } && !n.contains("group") && !n.contains("league phase")
        }
        func roundName(_ n: String) -> String {
            // "East RD 1 · Match 2" / "Eastern Conference First Round - Game 3" -> drop the match/game part
            let cut = n.components(separatedBy: CharacterSet(charactersIn: "·-,")).first ?? n
            return cut.trimmingCharacters(in: .whitespaces)
        }
        var order: [String] = []
        var map: [String: [Game]] = [:]
        for g in knockout.sorted(by: { $0.date < $1.date }) {
            let r = roundName(g.note ?? "")
            if map[r] == nil { order.append(r) }
            map[r, default: []].append(g)
        }
        rounds = order.map { ($0, map[$0] ?? []) }
        selected = max(0, rounds.lastIndex { $0.1.contains { $0.state != .post } } ?? rounds.count - 1)
        loading = false
    }
}

/// NavigationStack used inside every sheet, so game ↔ team pages push instead of stacking sheets.
struct SheetNav<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        NavigationStack {
            content()
                .navigationDestination(for: TeamRef.self) { TeamPageView(ref: $0) }
                .navigationDestination(for: PlayerRef.self) { PlayerPageView(ref: $0) }
                .navigationDestination(for: Game.self) { g in GameDetailView(game: g, isCurrent: true).background(Theme.base) }
        }
    }
}

/// Live table: applies the current score of every live soccer match as a provisional result and re-sorts,
/// so the table moves during the matchday. Rows keep their original rank for the movement arrows.
enum LiveTable {
    static func adjust(_ t: StandingsTable, live: [Game], leagueKey: String) -> StandingsTable {
        guard leagueKey.hasPrefix("soccer"), !live.isEmpty,
              let gp = t.columns.firstIndex(of: "GP"), let pts = t.columns.firstIndex(of: "PTS") else { return t }
        let w = t.columns.firstIndex(of: "W"), d = t.columns.firstIndex(of: "D") ?? t.columns.firstIndex(of: "T"),
            l = t.columns.firstIndex(of: "L"), gd = t.columns.firstIndex(of: "GD")
        var rows = t.rows
        func bump(_ id: String, _ i: Int?, _ by: Int) {
            guard let i, let r = rows.firstIndex(where: { $0.teamId == id }) else { return }
            let v = Int(rows[r].values[i].replacingOccurrences(of: "+", with: "")) ?? 0
            let n = v + by
            rows[r].values[i] = i == gd && n > 0 ? "+\(n)" : "\(n)"
        }
        for g in live {
            guard let a = g.away, let h = g.home, let sa = Int(a.score ?? ""), let sh = Int(h.score ?? "") else { continue }
            for c in [a, h] { bump(c.id, gp, 1) }
            bump(h.id, gd, sh - sa); bump(a.id, gd, sa - sh)
            if sh == sa { bump(h.id, d, 1); bump(a.id, d, 1); bump(h.id, pts, 1); bump(a.id, pts, 1) }
            else { let (win, lose) = sh > sa ? (h.id, a.id) : (a.id, h.id); bump(win, w, 1); bump(win, pts, 3); bump(lose, l, 1) }
        }
        rows.sort { x, y in
            let px = Int(x.values[pts]) ?? 0, py = Int(y.values[pts]) ?? 0
            if px != py { return px > py }
            let gx = gd.flatMap { Int(x.values[$0].replacingOccurrences(of: "+", with: "")) } ?? 0
            let gy = gd.flatMap { Int(y.values[$0].replacingOccurrences(of: "+", with: "")) } ?? 0
            return gx > gy
        }
        for i in rows.indices {
            rows[i].rank = i + 1
            let z = t.zones.first { $0.ranks.contains(i + 1) }
            rows[i].zoneColorHex = z?.colorHex; rows[i].zoneName = z?.name
        }
        var out = t; out.rows = rows
        return out
    }
}
