import SwiftUI

/// b37 (owner IMG_9170 + rule "fix every place that uses the same kind of card"): one W / D / L chip and one chip
/// strip for every form display (game Preview / H2H "Form going in", the Head to Head card's form line, team
/// comparison, the team Overview "Form & trends"). Strips are always drawn newest first (callers order them).
enum FormTone {
    static func color(_ r: String) -> Color {
        switch r.uppercased() {
        case "W": return Color(red: 0.13, green: 0.62, blue: 0.36)
        case "L": return Color(red: 0.86, green: 0.24, blue: 0.22)
        default: return Color.white.opacity(0.25)
        }
    }
}

struct FormChip: View {
    let result: String
    var size: CGFloat = 21
    /// Stretch to share a row equally (team pages' strips); fixed square otherwise.
    var fill: Bool = false
    var body: some View {
        Text(L.s(result.uppercased())).font(.rounded(size * 0.55, .heavy)).foregroundStyle(.white)
            .frame(width: fill ? nil : size, height: size)
            .frame(maxWidth: fill ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(FormTone.color(result)))
    }
}

struct FormStrip: View {
    let results: [String]
    var size: CGFloat = 21
    var spacing: CGFloat = 3.5
    var fill: Bool = false
    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Array(results.enumerated()), id: \.offset) { _, r in FormChip(result: r, size: size, fill: fill) }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(results.map { L.s($0.uppercased()) }.joined(separator: " "))
    }
}

/// The match-centre form entries of one side, newest first (dated entries by date; the source sends them oldest
/// first, so undated lists are reversed), each with the side's OWN score first ("3–1" for an away win).
struct FormLine: Identifiable {
    let id: Int
    let result: String
    let opp: String
    let home: Bool
    let score: String
    let date: String
}

enum FormLines {
    static func make(_ entries: [MCFormEntry]) -> [FormLine] {
        let ordered: [MCFormEntry] = entries.allSatisfy({ $0.date != nil })
            ? entries.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            : entries.reversed()
        return ordered.enumerated().map { i, e in
            var score = e.score.replacingOccurrences(of: " - ", with: "–")
            if let p = ToneScore.split(e.score) {
                score = e.home ? p.0 + "–" + p.1 : p.1 + "–" + p.0
            }
            let d = e.date.map { $0.formatted(.dateTime.month(.abbreviated).day().locale(L.language.locale)) } ?? ""
            return FormLine(id: i, result: e.result, opp: e.opp, home: e.home, score: score, date: d)
        }
    }
}

/// "Form going in": per side the crest + name with a compact newest-first strip, then plain rows in fixed columns —
/// result dot | opponent (truncates) + home / away | own score first (fixed width, result colour) | date (fixed
/// width, right-aligned, never clipped).
struct FormGoingInCard: View {
    let game: Game
    let form: [[MCFormEntry]]
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "flame.fill", tint: Color(red: 1, green: 0.62, blue: 0.2), title: L.s("Form going in"), trailing: L.s("Last 5, newest first"))
            block(game.home, FormLines.make(form[0]))
            if form.count > 1 {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                block(game.away, FormLines.make(form[1]))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    private func block(_ c: Competitor?, _ lines: [FormLine]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            head(c, lines.map(\.result))
            ForEach(lines) { l in
                HStack(spacing: 7) {
                    Circle().fill(FormTone.color(l.result)).frame(width: 7, height: 7)
                    Text(l.opp).font(.rounded(14, .semibold)).lineLimit(1).truncationMode(.tail).layoutPriority(1)
                    Text(l.home ? L.s("home") : L.s("away")).font(.rounded(11, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).fixedSize()
                    Spacer(minLength: 4)
                    Text(l.score).font(.num(14, .bold)).monospacedDigit().foregroundStyle(l.result == "L" ? DS.pearl.opacity(0.6) : DS.pearl)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: 46, alignment: .center)
                    Text(l.date).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: 54, alignment: .trailing)
                }
                .frame(minHeight: 26)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func head(_ c: Competitor?, _ results: [String]) -> some View {
        let row = HStack(spacing: 7.5) {
            TeamLogo(url: c?.logoURL, size: 21.5, fallbackText: c?.abbreviation ?? "")
            Text(c?.displayShort ?? "").font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            FormStrip(results: results, size: 21)
        }
        .padding(.bottom, 2)
        if let c {
            NavigationLink(value: TeamRef(leagueKey: game.leagueKey, teamId: c.id)) { row.contentShape(Rectangle()) }
                .buttonStyle(PressableRowStyle())
        } else { row }
    }
}
