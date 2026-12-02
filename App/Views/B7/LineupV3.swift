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
            VStack(spacing: 9) {
                if modes.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5.5) {
                            ForEach(modes) { m in
                                Button { withAnimation(Theme.ease) { badge = m }; Haptics.select() } label: {
                                    Text(m.title).font(.rounded(13, .heavy)).padding(.horizontal, 10.5).frame(height: 28.5)
                                        .foregroundStyle(mode == m ? Color.black : .white)
                                        .background(Capsule().fill(mode == m ? Color.white : Color.white.opacity(0.10)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                teamStrip(side, mode: mode, color: color)
                BadgePitch(side: side, color: color, potm: potm, mode: mode, onPitch: OnPitch.ids(side, live: game.isLive)) { p in ref(p, teamId: teamId, side: side, color: color) }
            }
            .card(padding: 10)

            coachCard
            // Build 19 (owner): one Bench card, two columns — players who came on first (arrow + minute + rating).
            bench(side, color: color, teamId: teamId)
            if !side.unavailable.isEmpty { UnavailableGrid(title: L.s("Injured and suspended"), players: side.unavailable, color: color, leagueKey: game.leagueKey) }
            EventLegend()
        }
    }

    // MARK: team strip

    private func teamStrip(_ side: MCSide, mode: LineupBadge?, color: Color) -> some View {
        let team = showHome ? game.home : game.away
        let squad = showHome ? mc?.homeSquad : mc?.awaySquad
        let rated = side.starters.compactMap(\.rating)
        let values = side.starters.compactMap(\.value)
        let ages = side.starters.compactMap(\.age)
        let agg: (String, String)? = {
            switch mode {
            case .rating: return rated.isEmpty ? nil : (L.s("Avg rating"), String(format: "%.1f", rated.reduce(0, +) / Double(rated.count)))
            case .value:
                let v = values.isEmpty ? squad?.value : values.reduce(0, +)
                return v.map { (L.s("Squad value"), MoneyShort.s($0)) }
            case .age:
                let a = ages.isEmpty ? squad?.avgAge : Double(ages.reduce(0, +)) / Double(ages.count)
                return a.map { (L.s("Avg age"), String(format: "%.1f", $0)) }
            case .country:
                let n = Set(side.starters.compactMap(\.flag)).count
                return n > 0 ? (L.s("Nations"), "\(n)") : nil
            case .distance:
                let ds = side.starters.compactMap(\.dist)
                return ds.isEmpty ? nil : (L.s("Team distance"), String(format: "%.1f km", ds.reduce(0, +) / 1000))
            case .speed:
                let ss = side.starters.compactMap(\.speed)
                return ss.isEmpty ? nil : (L.s("Top speed"), String(format: "%.1f km/h", ss.max() ?? 0))
            case nil: return nil
            }
        }()
        return HStack(spacing: 9) {
            TeamLogo(url: team?.logoURL, size: 23.5, fallbackText: team?.abbreviation ?? "")
            Text(team?.shortName ?? side.name).font(.rounded(16, .heavy)).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 6)
            if let a = agg {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(a.1).font(.num(16, .heavy)).monospacedDigit().contentTransition(.numericText())
                    Text(a.0).font(.rounded(10, .bold)).foregroundStyle(Theme.tertiary)
                }
            }
            if let f = side.formation {
                Text(f).font(.num(13, .heavy)).monospacedDigit().padding(.horizontal, 8).frame(height: 23.5)
                    .background(Capsule().fill(color.opacity(0.35)))
            }
        }
        .padding(.horizontal, 5.5)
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

    @ViewBuilder private func bench(_ side: MCSide, color: Color, teamId: String?) -> some View {
        let came = side.subs.filter { $0.subIn != nil }.sorted { ($0.subIn ?? 0) < ($1.subIn ?? 0) }
        let all = came + side.subs.filter { $0.subIn == nil }
        let onNow = OnPitch.ids(side, live: game.isLive)
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text(L.s("Bench")).font(.rounded(18, .heavy))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9, alignment: .leading), GridItem(.flexible(), spacing: 9, alignment: .leading)], spacing: 10.5) {
                    ForEach(all) { p in
                        PlayerLink(ref: ref(p, teamId: teamId, side: side, color: color)) {
                            HStack(spacing: 7.5) {
                                PlayerFaceAsync(name: p.name, number: p.number, color: color, size: 32.5, photoId: p.id)
                                    .overlay(alignment: .topTrailing) {
                                        if let r = p.rating { RatingBadge(rating: r).offset(x: 9, y: -3.5) }
                                    }
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 3.5) {
                                        if onNow?.contains(p.id) == true { OnCourtDot(size: 7.5) }
                                        Text((p.number.isEmpty ? "" : p.number + " ") + Self.short(p.name)).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                                        NewBadge(name: p.name, team: side.name, size: 7.5)
                                    }
                                    HStack(spacing: 3.5) {
                                        if let m = p.subIn {
                                            I20Icon("arrow.up", size: 8, weight: .black).foregroundStyle(Theme.brand)
                                            Text("\(m)'").font(.num(11, .heavy)).monospacedDigit().foregroundStyle(Theme.secondary)
                                        }
                                        if let pos = p.pos { Text(SlotPicker.position(pos)).font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                                        if let d = p.dist { Text(String(format: "%.1f km", d / 1000) + (p.rankDist.map { " · #\($0)" } ?? "")).font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                                        if let v = p.speed { Text(String(format: "%.0f km/h", v)).font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 39.5).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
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
    var playerRef: (MCPlayer) -> PlayerRef? = { _ in nil }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 14.5).fill(LinearGradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.07, green: 0.28, blue: 0.16)], startPoint: .top, endPoint: .bottom))
                PitchMarkings().stroke(Color.white.opacity(0.22), lineWidth: 1.2)
                ForEach(side.starters) { p in
                    PlayerLink(ref: playerRef(p)) { face(p) }
                        .position(x: (p.x ?? 0.5) * geo.size.width, y: (1 - (p.y ?? 0.5)) * (geo.size.height - 56) + 28)
                }
            }
        }
        .frame(height: 441)
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Build 19 (owner): event badges on the face, our own dark style. Goal ball bottom-right (count), assist boot
    /// bottom-left, own goal red ball, card top-left, sub-off arrow + minute above, captain "C" before the name,
    /// mode chip (rating by default; star for the player of the match) top-right.
    private func face(_ p: MCPlayer) -> some View {
        let ev = p.events.compactMap(EventIcon.from)
        let goals = ev.filter { $0 == .goal }.count, assists = ev.filter { $0 == .assist }.count
        let own = ev.contains(.ownGoal)
        let card: EventIcon? = ev.contains(.red) ? .red : ev.contains(.secondYellow) ? .secondYellow : ev.contains(.yellow) ? .yellow : nil
        // Build 20 (owner IMG_8994): every badge has its own corner, never two on one: rating top-right, card
        // top-left, goals / assists / own goal together bottom-right, sub-off minute bottom-left.
        return VStack(spacing: 2) {
            Color.clear.frame(height: 4.5)
            PlayerFaceAsync(name: p.name, number: p.number, color: color, size: 36, photoId: p.id)
                .overlay(alignment: .topTrailing) { badge(p).offset(x: 12.5, y: -5.5) }
                .overlay(alignment: .topLeading) {
                    if let card {
                        RoundedRectangle(cornerRadius: 1.5).fill(card == .yellow ? Color.yellow : card == .secondYellow ? Color.orange : Color.red)
                            .frame(width: 7.5, height: 10).overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.black.opacity(0.35), lineWidth: 0.6))
                            .offset(x: -3.0, y: -2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if goals > 0 || own || assists > 0 {
                        HStack(spacing: 1) {
                            if goals > 0 { I20Icon(EventIcon.goal.symbol, size: 8, weight: .bold).foregroundStyle(.white) }
                            if goals > 1 { Text("\(goals)").font(.system(size: 7.5, weight: .heavy)).foregroundStyle(.white) }
                            if own { I20Icon(EventIcon.ownGoal.symbol, size: 8, weight: .bold).foregroundStyle(DS.coral) }
                            if assists > 0 { I20Icon(EventIcon.assist.symbol, size: 7.5, weight: .bold).foregroundStyle(DS.mint) }
                            if assists > 1 { Text("\(assists)").font(.system(size: 7.5, weight: .heavy)).foregroundStyle(.white) }
                        }
                        .padding(2).background(Capsule().fill(Color.black.opacity(0.65))).offset(x: 9, y: 4.5)
                    } else {
                        NewBadge(name: p.name, team: side.name, size: 6.0).offset(x: 14.5, y: 2)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let m = p.subOut {
                        HStack(spacing: 1) {
                            I20Icon("arrow.down", size: 6.0, weight: .heavy).foregroundStyle(DS.coral)
                            Text("\(m)'").font(.system(size: 8.0, weight: .heavy)).monospacedDigit().foregroundStyle(DS.pearl)
                        }
                        .padding(.horizontal, 3.0).frame(height: 11).background(Capsule().fill(Color.black.opacity(0.7)))
                        .offset(x: -11, y: 4.5)
                    }
                }
            HStack(spacing: 2) {
                if onPitch?.contains(p.id) == true { OnCourtDot(size: 6.5) }
                if p.captain {
                    Text("C").font(.system(size: 7.5, weight: .black)).foregroundStyle(Color.black)
                        .frame(width: 10, height: 10).background(Circle().fill(DS.champagne))
                }
                Text("\(p.number) \(p.name.split(separator: " ").last.map(String.init) ?? p.name)")
                    .font(.system(size: 9, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 72)
        }
    }

    @ViewBuilder private func badge(_ p: MCPlayer) -> some View {
        switch mode {
        case .rating: if let r = p.rating { RatingBadge(rating: r, star: p.name == potm).scaleEffect(1.15) }
        case .value: if let v = p.value { pill(MoneyShort.s(v), Color(red: 0.2, green: 0.45, blue: 0.95)) }
        case .age: if let a = p.age { pill("\(a)", Color(white: 0.25)) }
        case .country: if let f = p.flag { Text(f).font(.system(size: TypeScale.snap(13.5))).shadow(color: .black.opacity(0.4), radius: 1) }
        case .distance: if let d = p.dist { pill(String(format: "%.1fkm", d / 1000), Color(red: 0.15, green: 0.55, blue: 0.45)) }
        case .speed: if let v = p.speed { pill(String(format: "%.0fkm/h", v), Color(red: 0.55, green: 0.3, blue: 0.85)) }
        case nil: EmptyView()
        }
    }

    private func pill(_ t: String, _ c: Color) -> some View {
        Text(t).font(.system(size: 8, weight: .heavy)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 3.5).padding(.vertical, 1).background(Capsule().fill(c))
            .fixedSize()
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
