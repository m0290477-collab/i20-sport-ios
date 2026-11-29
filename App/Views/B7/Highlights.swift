import SwiftUI
import WebKit

// Highlights tab (soccer, after full time): our own 2D goal replays drawn from the shot data, plus the
// official league/club highlight video when one exists and allows embedding. The video plays inside the app
// in a sandboxed web view: every navigation away from the player and every new window is blocked.

struct HighlightsTab: View {
    let game: Game
    let mc: MatchCenterData?
    var detail: GameDetail? = nil
    /// True ~2 s after the page opened: from then on nothing here may stay a skeleton.
    var gaveUp: Bool = false
    let homeColor: Color
    let awayColor: Color
    private var videos: OfficialVideos { OfficialVideos.shared }

    var body: some View {
        let mid = mc?.matchId
        let wantsVideo = FeatureFlags.officialVideo && game.state == .post && (mc?.hasVideo ?? false) && mid != nil
        let status: OfficialVideos.Status = mid.map { videos.status($0) } ?? .noVideo
        let replayGoals = (mc?.shots ?? []).filter { $0.isGoal }.sorted { ($0.minute, $0.added ?? 0) < ($1.minute, $1.added ?? 0) }
        let basicGoals = detail?.goals ?? []
        // Still waiting only while neither source has answered and the 2 s cap hasn't passed.
        let waiting = replayGoals.isEmpty && basicGoals.isEmpty && !gaveUp
            && (mc == nil && !MatchCenterStore.shared.missing.contains(game.id) || detail == nil)
        VStack(spacing: 14) {
            if wantsVideo, let id = mid, status != .failed, status != .noVideo {
                // Probes the player invisibly; the card only appears once the video is cued and playable.
                OfficialVideoCard(matchId: id, game: game)
            }
            if let m = mc, let hid = m.home?.id, !replayGoals.isEmpty {
                // Full version: animated replay from the shot data, then the list.
                GoalReplayCard(game: game, goals: replayGoals, homeId: hid, events: m.events, homeColor: homeColor, awayColor: awayColor)
                    .featureIntro(.replay)
                if !basicGoals.isEmpty { GoalsListCard(game: game, goals: basicGoals, homeColor: homeColor, awayColor: awayColor, mcGoals: replayGoals) }
            } else if !basicGoals.isEmpty {
                // No shot data for this match (not matched / cup tie): the goals list from the basic event list.
                GoalsListCard(game: game, goals: basicGoals, homeColor: homeColor, awayColor: awayColor)
            } else if waiting {
                SkeletonCard(lines: 4)
            } else if game.competitors.contains(where: { (Int($0.score ?? "0") ?? 0) > 0 }) {
                // Goals were scored but this match has no goal details anywhere (lower-league cup tie).
                EmptyCard(title: L.s("No goal details for this match"), subtitle: L.s("Only the final score is available for this game.")).card()
            } else {
                EmptyCard(title: L.s("No goals to replay"), subtitle: L.s("Goal replays appear here after each goal.")).card()
            }
        }
        .task(id: mid ?? "") { if wantsVideo, let id = mid { await videos.load(id) } }
    }
}

/// Every goal in order: minute, scorer photo (initials when there is none), assist, score after the goal.
struct GoalsListCard: View {
    let game: Game
    let goals: [GoalEvent]
    let homeColor: Color
    let awayColor: Color
    /// Match-centre goals (they carry the photo-service player id): matched by surname for the scorer photo.
    var mcGoals: [MCShot] = []
    @Environment(Router.self) private var router
    @State private var selected: String?

    private func photoId(_ name: String) -> String? {
        let last = SearchIndex.fold(name).split(separator: " ").last.map(String.init) ?? ""
        guard last.count >= 3 else { return nil }
        return mcGoals.first { SearchIndex.fold($0.player).split(separator: " ").contains { $0 == last } }?.playerId
    }
    private func team(_ g: GoalEvent) -> Competitor? { g.teamId == game.home?.id ? game.home : game.away }
    private func color(_ g: GoalEvent) -> Color { g.teamId == game.home?.id ? homeColor : awayColor }

    // Build 10 (approved G1): goals & assists with the scorer's and the assister's photos; tapping a goal puts its
    // scorer in the spotlight (goals in this game, shots and xG from the match centre); photos open the profile.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            V2CardHeader(symbol: "soccerball", tint: Theme.brand, title: L.s("Goals & assists"), trailing: L.s("tap a goal to see the scorer"))
                .padding(.bottom, 6)
            if let g = goals.first(where: { $0.id == (selected ?? goals.first?.id) }) { spotlight(g) }
            ForEach(goals) { g in
                Button { withAnimation(Theme.ease) { selected = g.id }; Haptics.select() } label: { row(g, on: g.id == (selected ?? goals.first?.id)) }
                    .buttonStyle(PressableRowStyle())
            }
        }
        .card()
    }

    private func spotlight(_ g: GoalEvent) -> some View {
        let t = team(g), c = color(g)
        let mine = goals.filter { SearchIndex.fold($0.scorer) == SearchIndex.fold(g.scorer) && !$0.ownGoal }.count
        let shots = mcGoals.filter { SearchIndex.fold($0.player).split(separator: " ").last == SearchIndex.fold(g.scorer).split(separator: " ").last }
        let xg = shots.map(\.xg).reduce(0, +)
        return Button { openPlayer(g.scorer, id: g.scorerId) } label: {
            HStack(alignment: .center, spacing: 14) {
                ScorerPhoto(name: g.scorer, espn: nil, team: t?.name, color: c, photoId: photoId(g.scorer))
                    .frame(width: 92, height: 92).background(Circle().fill(DS.s2)).clipShape(Circle())
                    .overlay(Circle().strokeBorder(c, lineWidth: 3))
                    .shadow(color: c.opacity(0.45), radius: 14)
                VStack(alignment: .leading, spacing: 5) {
                    Text(g.scorer).font(.rounded(22, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(t?.name ?? "").font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                    Label(g.ownGoal ? L.s("Own goal") : mine == 1 ? L.s("1 goal in this game") : L.f("%d goals in this game", mine), systemImage: "soccerball")
                        .font(.rounded(15, .heavy)).foregroundStyle(.white)
                    if !shots.isEmpty {
                        Text(L.f("xG %@", String(format: "%.2f", xg))).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L.s("Opens the player"))
    }

    private func row(_ g: GoalEvent, on: Bool) -> some View {
        let isHome = g.teamId == game.home?.id
        let c = color(g), t = team(g)
        return HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                ScorerPhoto(name: g.scorer, espn: nil, team: t?.name, color: c, photoId: photoId(g.scorer))
                    .frame(width: 48, height: 48).background(Circle().fill(DS.s2)).clipShape(Circle())
                    .overlay(Circle().strokeBorder(c.opacity(0.9), lineWidth: 2))
                if let a = g.assist, !a.isEmpty {
                    ScorerPhoto(name: a, espn: nil, team: t?.name, color: c, photoId: photoId(a))
                        .frame(width: 28, height: 28).background(Circle().fill(DS.s2)).clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                        .offset(x: 8, y: 6)
                } else {
                    TeamLogo(url: t?.logoURL, size: 18, fallbackText: t?.abbreviation ?? "")
                        .background(Circle().fill(Color.black).frame(width: 22, height: 22)).offset(x: 4, y: 3)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(g.clock).font(.num(15, .heavy)).foregroundStyle(Theme.live).monospacedDigit()
                    Text(g.scorer).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                    if g.penalty { tag(L.s("Pen")) }
                    if g.ownGoal { tag(L.s("OG")) }
                }
                if let a = g.assist, !a.isEmpty {
                    Button { openPlayer(a, id: nil) } label: {
                        Label(L.f("Assist · %@", a), systemImage: "arrow.turn.up.right").font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer(minLength: 6)
            HStack(spacing: 3) {
                Text("\(g.homeScore)").foregroundStyle(isHome ? .white : Theme.tertiary)
                Text("–").foregroundStyle(Theme.tertiary)
                Text("\(g.awayScore)").foregroundStyle(isHome ? Theme.tertiary : .white)
            }
            .font(.num(17, .heavy)).monospacedDigit()
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(.vertical, 8).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(on ? Color.white.opacity(0.07) : .clear))
        .environment(\.layoutDirection, .leftToRight)
        .contentShape(Rectangle())
    }

    private func openPlayer(_ name: String, id: String?) {
        Haptics.tap()
        if let id, !id.isEmpty { router.push(PlayerRef(leagueKey: game.leagueKey, athleteId: id, name: name, fmId: photoId(name))) }
        else if let fm = photoId(name) ?? SearchIndex.shared.player(named: name, team: nil)?.id { router.push(PlayerRef(leagueKey: game.leagueKey, athleteId: "fm" + fm, name: name, fmId: fm)) }
    }

    private func tag(_ t: String) -> some View {
        Text(t).font(.rounded(11, .heavy)).foregroundStyle(Theme.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.1)))
    }
}

/// Scorer photo (build 9): the on-device player index by name + club first (instant, no request), then the
/// headshot by athlete id, then a name lookup; initials only when all of them fail.
struct ScorerPhoto: View {
    let name: String
    let espn: URL?
    let team: String?
    let color: Color
    var photoId: String? = nil
    @State private var extra: [URL] = []
    var body: some View {
        let direct = photoId.flatMap { URL(string: "https://images.fotmob.com/image_resources/playerimages/\($0).png") }
        let indexed = SearchIndex.shared.player(named: name, team: team)?.photoURL
        let urls = ([direct, indexed, espn].compactMap { $0 } + extra).reduce(into: [URL]()) { if !$0.contains($1) { $0.append($1) } }
        CachedImage(urls: urls, contentMode: .fill, fillAlignment: .top) {
            Circle().fill(LinearGradient(colors: [color.opacity(0.7), DS.s3], startPoint: .top, endPoint: .bottom))
                .overlay(Text(PlayerAvatar.initials(name)).font(.rounded(15, .heavy)).foregroundStyle(.white.opacity(0.92)))
        }
        .id(urls.first?.absoluteString ?? name)
        .task(id: name) {
            SearchIndex.shared.warm()
            guard indexed == nil, direct == nil else { return }
            let found = await PlayerPhotos.shared.urls(name: name, espn: nil, team: team)
            if !found.isEmpty { extra = found }
        }
    }
}

// MARK: - Goal replay

struct GoalReplayCard: View {
    let game: Game
    let goals: [MCShot]
    let homeId: String
    let events: [MCEvent]
    let homeColor: Color
    let awayColor: Color
    @State private var index = 0
    @State private var start: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let duration: Double = 1.6

    var body: some View {
        let shot = goals[min(index, goals.count - 1)]
        let isHome = shot.teamId == homeId
        let color = isHome ? homeColor : awayColor
        let team = isHome ? game.home : game.away
        VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "play.rectangle.fill", tint: Theme.brand, title: L.s("Goal replay"), trailing: L.f("%d of %d", index + 1, goals.count))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(goals.enumerated()), id: \.offset) { i, g in
                        let home = g.teamId == homeId
                        Button { select(i) } label: {
                            HStack(spacing: 5) {
                                Text(clock(g)).font(.num(13, .heavy)).monospacedDigit()
                                Text(surname(g.player)).font(.rounded(13, .bold)).lineLimit(1)
                            }
                            .padding(.horizontal, 11).frame(height: 32)
                            .foregroundStyle(i == index ? Color.black : .white)
                            .background(Capsule().fill(i == index ? Color.white : (home ? homeColor : awayColor).opacity(0.3)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: start == nil)) { tl in
                    let p = progress(at: tl.date)
                    ReplayPitch(shot: shot, progress: p, color: color)
                        .onChange(of: p >= 1) { _, done in if done { start = nil } }
                }
                .aspectRatio(1.25, contentMode: .fit)
                HStack(spacing: 6) {
                    TeamLogo(url: team?.logoURL, size: 22, fallbackText: team?.abbreviation ?? "")
                    Text(clock(shot)).font(.num(14, .heavy)).monospacedDigit()
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(.black.opacity(0.55)))
                .padding(10)
            }
            .environment(\.layoutDirection, .leftToRight)
            VStack(alignment: .leading, spacing: 4) {
                Text((shot.ownGoal ? L.s("Own goal") + " · " : "") + shot.player).font(.rounded(20, .heavy))
                Text(detailLine(shot)).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary)
            }
            HStack {
                Button { replay() } label: {
                    Label(L.s("Replay"), systemImage: "arrow.counterclockwise").font(.rounded(15, .heavy))
                        .padding(.horizontal, 16).frame(height: 40)
                        .background(Capsule().fill(Theme.brand)).foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(L.s("Illustrative: shot spot and finish from match data")).font(.rounded(11, .medium)).foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.trailing)
            }
        }
        .card()
        .onAppear { replay() }
    }

    private func progress(at d: Date) -> Double {
        guard let s = start else { return 1 }
        return min(1, max(0, d.timeIntervalSince(s) / duration))
    }
    private func select(_ i: Int) { Haptics.select(); index = i; replay() }
    private func replay() { start = reduceMotion ? nil : Date() }
    private func clock(_ s: MCShot) -> String { s.added.map { "\(s.minute)+\($0)'" } ?? "\(s.minute)'" }
    private func surname(_ n: String) -> String { n.split(separator: " ").last.map(String.init) ?? n }

    private func detailLine(_ s: MCShot) -> String {
        var parts: [String] = []
        let dist = hypot(105 - s.x, 34 - s.y)
        parts.append(L.f("%d m out", Int(dist.rounded())))
        switch s.shotType {
        case "LeftFoot": parts.append(L.s("left foot"))
        case "RightFoot": parts.append(L.s("right foot"))
        case "Header": parts.append(L.s("header"))
        default: break
        }
        switch s.situation {
        case "FromCorner": parts.append(L.s("from a corner"))
        case "SetPiece", "FreeKick": parts.append(L.s("set piece"))
        case "Penalty": parts.append(L.s("penalty"))
        case "FastBreak": parts.append(L.s("counter-attack"))
        default: break
        }
        parts.append(L.f("xG %@", String(format: "%.2f", s.xg)))
        if let a = events.first(where: { $0.type == "Goal" && $0.minute == s.minute && ($0.player.map { $0.contains(surname(s.player)) } ?? false) })?.assist {
            parts.append(L.f("assist %@", a))
        }
        return parts.joined(separator: " · ")
    }
}

/// Attacking half of the pitch (goal at the top) with the ball travelling from the shot spot into the net,
/// then the goal mouth showing where it went in. One Canvas pass per frame, only while the replay runs.
struct ReplayPitch: View {
    let shot: MCShot
    let progress: Double
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            // Field: x 52.5…105 (half), y 0…68. Screen: goal line at the top.
            let pad: CGFloat = 14
            let field = CGRect(x: pad, y: pad + 34, width: w - pad * 2, height: h - pad * 2 - 34)
            func pt(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: field.minX + CGFloat(y / 68) * field.width, y: field.minY + CGFloat((105 - x) / 52.5) * field.height)
            }
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 18),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.06, green: 0.25, blue: 0.14)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<6 where i % 2 == 0 {
                let band = CGRect(x: field.minX, y: field.minY + field.height * CGFloat(i) / 6, width: field.width, height: field.height / 6)
                ctx.fill(Path(band), with: .color(.white.opacity(0.03)))
            }
            let line = GraphicsContext.Shading.color(.white.opacity(0.55))
            ctx.stroke(Path(field), with: line, lineWidth: 1.4)
            let box = CGRect(x: pt(105, 13.84).x, y: field.minY, width: pt(105, 54.16).x - pt(105, 13.84).x, height: pt(88.5, 0).y - field.minY)
            ctx.stroke(Path(box), with: line, lineWidth: 1.4)
            let six = CGRect(x: pt(105, 24.84).x, y: field.minY, width: pt(105, 43.16).x - pt(105, 24.84).x, height: pt(99.5, 0).y - field.minY)
            ctx.stroke(Path(six), with: line, lineWidth: 1.4)
            let spot = pt(94, 34)
            ctx.fill(Path(ellipseIn: CGRect(x: spot.x - 2, y: spot.y - 2, width: 4, height: 4)), with: line)
            var arc = Path()
            arc.addArc(center: spot, radius: field.width * CGFloat(9.15 / 68), startAngle: .degrees(37), endAngle: .degrees(143), clockwise: false)
            ctx.stroke(arc, with: line, lineWidth: 1.4)
            // Goal frame above the line.
            let gl = pt(105, 30.34), gr = pt(105, 37.66)
            let goal = CGRect(x: gl.x, y: field.minY - 12, width: gr.x - gl.x, height: 12)
            ctx.stroke(Path(goal), with: .color(.white), lineWidth: 2)
            // Ball path.
            let from = pt(shot.x, shot.y)
            let gy = shot.goalY ?? 34
            let to = CGPoint(x: pt(105, gy).x, y: field.minY - 6)
            let mid = CGPoint(x: (from.x + to.x) / 2 + (to.x - from.x) * 0.12, y: (from.y + to.y) / 2 - 6)
            func bez(_ t: Double) -> CGPoint {
                let u = 1 - t
                return CGPoint(x: u * u * from.x + 2 * u * t * mid.x + t * t * to.x, y: u * u * from.y + 2 * u * t * mid.y + t * t * to.y)
            }
            let t = easeOut(progress)
            var trail = Path(); trail.move(to: from)
            for i in 1...24 { trail.addLine(to: bez(t * Double(i) / 24)) }
            ctx.stroke(trail, with: .color(color.opacity(0.95)), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 5]))
            // Shooter marker.
            ctx.fill(Path(ellipseIn: CGRect(x: from.x - 9, y: from.y - 9, width: 18, height: 18)), with: .color(color))
            ctx.stroke(Path(ellipseIn: CGRect(x: from.x - 9, y: from.y - 9, width: 18, height: 18)), with: .color(.white), lineWidth: 2)
            // Ball.
            let b = bez(t)
            let r: CGFloat = 6
            ctx.fill(Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)), with: .color(.white))
            ctx.stroke(Path(ellipseIn: CGRect(x: b.x - r, y: b.y - r, width: r * 2, height: r * 2)), with: .color(.black.opacity(0.5)), lineWidth: 1)
            // Goal mouth inset once the ball is in.
            if progress >= 1 {
                let iw = min(w * 0.42, 170), ih = iw * 0.34
                let inset = CGRect(x: w - iw - 12, y: h - ih - 30, width: iw, height: ih)
                ctx.fill(Path(roundedRect: inset.insetBy(dx: -8, dy: -8).offsetBy(dx: 0, dy: 4), cornerRadius: 12), with: .color(.black.opacity(0.55)))
                for i in 1..<8 {
                    var v = Path(); v.move(to: CGPoint(x: inset.minX + inset.width * CGFloat(i) / 8, y: inset.minY)); v.addLine(to: CGPoint(x: inset.minX + inset.width * CGFloat(i) / 8, y: inset.maxY))
                    ctx.stroke(v, with: .color(.white.opacity(0.12)), lineWidth: 0.6)
                }
                var frame = Path(); frame.move(to: CGPoint(x: inset.minX, y: inset.maxY)); frame.addLine(to: CGPoint(x: inset.minX, y: inset.minY))
                frame.addLine(to: CGPoint(x: inset.maxX, y: inset.minY)); frame.addLine(to: CGPoint(x: inset.maxX, y: inset.maxY))
                ctx.stroke(frame, with: .color(.white), lineWidth: 2.5)
                let fx = CGFloat((gy - 30.34) / 7.32), fz = CGFloat(min(max(shot.goalZ ?? 0.4, 0), 2.44) / 2.44)
                let bp = CGPoint(x: inset.minX + inset.width * min(max(fx, 0.04), 0.96), y: inset.maxY - inset.height * min(max(fz, 0.08), 0.94))
                ctx.fill(Path(ellipseIn: CGRect(x: bp.x - 6, y: bp.y - 6, width: 12, height: 12)), with: .color(color))
                ctx.stroke(Path(ellipseIn: CGRect(x: bp.x - 6, y: bp.y - 6, width: 12, height: 12)), with: .color(.white), lineWidth: 2)
            }
        }
        .accessibilityLabel(L.f("Goal by %@", shot.player))
    }

    private func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 2.4) }
}

// MARK: - Official highlight video (sandboxed, revealed only when playable)

@MainActor
@Observable
final class OfficialVideos {
    static let shared = OfficialVideos()
    enum Status: Equatable { case unknown, noVideo, probing, ready, failed }
    private(set) var ids: [String: String] = [:]      // match id -> video id ("" = none)
    private(set) var states: [String: Status] = [:]   // match id -> player state
    func status(_ matchId: String) -> Status {
        if let s = states[matchId] { return s }
        guard let v = ids[matchId] else { return .unknown }
        return v.isEmpty ? .noVideo : .probing
    }
    func load(_ matchId: String) async {
        guard ids[matchId] == nil else { return }
        let j = await RelayClient.shared.get("mc/video", ["id": matchId])
        ids[matchId] = j?["videoId"].string ?? ""
    }
    func set(_ matchId: String, _ s: Status) {
        // A failure is final for this session (embedding blocked, removed, region-locked…).
        if states[matchId] == .failed { return }
        states[matchId] = s
    }
}

struct OfficialVideoCard: View {
    let matchId: String
    let game: Game
    @State private var playRequest = 0
    @State private var playing = false
    private var videos: OfficialVideos { OfficialVideos.shared }

    var body: some View {
        let ready = videos.status(matchId) == .ready
        if let v = videos.ids[matchId], !v.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if ready { V2CardHeader(symbol: "film.fill", tint: Theme.live, title: L.s("Official highlights")) }
                ZStack {
                    SafeVideoPlayer(videoId: v, playRequest: playRequest) { ev in
                        switch ev {
                        case .cued: videos.set(matchId, .ready)
                        case .playing: playing = true; videos.set(matchId, .ready)
                        case .ended: playing = false
                        case .failed: withAnimation(Theme.ease) { videos.set(matchId, .failed) }
                        }
                    }
                    .opacity(ready && playing ? 1 : 0.001)
                    .allowsHitTesting(ready && playing)
                    if ready && !playing {
                        Button { Haptics.select(); playRequest += 1 } label: { poster }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L.s("Play highlights"))
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .fixedSize(horizontal: false, vertical: true)   // full player size even while the card is collapsed
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(ready ? 16 : 0)
            .background { if ready { CardBackground(radius: 26) } }
            // Until the player says the video is cued, the card takes (almost) no space and shows nothing.
            .frame(height: ready ? nil : 1, alignment: .top)
            .clipped()
            .opacity(ready ? 1 : 0.001)
            .accessibilityHidden(!ready)
            #if DEBUG
            .onChange(of: ready) { _, r in if r, UserDefaults.standard.bool(forKey: "autoplayvideo") { playRequest += 1 } }
            #endif
        }
    }

    private var poster: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: TeamColor.usable(game.home?.colorHex, game.home?.altColorHex)),
                                    Color(hex: TeamColor.usable(game.away?.colorHex, game.away?.altColorHex))],
                           startPoint: .leading, endPoint: .trailing).opacity(0.8)
            Color.black.opacity(0.25)
            HStack(spacing: 22) {
                TeamLogo(url: game.home?.logoURL, size: 52)
                Circle().fill(.white).frame(width: 62, height: 62)
                    .overlay(I20Icon("play.fill", size: 24, weight: .heavy).foregroundStyle(.black).offset(x: 2))
                TeamLogo(url: game.away?.logoURL, size: 52)
            }
        }
        .contentShape(Rectangle())
    }
}

/// The official player through the IFrame Player API, inline. `onReady` cues the video; the card is shown
/// only after the cued/playing state arrives. Any `onError` (101/150/153 = embedding not allowed, 100 = gone,
/// 2/5 = bad request / HTML5 error) removes the card, so a player error page or a "watch elsewhere" link
/// never shows. Every navigation that is not the player itself, and every new window, is cancelled.
struct SafeVideoPlayer: UIViewRepresentable {
    enum Event { case cued, playing, ended, failed }
    let videoId: String
    var playRequest: Int
    let onEvent: (Event) -> Void

    func makeCoordinator() -> Guard { Guard(onEvent: onEvent) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.websiteDataStore = .nonPersistent()
        cfg.userContentController.add(context.coordinator, name: "i20")
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 180), configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.isScrollEnabled = false
        wv.allowsLinkPreview = false
        wv.allowsBackForwardNavigationGestures = false
        let safe = videoId.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{position:absolute;inset:0;width:100%;height:100%}</style></head>
        <body><div id="p"></div><script>
        function post(m){try{window.webkit.messageHandlers.i20.postMessage(m)}catch(e){}}
        var player, cued=false;
        function onYouTubeIframeAPIReady(){
          player=new YT.Player('p',{host:'https://www.youtube-nocookie.com',width:'100%',height:'100%',
            playerVars:{playsinline:1,rel:0,modestbranding:1,iv_load_policy:3,fs:1,controls:1,disablekb:1,origin:'https://i20i.com'},
            events:{
              onReady:function(e){ e.target.cueVideoById('\(safe)'); },
              onStateChange:function(e){ if(e.data===5){cued=true;post('cued')} else if(e.data===1){post('playing')} else if(e.data===0){post('ended')} },
              onError:function(e){ post('error:'+e.data) }
            }});
        }
        setTimeout(function(){ if(!cued) post('error:timeout') }, 15000);
        function i20play(){ if(player&&player.playVideo){player.playVideo()} }
        </script><script src="https://www.youtube.com/iframe_api" onerror="post('error:api')"></script></body></html>
        """
        context.coordinator.base = URL(string: "https://i20i.com/")
        wv.loadHTMLString(html, baseURL: context.coordinator.base)
        context.coordinator.webView = wv
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if playRequest != context.coordinator.lastPlay {
            context.coordinator.lastPlay = playRequest
            uiView.evaluateJavaScript("i20play()")
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Guard) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "i20")
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
    }

    @MainActor
    final class Guard: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var base: URL?
        var lastPlay = 0
        weak var webView: WKWebView?
        let onEvent: (Event) -> Void
        private var mainLoaded = false
        private var failed = false
        init(onEvent: @escaping (Event) -> Void) { self.onEvent = onEvent }
        private static let playerHosts = ["youtube-nocookie.com", "youtube.com", "google.com", "googlevideo.com", "gstatic.com", "ytimg.com",
                                          "doubleclick.net", "googleapis.com", "ggpht.com"]

        func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
            guard !failed, let m = message.body as? String else { return }
            #if DEBUG
            NSLog("i20video msg %@", m)
            #endif
            switch m {
            case "cued": onEvent(.cued)
            case "playing": onEvent(.playing)
            case "ended": onEvent(.ended)
            default:
                if m.hasPrefix("error") { failed = true; webView?.stopLoading(); onEvent(.failed) }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let frame = action.targetFrame else { return .cancel }      // new windows: never
            let url = action.request.url
            if frame.isMainFrame {
                // Only the first load of our own wrapper page; any later top-level navigation would leave the player.
                if !mainLoaded, url == base || url?.absoluteString == "about:blank" { mainLoaded = true; return .allow }
                return .cancel
            }
            if action.navigationType == .linkActivated {
                #if DEBUG
                NSLog("i20video blocked link %@", url?.absoluteString ?? "nil")
                #endif
                return .cancel
            }
            let host = url?.host?.lowercased() ?? ""
            if url?.scheme == "about" || Self.playerHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return .allow }
            #if DEBUG
            NSLog("i20video blocked subframe %@ type %d", url?.absoluteString ?? "nil", action.navigationType.rawValue)
            #endif
            return .cancel
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail() }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail() }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { fail() }
        private func fail() {
            guard !failed else { return }
            #if DEBUG
            NSLog("i20video navigation failure")
            #endif
            failed = true; onEvent(.failed)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    }
}
