import SwiftUI

/// Standings "what-if": pick results for the league's remaining games in the next 14 days
/// and watch the table recalculate (points for soccer/hockey, win % for US leagues).
struct WhatIfView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let leagueKey: String

    enum Outcome: Hashable { case away, draw, home }

    @State private var games: [Game] = []
    @State private var picks: [String: Outcome] = [:]
    @State private var tableIndex = 0
    @State private var loading = true

    private var tables: [StandingsTable] { store.standings[leagueKey] ?? [] }
    private var sport: Sport { LeagueCatalog.league(leagueKey)?.sport ?? .soccer }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if tables.count > 1 {
                        Picker("", selection: $tableIndex) {
                            ForEach(tables.indices, id: \.self) { i in Text(tables[i].name).tag(i) }
                        }
                        .pickerStyle(.segmented)
                    }
                    if let t = tables[safe: tableIndex] {
                        projected(t)
                        Text(L.s("Remaining games")).font(.rounded(18, .heavy)).frame(maxWidth: .infinity, alignment: .leading)
                        if loading { ProgressView() }
                        ForEach(games.filter { g in g.competitors.contains { c in t.rows.contains { $0.teamId == c.id } } }) { g in
                            pickRow(g)
                        }
                    }
                }
                .padding(14)
            }
            .background(Theme.base)
            .navigationTitle(L.s("What-if"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L.s("Reset")) { picks = [:] } }
                ToolbarItem(placement: .topBarTrailing) { Button(L.s("Done")) { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await store.loadStandings(leagueKey)
            let cal = Calendar.current
            let range = ESPNDate.dayKey(Date()) + "-" + ESPNDate.dayKey(cal.date(byAdding: .day, value: 14, to: Date())!)
            games = ((try? await ESPNClient.shared.scoreboard(leagueKey, dates: range).games) ?? []).filter { $0.state == .pre }
            loading = false
        }
    }

    private func pickRow(_ g: Game) -> some View {
        HStack(spacing: 8) {
            Text(GameText.shortDate(g.date)).font(.rounded(11, .regular)).foregroundStyle(Theme.tertiary).frame(width: 64, alignment: .leading)
            choice(g, .away, g.away?.abbreviation ?? "")
            if sport == .soccer { choice(g, .draw, L.s("Draw")) }
            choice(g, .home, g.home?.abbreviation ?? "")
        }
        .card(padding: 10)
    }

    private func choice(_ g: Game, _ o: Outcome, _ title: String) -> some View {
        let on = picks[g.id] == o
        return Button {
            picks[g.id] = on ? nil : o
            Haptics.select()
        } label: {
            Text(title).font(.rounded(15, .semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                .foregroundStyle(on ? .black : .white)
                .background(Capsule().fill(on ? Color.white : Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    // MARK: recalculation

    private struct Proj: Identifiable { var id: String { row.teamId }; var row: StandingsRow; var oldRank: Int; var nums: [String: Double] }

    private func compute(_ t: StandingsTable) -> [Proj] {
        var list: [Proj] = t.rows.map { r in
            var n: [String: Double] = [:]
            for (i, c) in t.columns.enumerated() { n[c] = Double(r.values[safe: i]?.replacingOccurrences(of: "+", with: "") ?? "") ?? 0 }
            return Proj(row: r, oldRank: r.rank, nums: n)
        }
        func bump(_ id: String, _ f: (inout [String: Double]) -> Void) {
            if let i = list.firstIndex(where: { $0.row.teamId == id }) { f(&list[i].nums) }
        }
        for g in games {
            guard let o = picks[g.id], let a = g.away?.id, let h = g.home?.id else { continue }
            let win = o == .home ? h : a, lose = o == .home ? a : h
            switch sport {
            case .soccer:
                for id in [a, h] { bump(id) { $0["GP", default: 0] += 1 } }
                if o == .draw {
                    for id in [a, h] { bump(id) { $0["D", default: 0] += 1; $0["T", default: 0] += 1; $0["PTS", default: 0] += 1 } }
                } else {
                    bump(win) { $0["W", default: 0] += 1; $0["PTS", default: 0] += 3; $0["GD", default: 0] += 1 }
                    bump(lose) { $0["L", default: 0] += 1; $0["GD", default: 0] -= 1 }
                }
            case .hockey:
                for id in [a, h] { bump(id) { $0["GP", default: 0] += 1 } }
                bump(win) { $0["W", default: 0] += 1; $0["PTS", default: 0] += 2 }
                bump(lose) { $0["L", default: 0] += 1 }
            default:
                bump(win) { $0["W", default: 0] += 1 }
                bump(lose) { $0["L", default: 0] += 1 }
            }
        }
        for i in list.indices {
            let w = list[i].nums["W"] ?? 0, l = list[i].nums["L"] ?? 0
            list[i].nums["PCT"] = w + l > 0 ? w / (w + l) : 0
        }
        list.sort { x, y in
            switch sport {
            case .soccer:
                if x.nums["PTS"] != y.nums["PTS"] { return (x.nums["PTS"] ?? 0) > (y.nums["PTS"] ?? 0) }
                return (x.nums["GD"] ?? 0) > (y.nums["GD"] ?? 0)
            case .hockey: return (x.nums["PTS"] ?? 0) > (y.nums["PTS"] ?? 0)
            default: return (x.nums["PCT"] ?? 0) > (y.nums["PCT"] ?? 0)
            }
        }
        return list
    }

    private func projected(_ t: StandingsTable) -> some View {
        let rows = compute(t)
        let cols = t.columns.filter { $0 != "GB" }
        return VStack(alignment: .leading, spacing: 0) {
            Text(L.s("Projected table")).font(.rounded(18, .heavy)).padding(.bottom, 8)
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, p in
                HStack(spacing: 8) {
                    Text("\(i + 1)").frame(width: 22, alignment: .leading).foregroundStyle(Theme.secondary)
                    move(p.oldRank - (i + 1))
                    TeamLogo(url: p.row.logoURL, size: 18, fallbackText: p.row.abbreviation)
                    Text(p.row.name).lineLimit(1)
                    Spacer()
                    ForEach(cols, id: \.self) { c in
                        Text(c == "PCT" ? String(format: "%.3f", p.nums[c] ?? 0).replacingOccurrences(of: "0.", with: ".")
                                        : String(Int(p.nums[c] ?? 0)))
                            .frame(width: c == "PCT" ? 44 : 30)
                            .fontWeight(c == cols.last ? .bold : .regular)
                    }
                }
                .font(.rounded(15, .regular)).monospacedDigit()
                .padding(.vertical, 6)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    @ViewBuilder
    private func move(_ d: Int) -> some View {
        if d > 0 { Image(systemName: "arrowtriangle.up.fill").font(.system(size: 8)).foregroundStyle(.green).frame(width: 10) }
        else if d < 0 { Image(systemName: "arrowtriangle.down.fill").font(.system(size: 8)).foregroundStyle(.red).frame(width: 10) }
        else { Color.clear.frame(width: 10) }
    }
}
