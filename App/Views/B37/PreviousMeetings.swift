import SwiftUI

/// b37 (owner IMG_9166: "Previous meetings" messy, no soul): one Previous meetings card for every sport. Past results
/// only (no "Next" fixture), a summary strip (both crests, W · Draws · W, a three-colour bar in the team colours,
/// counted from the rows listed), then fixed columns — date (+ competition) | home crest + name | score pill |
/// away crest + name | result dot from the current home team's side — so every score sits in one vertical line.
/// Rows are built once per input (memo), never on a redraw.
struct MeetingRow: Identifiable {
    let id: String
    let date: String
    let comp: String?
    let homeName: String, awayName: String
    let homeLogo: URL?, awayLogo: URL?
    let homeAbbr: String, awayAbbr: String
    let score: String
    let homeTone: ResultTone, awayTone: ResultTone
    /// Result for the current game's home team (.plain when the row's sides could not be matched).
    let ours: ResultTone
    /// The past game itself when the source gave one with ids (ESPN), so the row opens its page.
    let link: Game?
}

struct MeetingsModel {
    let rows: [MeetingRow]
    let homeWins: Int, draws: Int, awayWins: Int
    var counted: Int { homeWins + draws + awayWins }
}

enum PreviousMeetings {
    private static var memo: [Int: MeetingsModel] = [:]

    private static func dateText(_ d: Date?) -> String {
        guard let d else { return "" }
        return d.formatted(.dateTime.month(.abbreviated).day().year().locale(L.language.locale))
    }

    private static func model(_ rows: [MeetingRow]) -> MeetingsModel {
        MeetingsModel(rows: rows, homeWins: rows.filter { $0.ours == .win }.count,
                      draws: rows.filter { $0.ours == .draw }.count, awayWins: rows.filter { $0.ours == .loss }.count)
    }

    private static func cached(_ key: Int, _ make: () -> MeetingsModel) -> MeetingsModel {
        if let m = memo[key] { return m }
        let m = make()
        if memo.count > 60 { memo.removeAll() }
        memo[key] = m
        return m
    }

    /// Match-centre meetings (names only, no ids): past rows with a real score, newest first.
    static func fromMatchCentre(game: Game, meetings: [MCMeeting]) -> MeetingsModel {
        var h = Hasher(); h.combine("mc"); h.combine(game.id); h.combine(meetings); h.combine(L.code)
        return cached(h.finalize()) {
            let now = Date()
            let past = meetings.filter { m in
                if let d = m.date, d > now { return false }
                return ToneScore.split(m.score) != nil
            }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
            let rows = past.map { m -> MeetingRow in
                let t = ResultTone.pair(text: m.score)
                let hc = side(m.home, game), ac = side(m.away, game)
                var ours = ResultTone.plain
                if let gh = game.home {
                    if hc?.id == gh.id { ours = t.0 } else if ac?.id == gh.id { ours = t.1 }
                }
                let parts = ToneScore.split(m.score)
                let score = parts.map { $0.0 + "–" + $0.1 + ($0.2.map { " " + $0 } ?? "") } ?? m.score
                return MeetingRow(id: m.id, date: dateText(m.date), comp: m.league?.trimmingCharacters(in: .whitespaces).nilIfBlank,
                                  homeName: hc?.displayShort ?? ClubName.short(m.home, game: game), awayName: ac?.displayShort ?? ClubName.short(m.away, game: game),
                                  homeLogo: hc?.logoURL, awayLogo: ac?.logoURL,
                                  homeAbbr: hc?.abbreviation ?? String(m.home.prefix(3)).uppercased(),
                                  awayAbbr: ac?.abbreviation ?? String(m.away.prefix(3)).uppercased(),
                                  score: score, homeTone: t.0, awayTone: t.1, ours: ours, link: nil)
            }
            return model(rows)
        }
    }

    /// ESPN's previous meetings (full games with ids): finished games only, newest first; each opens its page.
    static func fromGames(game: Game, games: [Game]) -> MeetingsModel {
        var h = Hasher(); h.combine("espn"); h.combine(game.id); h.combine(games.map(\.id)); h.combine(games.map(\.state.rawValueText)); h.combine(L.code)
        return cached(h.finalize()) {
            let past = games.filter { $0.state == .post && $0.competitors.count == 2 }.sorted { $0.date > $1.date }
            let rows = past.map { m -> MeetingRow in
                let hs = m.home, aw = m.away
                let ht = GameText.tone(hs, in: m), at = GameText.tone(aw, in: m)
                var ours = ResultTone.plain
                if let gh = game.home?.id { if hs?.id == gh { ours = ht } else if aw?.id == gh { ours = at } }
                let comp = m.competition?.trimmingCharacters(in: .whitespaces).nilIfBlank
                    ?? (m.leagueKey != game.leagueKey ? LeagueCatalog.league(m.leagueKey)?.name(L.language) : nil)
                return MeetingRow(id: m.id, date: dateText(m.date), comp: comp,
                                  homeName: hs?.displayShort ?? "", awayName: aw?.displayShort ?? "",
                                  homeLogo: hs?.logoURL, awayLogo: aw?.logoURL,
                                  homeAbbr: hs?.abbreviation ?? "", awayAbbr: aw?.abbreviation ?? "",
                                  score: (hs?.score ?? "") + "–" + (aw?.score ?? ""),
                                  homeTone: ht, awayTone: at, ours: ours, link: m.id.isEmpty ? nil : m)
            }
            return model(rows)
        }
    }

    private static func side(_ name: String, _ game: Game) -> Competitor? {
        game.competitors.first { ClubName.matches(name, $0) }
    }
}

private extension String { var nilIfBlank: String? { isEmpty ? nil : self } }
private extension GameState { var rawValueText: String { String(describing: self) } }

struct PreviousMeetingsCard: View {
    let game: Game
    let model: MeetingsModel
    @State private var all = false
    private let firstCount = 6

    private static func hexColor(_ c: Competitor?) -> String { TeamColor.usable(c?.colorHex, c?.altColorHex) }
    private var colors: (Color, Color) { Self.teamColors(game) }
    /// Team colours for the bar; two near-identical colours (Liverpool / Sunderland reds) fall back to the away
    /// side's alternate, then to sky so the three parts always read apart. b38: shared with the form card's bar.
    static func teamColors(_ game: Game) -> (Color, Color) {
        let h = hexColor(game.home)
        var a = hexColor(game.away)
        if Self.close(h, a) {
            if let alt = game.away?.altColorHex, !Self.close(h, alt), TeamColor.usable(alt, nil) == alt { a = alt } else { return (Color(hex: h), DS.sky) }
        }
        return (Color(hex: h), Color(hex: a))
    }
    private static func rgb(_ s: String) -> (Double, Double, Double)? {
        var s = s; while s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF))
    }
    private static func close(_ a: String, _ b: String) -> Bool {
        guard let x = rgb(a), let y = rgb(b) else { return false }
        let d = (x.0 - y.0) * (x.0 - y.0) + (x.1 - y.1) * (x.1 - y.1) + (x.2 - y.2) * (x.2 - y.2)
        return d < 90 * 90
    }

    var body: some View {
        let rows = model.rows
        let shown = all ? rows : Array(rows.prefix(firstCount))
        VStack(alignment: .leading, spacing: 0) {
            V2CardHeader(symbol: "clock.arrow.circlepath", tint: Theme.brand, title: L.s("Previous meetings")).padding(.bottom, 10.5)
            if model.counted > 0 { summary.padding(.bottom, 10.5) }
            ForEach(shown) { r in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                if let g = r.link {
                    NavigationLink(value: g) { row(r).contentShape(Rectangle()) }.buttonStyle(PressableRowStyle())
                } else { row(r) }
            }
            if rows.count > firstCount {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                Button { Haptics.select(); all.toggle() } label: {
                    Text(all ? L.s("Show less") : L.f("Show all (%d more)", rows.count - firstCount))
                        .font(.rounded(13, .bold)).foregroundStyle(Theme.brand)
                        .frame(maxWidth: .infinity).frame(height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var summary: some View {
        let (hc, ac) = colors
        let total = Double(max(1, model.counted))
        return VStack(spacing: 8) {
            HStack(spacing: 7.5) {
                TeamLogo(url: game.home?.logoURL, size: 27, fallbackText: game.home?.abbreviation ?? "")
                VStack(alignment: .leading, spacing: 0) {
                    Text(game.home?.displayShort ?? "").font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75)
                    Text(L.s("W") + " \(model.homeWins)").font(.num(17, .heavy)).foregroundStyle(hc.readable).monospacedDigit()
                }
                Spacer(minLength: 4)
                VStack(spacing: 0) {
                    Text(L.s("Draws")).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                    Text("\(model.draws)").font(.num(17, .heavy)).foregroundStyle(DS.pearl).monospacedDigit()
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(game.away?.displayShort ?? "").font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75)
                    Text(L.s("W") + " \(model.awayWins)").font(.num(17, .heavy)).foregroundStyle(ac.readable).monospacedDigit()
                }
                TeamLogo(url: game.away?.logoURL, size: 27, fallbackText: game.away?.abbreviation ?? "")
            }
            GeometryReader { g in
                let w = max(0, g.size.width - 6)
                HStack(spacing: 3) {
                    if model.homeWins > 0 { Capsule().fill(hc).frame(width: max(6, w * Double(model.homeWins) / total)) }
                    if model.draws > 0 { Capsule().fill(Color.white.opacity(0.35)).frame(width: max(6, w * Double(model.draws) / total)) }
                    if model.awayWins > 0 { Capsule().fill(ac) }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 8)
        }
        .accessibilityElement(children: .combine)
    }

    private func dot(_ t: ResultTone) -> Color {
        switch t {
        case .win: return Color(red: 0.13, green: 0.62, blue: 0.36)
        case .loss: return Color(red: 0.86, green: 0.24, blue: 0.22)
        case .draw: return Color.white.opacity(0.45)
        case .plain: return .clear
        }
    }

    private func row(_ r: MeetingRow) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.date).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let c = r.comp {
                    Text(c).font(.rounded(10.5, .medium)).foregroundStyle(Theme.tertiary.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(width: 74, alignment: .leading)
            HStack(spacing: 5) {
                Text(r.homeName).font(.rounded(14, r.homeTone.weight(.semibold))).lineLimit(1).minimumScaleFactor(0.7)
                TeamLogo(url: r.homeLogo, size: 18, fallbackText: r.homeAbbr).frame(width: 19.5)
            }
            .opacity(r.homeTone.opacity)
            .frame(maxWidth: .infinity, alignment: .trailing)
            ToneScore(text: r.score, size: 14.5, tones: (r.homeTone, r.awayTone))
                .minimumScaleFactor(0.7)
                .frame(width: 70, height: 26)
                .background(Capsule().fill(Color.white.opacity(0.07)))
            HStack(spacing: 5) {
                TeamLogo(url: r.awayLogo, size: 18, fallbackText: r.awayAbbr).frame(width: 19.5)
                Text(r.awayName).font(.rounded(14, r.awayTone.weight(.semibold))).lineLimit(1).minimumScaleFactor(0.7)
            }
            .opacity(r.awayTone.opacity)
            .frame(maxWidth: .infinity, alignment: .leading)
            Circle().fill(dot(r.ours)).frame(width: 7, height: 7)
        }
        .frame(minHeight: 46)
        .accessibilityElement(children: .combine)
    }
}
