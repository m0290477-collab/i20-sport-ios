import SwiftUI

/// League standings cards (one per conference / group) with zone markers and a legend.
struct StandingsSection: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let leagueKey: String
    let highlight: Set<String>
    var tables: [StandingsTable]? = nil   // pass to render embedded (game page) tables
    var pushTeams = false                 // inside a sheet NavigationStack: push the team page
    /// Club colours for teams to highlight strongly (the two teams of the open game).
    var teamColors: [String: Color] = [:]
    /// Build 13: league pages draw each table's rows lazily (they sit in the page's lazy stack).
    var lazy = false
    /// b41 (owner: live table): games the caller knows are live with a fresher score than the day list (the open game
    /// page's own copy); they replace the list's copy so the table moves with the score on screen.
    var liveExtra: [Game] = []

    var body: some View {
        let list = tables ?? store.table(leagueKey) ?? []
        VStack(spacing: 12.5) {
            let extra = liveExtra.filter { $0.isLive && $0.leagueKey == leagueKey }
            let live = store.games(leagueKey, .today).filter { g in g.isLive && !extra.contains { $0.id == g.id } } + extra
            ForEach(list) { t in
                StandingsCard(table: Self.memoTable(t, live: live, leagueKey: leagueKey, single: list.count == 1), leagueKey: leagueKey, highlight: highlight,
                              pushTeams: pushTeams, isLive: !live.isEmpty && leagueKey.hasPrefix("soccer"), teamColors: teamColors, lazyRows: lazy)
                    .equatable()
            }
        }
        .task(id: leagueKey) { if tables == nil { await store.loadStandings(leagueKey) } }
    }

    /// One-table leagues get our own title ("LaLiga Table") instead of the feed's long name.
    @MainActor private static func titled(_ t: StandingsTable, leagueKey: String, single: Bool) -> StandingsTable {
        guard single, let n = LeagueCatalog.league(leagueKey)?.name(L.language) else { return t }
        var c = t; c.name = L.f("%@ Table", n); return c
    }

    /// Build 29 (hang hunt #2 item 10): the live-adjusted, titled table is built once per (table, live scores,
    /// language) and reused by every body pass (league page and game page), instead of rebuilt on each one.
    @MainActor private static var memo: [String: (sig: Int, out: StandingsTable)] = [:]
    @MainActor private static func memoTable(_ t: StandingsTable, live: [Game], leagueKey: String, single: Bool) -> StandingsTable {
        var h = Hasher()
        h.combine(t); h.combine(single); h.combine(L.language)
        for g in live { h.combine(g.id); h.combine(g.competitors.map { $0.score ?? "" }); h.combine(g.state) }
        let sig = h.finalize()
        let k = leagueKey + "|" + t.id
        if let m = memo[k], m.sig == sig { return m.out }
        let out = titled(LiveTable.adjust(t, live: live, leagueKey: leagueKey), leagueKey: leagueKey, single: single)
        if memo.count > 120 { memo.removeAll() }
        memo[k] = (sig, out)
        return out
    }
}

struct StandingsCard: View, Equatable {
    /// Build 29: an unchanged table is not re-rendered when the page around it updates.
    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.table == b.table && a.leagueKey == b.leagueKey && a.highlight == b.highlight && a.pushTeams == b.pushTeams
            && a.isLive == b.isLive && a.teamColors == b.teamColors && a.lazyRows == b.lazyRows
    }
    @Environment(Router.self) private var router
    let table: StandingsTable
    let leagueKey: String
    let highlight: Set<String>
    var pushTeams = false
    var isLive = false
    var teamColors: [String: Color] = [:]
    var lazyRows = false

    private var zones: [ZonePalette.Zone] { ZonePalette.zones(table, leagueKey: leagueKey) }

    var body: some View {
        let zs = zones
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                LeagueLogo(league: LeagueCatalog.league(leagueKey), size: 21.5)
                    .frame(width: 27, height: 27).background(Circle().fill(Color.white.opacity(0.08)))
                Text(table.name).font(.rounded(18, .heavy)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if isLive {
                    Text(L.s("LIVE")).font(.rounded(11, .heavy)).padding(.horizontal, 5.5).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.live)).foregroundStyle(.white)
                }
            }
            .padding(.bottom, 10.5)
            header
            if lazyRows { LazyVStack(spacing: 0) { tableRows(zs) } } else { tableRows(zs) }
            if !zs.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 7.5) {
                    ForEach(zs, id: \.name) { z in
                        HStack(spacing: 5.5) {
                            RoundedRectangle(cornerRadius: 2).fill(z.color).frame(width: 10.5, height: 10.5)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(z.label).font(.rounded(12, .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                                Text(z.rangeText).font(.num(11, .medium)).foregroundStyle(Theme.tertiary).monospacedDigit()
                            }
                        }
                    }
                }
                .padding(.top, 12.5)
            }
        }
        .card()
    }

    @ViewBuilder
    private func tableRows(_ zs: [ZonePalette.Zone]) -> some View {
            ForEach(Array(table.rows.enumerated()), id: \.element.id) { i, r in
                let z = ZonePalette.zone(for: r, in: zs)
                // Dashed divider where the zone changes (e.g. after 4th: Champions League).
                if i > 0, ZonePalette.zone(for: table.rows[i - 1], in: zs)?.name != z?.name {
                    Line().stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(Color.white.opacity(0.16)).frame(height: 1)
                }
                if pushTeams {
                    NavigationLink(value: TeamRef(leagueKey: leagueKey, teamId: r.teamId)) { row(r, zone: z) }.buttonStyle(PressableRowStyle())
                } else {
                    Button { router.teamSheet = TeamRef(leagueKey: leagueKey, teamId: r.teamId) } label: { row(r, zone: z) }
                        .buttonStyle(PressableRowStyle())
                }
            }
    }

    /// Narrow numeric columns so the team name gets the room; PCT/GD/GB a little wider. Never wraps.
    static func width(_ column: String) -> CGFloat {
        switch column {
        case "PCT": return 42
        case "FORM": return 54
        case "%": return 46
        case "NRR": return 40
        case "PD", "DIFF": return 38
        case "F", "A", "PF", "PA": return 32
        case "GD", "GB": return 34
        case "GP", "MP", "PL": return 36   // build 9: "GP" and 2-3 digit counts were clipped at 28 pt
        case "PTS", "P": return 32
        default: return 28
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text("#").frame(width: 30.5, alignment: .center)
            if isLive { Color.clear.frame(width: 10.5) }
            Text(L.s("Teams")).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 23.5)
            ForEach(table.columns, id: \.self) { c in
                Text(c).lineLimit(1).fixedSize().frame(width: Self.width(c))
            }
        }
        .font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
        .frame(height: 16.5)
        .padding(.bottom, 3.5)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func row(_ r: StandingsRow, zone: ZonePalette.Zone?) -> some View {
        let club = teamColors[r.teamId]
        let hl = highlight.contains(r.teamId)
        let accent: Color? = club ?? zone?.color
        let leader = r.rank == 1
        return HStack(spacing: 0) {
            // Position pill: fixed width, monospaced, never wraps.
            Text("\(r.rank)")
                .font(.system(size: TypeScale.snap(12.0), weight: .heavy, design: .rounded)).monospacedDigit()
                .lineLimit(1).fixedSize()
                .foregroundStyle(zone != nil ? Color.white : (leader ? Theme.gold : Theme.secondary))
                .frame(width: 23.5, height: 19.5)
                .background(RoundedRectangle(cornerRadius: 6.0, style: .continuous).fill(zone?.color.opacity(0.85) ?? (leader ? Theme.gold.opacity(0.18) : Color.clear)))
                .frame(width: 30.5)
            // Build 13 (owner addition 2): live table arrows — places gained/lost since kick-off.
            if isLive {
                Group {
                    if let m = r.liveMove, m != 0 {
                        Image(systemName: m > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(m > 0 ? Color(red: 0.3, green: 0.85, blue: 0.5) : Color(red: 1, green: 0.42, blue: 0.35))
                            .accessibilityLabel(m > 0 ? L.f("Up %d", m) : L.f("Down %d", -m))
                    } else if r.playingLive == true {
                        Circle().fill(DS.coral).frame(width: 4.5, height: 4.5).accessibilityLabel(L.s("Playing now"))
                    } else { Color.clear }
                }
                .frame(width: 10.5)
            }
            HStack(spacing: 7.5) {
                TeamLogo(url: r.logoURL, size: 16.5, fallbackText: r.abbreviation)
                    .shadow(color: (club ?? .clear).opacity(0.9), radius: club == nil ? 0 : 6)
                Text(r.name).lineLimit(1).minimumScaleFactor(0.75).truncationMode(.tail)
                if hl { I20Icon("star.fill", size: 7.5).foregroundStyle(Theme.gold) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(r.values.enumerated()), id: \.offset) { i, v in
                let col = table.columns[safe: i] ?? ""
                Text(Self.format(v, column: col)).lineLimit(1).fixedSize()
                    .frame(width: Self.width(col))
                    .fontWeight(i == r.values.count - 1 ? .bold : .regular)
            }
        }
        .font(.num(14, hl || club != nil ? .bold : .regular)).monospacedDigit()
        .environment(\.layoutDirection, .leftToRight)
        .padding(.vertical, 6.0)
        .background {
            ZStack(alignment: .leading) {
                if let club {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(LinearGradient(colors: [club.opacity(0.45), club.opacity(0.12)], startPoint: .leading, endPoint: .trailing))
                } else if let z = zone {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(z.color.opacity(0.08))
                } else if leader {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.gold.opacity(0.06))
                }
                if let accent { RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 3.5).padding(.vertical, 3.0) }
            }
            .padding(.horizontal, -8)
        }
        .contentShape(Rectangle())
    }
}

/// Zone colours: our palette by competition (Champions League blue, Europa orange, Conference green,
/// relegation red, promotion/playoffs…), ranks from the feed's own notes. NBA tables get the
/// playoff (1–6) and play-in (7–10) lines when the feed sends none.
enum ZonePalette {
    struct Zone { let name: String; let label: String; let color: Color; let ranks: [Int]
        var rangeText: String {
            guard let lo = ranks.min(), let hi = ranks.max() else { return "" }
            return lo == hi ? "\(lo)" : "\(lo)–\(hi)"
        }
    }

    static func color(for name: String, fallback: String?) -> Color {
        let n = name.lowercased()
        if n.contains("relegation playoff") || n.contains("relegation play-off") { return Color(hex: "F97316") }
        if n.contains("relegat") { return Color(hex: "EF4444") }
        if n.contains("champions league") && n.contains("qualif") { return Color(hex: "60A5FA") }
        if n.contains("champions league") || n.contains("libertadores") || n.contains("champions cup") || n.contains("afc champions") { return Color(hex: "3B82F6") }
        if n.contains("europa") || n.contains("sudamericana") { return Color(hex: "F59E0B") }
        if n.contains("conference") { return Color(hex: "10B981") }
        if n.contains("promot") && n.contains("play") { return Color(hex: "A855F7") }
        if n.contains("promot") { return Color(hex: "22C55E") }
        if n.contains("play-in") || n.contains("play in") { return Color(hex: "EAB308") }
        if n.contains("playoff") || n.contains("play-off") || n.contains("knockout") || n.contains("round of 16") { return Color(hex: "8B5CF6") }
        return fallback.map { Color(hex: $0) } ?? Color(hex: "64748B")
    }

    static func zones(_ t: StandingsTable, leagueKey: String) -> [Zone] {
        if !t.zones.isEmpty {
            return t.zones.map { z in Zone(name: z.name, label: z.name, color: color(for: z.name, fallback: z.colorHex), ranks: z.ranks) }
                .sorted { ($0.ranks.min() ?? 0) < ($1.ranks.min() ?? 0) }
        }
        if leagueKey == "basketball/nba", t.rows.count >= 10, t.rows.count <= 16 {
            return [Zone(name: "playoffs", label: L.s("Playoffs"), color: Color(hex: "3B82F6"), ranks: Array(1...6)),
                    Zone(name: "playin", label: L.s("Play-In"), color: Color(hex: "EAB308"), ranks: Array(7...10))]
        }
        return []
    }

    static func zone(for r: StandingsRow, in zs: [Zone]) -> Zone? {
        if let n = r.zoneName, let z = zs.first(where: { $0.name == n }) { return z }
        return zs.first { $0.ranks.contains(r.rank) && r.zoneName == nil && ($0.name == "playoffs" || $0.name == "playin") }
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
    @Environment(Router.self) private var router

    var body: some View {
        // Build 10: a pushed page (back / swipe right), no sheet and no X.
        VStack(spacing: 10.5) {
                SheetHeader(title: LeagueCatalog.league(leagueKey)?.name(L.language) ?? L.s("Bracket"),
                            subtitle: L.s("Bracket"),
                            leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }))
                if loading { ProgressView().padding(.top, 54) }
                else if rounds.isEmpty {
                    EmptyCard(title: L.s("Bracket"), subtitle: L.s("No Upcoming Events"))
                } else {
                    PillTabs(items: Array(rounds.indices), selection: $selected) { rounds[$0].0 }
                    ScrollView {
                        LazyVStack(spacing: 9) {
                            ForEach(rounds[selected].1) { g in
                                Button { router.open(rounds[selected].1, at: g) } label: { GameRow(game: g).equatable().card(padding: 10) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10.5)
                    }
                }
                Spacer(minLength: 0)
            }
        .background(SectionBackdrop(palette: .league(leagueKey)))
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    private func load() async {
        let cal = Calendar.current
        // The scoreboard no longer takes day ranges (HTTP 400): fetch whole months, 4 back and 2 ahead.
        var games: [Game] = []
        var seen = Set<String>()
        for m in -4...2 {
            guard let d = cal.date(byAdding: .month, value: m, to: Date()) else { continue }
            let key = String(ESPNDate.dayKey(d).prefix(6))
            for g in (try? await ESPNClient.shared.scoreboard(leagueKey, dates: key).games) ?? [] where seen.insert(g.id).inserted { games.append(g) }
        }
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
    @Environment(Router.self) private var router
    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.sheetPath) {
            content()
                .background(SwipeBackEnabler().frame(width: 0, height: 0))
                .i20Destinations()
                .environment(\.i20InStack, true)
        }
    }
}

/// Live table: applies the current score of every live soccer match as a provisional result and re-sorts,
/// so the table moves during the matchday. Rows keep their original rank for the movement arrows.
enum LiveTable {
    @MainActor static func adjust(_ t: StandingsTable, live: [Game], leagueKey: String) -> StandingsTable {
        guard leagueKey.hasPrefix("soccer"), !live.isEmpty,
              let gp = t.columns.firstIndex(of: "GP"), let pts = t.columns.firstIndex(of: "PTS") else { return t }
        // Build 15: the relay's live table, when it was built from the same scores (the code below is the fallback).
        if let r = Derived.shared.liveTable(t, live: live, leagueKey: leagueKey) { return r }
        let w = t.columns.firstIndex(of: "W"), d = t.columns.firstIndex(of: "D") ?? t.columns.firstIndex(of: "T"),
            l = t.columns.firstIndex(of: "L"), gd = t.columns.firstIndex(of: "GD")
        var rows = t.rows
        let before = Dictionary(t.rows.map { ($0.teamId, $0.rank) }, uniquingKeysWith: { a, _ in a })
        let playing = Set(live.flatMap { $0.competitors.map(\.id) })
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
            rows[i].liveMove = before[rows[i].teamId].map { $0 - (i + 1) }
            rows[i].playingLive = playing.contains(rows[i].teamId)
            let z = t.zones.first { $0.ranks.contains(i + 1) }
            rows[i].zoneColorHex = z?.colorHex; rows[i].zoneName = z?.name
        }
        var out = t; out.rows = rows
        return out
    }
}
