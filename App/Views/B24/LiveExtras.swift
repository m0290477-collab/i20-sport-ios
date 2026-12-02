import SwiftUI

// MARK: - Build 24: live-row extras (owner brief B)
//
// One relay call (/x/live?leagues=…) every 5 s for the live games on screen — never a summary per game from the
// phone. Only real values are shown; anything the source lacks stays hidden. Rows keep their height: the extras
// sit where a live row already has room (under the team name, beside it, or in the centre status line).
//   NFL / college football: down & distance + ball on (centre), possession ◆ beside the name, timeouts as dots
//                           under the name, red zone tint on the down & distance
//   MLB:                    count, outs, bases diamond, inning half (centre)
//   NBA / WNBA / NCAA:      timeouts as dots, BONUS tag, possession ◆
//   Soccer:                 red cards beside the name, added time next to the clock
//   NHL:                    PP / EN tag beside the team (NHL's own public score feed)
//   Every sport:            last play, one line, in the game page header

struct LiveX: Equatable {
    var last: String?
    var dd: String?
    var on: String?
    var poss: String?
    var rz = false
    var to: [String: Int] = [:]
    var balls: Int?, strikes: Int?, outs: Int?
    var bases: [Bool]?
    var half: String?
    var inning: Int?
    var reds: [String: Int] = [:]
    var added: String?
    var bonus: Set<String> = []
    var pp: [String: String] = [:]

    init(_ j: J) {
        last = j["last"].string; dd = j["dd"].string; on = j["on"].string; poss = j["poss"].string
        rz = j["rz"].bool == true
        to = j["to"].dict.compactMapValues { $0.int }
        balls = j["b"].int; strikes = j["s"].int; outs = j["o"].int
        let b = j["bases"].array.compactMap { $0.bool }; bases = b.count == 3 ? b : nil
        half = j["half"].string; inning = j["inning"].int
        reds = j["reds"].dict.compactMapValues { $0.int }
        added = j["added"].string
        bonus = Set(j["bonus"].dict.filter { $0.value.bool == true }.keys)
        pp = j["pp"].dict.compactMapValues { $0.string }
    }
    init() {}
}

@MainActor
@Observable
final class LiveExtrasStore {
    static let shared = LiveExtrasStore()
    private(set) var x: [String: LiveX] = [:]
    @ObservationIgnored private var interest: [String: Int] = [:]
    @ObservationIgnored private var loop: Task<Void, Never>?

    static let supported: (String) -> Bool = { k in
        k.hasPrefix("soccer/") || ["football/nfl", "football/college-football", "football/ufl", "baseball/mlb", "basketball/nba", "basketball/wnba",
                                    "basketball/mens-college-basketball", "basketball/womens-college-basketball", "hockey/nhl"].contains(k)
    }

    /// Called from a `.task` of a screen showing live games: keeps those leagues polled while the screen is up.
    func watch(_ leagues: [String]) async {
        let ls = Array(Set(leagues.filter(Self.supported))).sorted()
        guard !ls.isEmpty else { return }
        for l in ls { interest[l, default: 0] += 1 }
        start()
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
        for l in ls { interest[l] = max(0, (interest[l] ?? 1) - 1); if interest[l] == 0 { interest[l] = nil } }
        if interest.isEmpty { loop?.cancel(); loop = nil }
    }

    private func start() {
        guard loop == nil else { return }
        loop = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let ls = Array(self.interest.keys).sorted().prefix(16)
                if !ls.isEmpty, UIApplication.shared.applicationState != .background,
                   let j = await RelayClient.shared.get("x/live", ["leagues": ls.joined(separator: ",")], timeout: 6) {
                    var next: [String: LiveX] = [:]
                    for (id, v) in j["g"].dict { next[id] = LiveX(v) }
                    if next != self.x { self.x = next }
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func of(_ g: Game) -> LiveX? { g.state == .live ? x[g.eventId] : nil }
}

/// Timeouts left as small dots (filled = left). NFL 3, NBA 7, WNBA / NCAA 4–5 — max taken from the sport.
struct TimeoutDots: View {
    let left: Int
    let max: Int
    var leading: Bool
    /// Build 34 (owner IMG_9129): the game header passes a bigger dot; list rows keep 3.5.
    var dot: CGFloat = 3.5
    var body: some View {
        HStack(spacing: dot * 0.8) {
            ForEach(0..<max, id: \.self) { i in
                Circle().fill(i < left ? DS.pearl.opacity(0.85) : Color.white.opacity(0.16)).frame(width: dot, height: dot)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.f("%d timeouts left", left))
    }
    static func count(for leagueKey: String) -> Int {
        switch leagueKey {
        case "basketball/nba": 7
        case "basketball/wnba": 4
        case "basketball/mens-college-basketball", "basketball/womens-college-basketball": 4
        default: 3
        }
    }
}

/// A tiny tag beside a team name (BONUS, PP, EN) or the possession mark.
struct LiveTag: View {
    let text: String
    var tint: Color = DS.mint
    var body: some View {
        Text(text).font(.system(size: 10, weight: .heavy)).foregroundStyle(tint)
            .padding(.horizontal, 3.5).padding(.vertical, 1)
            .background(Capsule().fill(tint.opacity(0.16)))
            .lineLimit(1).fixedSize()
    }
}

struct RedCardMarks: View {
    let n: Int
    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<min(n, 3), id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1, style: .continuous).fill(Color(hex: "E5322D")).frame(width: 6, height: 8.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.f("%d red cards", n))
    }
}

/// The extras under / beside one team name in a live row. Fixed small heights, so the row never grows.
struct TeamLiveExtras: View {
    let game: Game
    let team: Competitor
    let x: LiveX
    var leading: Bool
    var body: some View {
        HStack(spacing: 4) {
            if game.sport == .soccer, let n = x.reds[team.id], n > 0 { RedCardMarks(n: n) }
            if x.poss == team.id { Image(systemName: game.sport == .football ? "football.fill" : "circle.fill")
                    .font(.system(size: game.sport == .football ? 8.5 : 5, weight: .bold)).foregroundStyle(DS.champagne)
                    .accessibilityLabel(L.s("Possession")) }
            if x.bonus.contains(team.id) { LiveTag(text: L.s("BONUS"), tint: DS.champagne) }
            if let p = x.pp[team.id] { LiveTag(text: p, tint: DS.coral) }
            if let t = x.to[team.id] { TimeoutDots(left: t, max: Swift.max(t, TimeoutDots.count(for: game.leagueKey)), leading: leading) }
        }
        .frame(height: 9)
        .environment(\.layoutDirection, .leftToRight)
    }
    static func has(_ x: LiveX, _ g: Game, _ c: Competitor) -> Bool {
        (g.sport == .soccer && (x.reds[c.id] ?? 0) > 0) || x.poss == c.id || x.bonus.contains(c.id) || x.pp[c.id] != nil || x.to[c.id] != nil
    }
}

/// Centre line extras: NFL down & distance (red zone tinted) / MLB count + outs + inning half.
struct CentreLiveLine: View {
    let game: Game
    let x: LiveX
    var body: some View {
        if game.sport == .football, let dd = x.dd {
            Text([dd, x.on].compactMap { $0 }.joined(separator: " · "))
                .font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(x.rz ? DS.coral : Theme.tertiary)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityLabel(x.rz ? L.f("%@, red zone", dd) : dd)
        } else if game.sport == .baseball, let b = x.balls, let s = x.strikes {
            Text(Self.baseball(x, b, s)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                .lineLimit(1).minimumScaleFactor(0.6)
        } else if game.sport == .soccer, let a = x.added {
            Text(L.f("Added time %@", a)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
        }
    }
    static func baseball(_ x: LiveX, _ b: Int, _ s: Int) -> String {
        let h: String? = switch x.half { case "top": "▲"; case "bot": "▼"; case "mid": L.s("Mid"); case "end": L.s("End"); default: nil }
        return [h.map { $0 + (x.inning.map { String($0) } ?? "") }, "\(b)-\(s)", x.outs.map { L.f("%d out", $0) }].compactMap { $0 }.joined(separator: " · ")
    }
    static func has(_ x: LiveX, _ g: Game) -> Bool {
        (g.sport == .football && x.dd != nil) || (g.sport == .baseball && x.balls != nil) || (g.sport == .soccer && x.added != nil)
    }
}

/// Game page header: the last play in one line (every sport), under the score.
struct LastPlayLine: View {
    let game: Game
    @State private var store = LiveExtrasStore.shared
    var body: some View {
        Group {
            if let t = store.of(game)?.last, !t.isEmpty {
                Text(t).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.mist)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(L.f("Last play: %@", t))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.of(game)?.last)
        .task(id: game.state == .live ? game.leagueKey : "") { if game.state == .live { await store.watch([game.leagueKey]) } }
    }
}
