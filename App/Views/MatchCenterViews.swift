import AVKit
import Charts
import SwiftUI

// MARK: - Rating colours (0–10)

func ratingColor(_ r: Double) -> Color {
    switch r {
    case 8...: return Color(red: 0.13, green: 0.55, blue: 0.95)
    case 7..<8: return Color(red: 0.0, green: 0.75, blue: 0.45)
    case 6..<7: return Color(red: 0.95, green: 0.6, blue: 0.1)
    default: return Color(red: 0.9, green: 0.25, blue: 0.2)
    }
}

struct RatingBadge: View {
    let rating: Double
    var star = false
    var body: some View {
        HStack(spacing: 1) {
            if star { Image(systemName: "star.fill").font(.system(size: 7)) }
            Text(String(format: "%.1f", rating)).font(.system(size: 9, weight: .heavy)).monospacedDigit()
        }
        .padding(.horizontal, 4).padding(.vertical, 1)
        .background(Capsule().fill(ratingColor(rating)))
        .foregroundStyle(.white)
    }
}

/// Event icons shown on faces + legend.
enum EventIcon: String, CaseIterable {
    case goal, ownGoal, missedPenalty, savedPenalty, assist, sub, yellow, red, secondYellow, injured
    var symbol: String {
        switch self {
        case .goal: "soccerball"
        case .ownGoal: "soccerball.inverse"
        case .missedPenalty: "xmark.circle"
        case .savedPenalty: "hand.raised.fill"
        case .assist: "shoeprints.fill"
        case .sub: "arrow.left.arrow.right"
        case .yellow, .red, .secondYellow: "rectangle.portrait.fill"
        case .injured: "cross.case.fill"
        }
    }
    var color: Color {
        switch self { case .yellow: .yellow
        case .red: .red
        case .secondYellow: .orange
        case .ownGoal, .missedPenalty: .red
        default: .white }
    }
    var title: String {
        switch self {
        case .goal: L.s("Goal")
        case .ownGoal: L.s("Own goal")
        case .missedPenalty: L.s("Missed penalty")
        case .savedPenalty: L.s("Saved penalty")
        case .assist: L.s("Assist")
        case .sub: L.s("Substitution")
        case .yellow: L.s("Yellow card")
        case .red: L.s("Red card")
        case .secondYellow: L.s("Second yellow")
        case .injured: L.s("Injured")
        }
    }
    static func from(_ raw: String) -> EventIcon? {
        let r = raw.lowercased()
        if r.contains("own") { return .ownGoal }
        if r.contains("missed") { return .missedPenalty }
        if r.contains("saved") { return .savedPenalty }
        if r.contains("goal") { return .goal }
        if r.contains("assist") { return .assist }
        if r.contains("second") || r.contains("yellowred") { return .secondYellow }
        if r.contains("red") { return .red }
        if r.contains("yellow") { return .yellow }
        if r.contains("injur") { return .injured }
        return nil
    }
}

// MARK: - Lineup with ratings (positions from the data's own layout)

struct RatedPitch: View {
    let side: MCSide
    let color: Color
    let potm: String?
    var onPlayer: (MCPlayer) -> Void = { _ in }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(LinearGradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.07, green: 0.28, blue: 0.16)], startPoint: .top, endPoint: .bottom))
                PitchMarkings().stroke(Color.white.opacity(0.22), lineWidth: 1.2)
                ForEach(side.starters) { p in
                    // Layout y: 0 = own goal → draw goalkeeper at the bottom.
                    face(p)
                        .position(x: (p.x ?? 0.5) * geo.size.width, y: (1 - (p.y ?? 0.5)) * (geo.size.height - 50) + 25)
                        .onTapGesture { onPlayer(p) }
                }
            }
        }
        .frame(height: 480)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func face(_ p: MCPlayer) -> some View {
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                PlayerFaceAsync(name: p.name, number: p.number, color: color, size: 38)
                if let r = p.rating { RatingBadge(rating: r, star: p.name == potm).offset(x: 10, y: -6) }
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 1) {
                    ForEach(Array(p.events.compactMap(EventIcon.from).prefix(3).enumerated()), id: \.offset) { _, e in
                        Image(systemName: e.symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(e.color)
                    }
                    if p.subOut != nil { Image(systemName: "arrow.down").font(.system(size: 8, weight: .heavy)).foregroundStyle(.red) }
                }
                .padding(2).background(Capsule().fill(.black.opacity(0.55))).offset(x: -6, y: 4)
            }
            Text("\(p.number) \(p.name.split(separator: " ").last.map(String.init) ?? p.name)")
                .font(.system(size: 10, weight: .semibold)).lineLimit(1).frame(width: 74)
        }
    }
}

struct PlayerFaceAsync: View {
    let name: String
    let number: String
    let color: Color
    var size: CGFloat = 38
    var espn: URL? = nil
    @State private var urls: [URL] = []
    var body: some View {
        PlayerDot(urls: urls, number: number, color: color, size: size)
            .task(id: name) { urls = await PlayerPhotos.shared.urls(name: name, espn: espn) }
    }
}

struct EventLegend: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(EventIcon.allCases, id: \.self) { e in
                Label { Text(e.title).font(.caption2) } icon: { Image(systemName: e.symbol).foregroundStyle(e.color).font(.caption2) }
            }
        }
        .card()
    }
}

struct UnavailableGrid: View {
    let title: String
    let players: [MCUnavailable]
    let color: Color
    var body: some View {
        if !players.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.rounded(18, .heavy))
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(players) { p in
                        HStack(spacing: 8) {
                            PlayerFaceAsync(name: p.name, number: p.number ?? "", color: color, size: 34)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: p.type.contains("susp") ? "rectangle.portrait.fill" : "cross.case.fill")
                                        .font(.system(size: 9)).foregroundStyle(p.type.contains("susp") ? .red : .white)
                                        .padding(2).background(Circle().fill(.black.opacity(0.6)))
                                }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.name).font(.caption.weight(.semibold)).lineLimit(1)
                                Text(p.type.contains("susp") ? L.s("Suspended") : L.s("Injured")).font(.caption2).foregroundStyle(Theme.secondary)
                                if let r = p.expectedReturn { Text(r).font(.caption2).foregroundStyle(Theme.tertiary).lineLimit(1) }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - Momentum, shot map, top stats

struct MomentumChart: View {
    let points: [(Int, Double)]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.s("Match momentum")).font(.rounded(18, .heavy))
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    BarMark(x: .value("Min", p.0), y: .value("Momentum", p.1))
                        .foregroundStyle(p.1 >= 0 ? homeColor : awayColor)
                }
                RuleMark(y: .value("0", 0)).foregroundStyle(Theme.hairline)
            }
            .chartYAxis(.hidden)
            .chartXAxis { AxisMarks(values: [0, 45, 90]) { AxisValueLabel() } }
            .frame(height: 110)
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct ShotMapView: View {
    let shots: [MCShot]
    let homeId: String
    let homeColor: Color
    let awayColor: Color
    @State private var selected: MCShot?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L.s("Shot map")).font(.rounded(18, .heavy))
            GeometryReader { geo in
                // Pitch coordinates are 0…105 × 0…68 (attacking right); home left→right, away mirrored.
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.08, green: 0.30, blue: 0.17))
                    PitchMarkingsH().stroke(Color.white.opacity(0.22), lineWidth: 1)
                    ForEach(shots) { s in
                        let home = s.teamId == homeId
                        let x = home ? s.x / 105 : 1 - s.x / 105
                        let y = home ? s.y / 68 : 1 - s.y / 68
                        Circle()
                            .fill(s.type == "Goal" ? (home ? homeColor : awayColor) : Color.clear)
                            .overlay(Circle().stroke(home ? homeColor : awayColor, lineWidth: 1.5))
                            .frame(width: 8 + 26 * s.xg, height: 8 + 26 * s.xg)
                            .position(x: x * geo.size.width, y: y * geo.size.height)
                            .onTapGesture { selected = s }
                    }
                }
            }
            .frame(height: 200)
            if let s = selected {
                Text("\(s.minute)' \(s.player) · xG \(String(format: "%.2f", s.xg)) · \(s.type)").font(.caption).foregroundStyle(Theme.secondary)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .card()
    }
}

struct PitchMarkingsH: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let i = r.insetBy(dx: 6, dy: 6)
        p.addRect(i); p.move(to: CGPoint(x: i.midX, y: i.minY)); p.addLine(to: CGPoint(x: i.midX, y: i.maxY))
        p.addEllipse(in: CGRect(x: i.midX - 25, y: i.midY - 25, width: 50, height: 50))
        let bw = i.width * 0.16, bh = i.height * 0.6
        p.addRect(CGRect(x: i.minX, y: i.midY - bh / 2, width: bw, height: bh)); p.addRect(CGRect(x: i.maxX - bw, y: i.midY - bh / 2, width: bw, height: bh))
        return p
    }
}

struct TopStatsCard: View {
    let stats: [MCStat]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        VStack(spacing: 12) {
            Text(L.s("Top stats")).font(.rounded(18, .heavy)).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(stats) { s in
                let a = Double(s.away) ?? 0, h = Double(s.home) ?? 0
                StatBar(stat: TeamStat(key: s.key, label: s.title, away: s.away, home: s.home, awayValue: a, homeValue: h), awayColor: awayColor, homeColor: homeColor)
            }
        }
        .card()
    }
}

// MARK: - Community vote

struct VoteCard: View {
    let game: Game
    @State private var tally: VoteTally?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.s("Who will win?")).font(.rounded(18, .heavy))
            HStack(spacing: 8) {
                option("away", game.away?.abbreviation ?? "1")
                if game.sport == .soccer { option("draw", L.s("Draw")) }
                option("home", game.home?.abbreviation ?? "2")
            }
            if let t = tally, t.total > 0 { Text(L.f("%d votes", t.total)).font(.caption2).foregroundStyle(Theme.tertiary) }
        }
        .card()
        .task { tally = await Votes.load(game) }
    }
    private func option(_ key: String, _ title: String) -> some View {
        let n = key == "away" ? tally?.away : key == "home" ? tally?.home : tally?.draw
        let voted = tally?.mine != nil
        return Button {
            guard !voted, game.state == .pre else { return }
            Task { if let t = await Votes.cast(game, key) { withAnimation(.spring) { tally = t } }; Haptics.select() }
        } label: {
            VStack(spacing: 4) {
                Text(title).font(.subheadline.weight(.bold))
                if voted, let t = tally { Text("\(t.pct(n ?? 0))%").font(.caption.weight(.heavy)).monospacedDigit().contentTransition(.numericText()) }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.1))
                        if voted, let t = tally { Capsule().fill(tally?.mine == key ? Theme.brand.opacity(0.6) : Color.white.opacity(0.2)).frame(width: g.size.width * CGFloat(t.pct(n ?? 0)) / 100) }
                    }
                }
            )
        }
        .buttonStyle(.plain)
        .disabled(game.state != .pre && !voted)
    }
}

// MARK: - Official short clips (≤ 150 s, inline)

struct ClipsRow: View {
    let clips: [VideoClip]
    @State private var playing: VideoClip?
    var body: some View {
        if !clips.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(L.s("Clips")).font(.rounded(18, .heavy))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(clips) { c in
                            Button { if c.mp4 != nil { playing = c } else if let w = c.web { UIApplication.shared.open(w) } } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    ZStack {
                                        CachedImage(c.thumbnail, contentMode: .fill) { Color.white.opacity(0.08) }
                                            .frame(width: 200, height: 112).clipped()
                                        Image(systemName: "play.circle.fill").font(.system(size: 34)).foregroundStyle(.white.opacity(0.9))
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    Text(c.title).font(.caption).lineLimit(2).frame(width: 200, alignment: .leading)
                                    Text("\(c.duration / 60):\(String(format: "%02d", c.duration % 60))").font(.caption2).foregroundStyle(Theme.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .card()
            .sheet(item: $playing) { c in
                if let u = c.mp4 { VideoPlayer(player: AVPlayer(url: u)).ignoresSafeArea().presentationDetents([.medium, .large]) }
            }
        }
    }
}

// MARK: - Facts timeline (events with icons)

struct FactsTimeline: View {
    let events: [MCEvent]
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        let shown = events.filter { ["Goal", "Card", "Substitution", "Half", "MissedPenalty"].contains($0.type) }
        if !shown.isEmpty {
            VStack(spacing: 8) {
                ForEach(shown) { e in
                    HStack {
                        if e.isHome { row(e).frame(maxWidth: .infinity, alignment: .leading) } else { Spacer() }
                        Text(e.type == "Half" ? "HT" : "\(e.minute)'").font(.caption.weight(.bold)).monospacedDigit().frame(width: 38)
                            .padding(4).background(Capsule().fill(Color.white.opacity(0.1)))
                        if !e.isHome && e.type != "Half" { row(e).frame(maxWidth: .infinity, alignment: .trailing) } else { Spacer() }
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .card()
        }
    }
    private func row(_ e: MCEvent) -> some View {
        let icon: EventIcon? = e.type == "Goal" ? .goal : e.type == "Card" ? EventIcon.from(e.card ?? "yellow") : e.type == "Substitution" ? .sub : e.type == "MissedPenalty" ? .missedPenalty : nil
        return HStack(spacing: 6) {
            if let i = icon { Image(systemName: i.symbol).foregroundStyle(i.color).font(.caption) }
            VStack(alignment: .leading, spacing: 0) {
                Text(e.player ?? "").font(.caption.weight(.semibold))
                if let a = e.assist { Text(a).font(.caption2).foregroundStyle(Theme.tertiary) }
            }
            if e.type == "Goal", let h = e.homeScore, let a = e.awayScore { Text("\(h)–\(a)").font(.caption.weight(.heavy)).monospacedDigit() }
        }
    }
}
