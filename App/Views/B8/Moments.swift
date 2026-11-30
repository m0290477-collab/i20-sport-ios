import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Moments (build 8): key plays as cards, one-tap preset reactions, heat meter, preset chants,
// "Moment of the match" vote at full time, shareable card. No free text anywhere.

struct KeyMoment: Identifiable, Hashable {
    enum Kind: String, Hashable { case goal, ownGoal, penalty, red, missedPenalty, video, score }
    let id: String
    let kind: Kind
    let clock: String
    let minute: Int
    let isHome: Bool?
    let player: String
    let playerId: String?
    let assist: String?
    let homeScore: Int?
    let awayScore: Int?
    let shot: MCShot?
    let statLine: String?
    let sportTitle: String?
    /// Build 11 (Moments chips): a score of any sport ("Goals") / a big moment ("Big plays").
    var scoring: Bool = false
    var big: Bool = false

    var title: String {
        switch kind {
        case .goal: L.s("GOAL")
        case .ownGoal: L.s("OWN GOAL")
        case .penalty: L.s("PENALTY GOAL")
        case .red: L.s("RED CARD")
        case .missedPenalty: L.s("PENALTY MISSED")
        case .video: L.s("VAR")
        case .score: sportTitle ?? L.s("MOMENT")
        }
    }
    var symbol: String {
        switch kind {
        case .goal, .ownGoal, .penalty: "goal.ball"
        case .red: "rectangle.portrait.fill"
        case .missedPenalty: "xmark.circle.fill"
        case .video: "tv.fill"
        case .score: "flame.fill"
        }
    }
    var surname: String { player.split(separator: " ").last.map(String.init) ?? player }
    /// Short text the relay keeps for the Live Activity ("GOAL · Salah 67'"). Always English keys + names.
    var label: String { [kind == .score ? (sportTitle ?? "MOMENT") : kind.rawValue.uppercased(), surname + " " + clock].joined(separator: " · ") }
    var photo: URL? { playerId.flatMap(PlayerSearch.fotmobPhoto) }
}

/// Build 13: not main-actor bound — the Moments feed builds every filter's list off the main thread.
enum KeyMoments {
    /// `includeBig`: also non-scoring big plays (turnovers, long gains) — the Moments feed's "Big plays" chip.
    static func build(game g: Game, mc: MatchCenterData?, detail: GameDetail?, includeBig: Bool = false) -> [KeyMoment] {
        if g.sport == .soccer, let mc, !mc.events.isEmpty { return soccer(g, mc) }
        return fromPlays(g, detail, includeBig: includeBig)
    }

    private static func surname(_ n: String) -> String { n.split(separator: " ").last.map(String.init) ?? n }

    private static func soccer(_ g: Game, _ mc: MatchCenterData) -> [KeyMoment] {
        let people = (mc.home?.starters ?? []) + (mc.home?.subs ?? []) + (mc.away?.starters ?? []) + (mc.away?.subs ?? [])
        func person(_ name: String?) -> MCPlayer? {
            guard let name, !name.isEmpty else { return nil }
            return people.first { $0.name == name } ?? people.first { surname($0.name) == surname(name) }
        }
        let goalsBy = Dictionary(grouping: mc.events.filter { $0.type == "Goal" && !$0.ownGoal }, by: { $0.player ?? "" }).mapValues(\.count)
        var out: [KeyMoment] = []
        for e in mc.events {
            var kind: KeyMoment.Kind?
            if e.type == "Goal" { kind = e.ownGoal ? .ownGoal : (e.penalty ? .penalty : .goal) }
            else if e.type == "Card", e.isRed { kind = .red }
            else if e.type == "MissedPenalty" { kind = .missedPenalty }
            else if e.varText != nil { kind = .video }
            guard let kind, let name = e.player, !name.isEmpty else { continue }
            let p = person(name)
            var stats: [String] = []
            if let n = goalsBy[name], n > 1, kind == .goal || kind == .penalty { stats.append(L.f("%d goals", n)) }
            if let r = p?.rating { stats.append("★ " + String(format: "%.1f", r)) }
            if kind == .video, let v = e.varText { stats.append(v) }
            var shot: MCShot?
            if kind == .goal || kind == .penalty || kind == .ownGoal {
                shot = mc.shots.first(where: { $0.isGoal && $0.minute == e.minute && surname($0.player) == surname(name) })
            }
            // Big: red cards, penalties (scored or missed), VAR, and late (85'+) goals that level or win it.
            let goal = kind == .goal || kind == .penalty || kind == .ownGoal
            let late = goal && e.minute >= 85 && (e.homeScore.flatMap { h in e.awayScore.map { a in abs(h - a) <= 1 } } ?? false)
            out.append(KeyMoment(id: "s-" + e.id, kind: kind, clock: e.clock, minute: e.minute, isHome: e.isHome, player: name,
                                 playerId: p?.id, assist: e.assist, homeScore: e.homeScore, awayScore: e.awayScore, shot: shot,
                                 statLine: stats.isEmpty ? nil : stats.joined(separator: " · "), sportTitle: nil,
                                 scoring: goal, big: kind == .red || kind == .penalty || kind == .missedPenalty || kind == .video || late))
        }
        return out.reversed()          // newest first
    }

    private static func fromPlays(_ g: Game, _ d: GameDetail?, includeBig: Bool) -> [KeyMoment] {
        guard let d else { return [] }
        let title: String = switch g.sport {
        case .football: L.s("TOUCHDOWN")
        case .hockey: L.s("GOAL")
        case .baseball: L.s("RUN")
        case .basketball: L.s("BIG PLAY")
        case .rugby, .rugbyLeague: L.s("TRY")
        default: L.s("MOMENT")
        }
        var out: [KeyMoment] = []
        var prev: (Int, Int)? = nil
        // Build 13: the score just before each play (plays are newest first, so it is the next older play's).
        var olderScore: [String: (Int, Int)] = [:]
        if g.sport == .basketball {
            var last: (Int, Int)? = nil
            for p in d.plays.reversed() {
                if let last { olderScore[p.id] = last }
                if let h = p.homeScore, let a = p.awayScore { last = (h, a) }
            }
        }
        var andOne: (String, String?)? = nil
        for p in d.plays where !p.text.isEmpty {
            defer { if let h = p.homeScore, let a = p.awayScore { prev = (h, a) } }
            let sum: PlaySummary.Result = g.sport == .football
                ? PlaySummary.football(p.text, scoring: p.isScoring)
                : PlaySummary.generic(p.text, scoring: p.isScoring && g.sport != .basketball, key: p.isKey)
            // Basketball scores constantly: only plays flagged as key make a card. Elsewhere scoring plays, plus
            // (feed only) the non-scoring big plays.
            // Build 13 (owner, IMG_8922): basketball cards only for real highlights (dunks, threes that matter,
            // blocks, steals, and-ones, late lead changes, buzzer beaters); never plain free throws or short jumpers.
            var hoop: String? = nil
            if g.sport == .basketball {
                if Self.isAndOneFreeThrow(p) { andOne = (p.clock, p.teamId) }
                hoop = Self.hoopsTitle(p, before: olderScore[p.id], league: g.leagueKey)
                // Plays run newest first, so the and-one free throw is seen just before its made basket.
                if let a = andOne, a.0 == p.clock, a.1 == p.teamId, !p.text.lowercased().contains("free throw"),
                   p.text.lowercased().contains(" makes ") {
                    hoop = hoop ?? L.s("AND-ONE")
                    if hoop != L.s("BUZZER BEATER") && hoop != L.s("LEAD CHANGE") { hoop = L.s("AND-ONE") }
                    andOne = nil
                }
            }
            let keep: Bool = g.sport == .basketball ? hoop != nil : (p.isScoring || (includeBig && sum.big && g.sport == .football))
            guard keep else { continue }
            // A score that levels the game or puts a team in front is a big moment too.
            var big = sum.big || g.sport == .basketball
            if p.isScoring, let h = p.homeScore, let a = p.awayScore, let pr = prev {
                let before = pr.0 == pr.1 ? 0 : (pr.0 > pr.1 ? 1 : -1), after = h == a ? 0 : (h > a ? 1 : -1)
                if before != after { big = true }
            }
            let low = sum.text.lowercased()
            let field = g.sport == .football && low.contains("field goal")
            let cardTitle: String = {
                if let hoop { return hoop }
                guard g.sport == .football else { return title }
                if field { return L.s("FIELD GOAL") }
                if low.contains("interception") || low.contains("pick-six") { return L.s("INTERCEPTION") }
                if low.contains("fumble") { return L.s("FUMBLE") }
                if low.contains("safety") { return L.s("SAFETY") }
                if !p.isScoring && !low.contains(" td") { return L.s("BIG PLAY") }
                return title
            }()
            out.append(KeyMoment(id: "p-" + p.id, kind: .score, clock: p.clock, minute: 0, isHome: p.teamId.map { $0 == g.home?.id },
                                 player: sum.actor ?? p.text.split(separator: " ").prefix(2).joined(separator: " "), playerId: nil, assist: nil,
                                 homeScore: p.homeScore, awayScore: p.awayScore, shot: nil, statLine: sum.text,
                                 sportTitle: cardTitle, scoring: sum.scoring && g.sport != .basketball, big: big))
            if out.count >= 30 { break }
        }
        return out
    }

    /// Seconds left in the period from "1:22" / "41.2" / "0.0".
    static func clockSeconds(_ c: String) -> Double? {
        let parts = c.split(separator: ":")
        if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) { return m * 60 + s }
        return Double(c)
    }

    /// The card title for a basketball play worth a card, nil for an ordinary one.
    static func hoopsTitle(_ p: Play, before prev: (Int, Int)?, league: String) -> String? {
        let low = p.text.lowercased()
        if low.contains("free throw") { return nil }
        let made = low.contains(" makes ") || low.contains(" made ") || p.isScoring
        let missed = low.contains(" misses ") || low.contains(" missed ")
        let regulation = league.contains("college") && !league.contains("women") ? 2 : 4
        let secs = clockSeconds(p.clock) ?? 999
        let period = p.period ?? 0
        let clutch = period >= regulation && secs <= 300
        // Lead change / tie in the last 5 minutes of the 4th (or OT).
        var leadChange = false
        if made, let h = p.homeScore, let a = p.awayScore, let pr = prev {
            let before = pr.0 == pr.1 ? 0 : (pr.0 > pr.1 ? 1 : -1), after = h == a ? 0 : (h > a ? 1 : -1)
            leadChange = before != after
        }
        if made, secs <= 1.0, !missed { return L.s("BUZZER BEATER") }
        if made, clutch, leadChange { return L.s("LEAD CHANGE") }
        if made, low.contains("dunk") || low.contains("alley oop") || low.contains("alley-oop") || low.contains("slam") { return L.s("DUNK") }
        if made, low.contains("three point") || low.contains("3-pt") || low.contains("three-point") {
            let feet = low.range(of: #"(\d+)-foot"#, options: .regularExpression).flatMap { Int(low[$0].prefix { $0.isNumber }) } ?? 0
            if clutch || leadChange || feet >= 28 { return L.s("3-POINTER") }
            return nil
        }
        if low.contains("block") { return L.s("BLOCK") }
        if low.contains("steal") { return L.s("STEAL") }
        return nil
    }

    /// "makes free throw 1 of 1" right after a made shot = and-one.
    static func isAndOneFreeThrow(_ p: Play) -> Bool {
        let low = p.text.lowercased()
        return low.contains("makes free throw 1 of 1") || low.contains("and one") || low.contains("and-one")
    }
}

// MARK: - Relay state

@MainActor
@Observable
final class MomentsStore {
    static let shared = MomentsStore()
    struct State: Equatable {
        var reactions: [String: [String: Int]] = [:]
        var mine: [String: String] = [:]
        var heat: Int = 0
        var chants: [String: Int] = [:]
        var hottestId: String?
        var hottestLabel: String?
        var motm: [String: Int] = [:]
        var myMotm: String?
    }
    private(set) var states: [String: State] = [:]
    @ObservationIgnored private var loadedAt: [String: Date] = [:]

    static func key(_ g: Game) -> String { g.leagueKey + ":" + g.eventId }
    func state(_ g: Game) -> State { states[Self.key(g)] ?? State() }
    /// For the Live Activity (also sent by the relay): the hottest moment once it has a few reactions.
    static func hotLabel(for g: Game) -> String? {
        let s = shared.state(g)
        guard let id = s.hottestId, (s.reactions[id]?.values.reduce(0, +) ?? 0) >= 3 else { return nil }
        return s.hottestLabel
    }

    func load(_ g: Game, force: Bool = false) async {
        let k = Self.key(g)
        if !force, let at = loadedAt[k], Date().timeIntervalSince(at) < (g.isLive ? 12 : 120) { return }
        loadedAt[k] = Date()
        guard let j = await RelayClient.shared.get("m/state", ["game": k, "device": RelayClient.shared.deviceId]) else { return }
        apply(j, k)
    }

    private func apply(_ j: J, _ k: String) {
        var s = State()
        for (id, v) in j["reactions"].dict { s.reactions[id] = v.dict.mapValues { $0.int ?? 0 } }
        for (id, v) in j["mine"].dict { s.mine[id] = v.string }
        s.heat = j["heat"].int ?? 0
        s.chants = j["chants"].dict.mapValues { $0.int ?? 0 }
        s.hottestId = j["hottest"]["id"].string
        s.hottestLabel = j["hottest"]["label"].string
        s.motm = j["motm"]["counts"].dict.mapValues { $0.int ?? 0 }
        s.myMotm = j["motm"]["mine"].string
        if states[k] != s { states[k] = s }
    }

    func react(_ g: Game, _ m: KeyMoment, _ r: String) async {
        let k = Self.key(g)
        var s = state(g)
        let previous = s.mine[m.id]
        let next: String? = previous == r ? nil : r
        // Optimistic: the tap shows at once; the relay's answer then replaces it.
        if let previous { s.reactions[m.id, default: [:]][previous, default: 1] -= 1 }
        if let next { s.reactions[m.id, default: [:]][next, default: 0] += 1 }
        s.mine[m.id] = next
        states[k] = s
        var body: [String: Any] = ["game": k, "moment": m.id, "label": m.label, "device": RelayClient.shared.deviceId]
        if let next { body["r"] = next } else { body["r"] = NSNull() }
        if let j = await RelayClient.shared.post("m/react", body) { apply(j, k) }
    }

    func chant(_ g: Game, _ c: String) async {
        let k = Self.key(g)
        var s = state(g); s.chants[c, default: 0] += 1; states[k] = s
        if let j = await RelayClient.shared.post("m/chant", ["game": k, "chant": c, "device": RelayClient.shared.deviceId]) { apply(j, k) }
    }

    func voteMotm(_ g: Game, _ m: KeyMoment) async {
        let k = Self.key(g)
        var s = state(g)
        guard s.myMotm == nil else { return }
        s.myMotm = m.id; s.motm[m.id, default: 0] += 1; states[k] = s
        if let j = await RelayClient.shared.post("m/motm", ["game": k, "moment": m.id, "device": RelayClient.shared.deviceId]) { apply(j, k) }
    }
}

enum MomentReaction: String, CaseIterable, Identifiable {
    case fire, goat, wow, clap, laugh, sad
    var id: String { rawValue }
    var emoji: String {
        switch self {
        case .fire: return "🔥"
        case .goat: return "🐐"
        case .wow: return "😮"
        case .clap: return "👏"
        case .laugh: return "😂"
        case .sad: return "💔"
        }
    }
    var name: String {
        switch self {
        case .fire: return L.s("Fire")
        case .goat: return L.s("Legend")
        case .wow: return L.s("Wow")
        case .clap: return L.s("Applause")
        case .laugh: return L.s("Funny")
        case .sad: return L.s("Heartbreak")
        }
    }
}

/// Preset chants. Each has its own English and Arabic text; the app language picks which one shows.
enum Chant: String, CaseIterable, Identifiable {
    case yalla, vamos, come_on, defence, one_more, what_a_goal, referee, champions
    var id: String { rawValue }
    var text: String {
        let ar = L.isArabic
        switch self {
        case .yalla: return ar ? "يلا يلا!" : "Yalla!"
        case .vamos: return ar ? "هيا بنا!" : "Vamos!"
        case .come_on: return ar ? "شدّوا حيلكم!" : "Come on!"
        case .defence: return ar ? "دفاع دفاع!" : "De-fence!"
        case .one_more: return ar ? "واحد ثاني!" : "One more!"
        case .what_a_goal: return ar ? "يا سلام!" : "What a goal!"
        case .referee: return ar ? "يا حكم!" : "Ref!"
        case .champions: return ar ? "أبطال!" : "Champions!"
        }
    }
    var emoji: String {
        switch self {
        case .yalla: return "📣"
        case .vamos: return "💪"
        case .come_on: return "🙌"
        case .defence: return "🧱"
        case .one_more: return "☝️"
        case .what_a_goal: return "🤩"
        case .referee: return "🟨"
        case .champions: return "🏆"
        }
    }
}

// MARK: - Tab

struct MomentsTab: View {
    let game: Game
    let mc: MatchCenterData?
    let detail: GameDetail?
    let homeColor: Color
    let awayColor: Color
    @State private var moments = MomentsStore.shared

    var body: some View {
        let list = KeyMoments.build(game: game, mc: mc, detail: detail)
        let st = moments.state(game)
        VStack(spacing: 14) {
            if game.state != .pre { HeatChantCard(game: game, state: st, homeColor: homeColor, awayColor: awayColor) }
            if game.state == .post, list.count > 1 { MotmCard(game: game, moments: Array(list.prefix(8)), state: st, homeColor: homeColor, awayColor: awayColor) }
            if list.isEmpty {
                EmptyCard(title: game.state == .pre ? L.s("Moments start at kick-off") : L.s("No key moments yet"),
                          subtitle: L.s("Goals, red cards and big plays appear here as cards you can react to.")).card()
            }
            ForEach(list) { m in
                MomentCard(game: game, moment: m, state: st, homeColor: homeColor, awayColor: awayColor)
            }
        }
        .task(id: game.state.rawValue) {
            await moments.load(game, force: true)
            // Live: the counts refresh every 12 s while this tab is open (one small request, nothing else polls).
            while game.isLive, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(12 * Heat.factor))
                guard !Task.isCancelled else { break }
                await DataStore.shared.waitForForeground()
                await moments.load(game)
            }
        }
    }
}

/// Live heat meter (how much fans are reacting right now) + preset chants.
struct HeatChantCard: View {
    let game: Game
    let state: MomentsStore.State
    let homeColor: Color
    let awayColor: Color
    @State private var burst: [ChantBurst] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct ChantBurst: Identifiable { let id = UUID(); let text: String; let x: CGFloat }

    private var heatWord: String {
        switch state.heat {
        case ..<15: L.s("Calm")
        case ..<40: L.s("Warming up")
        case ..<70: L.s("Hot")
        default: L.s("On fire")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                V2CardHeader(symbol: "flame.fill", tint: Color(red: 1, green: 0.5, blue: 0.15), title: L.s("Fan heat"), trailing: heatWord)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.8, blue: 0.2), Color(red: 1, green: 0.45, blue: 0.1), Theme.live],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(14, geo.size.width * CGFloat(state.heat) / 100))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: state.heat)
                }
            }
            .frame(height: 12)
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityElement().accessibilityLabel(L.s("Fan heat")).accessibilityValue("\(state.heat)%, \(heatWord)")
            Text(L.s("Quick chants")).font(.rounded(13, .heavy)).foregroundStyle(Theme.tertiary).textCase(.uppercase)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(Chant.allCases) { c in
                    Button { send(c) } label: {
                        HStack(spacing: 6) {
                            Text(c.emoji)
                            Text(c.text).font(.rounded(15, .heavy)).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 2)
                            if let n = state.chants[c.rawValue], n > 0 {
                                Text(Self.compact(n)).font(.num(12, .heavy)).foregroundStyle(Theme.secondary).monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 12).frame(height: 42)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
        .overlay(alignment: .bottom) {
            ZStack {
                ForEach(burst) { b in
                    Text(b.text).font(.rounded(17, .black)).foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.brand.opacity(0.85)))
                        .offset(x: b.x)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                }
            }
            .padding(.bottom, 60)
            .allowsHitTesting(false)
        }
    }

    private func send(_ c: Chant) {
        Haptics.tap()
        Task { await MomentsStore.shared.chant(game, c.rawValue) }
        guard !reduceMotion else { return }
        let b = ChantBurst(text: c.emoji + " " + c.text, x: CGFloat.random(in: -60...60))
        withAnimation(.easeOut(duration: 0.25)) { burst.append(b) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { withAnimation(.easeIn(duration: 0.25)) { burst.removeAll { $0.id == b.id } } }
    }

    static func compact(_ n: Int) -> String { n >= 1000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)" }
}

/// One key moment: badge, player photo + stat line, score, mini 2D replay (goals with shot data), reactions, share.
struct MomentCard: View {
    let game: Game
    let moment: KeyMoment
    let state: MomentsStore.State
    let homeColor: Color
    let awayColor: Color
    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sideColor: Color { moment.isHome == true ? homeColor : moment.isHome == false ? awayColor : Theme.brand }
    private var team: Competitor? { moment.isHome == true ? game.home : moment.isHome == false ? game.away : nil }
    private var badgeColor: Color {
        switch moment.kind {
        case .red: Theme.live
        case .missedPenalty, .video: Color(white: 0.5)
        default: Theme.brand
        }
    }

    var body: some View {
        let counts = state.reactions[moment.id] ?? [:]
        let total = counts.values.reduce(0, +)
        let hot = state.hottestId == moment.id && total >= 3
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label { Text(moment.title) } icon: { I20Icon(moment.symbol, size: 13, weight: .black) }.font(.rounded(13, .black)).labelStyle(.titleAndIcon)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Capsule().fill(badgeColor.opacity(0.22))).foregroundStyle(badgeColor)
                Text(moment.clock).font(.num(15, .heavy)).monospacedDigit().foregroundStyle(Theme.secondary)
                if hot {
                    Label(L.s("Hottest"), systemImage: "flame.fill").font(.rounded(12, .heavy)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.15))
                }
                Spacer()
                if let h = moment.homeScore, let a = moment.awayScore {
                    Text(game.homeFirst ? "\(h)–\(a)" : "\(a)–\(h)").font(.num(17, .heavy)).monospacedDigit()
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            HStack(spacing: 14) {
                if moment.playerId != nil {
                    PlayerAvatar(player: FollowedPlayer(playerId: moment.playerId ?? "", source: "fm", name: moment.player, photoURL: moment.photo),
                                 size: 60, ring: sideColor)
                } else {
                    TeamLogo(url: team?.logoURL, size: 48, fallbackText: team?.abbreviation ?? "")
                        .frame(width: 60, height: 60).background(Circle().fill(Color.white.opacity(0.06)))
                }
                VStack(alignment: .leading, spacing: 3) {
                    // Build 11: our own short summary (2 lines max, already cut at a clause boundary).
                    Text(moment.kind == .score ? (moment.statLine ?? moment.player) : moment.player)
                        .font(.rounded(moment.kind == .score ? 17 : 21, .heavy)).lineLimit(moment.kind == .score ? 2 : 1)
                        .minimumScaleFactor(moment.kind == .score ? 0.85 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                    if moment.kind != .score {
                        HStack(spacing: 6) {
                            TeamLogo(url: team?.logoURL, size: 16, fallbackText: team?.abbreviation ?? "")
                            Text([team?.shortName, moment.assist.map { L.f("assist %@", $0) }].compactMap { $0 }.joined(separator: " · "))
                                .font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                        }
                        if let s = moment.statLine { Text(s).font(.rounded(14, .heavy)).foregroundStyle(Theme.gold).lineLimit(1) }
                    }
                }
                Spacer(minLength: 0)
            }
            if let shot = moment.shot {
                ZStack(alignment: .bottomTrailing) {
                    TimelineView(.animation(minimumInterval: 1 / 60, paused: start == nil)) { tl in
                        let p = progress(tl.date)
                        ReplayPitch(shot: shot, progress: p, color: sideColor)
                            .onChange(of: p >= 1) { _, done in if done { start = nil } }
                    }
                    .aspectRatio(1.6, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Button { replay() } label: {
                        I20Icon("arrow.counterclockwise", size: 14, weight: .heavy).foregroundStyle(.black)
                            .frame(width: 36, height: 36).background(Circle().fill(Color.white))
                    }
                    .buttonStyle(.plain).padding(10)
                    .accessibilityLabel(L.s("Replay"))
                }
                .environment(\.layoutDirection, .leftToRight)
                .onTapGesture { replay() }
            }
            HStack(spacing: 6) {
                ForEach(MomentReaction.allCases) { r in
                    let mine = state.mine[moment.id] == r.rawValue
                    let n = counts[r.rawValue] ?? 0
                    Button {
                        Haptics.tap()
                        Task { await MomentsStore.shared.react(game, moment, r.rawValue) }
                    } label: {
                        VStack(spacing: 1) {
                            Text(r.emoji).font(.system(size: 20)).scaleEffect(mine && !reduceMotion ? 1.12 : 1).emojiPop(mine ? 1 : 0)
                            Text(n > 0 ? HeatChantCard.compact(n) : " ").font(.num(11, .heavy)).monospacedDigit()
                                .foregroundStyle(mine ? Color.white : Theme.tertiary)
                        }
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(mine ? sideColor.opacity(0.45) : Color.white.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(mine ? sideColor : Color.clear, lineWidth: 1.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(r.name)
                    .accessibilityValue(n > 0 ? "\(n)" : "")
                    .accessibilityAddTraits(mine ? .isSelected : [])
                }
                // The picture is drawn only when the share sheet asks for it (no images kept per card).
                ShareLink(item: MomentShareImage(game: game, moment: moment),
                          preview: SharePreview(moment.title + " · " + moment.player, image: Image("BrandMark"))) {
                    I20Icon("square.and.arrow.up", size: 16, weight: .heavy).foregroundStyle(.white)
                        .frame(width: 46, height: 50)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                }
                .accessibilityLabel(L.s("Share"))
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .card(tint: sideColor)
    }

    private func progress(_ d: Date) -> Double {
        guard let s = start else { return 1 }
        return min(1, max(0, d.timeIntervalSince(s) / 1.6))
    }
    private func replay() { Haptics.select(); start = reduceMotion ? nil : Date() }

}

/// Share item for one moment: rendered to PNG on demand by the share sheet.
struct MomentShareImage: Transferable {
    let game: Game
    let moment: KeyMoment
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            let img = await MomentShareImage.render(item)
            return img?.pngData() ?? Data()
        }
    }
    @MainActor static func render(_ item: MomentShareImage) -> UIImage? {
        let team = item.moment.isHome == true ? item.game.home : item.moment.isHome == false ? item.game.away : nil
        let color = team.map { Color(hex: TeamColor.usable($0.colorHex, $0.altColorHex)) } ?? Theme.brand
        let card = MomentShareCard(game: item.game, moment: item.moment, color: color)
            .frame(width: 360, height: 450)
            .environment(\.colorScheme, .dark)
            .environment(\.layoutDirection, .leftToRight)
        let r = ImageRenderer(content: card)
        r.scale = 3
        return r.uiImage
    }
}

/// The picture that is shared: our own design, the score, the moment, the app mark. No outside branding.
struct MomentShareCard: View {
    let game: Game
    let moment: KeyMoment
    let color: Color
    var body: some View {
        ZStack {
            LinearGradient(colors: [color, color.opacity(0.35), .black], startPoint: .top, endPoint: .bottom)
            VStack(spacing: 14) {
                Text(moment.title).font(.system(size: 44, weight: .black)).fontWidth(.expanded).minimumScaleFactor(0.5).lineLimit(1)
                Text(moment.kind == .score ? (moment.statLine ?? "") : moment.player).font(.system(size: 26, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6)
                Text(moment.clock).font(.system(size: 20, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                if let s = moment.statLine, moment.kind != .score { Text(s).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 1, green: 0.8, blue: 0.2)) }
                HStack(spacing: 16) {
                    Text(game.leftSide?.abbreviation ?? "").font(.system(size: 22, weight: .heavy, design: .rounded))
                    Text(scoreText).font(.system(size: 46, weight: .heavy, design: .rounded)).monospacedDigit()
                    Text(game.rightSide?.abbreviation ?? "").font(.system(size: 22, weight: .heavy, design: .rounded))
                }
                Spacer().frame(height: 8)
                HStack(spacing: 6) {
                    Image("BrandMark").resizable().frame(width: 20, height: 20).clipShape(RoundedRectangle(cornerRadius: 5))
                    Text("i20 Sport").font(.system(size: 14, weight: .bold, design: .rounded))
                }
            }
            .foregroundStyle(.white)
            .padding(24)
        }
    }
    private var scoreText: String {
        guard let h = moment.homeScore, let a = moment.awayScore else { return "\(game.leftSide?.score ?? "") – \(game.rightSide?.score ?? "")" }
        return game.homeFirst ? "\(h) – \(a)" : "\(a) – \(h)"
    }
}

/// Full time: fans pick the moment of the match (one vote per phone), then everyone sees the split.
struct MotmCard: View {
    let game: Game
    let moments: [KeyMoment]
    let state: MomentsStore.State
    let homeColor: Color
    let awayColor: Color

    var body: some View {
        let total = max(1, state.motm.values.reduce(0, +))
        let voted = state.myMotm != nil
        VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "trophy.fill", tint: Theme.gold, title: L.s("Moment of the match"),
                         trailing: voted ? L.f("%d votes", state.motm.values.reduce(0, +)) : L.s("Vote"))
            ForEach(moments) { m in
                let n = state.motm[m.id] ?? 0
                let pct = Double(n) / Double(total)
                let mine = state.myMotm == m.id
                Button {
                    guard !voted else { return }
                    Haptics.select()
                    Task { await MomentsStore.shared.voteMotm(game, m) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: mine ? "checkmark.circle.fill" : (voted ? "circle" : "circle.dashed"))
                            .font(.system(size: 18, weight: .bold)).foregroundStyle(mine ? Theme.gold : Theme.tertiary)
                        Text(m.clock).font(.num(14, .heavy)).monospacedDigit().foregroundStyle(Theme.secondary).frame(width: 46, alignment: .leading)
                        Text(m.title + " · " + (m.kind == .score ? m.player : m.surname)).font(.rounded(16, .bold)).lineLimit(1)
                        Spacer(minLength: 4)
                        if voted { Text("\(Int((pct * 100).rounded()))%").font(.num(15, .heavy)).monospacedDigit() }
                    }
                    .padding(.horizontal, 12).frame(height: 46)
                    .background(alignment: .leading) {
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill((m.isHome == true ? homeColor : awayColor).opacity(voted ? 0.35 : 0))
                                .frame(width: voted ? geo.size.width * pct : 0)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mine ? .isSelected : [])
            }
        }
        .card(tint: Theme.gold.opacity(0.7))
    }
}
