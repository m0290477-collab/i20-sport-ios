import SwiftUI

/// What the badge on every player of the pitch shows. Only modes the data has are offered.
enum LineupBadge: String, CaseIterable, Identifiable {
    case rating, value, age, country, distance, speed
    var id: String { rawValue }
    var title: String {
        switch self { case .rating: L.s("Rating"); case .value: L.s("Market value"); case .age: L.s("Age"); case .country: L.s("Country")
        case .distance: L.s("Distance"); case .speed: L.s("Top speed") }
    }
    func available(_ side: MCSide) -> Bool {
        let all = side.starters
        switch self {
        case .rating: return all.contains { $0.rating != nil }
        case .value: return all.contains { $0.value != nil }
        case .age: return all.contains { $0.age != nil }
        case .country: return all.contains { $0.flag != nil }
        case .distance: return all.contains { $0.dist != nil }
        case .speed: return all.contains { $0.speed != nil }
        }
    }
}

enum MoneyShort {
    /// 73_400_000 → "€73M", 1_250_000_000 → "€1.25B", 800_000 → "€800K" (values are in euros).
    static func s(_ v: Double) -> String {
        if v >= 1e9 { return "€" + String(format: "%.2fB", v / 1e9) }
        if v >= 1e6 { return "€" + String(format: v >= 1e7 ? "%.0fM" : "%.1fM", v / 1e6) }
        if v >= 1e3 { return "€" + String(format: "%.0fK", v / 1e3) }
        return "€" + String(Int(v))
    }
}

/// Lineup tab: team switch, a chip row that sets the badge on every player (rating / market value / age /
/// country), a team strip with the matching aggregate, the pitch; then coaches side by side, substitutes with
/// minute + rating, the bench as a two-column grid, and injured / suspended players. Anything the data lacks
/// is left out (never a dash).
/// Build 19 (review #2): a live update re-evaluates the lineup only when its own data changed (not on every clock tick).
struct LineupTabV3: View, Equatable {
    static func == (a: Self, b: Self) -> Bool {
        a.game.id == b.game.id && a.game.state == b.game.state && a.home == b.home && a.away == b.away && a.potm == b.potm
            && a.homeColor == b.homeColor && a.awayColor == b.awayColor && a.espnLineups == b.espnLineups
            && a.mc?.homeCoachInfo == b.mc?.homeCoachInfo && a.mc?.awayCoachInfo == b.mc?.awayCoachInfo
            && a.mc?.homeCoach == b.mc?.homeCoach && a.mc?.awayCoach == b.mc?.awayCoach
            && a.mc?.homeSquad == b.mc?.homeSquad && a.mc?.awaySquad == b.mc?.awaySquad
    }

    let game: Game
    let home: MCSide
    let away: MCSide
    let potm: String?
    let homeColor: Color
    let awayColor: Color
    var mc: MatchCenterData? = nil
    var espnLineups: [Lineup] = []
    @State private var showHome = true
    @State private var badge: LineupBadge? = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "lineupmode").flatMap(LineupBadge.init(rawValue:))
        #else
        return nil
        #endif
    }()

    var body: some View {
        let side = showHome ? home : away
        let color = showHome ? homeColor : awayColor
        let teamId = showHome ? game.home?.id : game.away?.id
        let modes = LineupBadge.allCases.filter { $0.available(side) }
        let defaultMode: LineupBadge? = (game.state != .pre && modes.contains(.rating)) ? .rating : modes.first
        let mode = badge.flatMap { modes.contains($0) ? $0 : nil } ?? defaultMode
        VStack(spacing: 10.5) {
            Color.clear.frame(height: 4.5)   // build 20: the team switch never sits under the pinned tabs
            Segmented(items: game.homeFirst ? [true, false] : [false, true], selection: $showHome) { isHome in
                isHome ? "\(game.home?.abbreviation ?? "") \(home.formation ?? "")" : "\(game.away?.abbreviation ?? "") \(away.formation ?? "")"
            }
            if side.lineupType == "predicted" {
                Label(L.s("Predicted lineup"), systemImage: "sparkles").font(.rounded(13, .heavy)).foregroundStyle(Theme.gold)
            }
            if modes.count > 1 {
                // b42 (owner IMG_9210: first chip cut to "value"): the chips wrap onto a second line instead of
                // scrolling sideways, so every label shows in full from a proper leading edge.
                FlowRow(spacing: 6) {
                    ForEach(modes) { m in
                        Button { withAnimation(Theme.ease) { badge = m }; Haptics.select() } label: {
                            Text(m.title).font(.rounded(13, .heavy)).lineLimit(1).fixedSize().padding(.horizontal, 10.5).frame(height: 28.5)
                                .foregroundStyle(mode == m ? Color.black : .white)
                                .background(Capsule().fill(mode == m ? Color.white : Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
            }
            // Build 38 (owner FotMob reference): edge-to-edge pitch, team row on its top band, one height for both
            // teams (the tallest formation) so switching team never jumps.
            BadgePitch(side: side, color: color, potm: potm, mode: mode, onPitch: OnPitch.ids(side, live: game.isLive),
                       lines: max(LineupKit.shape(home.starters).lines, LineupKit.shape(away.starters).lines),
                       teamRow: teamStrip(side, mode: mode)) { p in ref(p, teamId: teamId, side: side, color: color) }
            coachCard
            // Build 19 (owner): one Bench card, two columns — players who came on first (arrow + minute + rating).
            bench(side, color: color, teamId: teamId, mode: mode)
            if !side.unavailable.isEmpty { UnavailableGrid(title: L.s("Injured and suspended"), players: side.unavailable, color: color, leagueKey: game.leagueKey) }
            // b42 (owner IMG_9209): the icon key goes to the very bottom of the Lineups page, after every other section.
            EventLegend()
        }
    }

    // MARK: team strip

    private func teamStrip(_ side: MCSide, mode: LineupBadge?) -> LineupTeamRow {
        let team = showHome ? game.home : game.away
        let squad = showHome ? mc?.homeSquad : mc?.awaySquad
        // b42 (owner IMG_9210): match stats (rating, distance, top speed) count every player who played — starters and
        // the subs who came on, with their real values; profile values (market value, age, nations) are the XI's.
        let played = side.starters + side.subs.filter { $0.subIn != nil }
        let rated = played.compactMap(\.rating)
        let values = side.starters.compactMap(\.value)
        let ages = side.starters.compactMap(\.age)
        let agg: (String, String, Color)? = {
            switch mode {
            case .rating:
                guard !rated.isEmpty else { return nil }
                let avg = rated.reduce(0, +) / Double(rated.count)
                return (String(format: "%.1f", avg), L.s("Avg rating"), LineupKit.chipColor(.rating, rating: avg))
            case .value:
                let v = values.isEmpty ? squad?.value : values.reduce(0, +)
                return v.map { (MoneyShort.s($0), L.s("Squad value"), LineupKit.chipColor(.value)) }
            case .age:
                let a = ages.isEmpty ? squad?.avgAge : Double(ages.reduce(0, +)) / Double(ages.count)
                return a.map { (String(format: "%.1f", $0), L.s("Avg age"), LineupKit.chipColor(.age)) }
            case .country:
                let n = Set(side.starters.compactMap(\.flag)).count
                return n > 0 ? ("\(n)", L.s("Nations"), LineupKit.chipColor(.country)) : nil
            case .distance:
                let ds = played.compactMap(\.dist)
                return ds.isEmpty ? nil : (String(format: "%.1f km", ds.reduce(0, +) / 1000), L.s("Team distance"), LineupKit.chipColor(.distance))
            case .speed:
                let ss = played.compactMap(\.speed)
                return ss.isEmpty ? nil : (String(format: "%.1f km/h", ss.max() ?? 0), L.s("Top speed"), LineupKit.chipColor(.speed))
            case nil: return nil
            }
        }()
        return LineupTeamRow(team: team, fallbackName: side.name, formation: side.formation, metric: agg)
    }

    // MARK: coaches

    @ViewBuilder private var coachCard: some View {
        let hc = mc?.homeCoachInfo ?? mc?.homeCoach.map { MCCoach(id: nil, name: $0, age: nil, country: nil) }
        let ac = mc?.awayCoachInfo ?? mc?.awayCoach.map { MCCoach(id: nil, name: $0, age: nil, country: nil) }
        if hc != nil || ac != nil {
            let left = game.homeFirst ? (hc, game.home, homeColor) : (ac, game.away, awayColor)
            let right = game.homeFirst ? (ac, game.away, awayColor) : (hc, game.home, homeColor)
            VStack(alignment: .leading, spacing: 9) {
                Text(L.s("Coach")).font(.rounded(18, .heavy))
                HStack(spacing: 9) {
                    coach(left.0, team: left.1, color: left.2)
                    coach(right.0, team: right.1, color: right.2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    @ViewBuilder private func coach(_ c: MCCoach?, team: Competitor?, color: Color) -> some View {
        if let c {
            NavigationLink(value: InfoRef.coach(c, team: team?.name ?? "", teamLogo: team?.logoURL, colorHex: team?.colorHex)) {
                VStack(spacing: 5.5) {
                    PlayerDot(urls: c.id.flatMap { URL(string: "https://images.fotmob.com/image_resources/playerimages/\($0).png") }.map { [$0] } ?? [],
                              number: "", color: color, size: 46.5, name: c.name)
                        .background(Circle().fill(Color.white.opacity(0.9)))
                        .overlay(alignment: .bottomTrailing) { TeamLogo(url: team?.logoURL, size: 16.5).offset(x: 3.5, y: 2) }
                    HStack(spacing: 3.5) {
                        if let f = c.flag { Text(f).font(.system(size: TypeScale.snap(12))) }
                        Text(c.name).font(.rounded(14, .bold)).lineLimit(2).multilineTextAlignment(.center)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 5.5).contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }

    // MARK: bench (came on first, then unused)

    /// Build 38: the shared two-line bench (number + name, then position and the minute he came on).
    @ViewBuilder private func bench(_ side: MCSide, color: Color, teamId: String?, mode: LineupBadge?) -> some View {
        let came = side.subs.filter { $0.subIn != nil }.sorted { ($0.subIn ?? 0) < ($1.subIn ?? 0) }
        let all = came + side.subs.filter { $0.subIn == nil }
        let onNow = OnPitch.ids(side, live: game.isLive)
        BenchCard(entries: all.map { p in
            BenchEntry(id: p.id, name: p.name, number: p.number, photoId: p.id, espn: nil, rating: p.rating,
                       position: p.pos.map(PositionName.text), subIn: p.subIn.map { "\($0)'" },
                       onNow: onNow?.contains(p.id) == true, team: side.name, ref: ref(p, teamId: teamId, side: side, color: color),
                       // b42 (owner IMG_9210): the chosen chip's value on every bench row; unused subs show only what
                       // exists for them (age, country, value) — match stats they don't have stay empty.
                       badge: LineupValueBadge.of(p, mode: mode, potm: potm), modeChosen: mode != nil)
        }, color: color)
    }

    static func short(_ n: String) -> String {
        let parts = n.split(separator: " ")
        guard parts.count > 1, let f = parts.first?.first else { return n }
        return "\(f). " + parts.dropFirst().joined(separator: " ")
    }

    /// The player page this lineup entry opens (pushed by the sheet's own navigation stack), if the player is known.
    private func ref(_ p: MCPlayer, teamId: String?, side: MCSide? = nil, color: Color? = nil) -> PlayerRef? {
        // Build 29 (item 8): the row's team colour, club, shirt and position ride along, so the player page's first
        // frame already has its final header.
        let shirt = p.number.isEmpty ? nil : p.number
        let club = side.map { s in game.competitors.first { $0.id == teamId }?.displayName ?? s.name }
        let crest = game.competitors.first { $0.id == teamId }?.logoURL
        if let e = PlayerMatch.espn(p, in: espnLineups, teamId: teamId) {
            return PlayerRef(leagueKey: game.leagueKey, athleteId: e.id, name: e.name, tint: color, team: club, teamLogo: crest, shirt: shirt, position: p.pos)
        }
        // Build 19: predicted / not-yet-matched lineups open the match-centre profile by its own id.
        guard !p.id.hasPrefix("n|"), !p.id.isEmpty else { return nil }
        return PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + p.id, name: p.name, fmId: p.id, tint: color, team: club, teamLogo: crest, shirt: shirt, position: p.pos)
    }
}

/// A row that pushes a player page through the enclosing stack's `PlayerRef` destination (no destination
/// modifier inside the lazy game page); a plain row when the player can't be matched.
struct PlayerLink<Label: View>: View {
    let ref: PlayerRef?
    @ViewBuilder var label: () -> Label
    var body: some View {
        if let ref {
            NavigationLink(value: ref) { label() }
                .buttonStyle(PressableRowStyle())
                .simultaneousGesture(TapGesture().onEnded { Haptics.select() })
                // b39 (owner: player pages slow to open): a player row that stays on screen reads his page ahead
                // (one at a time, low priority, saved on disk), so the tap usually opens a finished page.
                .task(id: ref.id) {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { PlayerLoader.prefetch(ref) }
                }
        } else {
            label()
        }
    }
}

/// The pitch with one badge per player for the chosen mode.
struct BadgePitch: View {
    let side: MCSide
    let color: Color
    let potm: String?
    let mode: LineupBadge?
    /// Build 25: ids on the pitch right now (live only; nil = no dots).
    var onPitch: Set<String>? = nil
    /// Build 38: formation lines the pitch is sized for (the taller of the two teams) and the team row on its top band.
    var lines: Int = 5
    var teamRow: LineupTeamRow? = nil
    var playerRef: (MCPlayer) -> PlayerRef? = { _ in nil }

    var body: some View {
        let widest = LineupKit.shape(side.starters).widest
        // b43 (owner IMG_9212): rows sit on fixed slots spaced from the slot height (LineupKit.slot), the source's y
        // only decides which line a player is on; the pitch grows with the lines.
        let li = LineupKit.lineIndex(side.starters)
        let height: CGFloat = LineupKit.pitchHeight(lines: max(lines, li.count))
        LineupPitchSurface(height: height, teamRow: teamRow) {
            GeometryReader { geo in
                let nameW: CGFloat = LineupKit.nameWidth(total: geo.size.width, widest: widest)
                let spots: [String: CGPoint] = Self.spots(side.starters, li, size: geo.size, nameW: nameW)
                ForEach(side.starters) { p in
                    PlayerLink(ref: playerRef(p)) { face(p, nameW: nameW) }
                        .position(spots[p.id] ?? CGPoint(x: geo.size.width / 2, y: geo.size.height / 2))
                }
            }
        }
    }

    /// b43: every starter's centre on the pitch — line by line from the slot spacing, x spread so names never touch.
    static func spots(_ players: [MCPlayer], _ li: (index: [String: Int], count: Int), size: CGSize, nameW: CGFloat) -> [String: CGPoint] {
        let usable: CGFloat = size.height - 2 * LineupKit.edge
        let minGap = Double((nameW + 4) / max(size.width, 1))
        let xs = xPositions(players, li.index, minGap: minGap)
        var out: [String: CGPoint] = [:]
        for p in players {
            let y: CGFloat
            if let i = li.index[p.id] {
                if li.count > 1 {
                    y = LineupKit.edge + usable * CGFloat(li.count - 1 - i) / CGFloat(li.count - 1)
                } else {
                    y = size.height / 2
                }
            } else {
                y = (1 - CGFloat(p.y ?? 0.5)) * usable + LineupKit.edge
            }
            let rawX: CGFloat = CGFloat(xs[p.id] ?? p.x ?? 0.5) * size.width
            let x: CGFloat = min(max(rawX, nameW / 2 + 2), size.width - nameW / 2 - 2)
            out[p.id] = CGPoint(x: x, y: y)
        }
        return out
    }

    /// Build 19 (owner): event badges on the face, our own dark style. Goal ball bottom-right (count), assist boot
    /// bottom-left, own goal red ball, card top-left, sub-off arrow + minute above, captain "C" before the name,
    /// mode chip (rating by default; star for the player of the match) top-right.
    private func face(_ p: MCPlayer, nameW: CGFloat) -> some View {
        let ev = p.events.compactMap(EventIcon.from)
        let goals = ev.filter { $0 == .goal }.count, assists = ev.filter { $0 == .assist }.count
        let own = ev.contains(.ownGoal)
        let ownCount = ev.filter { $0 == .ownGoal }.count
        let card: EventIcon? = ev.contains(.red) ? .red : ev.contains(.secondYellow) ? .secondYellow : ev.contains(.yellow) ? .yellow : nil
        // Build 20 (owner IMG_8994): every badge has its own corner, never two on one: rating top-right, card
        // top-left, goals / assists / own goal together bottom-right, sub-off minute bottom-left.
        // Build 42 (owner IMG_9190): fixed slots that never overlap — rating top-right, card top-left, goals / assists
        // / own goals in one row under the face, the sub-off minute beside the name (LineupFace42.swift).
        return VStack(spacing: 1.5) {
            Color.clear.frame(height: 5.5)
            PlayerFaceAsync(name: p.name, number: p.number, color: color, size: LineupKit.face, photoId: p.id)
                .lineupCornerChip { badge(p) }
                .lineupCard(card)
                .overlay(alignment: .bottomTrailing) {
                    if goals == 0 && !own && assists == 0 {
                        NewBadge(name: p.name, team: side.name, size: 6.0).offset(x: 14.5, y: 2)
                    }
                }
            LineupEventRow(goals: goals, assists: assists, ownGoals: ownCount)
            HStack(spacing: 2.5) {
                if onPitch?.contains(p.id) == true { OnCourtDot(size: 7) }
                if p.captain {
                    Text("C").font(.system(size: 8.5, weight: .black)).foregroundStyle(Color.black)
                        .frame(width: 12, height: 12).background(Circle().fill(DS.champagne))
                }
                Text(p.number.isEmpty ? LineupKit.surname(p.name) : "\(p.number) \(LineupKit.surname(p.name))")
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.65).allowsTightening(true)
                if let m = p.subOut { SubOffTag(minute: "\(m)") }
            }
            .frame(width: nameW, height: 15)
        }
        .frame(height: LineupKit.slot, alignment: .top)   // b43: every slot is the same height
    }

    /// b43: each line's x positions, spread evenly when two names would touch.
    static func xPositions(_ players: [MCPlayer], _ index: [String: Int], minGap: Double) -> [String: Double] {
        var out: [String: Double] = [:]
        let byLine = Dictionary(grouping: players.filter { index[$0.id] != nil }, by: { index[$0.id]! })
        for (_, line) in byLine {
            let xs = LineupKit.spread(line.map { $0.x ?? 0.5 }, minGap: minGap)
            for (p, x) in zip(line, xs) { out[p.id] = x }
        }
        return out
    }

    @ViewBuilder private func badge(_ p: MCPlayer) -> some View {
        switch mode {
        case .rating: if let r = p.rating { RatingBadge(rating: r, star: p.name == potm).scaleEffect(1.05 * LineupFaceKit.scale) }
        case .value: if let v = p.value { pill(MoneyShort.s(v), LineupKit.chipColor(.value)) }
        case .age: if let a = p.age { pill("\(a)", LineupKit.chipColor(.age)) }
        case .country: if let f = p.flag { Text(f).font(.system(size: TypeScale.snap(16))).shadow(color: .black.opacity(0.4), radius: 1) }
        case .distance: if let d = p.dist { pill(String(format: "%.1fkm", d / 1000), LineupKit.chipColor(.distance)) }
        case .speed: if let v = p.speed { pill(String(format: "%.0fkm/h", v), LineupKit.chipColor(.speed)) }
        case nil: EmptyView()
        }
    }

    private func pill(_ t: String, _ c: Color) -> some View {
        LineupChip(text: t, color: c, size: 10.5)
    }
}


/// Build 25 (owner): who is on the pitch now, live games only — the starting XI, minus players subbed off, plus
/// players subbed on, then sent-off players removed. Before the red cards are taken out the count must be exactly 11,
/// otherwise the data doesn't add up and nil is returned (no dots).
enum OnPitch {
    static func ids(_ side: MCSide, live: Bool) -> Set<String>? {
        guard live, side.starters.count == 11 else { return nil }
        let on = side.starters.filter { $0.subOut == nil } + side.subs.filter { $0.subIn != nil && $0.subOut == nil }
        guard on.count == 11 else { return nil }
        let sentOff: (MCPlayer) -> Bool = { p in
            let ev = p.events.compactMap(EventIcon.from); return ev.contains(.red) || ev.contains(.secondYellow)
        }
        return Set(on.filter { !sentOff($0) }.map(\.id))
    }
}
