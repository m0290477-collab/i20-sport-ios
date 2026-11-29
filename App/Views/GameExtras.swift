import Charts
import SwiftUI

// MARK: - Win probability (ESPN `winprobability`, US sports)

struct WinProbabilityCard: View {
    let game: Game
    let values: [Double]          // home win % after each play
    let awayColor: Color
    let homeColor: Color

    var body: some View {
        let last = values.last ?? 0.5
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L.s("Win Probability")).font(.rounded(18, .heavy))
                Spacer()
                Text("\(game.home?.abbreviation ?? "") \(Int((last * 100).rounded()))%")
                    .font(.num(15, .bold)).monospacedDigit().foregroundStyle(homeColor)
            }
            Chart {
                ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                    AreaMark(x: .value("Play", i), yStart: .value("Base", 0.5), yEnd: .value("Home", v))
                        .foregroundStyle(v >= 0.5 ? homeColor.opacity(0.35) : awayColor.opacity(0.35))
                    LineMark(x: .value("Play", i), y: .value("Home", v))
                        .foregroundStyle(.white)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                RuleMark(y: .value("Even", 0.5)).foregroundStyle(Theme.hairline)
            }
            .chartYScale(domain: 0...1)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(values: [0, 0.5, 1]) { v in
                    AxisValueLabel {
                        if let d = v.as(Double.self) {
                            Text(d == 1 ? (game.home?.abbreviation ?? "") : d == 0 ? (game.away?.abbreviation ?? "") : "50%")
                        }
                    }
                }
            }
            .frame(height: 150)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

// MARK: - 30-second catch-up (finished games; built only from play-by-play / key events)

struct CatchUpCard: View {
    let game: Game
    let detail: GameDetail

    private var lines: [String] {
        var out: [String] = []
        // Same order as the header (soccer: home on the left).
        if let l = game.leftSide, let r = game.rightSide {
            out.append("\(l.displayShort) \(l.score ?? "") – \(r.score ?? "") \(r.displayShort)")
        }
        // Scorers (soccer) or scoring plays (others), oldest first.
        if !detail.scorers.isEmpty {
            for c in [game.leftSide, game.rightSide].compactMap({ $0 }) {
                if let s = detail.scorers[c.id], !s.isEmpty { out.append("⚽ \(c.displayShort): " + (L.isArabic ? s.map { "\u{2066}" + $0 + "\u{2069}" } : s).joined(separator: L.isArabic ? "، " : ", ")) }
            }
        }
        let key = detail.plays.filter(\.isKey).reversed()
        let scoring = key.filter(\.isScoring)
        // Lead changes, from running scores when available.
        var leader = 0, changes = 0
        for p in scoring {
            guard let a = p.awayScore, let h = p.homeScore else { continue }
            let now = a == h ? 0 : (a > h ? -1 : 1)
            if now != 0 && now != leader { if leader != 0 { changes += 1 }; leader = now }
        }
        if changes > 0 { out.append(L.f("%d lead changes", changes)) }
        if game.sport != .soccer {
            // Arabic: the feed's play text is English, so the line is built from the play's type instead.
            for p in scoring.suffix(3) {
                if L.isArabic {
                    let l = PlayText.line(p, game: game)
                    out.append("• \(p.clock) \(l.title)" + (l.player.map { " · " + $0 } ?? "") + (l.score.map { " · " + $0 } ?? ""))
                } else { out.append("• \(p.clock) \(p.text)") }
            }
        } else {
            for p in key.filter({ [PlayText.Kind.red, .penaltyMissed, .varCheck].contains(PlayText.kind($0)) }).prefix(3) {
                let l = PlayText.line(p, game: game)
                out.append("• \(p.clock) \(l.title)" + (l.player.map { " · " + $0 } ?? ""))
            }
        }
        if let poss = detail.teamStats.first(where: { $0.key == "possessionPct" }) {
            out.append("\(L.s("Possession")): " + "\u{2066}" + (game.homeFirst ? "\(poss.home)% – \(poss.away)%" : "\(poss.away)% – \(poss.home)%") + "\u{2069}")
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L.s("30-second catch-up"), systemImage: "stopwatch").font(.rounded(18, .heavy))
            ForEach(lines, id: \.self) { Text($0).font(.rounded(15, .regular)).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
