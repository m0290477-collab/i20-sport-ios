import SwiftUI

// Tennis: names with flags (doubles show both players), a fixed right-aligned set grid
// (one column per set, monospaced, tiebreak as a small superscript), the winner arrow in its own column.

enum TennisGrid {
    static func setCount(_ g: Game) -> Int { max(1, g.competitors.map(\.linescores.count).max() ?? 0) }

    /// Whether competitor `i` won set `s` (compares the games in that set).
    static func wonSet(_ g: Game, _ i: Int, _ s: Int) -> Bool {
        guard g.competitors.count == 2 else { return false }
        let mine = Int(Double(g.competitors[i].linescores[safe: s] ?? "") ?? -1)
        let other = Int(Double(g.competitors[1 - i].linescores[safe: s] ?? "") ?? -1)
        if mine == other, let a = Int(g.competitors[i].tiebreaks?[safe: s] ?? ""), let b = Int(g.competitors[1 - i].tiebreaks?[safe: s] ?? "") { return a > b }
        return mine > other && mine >= 0
    }

    static func games(_ v: String) -> String {
        if let d = Double(v) { return String(Int(d)) }
        return v
    }

    // Rest-gaps: derivations the feed supports but the page never showed.
    /// "RET" / "WO" for the player who did not finish (the status detail carries the word).
    static func endBadge(_ g: Game, _ i: Int) -> String? {
        guard g.state == .post, g.competitors.indices.contains(i), g.competitors[i].isWinner != true else { return nil }
        let d = (g.statusDetail ?? "").lowercased()
        if d.contains("walkover") { return "WO" }
        if d.contains("retir") { return "RET" }
        return nil
    }
    /// Best-of from the sets evidence: a 4th set played, or 3 sets won, means five; a finished
    /// two-set win means three. Anything else stays unlabelled rather than guessed.
    static func bestOf(_ g: Game) -> String? {
        let sets = g.competitors.map(\.linescores.count).max() ?? 0
        if sets >= 4 { return L.s("Best of 5") }
        if g.state == .post, let w = g.competitors.first(where: { $0.isWinner == true }) {
            let won = (0..<sets).filter { s in g.competitors.firstIndex(of: w).map { wonSet(g, $0, s) } ?? false }.count
            if won >= 3 { return L.s("Best of 5") }
            if won == 2 { return L.s("Best of 3") }
        }
        return nil
    }
    /// The official-style sentence: "Sinner def. Alcaraz 6-4, 3-6, 7-6(4)".
    static func sentence(_ g: Game) -> String? {
        guard g.state == .post, g.competitors.count == 2,
              let wi = g.competitors.firstIndex(where: { $0.isWinner == true }) else { return nil }
        let w = g.competitors[wi], l = g.competitors[1 - wi]
        let sets = (0..<TennisGrid.setCount(g)).map { s -> String in
            let wg = games(w.linescores[safe: s] ?? ""), lg = games(l.linescores[safe: s] ?? "")
            var t = wg + "-" + lg
            if let tb = l.tiebreaks?[safe: s], !tb.isEmpty, wonSet(g, wi, s), Int(wg) == 7 { t += "(" + tb + ")" }
            return t
        }.filter { !$0.hasPrefix("-") }
        guard !sets.isEmpty else { return nil }
        let badge = endBadge(g, 1 - wi).map { " · " + $0 } ?? ""
        return (w.pairName ?? w.name) + " " + L.s("def.") + " " + (l.pairName ?? l.name) + " " + sets.joined(separator: ", ") + badge
    }
}

/// Flags for a singles player (one) or a doubles pair (two, stacked).
struct TennisFlags: View {
    let c: Competitor
    var width: CGFloat = 19.5
    var body: some View {
        let flags = c.flags ?? (c.logoURL.map { [$0] } ?? [])
        Group {
            if flags.count >= 2 {
                VStack(spacing: 2) {
                    ForEach(Array(flags.prefix(2).enumerated()), id: \.offset) { _, u in flag(u, h: width * 0.5) }
                }
            } else if let u = flags.first {
                flag(u, h: width * 0.68)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.12)).frame(width: width, height: width * 0.68)
            }
        }
        .frame(width: width)
    }

    private func flag(_ u: URL, h: CGFloat) -> some View {
        CachedImage(urls: [u], contentMode: .fill) { RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.12)) }
            .frame(width: width, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }
}

/// Fixed-width set grid shared by the list row and the match page.
struct TennisSetCells: View {
    let game: Game
    let index: Int
    var cell: CGFloat = 20
    var size: CGFloat = 14.5
    var body: some View {
        let c = game.competitors[index]
        HStack(spacing: 2) {
            ForEach(0..<TennisGrid.setCount(game), id: \.self) { s in
                let won = TennisGrid.wonSet(game, index, s)
                let v = c.linescores[safe: s].map(TennisGrid.games) ?? ""
                let tb = c.tiebreaks?[safe: s] ?? ""
                HStack(alignment: .top, spacing: 0) {
                    Text(v).font(.system(size: size, weight: won ? .heavy : .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(won ? Color.white : Color.white.opacity(0.55))
                    if !tb.isEmpty {
                        Text(tb).font(.system(size: size * 0.55, weight: .bold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(Theme.secondary).baselineOffset(size * 0.45)
                    }
                }
                .lineLimit(1).fixedSize()
                .frame(width: tb.isEmpty ? cell : cell + size * 0.6, alignment: .trailing)
            }
        }
        .fixedSize()
    }
}

struct TennisRow: View {
    @Environment(DataStore.self) private var store
    let game: Game

    private var hidden: Bool { store.scoreHidden(game) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6.0) {
            HStack(spacing: 5.5) {
                Text([game.roundName, game.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                Spacer(minLength: 8)
                if game.isLive { Circle().fill(Theme.live).frame(width: 5.5, height: 5.5) }
                Text(game.state == .pre ? GameText.dayTime(game.date) : GameText.status(game))
                    .font(.rounded(12, .semibold)).foregroundStyle(game.isLive ? Theme.live : Theme.secondary)
                    .lineLimit(1).fixedSize()
                    .padding(.trailing, 12.5)    // sits over the set grid, not over the arrow column
            }
            ForEach(Array(game.competitors.prefix(2).enumerated()), id: \.offset) { i, c in
                HStack(spacing: 7.5) {
                    TennisFlags(c: c)
                    // Rest-gaps: the live serve dot — the feed's own `possession` flag on the server.
                    if game.isLive, c.serving == true, !hidden {
                        Circle().fill(Theme.gold).frame(width: 7, height: 7).accessibilityLabel(Text(L.s("Serving")))
                    }
                    Text(c.pairName ?? c.shortName)
                        .font(.rounded(16, (hidden ? ResultTone.plain : GameText.tone(c, in: game)).weight(.medium)))
                        .foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.tail)
                    if let s = c.seed, !s.isEmpty { Text("(\(s))").font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).fixedSize() }
                    if let b = TennisGrid.endBadge(game, i), !hidden { Text(b).font(.rounded(11, .heavy)).foregroundStyle(Theme.live).fixedSize() }
                    Spacer(minLength: 6)
                    if game.state != .pre {
                        if hidden {
                            I20Icon("eye.slash", size: 10.5, weight: .regular).foregroundStyle(Theme.tertiary)
                        } else {
                            TennisSetCells(game: game, index: i).layoutPriority(2)
                        }
                    }
                    Group {
                        if c.isWinner == true, !hidden { I20Icon("arrowtriangle.left.fill", size: 7.5, weight: .bold) }
                        else { Color.clear }
                    }
                    .frame(width: 9)
                }
                .frame(minHeight: 23.5)
                .opacity((hidden ? ResultTone.plain : GameText.tone(c, in: game)).opacity)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture { if hidden { store.revealed.insert(game.id) } }
    }
}

/// Match page score card: a "Set" header aligned to the same grid.
struct TennisScoreCard: View {
    let game: Game
    let hidden: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Rest-gaps: round + court + best-of, from the competition's own fields.
            if game.roundName != nil || game.venueCourt != nil || TennisGrid.bestOf(game) != nil {
                HStack(spacing: 7) {
                    if let r = game.roundName { Text(r).font(.rounded(13.5, .bold)).foregroundStyle(Theme.gold) }
                    if let c = game.venueCourt { Text(c).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary) }
                    Spacer(minLength: 0)
                    if let bo = TennisGrid.bestOf(game) { Text(bo).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary) }
                }
            }
            HStack(spacing: 7.5) {
                Text(game.note ?? "").font(.rounded(14, .bold)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 6)
                HStack(spacing: 2) {
                    ForEach(0..<TennisGrid.setCount(game), id: \.self) { s in
                        Text("\(s + 1)").font(.num(12, .bold)).foregroundStyle(Theme.tertiary).monospacedDigit()
                            .frame(width: setWidth(s), alignment: .trailing)
                    }
                }
                .fixedSize()
                Color.clear.frame(width: 12.5)
            }
            ForEach(Array(game.competitors.prefix(2).enumerated()), id: \.offset) { i, c in
                HStack(spacing: 9) {
                    TennisFlags(c: c, width: 25.5)
                    if game.isLive, c.serving == true, !hidden {
                        Circle().fill(Theme.gold).frame(width: 7.5, height: 7.5).accessibilityLabel(Text(L.s("Serving")))
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(c.pairName ?? c.name).font(.rounded(17, (hidden ? ResultTone.plain : GameText.tone(c, in: game)).weight(.semibold))).lineLimit(1).minimumScaleFactor(0.7)
                            if let b = TennisGrid.endBadge(game, i), !hidden { Text(b).font(.rounded(11.5, .heavy)).foregroundStyle(Theme.live).fixedSize() }
                        }
                        if c.pairName != nil { Text(c.name).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.7) }
                    }
                    Spacer(minLength: 6)
                    if !hidden, game.state != .pre { TennisSetCells(game: game, index: i, cell: 26, size: 18).layoutPriority(2) }
                    Group {
                        if c.isWinner == true, !hidden { I20Icon("trophy.fill", size: 10).foregroundStyle(Theme.gold) }
                        else { Color.clear }
                    }
                    .frame(width: 12.5)
                }
                .opacity((hidden ? ResultTone.plain : GameText.tone(c, in: game)).opacity)
            }
            // Rest-gaps: the official-style result sentence under a finished match.
            if !hidden, let sent = TennisGrid.sentence(game) {
                Text(sent).font(.rounded(13.5, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }

    /// Header cells match the widest tiebreak cell in that column.
    private func setWidth(_ s: Int) -> CGFloat {
        let tb = game.competitors.contains { !($0.tiebreaks?[safe: s] ?? "").isEmpty }
        return tb ? 26 + 12 : 26
    }
}

/// Tennis list: grouped by tournament, the main tournaments first, lesser ones (ITF, Challenger,
/// qualifying) collapsed behind "Show N more". Each tournament shows its first matches, live first.
struct TennisGroupedList<Row: View>: View {
    let games: [Game]
    @ViewBuilder let row: (Game, [Game]) -> Row
    @State private var showLesser = false
    @State private var expanded: Set<String> = []
    private var perTournament: Int { 6 }

    struct Tournament: Identifiable { let id: String; let games: [Game]; let rank: Int }

    static func rank(_ name: String) -> Int {
        let n = name.lowercased()
        if ["australian open", "roland garros", "french open", "wimbledon", "us open"].contains(where: n.contains) { return 0 }
        if n.contains("finals") || n.contains("davis cup") || n.contains("billie jean") || n.contains("united cup") { return 1 }
        if n.contains("itf") || n.contains("challenger") || n.contains("qualif") || n.contains("w15") || n.contains("w35")
            || n.contains("w50") || n.contains("w75") || n.contains("m15") || n.contains("m25") || n.contains("125") { return 9 }
        if n.contains("1000") || n.contains("masters") { return 2 }
        return 4
    }

    private var tournaments: [Tournament] {
        var order: [String] = []
        var map: [String: [Game]] = [:]
        for g in games {
            let k = g.eventName ?? g.name
            if map[k] == nil { order.append(k) }
            map[k, default: []].append(g)
        }
        let stateRank: (Game) -> Int = { $0.isLive ? 0 : $0.state == .pre ? 1 : 2 }
        return order.map { k in
            let gs = (map[k] ?? []).enumerated().sorted { (stateRank($0.element), $0.offset) < (stateRank($1.element), $1.offset) }.map(\.element)
            return Tournament(id: k, games: gs, rank: Self.rank(k))
        }
        .sorted { ($0.rank, $0.games.contains(where: \.isLive) ? 0 : 1, -$0.games.count) < ($1.rank, $1.games.contains(where: \.isLive) ? 0 : 1, -$1.games.count) }
    }

    var body: some View {
        let all = tournaments
        let top = all.filter { $0.rank < 9 }
        let main = top.isEmpty ? Array(all.prefix(1)) : top
        let lesser = all.filter { t in !main.contains { $0.id == t.id } }
        VStack(spacing: 0) {
            ForEach(main) { t in section(t) }
            if !lesser.isEmpty {
                if showLesser {
                    ForEach(lesser) { t in section(t) }
                }
                Button {
                    withAnimation(Theme.ease) { showLesser.toggle() }
                    Haptics.select()
                } label: {
                    HStack(spacing: 5.5) {
                        Text(showLesser ? L.s("Show less") : L.f("Show %d more", lesser.count))
                        Text(showLesser ? "" : (lesser.count == 1 ? L.s("tournament") : L.s("tournaments"))).foregroundStyle(Theme.secondary)
                        I20Icon(showLesser ? "chevron.up" : "chevron.down", size: 10.5, weight: .bold)
                    }
                    .font(.rounded(15, .bold)).foregroundStyle(Theme.brand)
                    .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func section(_ t: Tournament) -> some View {
        let open = expanded.contains(t.id)
        let shown = open ? t.games : Array(t.games.prefix(perTournament))
        VStack(spacing: 0) {
            HStack(spacing: 5.5) {
                I20Icon("tennisball.fill", size: 10, weight: .bold).foregroundStyle(Theme.brand)
                Text(t.id).font(.rounded(14, .heavy)).lineLimit(1)
                Spacer()
                Text(L.f("%d matches", t.games.count)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            }
            .padding(.top, 10.5).padding(.bottom, 2)
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, g in
                if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                row(g, t.games)
            }
            if t.games.count > perTournament {
                Button {
                    withAnimation(Theme.ease) { if open { expanded.remove(t.id) } else { expanded.insert(t.id) } }
                } label: {
                    Text(open ? L.s("Show less") : L.f("Show %d more", t.games.count - perTournament))
                        .font(.rounded(14, .bold)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 5.5)
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }
}
