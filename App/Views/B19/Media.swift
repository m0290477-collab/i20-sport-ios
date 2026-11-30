import SwiftUI
import WebKit
import SafariServices

// MARK: - Build 19 (owner 2026-11-30): official highlight videos + publisher headlines
//
// Videos: the relay matches official league uploads (channel RSS) to a game or a club; the app plays them inline in
// YouTube's own embed player (served from our https page so embeds are allowed), YouTube branding kept, nothing
// downloaded. A video that can't play here (geo-blocked, removed) disappears silently. News: headline + source +
// time + the feed's own thumbnail; a tap opens the publisher's page in the in-app browser. Empty → nothing drawn.

struct MediaVideo: Identifiable, Hashable {
    let id: String
    let title: String
    let channel: String?
    let published: Date?
    let thumb: URL?
}

struct MediaNews: Identifiable, Hashable {
    var id: String { link.absoluteString }
    let title: String
    let source: String
    let link: URL
    let published: Date?
    let thumb: URL?
}

@MainActor
@Observable
final class MediaStore {
    static let shared = MediaStore()
    private(set) var videos: [String: [MediaVideo]] = [:]
    private(set) var news: [String: [MediaNews]] = [:]
    @ObservationIgnored private var fetched: [String: Date] = [:]
    @ObservationIgnored private var inFlight = Set<String>()
    /// Videos that reported they can't play on this phone (kept for the session).
    private(set) var blocked = Set<String>()

    private static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()
    private static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        if let d = iso.date(from: s) { return d }
        return isoFrac.date(from: s)
    }
    /// "2026-11-30T17:48:13.000Z" (news) and "2026-11-30T22:10:53+00:00" (videos) both parse.
    private static let isoFrac: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()

    static func gameKey(_ g: Game) -> String { "g|" + g.leagueKey + "|" + g.eventId }
    static func teamKey(_ league: String, _ team: String) -> String { "t|" + league + "|" + team }

    func blockVideo(_ id: String) { blocked.insert(id) }

    /// Build 20 (owner 11:49): news and videos come from our own site first (https://i24i.com/srv/x/…), then the old
    /// relay host on the same path, silently. ETag per URL: an unchanged list answers 304 and nothing redraws.
    /// Build 21 (owner, Wizards "No news right now" while the server had 8): a failed answer never locks the key for
    /// the ttl any more — it is asked again after ~6 s — and `answered` says which keys have had a real answer, so the
    /// screens show a skeleton until then and an empty line only after the server really said "nothing".
    @ObservationIgnored private var etags: [String: String] = [:]
    private(set) var answered = Set<String>()
    private static let retryAfterFailure: TimeInterval = 6
    private enum Fetch { case fresh(J), same, failed }
    private func fetch(_ path: String, _ query: [String: String], tag: String) async -> Fetch {
        let qs = query.filter { !$0.value.isEmpty }.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        for base in [RelayHost.primary, RelayHost.fallback] {
            var c = URLComponents(string: base + path); c?.queryItems = qs
            guard let url = c?.url else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = base == RelayHost.primary ? 5 : 8
            let key = tag + "|" + path + "?" + (c?.percentEncodedQuery ?? "")   // per screen key: a 304 always has our copy
            if let e = etags[key] { req.setValue(e, forHTTPHeaderField: "If-None-Match") }
            let t0 = PerfHooks.now()
            guard let (d, r) = try? await URLSession.shared.data(for: req), let h = r as? HTTPURLResponse else {
                PerfHooks.net(url, via: "media.fail", status: 0, bytes: 0, since: t0)
                if Task.isCancelled { return .failed }
                continue
            }
            if h.statusCode == 304 { return .same }
            guard h.statusCode == 200, let j = await RelayClient.parseOffMain(d) else {
                PerfHooks.net(url, via: "media.fail", status: h.statusCode, bytes: d.count, since: t0)
                continue
            }
            PerfHooks.net(url, via: "media", status: 200, bytes: d.count, since: t0)
            if let e = h.value(forHTTPHeaderField: "ETag") { etags[key] = e }
            return .fresh(j)
        }
        return .failed
    }

    /// Lets the key be asked again after a short pause instead of after the whole ttl.
    private func markFailed(_ k: String, ttl: TimeInterval) {
        fetched[k] = Date().addingTimeInterval(-ttl + Self.retryAfterFailure)
    }

    func loadVideos(key: String, query: [String: String], path: String = "x/videos", ttl: TimeInterval = 900) async {
        let k = "v" + key
        guard Date().timeIntervalSince(fetched[k] ?? .distantPast) > ttl, !inFlight.contains(k) else { return }
        inFlight.insert(k); defer { inFlight.remove(k) }
        let res = await fetch(path, query, tag: k)
        switch res {
        case .failed: markFailed(k, ttl: ttl); return
        case .same: fetched[k] = Date(); if !answered.contains(k) && videos[key] != nil { answered.insert(k) }; return
        case .fresh(let j):
            fetched[k] = Date()
            let v = j["videos"].array.compactMap { (x: J) -> MediaVideo? in
                guard let id = x["videoId"].string, let t = x["title"].string else { return nil }
                return MediaVideo(id: id, title: t, channel: x["channel"].string, published: Self.date(x["published"].string), thumb: x["thumb"].url)
            }
            if videos[key] != v { videos[key] = v }
            if !answered.contains(k) { answered.insert(k) }
        }
    }

    func loadNews(key: String, query: [String: String], path: String = "x/news", ttl: TimeInterval = 900) async {
        let k = "n" + key
        guard Date().timeIntervalSince(fetched[k] ?? .distantPast) > ttl, !inFlight.contains(k) else { return }
        inFlight.insert(k); defer { inFlight.remove(k) }
        let res = await fetch(path, query, tag: k)
        switch res {
        case .failed: markFailed(k, ttl: ttl); return
        case .same: fetched[k] = Date(); if !answered.contains(k) && news[key] != nil { answered.insert(k) }; return
        case .fresh(let j):
            fetched[k] = Date()
            let n = j["news"].array.compactMap { (x: J) -> MediaNews? in
                guard let t = x["title"].string, let l = x["link"].url, l.scheme == "https" else { return nil }
                return MediaNews(title: t, source: x["source"].string ?? "", link: l, published: Self.date(x["published"].string), thumb: x["thumb"].url)
            }
            if news[key] != n { news[key] = n }
            if !answered.contains(k) { answered.insert(k) }
        }
    }

    func hasAnswered(videos key: String) -> Bool { answered.contains("v" + key) }
    func hasAnswered(news key: String) -> Bool { answered.contains("n" + key) }
}

// MARK: videos

/// Highlights for one live or finished game.
/// Build 21 (owner IMG_9009, Espanyol 0-0 Getafe: "no highlights, nothing"): every league and sport — the big card sits
/// at the TOP of Summary (Stats for sports without a Summary) and on its own Highlights tab. While the official upload
/// isn't out yet a shimmering "Highlights coming soon" slot holds its place; it is asked again every ~5 s and the video
/// slides in by itself. The poll restarts when the game's state changes (pre → live → final).
struct GameHighlightsCard: View {
    let game: Game
    /// Draw the "coming soon" slot while nothing is found (false = hide, as before).
    var placeholder: Bool = true
    @State private var media = MediaStore.shared
    var body: some View {
        let key = MediaStore.gameKey(game)
        let list = (media.videos[key] ?? []).filter { !media.blocked.contains($0.id) }
        let active = game.state == .post || game.isLive
        Group {
            if !list.isEmpty { VideoListCard(title: L.s("Highlights"), videos: list) }
            else if placeholder && active { HighlightsComingSoon() }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: list.map(\.id))
        .task(id: key + "|" + String(describing: game.state)) {
            guard active else { return }
            // Build 20: live while on screen — every ~5 s (304 when nothing changed).
            let q = ["league": game.leagueKey, "home": game.home?.name ?? "", "away": game.away?.name ?? "",
                     "kickoff": ISO8601DateFormatter().string(from: game.date)]
            while !Task.isCancelled {
                await media.loadVideos(key: key, query: q, ttl: 4.5)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

/// The highlight slot before the official upload is out: a 16:9 shimmer with a quiet line.
struct HighlightsComingSoon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweep = false
    var body: some View {
        VStack(alignment: .leading, spacing: 9.5) {
            V2CardHeader(symbol: "play.rectangle.fill", tint: DS.coral, title: L.s("Highlights"))
            RoundedRectangle(cornerRadius: 12.5, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .overlay {
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, Color.white.opacity(0.10), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.5)
                            .offset(x: sweep ? geo.size.width : -geo.size.width * 0.5)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
                }
                .overlay {
                    VStack(spacing: 6) {
                        Image(systemName: "play.circle").font(.system(size: 31, weight: .semibold)).foregroundStyle(Color.white.opacity(0.55))
                        Text(L.s("Highlights coming soon")).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { sweep = true }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Recent official videos naming one club (team page).
struct TeamVideosCard: View {
    let leagueKey: String
    let teamName: String
    /// Build 21: skeleton until the first answer, then this line when there is nothing (nil = hide when empty).
    var emptyText: String? = nil
    @State private var media = MediaStore.shared
    var body: some View {
        let key = MediaStore.teamKey(leagueKey, teamName)
        let list = (media.videos[key] ?? []).filter { !media.blocked.contains($0.id) }
        Group {
            if !list.isEmpty { VideoListCard(title: L.s("Videos"), videos: list) }
            else if let emptyText {
                if media.hasAnswered(videos: key) {
                    Text(emptyText).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 22).card()
                } else { SkeletonCard(lines: 3) }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: list.map(\.id))
        .task(id: key) {
            while !Task.isCancelled {
                await media.loadVideos(key: key, query: ["league": leagueKey, "team": teamName], ttl: 4.5)
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
}

struct VideoListCard: View {
    let title: String
    let videos: [MediaVideo]
    @State private var playing: String?
    var body: some View {
        let first = videos.first { $0.id == playing } ?? videos[0]
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "play.rectangle.fill", tint: DS.coral, title: title)
            InlineVideo(video: first, playing: playing == first.id) { playing = first.id }
                .id(first.id)
            Text(first.title).font(.rounded(15, .semibold)).foregroundStyle(DS.pearl).lineLimit(2)
            if videos.count > 1 {
                ForEach(videos.filter { $0.id != first.id }) { v in
                    Button { Haptics.select(); playing = v.id } label: {
                        HStack(spacing: 9) {
                            CachedImage(urls: v.thumb.map { [$0] } ?? [], contentMode: .fill) { Rectangle().fill(Color.white.opacity(0.06)) }
                                .frame(width: 86.5, height: 48.5).clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                .overlay(Image(systemName: "play.fill").font(.system(size: 12.0, weight: .bold)).foregroundStyle(.white))
                            Text(v.title).font(.rounded(14, .medium)).foregroundStyle(DS.pearl).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// 16:9 slot: the video's own thumbnail with a play button; a tap swaps in the official embed player.
struct InlineVideo: View {
    let video: MediaVideo
    let playing: Bool
    let onPlay: () -> Void
    var body: some View {
        ZStack {
            if playing {
                YouTubeEmbed(videoId: video.id)
            } else {
                Button { Haptics.select(); onPlay() } label: {
                    ZStack {
                        CachedImage(urls: video.thumb.map { [$0] } ?? [], contentMode: .fill) { Rectangle().fill(Color.white.opacity(0.06)) }
                        Circle().fill(Color.black.opacity(0.55)).frame(width: 54, height: 54)
                            .overlay(Image(systemName: "play.fill").font(.system(size: 21.5, weight: .bold)).foregroundStyle(.white).offset(x: 2))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.f("Play %@", video.title))
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
    }
}

/// YouTube's official embed player (our https page hosts it). Navigation outside the player is blocked; a
/// playback error (geo-blocked, embedding off, removed) hides the video.
struct YouTubeEmbed: UIViewRepresentable {
    let videoId: String
    func makeCoordinator() -> Coordinator { Coordinator(videoId: videoId) }
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.websiteDataStore = .nonPersistent()
        cfg.userContentController.add(context.coordinator, name: "i20")
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.isOpaque = false; w.backgroundColor = .black; w.scrollView.isScrollEnabled = false
        w.navigationDelegate = context.coordinator; w.uiDelegate = context.coordinator
        let base = RelayClient.shared.base.appendingPathComponent("embed")
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "v", value: videoId)]
        if let u = c?.url { w.load(URLRequest(url: u)) }
        return w
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "i20")
        uiView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let videoId: String
        init(videoId: String) { self.videoId = videoId }
        func userContentController(_ u: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let s = message.body as? String, s.hasPrefix("error") else { return }
            let id = videoId
            Task { @MainActor in MediaStore.shared.blockVideo(id) }
        }
        private static let allowed = ["srv.irqus.com", "i24i.com", "youtube.com", "youtube-nocookie.com", "ytimg.com", "googlevideo.com", "google.com", "gstatic.com", "doubleclick.net", "googleapis.com"]
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let host = a.request.url?.host ?? ""
            let ok = Self.allowed.contains { host == $0 || host.hasSuffix("." + $0) } || a.request.url?.scheme == "about"
            // Only the player's own frames load; taps that would leave it (logo, "watch on") are ignored.
            decisionHandler(ok && (a.targetFrame?.isMainFrame == false || host == "srv.irqus.com" || host == "i24i.com" || a.navigationType == .other) ? .allow : .cancel)
        }
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    }
}

// MARK: news

struct NewsCard: View {
    let leagueKey: String
    let names: [String]
    var title: String = L.s("News")
    var limit: Int = 5
    /// Build 21: "x/news/latest" for a league's newest headlines (News screen).
    var path: String = "x/news"
    /// Build 21: draw a skeleton until the first real answer, then this line when the answer was empty
    /// (nil = draw nothing when empty, as before).
    var emptyText: String? = nil
    @State private var media = MediaStore.shared
    static func key(_ leagueKey: String, _ names: [String], path: String = "x/news") -> String {
        "n|" + leagueKey + "|" + names.joined(separator: ",") + (path == "x/news" ? "" : "|" + path)
    }
    var body: some View {
        let key = Self.key(leagueKey, names, path: path)
        let list = media.news[key] ?? []
        Group {
            if list.isEmpty, let emptyText {
                if media.hasAnswered(news: key) {
                    VStack(alignment: .leading, spacing: 6) {
                        V2CardHeader(symbol: "newspaper.fill", tint: DS.mint, title: title)
                        Text(emptyText).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).card()
                } else { SkeletonCard(lines: 3) }
            } else if !list.isEmpty {
                VStack(alignment: .leading, spacing: 3.5) {
                    V2CardHeader(symbol: "newspaper.fill", tint: DS.mint, title: title).padding(.bottom, 5.5)
                    ForEach(list.prefix(limit)) { n in
                        Button { Haptics.select(); InAppBrowser.open(n.link) } label: { row(n) }
                            .buttonStyle(PressableRowStyle())
                            .transition(.move(edge: .top).combined(with: .opacity))
                        if n.id != list.prefix(limit).last?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
        .task(id: key) {
            var q = ["league": leagueKey]
            for (i, n) in names.prefix(3).enumerated() { q[i == 0 ? "team" : i == 1 ? "team2" : "player"] = n }
            while !Task.isCancelled {
                await media.loadNews(key: key, query: q, path: path, ttl: 4.5)
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: list.map(\.id))
    }
    private func row(_ n: MediaNews) -> some View {
        HStack(alignment: .top, spacing: 10.5) {
            VStack(alignment: .leading, spacing: 3.5) {
                Text(n.title).font(.rounded(15, .semibold)).foregroundStyle(DS.pearl).lineLimit(3).multilineTextAlignment(.leading)
                HStack(spacing: 5.5) {
                    Text(n.source).font(.rounded(12, .bold)).foregroundStyle(DS.mint)
                    if let d = n.published {
                        Text("·").foregroundStyle(DS.slate)
                        Text(d, format: .relative(presentation: .named)).font(.rounded(12, .medium)).foregroundStyle(DS.slate)
                    }
                }
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let t = n.thumb {
                CachedImage(urls: [t], contentMode: .fill) { Rectangle().fill(Color.white.opacity(0.06)) }
                    .frame(width: 75.5, height: 50.5).clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

/// The publisher's article in the in-app browser (SFSafariViewController) over whatever is on screen.
@MainActor enum InAppBrowser {
    static func open(_ url: URL) {
        guard url.scheme == "https" else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        let vc = SFSafariViewController(url: url)
        vc.preferredControlTintColor = UIColor(DS.mint)
        vc.dismissButtonStyle = .close
        top.present(vc, animated: true)
    }
}
