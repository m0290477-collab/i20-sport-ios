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
            ForEach(list) { t in StandingsCard(table: t, leagueKey: leagueKey, highlight: highlight, pushTeams: pushTeams) }
        }
        .task(id: leagueKey) { if tables == nil { await store.loadStandings(leagueKey) } }
    }
}

struct StandingsCard: View {
    @Environment(Router.self) private var router
    let table: StandingsTable
    let leagueKey: String
    let highlight: Set<String>
    var pushTeams = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(table.name).font(.headline).padding(.bottom, 10)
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

    private var header: some View {
        HStack(spacing: 0) {
            Text(L.s("Teams")).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(table.columns, id: \.self) { c in Text(c).frame(width: 36) }
        }
        .font(.caption.weight(.semibold)).foregroundStyle(Theme.tertiary)
        .padding(.bottom, 6)
    }

    private func row(_ r: StandingsRow) -> some View {
        let hl = highlight.contains(r.teamId)
        return HStack(spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(r.zoneColorHex.map { Color(hex: $0) } ?? .clear).frame(width: 3, height: 18)
                Text("\(r.rank)").frame(width: 20, alignment: .leading).foregroundStyle(Theme.secondary)
                TeamLogo(url: r.logoURL, size: 20, fallbackText: r.abbreviation)
                Text(r.name).lineLimit(1)
                if hl { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Theme.gold) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(r.values.enumerated()), id: \.offset) { i, v in
                Text(v).frame(width: 36).fontWeight(i == r.values.count - 1 ? .bold : .regular)
            }
        }
        .font(.subheadline.weight(hl ? .bold : .regular)).monospacedDigit()
        .padding(.vertical, 7)
        .background(hl ? RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)).padding(.horizontal, -6) : nil)
        .contentShape(Rectangle())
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
        .sheet(item: $sheet) { GameSheet(context: $0) }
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
                .navigationDestination(for: Game.self) { g in GameDetailView(game: g, isCurrent: true).background(Theme.base) }
        }
    }
}
