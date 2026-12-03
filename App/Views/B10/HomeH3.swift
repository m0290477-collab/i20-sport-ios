import SwiftUI

// MARK: - Home H3 (approved 2026-11-29, i20-menu 32/33) — also used by league pages (12–14)
//
// One glass card: Yesterday · Today · Upcoming on top, then each league inline (logo, name ›, "1 LIVE"), rows with
// the crest above the FULL team name and the record beside the crest, time / score in the centre, a ticking live
// clock, scorer lines under live and finished football rows, a starting-grid block for motorsport. No odds.
// The card is drawn in segments (top · sections · bottom) that join seamlessly, so the rows stay lazy.

enum H3Segment {
    case top, middle, bottom, single
    /// Build 19 (owner, IMG_8962): the top of one league's own card — its header row on a slightly lighter solid band.
    case head
}

/// Background of one segment of the big Home card.
struct H3CardSegment: ViewModifier {
    let segment: H3Segment
    var tint: Color? = nil
    func body(content: Content) -> some View {
        let r: CGFloat = 18
        let shape: UnevenRoundedRectangle = {
            switch segment {
            case .top, .head: return UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: r, style: .continuous)
            case .middle: return UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 0, style: .continuous)
            case .bottom: return UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: r, bottomTrailingRadius: r, topTrailingRadius: 0, style: .continuous)
            case .single: return UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
            }
        }()
        content
            .background {
                ZStack {
                    shape.fill(Color(hex: "0C1216").opacity(0.55))
                    if segment == .top || segment == .single {
                        shape.fill(LinearGradient(colors: [Color.white.opacity(0.08), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)))
                    }
                    if segment == .head { shape.fill(Color.white.opacity(0.045)) }
                    // Build 25 (owner IMG_9060): a league header fades in from its league colour (leading edge).
                    if let tint, segment == .head { shape.fill(LinearGradient(colors: [tint.opacity(0.30), tint.opacity(0.06)], startPoint: .leading, endPoint: .trailing)) }
                    else if let tint { shape.fill(tint.opacity(0.10)) }
                }
            }
            .overlay {
                // Build 11 (perf): every game row is a middle segment; its edges are two plain 1-pt lines, no
                // GeometryReader per row. Top / bottom / single (two per card) keep the drawn path.
                if segment == .middle {
                    HStack(spacing: 0) {
                        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
                        Spacer(minLength: 0)
                        Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1)
                    }
                    .allowsHitTesting(false)
                } else {
                // Build 20 (owner 11:08): the edge is the SAME continuous shape as the fill (the old hand-drawn
                // quad-curve corners stuck out of it). The open side is pushed 1 pt outside and clipped away.
                shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    .padding(.bottom, (segment == .top || segment == .head) ? -1 : 0)
                    .padding(.top, segment == .bottom ? -1 : 0)
                    .clipped()
                .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    func h3Segment(_ s: H3Segment, tint: Color? = nil) -> some View { modifier(H3CardSegment(segment: s, tint: tint)) }
    /// Build 19: a league header as the top of its own card — lighter solid band, a thin league-tinted accent on the
    /// leading edge (solid fills only).
    func h3LeagueHead(_ leagueKey: String) -> some View {
        let c = Color(hex: LeagueCatalog.league(leagueKey)?.colorHex ?? "4BE3A8")
        return self.padding(.bottom, 9)
            .overlay(alignment: .leading) { Capsule().fill(c.opacity(0.9)).frame(width: 3.0).padding(.top, 14.5).padding(.bottom, 10.5) }
            .h3Segment(.head, tint: c)
    }
}

/// Build 20: opens a card that has no league header (league page rows, My Teams, empty / loading states).
struct H3CardTop: View {
    var body: some View { Color.clear.frame(height: 18).h3Segment(.top) }
}

/// Build 19: ends one league card and leaves a clear gap before the next one.
struct H3CardBreak: View {
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 18).h3Segment(.bottom)
            Color.clear.frame(height: 12.5)
        }
    }
}

/// Inline league header inside the card: logo · name › · "1 LIVE".
struct H3LeagueHeader: View {
    @Environment(Router.self) private var router
    let leagueKey: String
    var title: String? = nil
    var glyph: String? = nil
    var live: Int = 0
    var subtitle: String? = nil
    /// Build 29 (item 10): the pinned golden-games section (crown in champagne; opens the first game's league).
    var featured: Bool = false
    var body: some View {
        let def = LeagueCatalog.league(leagueKey)
        Button {
            Haptics.select()
            if glyph != nil { router.go(.myTeams) } else { router.go(.league(leagueKey)) }
        } label: {
            HStack(spacing: 9) {
                if featured {
                    Image(systemName: "crown.fill").font(.system(size: 15.5, weight: .bold)).foregroundStyle(Rivalry.gold).frame(width: 27, height: 27)
                } else if let glyph {
                    Glyph(name: glyph, size: 19.5).foregroundStyle(DS.champagne).frame(width: 27, height: 27)
                } else {
                    LeagueLogo(league: def, size: 23.5).frame(width: 27, height: 27)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5.5) {
                        Text(title ?? def?.name(L.language) ?? "").font(.system(size: TypeScale.snap(16.5), weight: .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                        Glyph(name: "chev", size: 13.5).foregroundStyle(DS.mist)
                    }
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if live > 0 {
                    HStack(spacing: 5.5) {
                        LiveDot(size: 6.0)
                        Text(L.f("%d LIVE", live)).font(.system(size: TypeScale.snap(12.0), weight: .heavy)).foregroundStyle(DS.coralText)
                    }
                    .padding(.horizontal, 10).frame(height: 25.5)
                    .background(Capsule().fill(DS.coral.opacity(0.18)))
                    .overlay(Capsule().stroke(DS.coral.opacity(0.35), lineWidth: 1))
                }
            }
            .padding(.horizontal, 16.5).padding(.top, 14.5).padding(.bottom, 3.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L.s("Opens the league"))
    }
}

/// One H3 game row (two-team sports). Build 13: Equatable — a list re-render skips rows whose game didn't change
/// (the row still updates itself from what it observes: spoiler setting, follows).
/// b42: the fixed sizes of the Home / league game row (one template for every team and sport).
enum H3Row {
    static let crest: CGFloat = 33
    static let crestBox: CGFloat = 36
    static let name: CGFloat = 13
    static let center: CGFloat = 92
    static let pill: CGFloat = 70
}

struct H3GameRow: View, Equatable {
    nonisolated static func == (a: H3GameRow, b: H3GameRow) -> Bool {
        MainActor.assumeIsolated { a.game == b.game && a.showDay == b.showDay && a.showLeague == b.showLeague }
    }
    @Environment(DataStore.self) private var store
    let game: Game
    /// Upcoming tab: the day goes under the time.
    var showDay: Bool = false
    var showLeague: Bool = false

    private var hidden: Bool { store.scoreHidden(game) }

    var body: some View {
        VStack(spacing: 5.5) {
            if showLeague, let n = LeagueCatalog.league(game.leagueKey)?.name(L.language) {
                Text(n).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            // b42 (owner IMG_9197–9202 "a bit smaller, ALL teams the same"): one fixed template, ~20% smaller.
            HStack(alignment: .center, spacing: 5.5) {
                side(game.leftSide, leading: true)
                center.frame(width: H3Row.center)
                side(game.rightSide, leading: false)
            }
            if !hidden, game.state != .pre, let goals = game.goals, !goals.isEmpty { scorers(goals) }
        }
        .environment(\.layoutDirection, .leftToRight)   // home · score · away, same in Arabic
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background {
            if game.isLive {
                Rectangle().fill(LinearGradient(colors: [DS.coral.opacity(0.10), DS.coral.opacity(0.04)], startPoint: .leading, endPoint: .trailing))
            }
        }
        .overlay(alignment: .leading) {
            if game.isLive {
                Capsule().fill(DS.coral).frame(width: 3.0).padding(.vertical, 10.5)
            }
        }
        .modifier(RowGoalFlash(game: game))
        .contentShape(Rectangle())
        // b42 (owner 14:53: games open fast or slow): a followed team's game that stays on screen reads its game
        // page ahead (disk first, one network read, at most 12 kept), so the tap usually opens a filled page.
        .task(id: game.id + game.state.rawValue) {
            guard followedSide != nil, game.state != .postponed else { return }
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled { await DataStore.shared.prefetchDetail(game) }
        }
    }

    private func displayName(_ c: Competitor) -> String {
        // Full names (owner rule: no abbreviations); college sports keep their school name.
        // A very long club name ("Brighton & Hove Albion") cut to "Brighton & Hov…": its short name instead.
        let full = c.displayName
        let base = game.sport == .soccer ? (full.count > 18 && c.displayShort.count < full.count ? c.displayShort : full) : c.displayShort
        return (c.seed.map { $0 + " " } ?? "") + base
    }

    @ViewBuilder
    private func side(_ c: Competitor?, leading: Bool) -> some View {
        if let c {
            let tone = hidden ? ResultTone.plain : GameText.tone(c, in: game)
            let mine = store.prefs.isFollowing(teamId: c.id, leagueKey: game.leagueKey)
            let crest = TeamLogo(url: c.logoURL, size: H3Row.crest, fallbackText: c.abbreviation)
                .frame(width: H3Row.crestBox, height: H3Row.crestBox)
                .contentShape(Circle())
                .crestMenu(c, leagueKey: game.leagueKey, sport: game.sport)
                .overlay(alignment: leading ? .topTrailing : .topLeading) {
                    if mine {
                        Glyph(name: "star_on", size: 10).foregroundStyle(DS.mint)
                            .padding(2).background(Circle().fill(DS.night))
                            .offset(x: leading ? 5 : -5, y: -4)
                            .accessibilityLabel(L.s("Following"))
                    }
                }
            let record = c.record.flatMap { $0.isEmpty ? nil : $0 }
            VStack(alignment: leading ? .leading : .trailing, spacing: 5.5) {
                HStack(spacing: 9) {
                    if !leading, let record { recordText(record) }
                    if !leading, let m = mark(c) { WinnerMark(outcome: m) }
                    crest
                    if leading, let record { recordText(record) }
                    if leading, let m = mark(c) { WinnerMark(outcome: m) }
                }
                // b42: one name size for every team (no auto-shrink); a long name is cut with "…".
                Text(displayName(c))
                    .font(.system(size: TypeScale.snap(H3Row.name), weight: tone.weight(.semibold)))
                    .foregroundStyle(DS.pearl).opacity(tone.opacity)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }

    /// Build 27: the followed team in this game (its view colours the score square).
    private var followedSide: Competitor? {
        game.competitors.first { store.prefs.isFollowing(teamId: $0.id, leagueKey: game.leagueKey) }
    }
    /// Build 27: small square beside `c` in a finished game with no followed team (green win, red loss, grey draw).
    private func mark(_ c: Competitor) -> TeamResultRow.Outcome? {
        guard game.state == .post, !hidden, followedSide == nil else { return nil }
        return TeamResultRow.outcome(game, teamId: c.id)
    }

    private func recordText(_ r: String) -> some View {
        Text(r).font(.num(12, .semibold)).foregroundStyle(DS.pearl.opacity(0.55)).monospacedDigit().lineLimit(1).fixedSize()
    }

    @ViewBuilder
    private var center: some View {
        VStack(spacing: 3.5) {
            switch game.state {
            case .pre:
                Text(GameText.time(game.date)).font(.num(18, .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.6)
                // Build 27 (owner): the game's date stands out under the kick-off time — bigger, semibold, red (#FF453A),
                // so days never run together in one list. "in 12 min" / "Starting" keep the small grey line.
                if let sub = preSub {
                    Text(sub).font(.system(size: TypeScale.snap(14), weight: .semibold)).foregroundStyle(Color(hex: "FF453A")).lineLimit(1).minimumScaleFactor(0.6)
                }
                if let soon = preSoon {
                    Text(soon).font(.system(size: TypeScale.snap(11.5), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.7)
                }
            case .postponed, .unknown:
                Text(GameText.status(game)).font(.num(16, .bold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.6)
            case .live, .post:
                let len = (game.leftSide?.score ?? "0").count + (game.rightSide?.score ?? "0").count
                let size: CGFloat = len >= 5 ? 20 : (len == 4 ? 23 : 26)
                if game.state == .post, !hidden, let f = followedSide {
                    // Build 27: a followed team's final — the score in its result square (green / red / grey).
                    let o = TeamResultRow.outcome(game, teamId: f.id)
                    Text("\(game.leftSide?.score ?? "0") – \(game.rightSide?.score ?? "0")")
                        .font(.num(size * 0.72, .heavy)).monospacedDigit().foregroundStyle(ResultBox.digits(o))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: H3Row.pill, height: size * 1.12)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ResultBox.fill(o)))
                        .overlay(alignment: .topLeading) { RedCardMark(count: game.reds(game.leftSide)).offset(x: 6, y: -10) }
                        .overlay(alignment: .topTrailing) { RedCardMark(count: game.reds(game.rightSide)).offset(x: -6, y: -10) }
                        .accessibilityLabel(o == .win ? L.s("Win") : o == .loss ? L.s("Loss") : L.s("Draw"))
                } else {
                HStack(spacing: 6.0) {
                    SpoilerScore(text: game.leftSide?.score ?? "0", hidden: hidden, size: size,
                                 tone: GameText.tone(game.leftSide, in: game), animated: true) { store.revealed.insert(game.id) }
                        .overlay(alignment: .top) { if !hidden { RedCardMark(count: game.reds(game.leftSide)).offset(y: -10) } }
                    Text("–").font(.num(17, .medium)).foregroundStyle(DS.slate)
                    SpoilerScore(text: game.rightSide?.score ?? "0", hidden: hidden, size: size,
                                 tone: GameText.tone(game.rightSide, in: game), animated: true) { store.revealed.insert(game.id) }
                        .overlay(alignment: .top) { if !hidden { RedCardMark(count: game.reds(game.rightSide)).offset(y: -10) } }
                }
                .fixedSize()
                }
                if game.isLive {
                    LiveClockPill(game: game, size: 12.5).pulseOnChange(game.competitors.map { $0.score ?? "" })
                } else {
                    Text(GameText.subStatus(game) ?? GameText.status(game)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            if game.isLive, game.sport == .baseball, let s = game.situation { BasesView(s: s) }
            if game.isLive, let dd = game.situation?.downDistance {
                Text(dd).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    /// "in 12 min" in the last hour; the day on the Upcoming tab.
    private var preSubIsDate: Bool {
        let mins = Int(game.date.timeIntervalSinceNow / 60)
        return !(mins >= 0 && mins < 60)
    }
    /// b42 (owner IMG_9197–9202: NBA upcoming rows had no date): every upcoming row shows its time AND its date on the
    /// same two lines — "Today" for today's games; "in 12 min" / "Starting" go on a small third line in the last hour.
    private var preSub: String? {
        if Calendar.current.isDateInToday(game.date) { return showDay ? L.s("Today") : nil }
        return GameText.shortDate(game.date)
    }
    private var preSoon: String? {
        let mins = Int(game.date.timeIntervalSinceNow / 60)
        guard mins >= 0, mins < 60 else { return nil }
        return mins <= 1 ? L.s("Starting") : L.f("in %d min", mins)
    }

    /// b41 (owner IMG_9188): each side's scorers on its own half (never across the centre or over the names), short
    /// surnames, one entry per player ("Güler 71', 80'"), at most two lines and then "+N".
    private func scorers(_ goals: [RowGoal]) -> some View {
        let a = ScorerLine.text(goals, teamId: game.leftSide?.id), b = ScorerLine.text(goals, teamId: game.rightSide?.id)
        return HStack(alignment: .top, spacing: 12) {
            HStack(alignment: .top, spacing: 5.5) {
                if !a.isEmpty {
                    FootballMark(size: 11).padding(.top, 1)
                    Text(a).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: 5.5) {
                if !b.isEmpty {
                    Text(b).lineLimit(2).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                    FootballMark(size: 11).padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: TypeScale.snap(11.5), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.75))
        .padding(.top, 2.5)
    }
}

/// b41 (owner IMG_9188): one side's scorers as a row shows them — short surname ("Camavinga", "Vinícius"), the same
/// player's goals together ("Güler 71', 80'"), pen / OG marks on their minute, at most 4 players then "+N" (goals).
enum ScorerLine {
    static let suffixes: Set<String> = ["junior", "júnior", "jr", "jr.", "filho", "neto", "sobrinho", "ii", "iii"]
    static func short(_ name: String) -> String {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard n.unicodeScalars.contains(where: { $0.isASCII && CharacterSet.letters.contains($0) }) else { return n }
        var parts = n.split(separator: " ").map(String.init)
        // "E. Camavinga" → drop the initials
        while parts.count > 1, let f = parts.first, f.count <= 3, f.hasSuffix(".") { parts.removeFirst() }
        guard parts.count > 1 else { return parts.first ?? n }
        if suffixes.contains(parts.last!.lowercased()) { return parts.count == 2 ? parts[0] : parts[parts.count - 2] }
        // particles stay with the surname ("van Dijk", "De Bruyne")
        let particles: Set<String> = ["van", "von", "de", "da", "di", "del", "der", "dos", "le", "la", "ben", "el", "al"]
        if parts.count >= 2, particles.contains(parts[parts.count - 2].lowercased()) { return parts.suffix(2).joined(separator: " ") }
        return parts.last!
    }
    static func text(_ goals: [RowGoal], teamId: String?, maxPlayers: Int = 4) -> String {
        guard let teamId else { return "" }
        var order: [String] = [], mins: [String: [String]] = [:], label: [String: String] = [:]
        for g in goals where g.teamId == teamId {
            let k = g.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            if mins[k] == nil { order.append(k); mins[k] = []; label[k] = short(g.name) }
            mins[k]!.append(g.minute + (g.penalty ? " (" + L.s("pen") + ")" : "") + (g.ownGoal ? " (" + L.s("OG") + ")" : ""))
        }
        let shown = order.prefix(maxPlayers)
        var out = shown.map { (label[$0] ?? "") + " " + (mins[$0] ?? []).joined(separator: ", ") }.joined(separator: ", ")
        let rest = order.dropFirst(maxPlayers).reduce(0) { $0 + (mins[$1]?.count ?? 0) }
        if rest > 0 { out += " +\(rest)" }
        return out
    }
}

/// Motorsport inside the card: session, time, and the top three of the grid (pre), the race (live) or the result.
struct H3GridBlock: View {
    @Environment(Router.self) private var router
    let game: Game
    var body: some View {
        let top = Array(game.competitors.sorted { ($0.order ?? 99) < ($1.order ?? 99) }.prefix(3))
        VStack(spacing: 5.5) {
            Text(game.eventName ?? game.name).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.mist).lineLimit(1)
            Text(sessionLine).font(.system(size: TypeScale.snap(15.0), weight: .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.7)
            if !top.isEmpty {
                Text(game.state == .pre ? L.s("Starting grid") : (game.isLive ? L.s("Running order") : L.s("Result"))).overlineStyle().padding(.top, 5.5)
                HStack(alignment: .top, spacing: 7.5) {
                    ForEach(Array(top.enumerated()), id: \.element.id) { i, c in
                        VStack(spacing: 7.5) {
                            CachedImage(urls: [c.headshotURL, c.logoURL].compactMap { $0 }, contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: 52.5)) {
                                Circle().fill(Color.white.opacity(0.08)).overlay(Text(c.abbreviation).font(.num(13, .bold)).foregroundStyle(DS.mist))
                            }
                            .frame(width: 52.5, height: 52.5)
                            .clipShape(Circle())
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(alignment: .bottomTrailing) {
                                if c.headshotURL != nil, let flag = c.logoURL {
                                    CachedImage(urls: [flag], contentMode: .fill, maxPixel: ImageCache.pixels(forSide: 19.5)) { Color.clear }
                                        .frame(width: 19.5, height: 19.5).clipShape(Circle())
                                        .overlay(Circle().stroke(DS.night, lineWidth: 2))
                                        .offset(x: 3.0, y: 3.0)
                                }
                            }
                            HStack(spacing: 3.5) {
                                Text("\(i + 1)").font(.num(15, .bold)).foregroundStyle(i == 0 ? DS.champagne : DS.pearl)
                                Text(c.displayShort).font(.system(size: TypeScale.snap(13.0), weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(.horizontal, 16.5).padding(.vertical, 10.5)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private var sessionLine: String {
        let s = game.note ?? L.s("Race")
        switch game.state {
        case .pre: return s + " · " + GameText.time(game.date)
        case .live: return s + " · " + L.s("Live")
        default: return s + " · " + GameText.status(game)
        }
    }
}

/// Card divider between sections (full width) and between rows (inset).
struct H3Divider: View {
    var inset: Bool = true
    var body: some View {
        Rectangle().fill(Color.white.opacity(inset ? 0.08 : 0.10)).frame(height: 1)
            .padding(.horizontal, inset ? 18 : 0)
    }
}

/// Build 14 (league-page scroll): the goal flash (five pieces of state, three overlays) only on rows that can score;
/// a fixture row stays a plain row until it kicks off.
private struct RowGoalFlash: ViewModifier {
    let game: Game
    @ViewBuilder
    func body(content: Content) -> some View {
        if game.state == .pre { content }
        else { content.goalFlash(game, left: GameRow.color(game.leftSide), right: GameRow.color(game.rightSide)) }
    }
}


/// Build 20 (owner 11:32): a tiny red card above a team's side of the score; the count inside when more than one.
struct RedCardMark: View {
    let count: Int
    var scale: CGFloat = 1
    var body: some View {
        if count > 0 {
            RoundedRectangle(cornerRadius: 1, style: .continuous).fill(Color(hex: "E5322D"))
                .frame(width: (count > 1 ? 7 : 5) * scale, height: 8 * scale)
                .overlay { if count > 1 { Text("\(count)").font(.system(size: 6.0 * scale, weight: .heavy)).foregroundStyle(.white) } }
                .accessibilityLabel(L.f("%d red cards", count))
        }
    }
}

extension Game {
    /// Red cards shown for this side (from the scoreboard details).
    func reds(_ c: Competitor?) -> Int { c.flatMap { redCards?[$0.id] } ?? 0 }
}
