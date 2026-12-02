import SwiftUI
import Charts

/// Build 13 (owner addition 8): the team's league position after each of its games this season, built on the
/// phone from the league's own results (3 points a win, 1 a draw; goal difference, then goals). Soccer leagues only.
struct SeasonPositionCard: View {
    let leagueKey: String
    let teamId: String
    let schedule: [Game]
    let color: Color
    @State private var points: [(Int, Int)] = []      // (game number, position)
    @State private var teams = 0

    @MainActor private static var cache: [String: ([(Int, Int)], Int)] = [:]

    var body: some View {
        Group {
            if points.count >= 3 {
                VStack(alignment: .leading, spacing: 9) {
                    V2CardHeader(symbol: "chart.line.uptrend.xyaxis", tint: color, title: L.s("Season position"),
                                 trailing: points.last.map { L.f("Now %d of %d", $0.1, teams) })
                    Chart {
                        ForEach(points, id: \.0) { p in
                            LineMark(x: .value("G", p.0), y: .value("P", p.1))
                                .interpolationMethod(.monotone)
                                .foregroundStyle(color)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        }
                        if let last = points.last {
                            PointMark(x: .value("G", last.0), y: .value("P", last.1)).foregroundStyle(color).symbolSize(70)
                                .annotation(position: .top) { Text("\(last.1)").font(.num(12, .heavy)).foregroundStyle(DS.pearl) }
                        }
                    }
                    .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                    .chartYAxis { AxisMarks(position: .leading, values: Self.ticks(teams)) { v in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.08))
                        AxisValueLabel().foregroundStyle(DS.slate)
                    } }
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisValueLabel().foregroundStyle(DS.slate) } }
                    .frame(height: 135)
                    .environment(\.layoutDirection, .leftToRight)
                    HStack {
                        Text(L.s("Games played")).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate)
                        Spacer()
                        if let best = points.map(\.1).min() {
                            Text(L.f("Best %d", best)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist)
                        }
                    }
                }
                .padding(14.5)
                .background(CardBackground(tint: color, radius: DS.R.card))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L.s("Season position") + ". " + (points.last.map { L.f("Now %d of %d", $0.1, teams) } ?? ""))
            }
        }
        .task(id: leagueKey + teamId + "\(schedule.count)") { await load() }
    }

    static func ticks(_ n: Int) -> [Int] { n <= 0 ? [1] : Array(Set([1, max(1, n / 4), max(1, n / 2), max(1, 3 * n / 4), n])).sorted() }

    private func load() async {
        guard leagueKey.hasPrefix("soccer/"), !ESPNClient.isRelayLeague(leagueKey) else { return }
        let ck = leagueKey + "#" + teamId + "#" + ESPNDate.dayKey(Date())
        if let c = Self.cache[ck] { points = c.0; teams = c.1; return }
        let played = schedule.filter { $0.state == .post }.sorted { $0.date < $1.date }
        guard let first = played.first?.date, played.count >= 3 else { return }
        let from = ESPNDate.dayKey(first), to = ESPNDate.dayKey(Date())
        // The month fetch covers at most 8 months; a longer season would give a wrong "now".
        let months = Calendar.current.dateComponents([.month], from: first, to: Date()).month ?? 0
        guard months <= 6 else { return }
        guard let board = try? await ESPNClient.shared.scoreboard(leagueKey, dates: from + "-" + to) else { return }
        let tid = teamId
        let result: ([(Int, Int)], Int) = await Task.detached(priority: .utility) {
            Self.compute(board.games, teamId: tid)
        }.value
        Self.cache[ck] = result
        points = result.0; teams = result.1
    }

    nonisolated static func compute(_ games: [Game], teamId: String) -> ([(Int, Int)], Int) {
        struct Row { var pts = 0, gd = 0, gf = 0 }
        var t: [String: Row] = [:]
        let done = games.filter { $0.state == .post && $0.competitors.count == 2 }.sorted { $0.date < $1.date }
        for g in done { for c in g.competitors where t[c.id] == nil { t[c.id] = Row() } }
        var out: [(Int, Int)] = []
        var n = 0
        // Positions are read after the whole day's games, so same-day rivals are counted.
        let days = Dictionary(grouping: done, by: { ESPNDate.dayKey($0.date) }).sorted { $0.key < $1.key }
        for (_, dayGames) in days {
            var playedToday = false
            for g in dayGames {
                guard let a = g.competitors.first, let b = g.competitors.last, let sa = Int(a.score ?? ""), let sb = Int(b.score ?? "") else { continue }
                t[a.id, default: Row()].gf += sa; t[b.id, default: Row()].gf += sb
                t[a.id, default: Row()].gd += sa - sb; t[b.id, default: Row()].gd += sb - sa
                if sa > sb { t[a.id, default: Row()].pts += 3 } else if sb > sa { t[b.id, default: Row()].pts += 3 }
                else { t[a.id, default: Row()].pts += 1; t[b.id, default: Row()].pts += 1 }
                if a.id == teamId || b.id == teamId { playedToday = true }
            }
            guard playedToday else { continue }
            n += 1
            let order = t.sorted { x, y in
                if x.value.pts != y.value.pts { return x.value.pts > y.value.pts }
                if x.value.gd != y.value.gd { return x.value.gd > y.value.gd }
                return x.value.gf > y.value.gf
            }
            if let i = order.firstIndex(where: { $0.key == teamId }) { out.append((n, i + 1)) }
        }
        return (out, t.count)
    }
}
