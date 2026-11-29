import SwiftUI
import WebKit

// Highlights tab (soccer, after full time): our own 2D goal replays drawn from the shot data, plus the
// official league/club highlight video when one exists and allows embedding. The video plays inside the app
// in a sandboxed web view: every navigation away from the player and every new window is blocked.

struct HighlightsTab: View {
    let game: Game
    let mc: MatchCenterData?
    let homeColor: Color
    let awayColor: Color
    var body: some View {
        VStack(spacing: 14) {
            if FeatureFlags.officialVideo, let m = mc, m.hasVideo, let id = m.matchId, game.state == .post { OfficialVideoCard(matchId: id, game: game) }
            if let m = mc, let hid = m.home?.id {
                let goals = m.shots.filter { $0.isGoal }.sorted { ($0.minute, $0.added ?? 0) < ($1.minute, $1.added ?? 0) }
                if goals.isEmpty {
                    EmptyCard(title: L.s("No goals to replay"), subtitle: L.s("Goal replays appear here after each goal.")).card()
                } else {
                    GoalReplayCard(game: game, goals: goals, homeId: hid, events: m.events, homeColor: homeColor, awayColor: awayColor)
                }
            } else {
                SkeletonCard(lines: 4)
            }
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
                                Text(clock(g)).font(.rounded(13, .heavy)).monospacedDigit()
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
                    Text(clock(shot)).font(.rounded(14, .heavy)).monospacedDigit()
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

// MARK: - Official highlight video (sandboxed)

@MainActor
@Observable
final class OfficialVideos {
    static let shared = OfficialVideos()
    private(set) var ids: [String: String] = [:]      // match id -> video id ("" = none)
    func load(_ matchId: String) async {
        guard ids[matchId] == nil else { return }
        let j = await RelayClient.shared.get("mc/video", ["id": matchId])
        ids[matchId] = j?["videoId"].string ?? ""
    }
}

struct OfficialVideoCard: View {
    let matchId: String
    let game: Game
    @State private var playing = false
    private var videoId: String? { OfficialVideos.shared.ids[matchId].flatMap { $0.isEmpty ? nil : $0 } }
    var body: some View {
        Group {
            if let v = videoId {
                VStack(alignment: .leading, spacing: 12) {
                    V2CardHeader(symbol: "film.fill", tint: Theme.live, title: L.s("Official highlights"))
                    ZStack {
                        if playing {
                            SandboxedVideo(videoId: v)
                        } else {
                            Button { Haptics.select(); playing = true } label: {
                                ZStack {
                                    LinearGradient(colors: [Color(hex: TeamColor.usable(game.home?.colorHex, game.home?.altColorHex)),
                                                            Color(hex: TeamColor.usable(game.away?.colorHex, game.away?.altColorHex))],
                                                   startPoint: .leading, endPoint: .trailing).opacity(0.8)
                                    Color.black.opacity(0.25)
                                    HStack(spacing: 22) {
                                        TeamLogo(url: game.home?.logoURL, size: 52)
                                        Circle().fill(.white).frame(width: 62, height: 62)
                                            .overlay(Image(systemName: "play.fill").font(.system(size: 24, weight: .heavy)).foregroundStyle(.black).offset(x: 2))
                                        TeamLogo(url: game.away?.logoURL, size: 52)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L.s("Play highlights"))
                        }
                    }
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .card()
            } else {
                // Keeps the Group non-empty so .task below actually runs before a video id is known.
                Color.clear.frame(height: 1).accessibilityHidden(true)
            }
        }
        .task {
            await OfficialVideos.shared.load(matchId)
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "autoplayvideo") { playing = true }
            #endif
        }
    }
}

/// The official embedded player only. Inline playback; links, logos and "watch elsewhere" buttons inside the
/// player cannot leave the app (new windows and every navigation that is not the player itself are cancelled).
struct SandboxedVideo: UIViewRepresentable {
    let videoId: String

    func makeCoordinator() -> Guard { Guard() }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.websiteDataStore = .nonPersistent()
        let wv = WKWebView(frame: .zero, configuration: cfg)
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
        <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style></head>
        <body><iframe src="https://www.youtube-nocookie.com/embed/\(safe)?playsinline=1&autoplay=1&rel=0&modestbranding=1&fs=1&iv_load_policy=3&origin=https://i20i.com"
        allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe></body></html>
        """
        context.coordinator.base = URL(string: "https://i20i.com/")
        wv.loadHTMLString(html, baseURL: context.coordinator.base)
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Guard) {
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
    }

    @MainActor
    final class Guard: NSObject, WKNavigationDelegate, WKUIDelegate {
        var base: URL?
        private var mainLoaded = false
        private static let playerHosts = ["youtube-nocookie.com", "youtube.com", "google.com", "googlevideo.com", "gstatic.com", "ytimg.com", "doubleclick.net"]

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let frame = action.targetFrame else { return .cancel }      // new windows: never
            let url = action.request.url
            if frame.isMainFrame {
                // Only the first load of our own wrapper page; any later top-level navigation would leave the player.
                if !mainLoaded, url == base || url?.absoluteString == "about:blank" { mainLoaded = true; return .allow }
                return .cancel
            }
            if action.navigationType == .linkActivated { return .cancel }
            let host = url?.host?.lowercased() ?? ""
            if url?.scheme == "about" || Self.playerHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { return .allow }
            return .cancel
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    }
}
