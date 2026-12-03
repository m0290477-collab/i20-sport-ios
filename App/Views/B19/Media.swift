import SwiftUI
import UIKit
import WebKit
import SafariServices
import AVKit
import AVFoundation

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
    /// Build 24: false when the channel blocks its embed (b35: such a clip is never listed).
    var embed: Bool = true
    /// b35b: the relay checked it and it embeds (`embeddable: true`); unchecked clips get one oEmbed check on the phone.
    var embedChecked: Bool = false
    /// Build 26: the relay sends this copy in place of the official clip, which can't play in the app.
    var fallback: Bool = false
}

struct MediaNews: Identifiable, Hashable {
    var id: String { link.absoluteString }
    let title: String
    let source: String
    let link: URL
    let published: Date?
    let thumb: URL?
    /// Build 41: the feed's own summary (relay `desc`; nil when the feed had none).
    var summary: String? = nil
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
    /// Build 25: videos whose embed refused on this phone (kept in lists, sorted last, labelled when tapped).
    private(set) var noEmbed = Set<String>()
    func markNoEmbed(_ id: String) { noEmbed.insert(id) }
    /// Build 24: tell the relay this video's embed failed on a real phone (error code + region), once per video, so
    /// other phones get the embeddable copy first.
    @ObservationIgnored private var reported = Set<String>()
    func reportUnplayable(_ id: String, code: String) {
        // b25c: debug / CI simulator builds never report (YouTube answers datacenter IPs with bot checks and 150s,
        // which marked good videos "YouTube only" for every phone).
        #if DEBUG
        return
        #else
        guard reported.insert(id).inserted else { return }
        let cc = Locale.current.region?.identifier ?? ""
        Task { _ = await RelayClient.shared.post("x/videos/unplayable", ["v": id, "code": code, "cc": cc]) }
        #endif
    }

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
            // b36: a hard deadline per host (timeoutInterval only counts idle time; a stalled request held News).
            guard let (d, r) = await Deadline.data(req, within: req.timeoutInterval + 0.5), let h = r as? HTTPURLResponse else {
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
        // b41: the region lets the relay leave out game clips whose rights don't cover it.
        var query = query
        if let cc = ClipStore.cc { query["cc"] = cc }
        let res = await fetch(path, query, tag: k)
        switch res {
        case .failed: markFailed(k, ttl: ttl); return
        case .same: fetched[k] = Date(); if !answered.contains(k) && videos[key] != nil { answered.insert(k) }; return
        case .fresh(let j):
            // b25c: the relay answers within ~7.5 s; `pending` = its cold lookup is still running and found nothing
            // yet — keep the skeleton and ask again on the next poll (not an empty "no videos" answer).
            if j["pending"].bool == true && j["videos"].array.isEmpty { markFailed(k, ttl: ttl); return }
            fetched[k] = Date()
            let v = j["videos"].array.compactMap { (x: J) -> MediaVideo? in
                guard let id = x["videoId"].string, let t = x["title"].string else { return nil }
                // b35b: the relay's field is `embeddable` (true / false / absent = not checked yet); `embed` was never
                // sent, so b35's filter let every clip through.
                let e = x["embeddable"].bool ?? x["embed"].bool
                return MediaVideo(id: id, title: t, channel: x["channel"].string, published: Self.date(x["published"].string), thumb: x["thumb"].url,
                                  embed: e != false, embedChecked: e == true, fallback: x["fallback"].bool == true)
            }
            if videos[key] != v { videos[key] = v }
            if !answered.contains(k) { answered.insert(k) }
        }
    }

    func loadNews(key: String, query: [String: String], path: String = "x/news", ttl: TimeInterval = 900) async {
        let k = "n" + key
        // Build 45: the headline feed is built from sources we no longer use (ESPN and others): never asked; every
        // News section says "Not available yet" until an official-only source exists.
        if LegalData.on { if !answered.contains(k) { answered.insert(k) }; if news[key] != nil { news[key] = nil }; return }
        guard Date().timeIntervalSince(fetched[k] ?? .distantPast) > ttl, !inFlight.contains(k) else { return }
        inFlight.insert(k); defer { inFlight.remove(k) }
        let res = await fetch(path, query, tag: k)
        switch res {
        case .failed: markFailed(k, ttl: ttl); return
        case .same: fetched[k] = Date(); if !answered.contains(k) && news[key] != nil { answered.insert(k) }; return
        case .fresh(let j):
            fetched[k] = Date()
            // Bughunt6: a story's id IS its link, and the relay dedups by folded title, not by link — the same
            // article arriving via two feeds with slightly different headlines would otherwise appear twice
            // with the same id (a duplicate-id list row). First copy wins, order unchanged.
            var seenLinks = Set<String>()
            let n = j["news"].array.compactMap { (x: J) -> MediaNews? in
                guard let t = x["title"].string, let l = x["link"].url, l.scheme == "https" else { return nil }
                let d = x["desc"].string?.trimmingCharacters(in: .whitespacesAndNewlines)
                return MediaNews(title: t, source: x["source"].string ?? "", link: l, published: Self.date(x["published"].string), thumb: x["thumb"].url,
                                 summary: (d?.isEmpty ?? true) ? nil : d)
            }.filter { seenLinks.insert($0.id).inserted }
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
    var placeholder: Bool = false   // b24: never a "coming soon" slot
    var inTab: Bool = false
    @State private var media = MediaStore.shared
    var body: some View {
        // b35b: one curated list (playable in the app, one copy per clip, one recap, naming one of the two teams).
        let list = Self.list(game, media)
        Group {
            if !list.isEmpty { VideoListCard(title: L.s("Highlights"), videos: list) }
            // Build 24 (owner IMG_9044): no big empty "coming soon" card while the game is live — highlights show
            // only when an upload exists; the Highlights tab keeps one quiet line instead.
            else if placeholder && game.state == .post { HighlightsComingSoon() }
            else if inTab && game.isLive {
                Text(L.s("Highlights appear here once the official clips are out."))
                    .font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 18).multilineTextAlignment(.center)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: list.map(\.id))
        // Build 25 (owner: "the videos were all removed"): the lookup no longer lives on this card. A `.task` on a
        // Group whose branches are all empty never runs (a Group hands its modifiers to its children, and there are
        // none), so once b24 dropped the "coming soon" slot the videos were never asked for. The page's stack polls
        // instead (`.highlightsPoll(game)`), and this card only draws what the store has.
    }
}

/// nba-gaps: the summary's own highlight clips (parsed into GameDetail.videos all along, with zero
/// readers). They fill the highlights slot only when the relay found no YouTube upload that plays in the app.
/// b35b (owner: no outside links, no freezing): only clips with a video file, played by the system's own player
/// inside the app (no web page); the same clip under two titles is listed once.
struct ESPNClipsCard: View {
    let game: Game
    let clips: [VideoClip]
    @State private var media = MediaStore.shared

    static func playable(_ clips: [VideoClip]) -> [VideoClip] {
        var ids = Set<String>(), keys: [Set<String>] = [], out: [VideoClip] = []
        for c in clips where c.mp4?.scheme == "https" && !c.title.isEmpty {
            guard ids.insert(c.id).inserted, ids.insert(c.mp4!.absoluteString).inserted else { continue }
            let k = VideoCuration.key(c.title)
            if keys.contains(k) { continue }
            keys.append(k); out.append(c)
            if out.count == 6 { break }
        }
        return out
    }

    var body: some View {
        let list = Self.playable(clips)
        if GameHighlightsCard.list(game, media).isEmpty, !list.isEmpty {
            VStack(alignment: .leading, spacing: 10.5) {
                V2CardHeader(symbol: "play.rectangle.fill", tint: DS.coral, title: L.s("Highlights"))
                ForEach(list) { c in
                    Button {
                        Haptics.select()
                        if let u = c.mp4 { NativeClipPlayer.present(u) }
                    } label: {
                        HStack(spacing: 9) {
                            CachedImage(urls: [c.thumbnail].compactMap { $0 }, contentMode: .fill, maxPixel: VideoThumbs.px(86.5)) { Rectangle().fill(Color.white.opacity(0.06)) }
                                .frame(width: 86.5, height: 48.5).clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                .overlay(Image(systemName: "play.fill").font(.system(size: 12.0, weight: .bold)).foregroundStyle(.white))
                                .overlay(alignment: .bottomTrailing) {
                                    if c.duration > 0 {
                                        Text(Self.dur(c.duration)).font(.num(10.5, .bold)).foregroundStyle(.white)
                                            .padding(.horizontal, 4).padding(.vertical, 1.5)
                                            .background(Capsule().fill(Color.black.opacity(0.65)))
                                            .padding(3.5)
                                    }
                                }
                            Text(c.title).font(.rounded(14, .medium)).foregroundStyle(DS.pearl).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    static func dur(_ s: Int) -> String { "\(s / 60):\(String(format: "%02d", s % 60))" }
}

/// b35b: a league's own clip file (ESPN mp4) in the system player, full screen over the app — the YouTube player is
/// stopped first (one video at a time) and the audio session set off the main thread.
@MainActor enum NativeClipPlayer {
    static func present(_ url: URL) {
        guard url.scheme == "https" else { return }
        YTPlayerModel.releaseActive()
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        AudioSessionForVideo.activate()
        let vc = RotatingPlayerController()   // b42: turns to landscape while open, back to portrait after
        vc.player = AVPlayer(url: url)
        vc.allowsPictureInPicturePlayback = false
        vc.entersFullScreenWhenPlaybackBegins = true
        top.present(vc, animated: true) { vc.player?.play() }
    }
}

extension GameHighlightsCard {
    /// The game's clips as every game surface shows them (hero + up to 5 more).
    @MainActor static func list(_ game: Game, _ media: MediaStore) -> [MediaVideo] {
        // b41: the game's own clips (ev…) are drawn by GameClipsCard with the system player, not repeated here.
        VideoCuration.curate((media.videos[MediaStore.gameKey(game)] ?? []).filter { !$0.id.hasPrefix("ev") }, scope: .game(home: game.home?.name, away: game.away?.name),
                             media: media, cap: 6)
    }
    /// One lookup loop per open game (every ~5 s while on screen; 304 when nothing changed).
    @MainActor static func poll(_ game: Game) async {
        guard game.state == .post || game.isLive else { return }
        let key = MediaStore.gameKey(game)
        let q = ["league": game.leagueKey, "home": game.home?.name ?? "", "away": game.away?.name ?? "",
                 "kickoff": ISO8601DateFormatter().string(from: game.date), "lname": LeagueCatalog.league(game.leagueKey)?.nameEn ?? ""]
        while !Task.isCancelled {
            // Build 29 (audit 26): never lands new videos (a spring-animated card) while a game card slides.
            while DataStore.shared.inTransition, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)) }
            await MediaStore.shared.loadVideos(key: key, query: q, ttl: 4.5)
            try? await Task.sleep(for: .seconds(5))
        }
    }
}

extension View {
    /// Build 25: polls a game's highlight videos from a view that is always there (the tab's stack), so the
    /// highlights card can be absent until a video exists. Restarts when the game's state changes.
    func highlightsPoll(_ game: Game) -> some View {
        task(id: MediaStore.gameKey(game) + "|" + String(describing: game.state)) { await GameHighlightsCard.poll(game) }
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
        // Perf-rocket4: the repeatForever sweep had no stop — a card kept alive off-screen (kept-alive pages)
        // kept animating. Resetting the state on disappear ends the sweep; onAppear restarts it as before.
        .onDisappear { sweep = false }
        .accessibilityElement(children: .combine)
    }
}

/// Recent official videos naming one club (team page Videos tab; the tab is shown only when this has clips).
struct TeamVideosCard: View {
    static func query(leagueKey: String, teamName: String, teamId: String) -> [String: String] {
        ["league": leagueKey, "team": teamName, "teamId": teamId, "lname": LeagueCatalog.league(leagueKey)?.nameEn ?? "",
         "cc": Locale.current.region?.identifier ?? ""]
    }
    /// b35 / b35b (owner: other teams' clips; repeats): the team's clips as the Videos tab shows them — playable in the
    /// app, naming this team (every sport, football too), one copy per clip, one recap per game; hero + up to 9.
    @MainActor static func list(leagueKey: String, teamName: String, _ media: MediaStore) -> [MediaVideo] {
        VideoCuration.curate(media.videos[MediaStore.teamKey(leagueKey, teamName)] ?? [], scope: .team(teamName), media: media, cap: 10)
    }

    let leagueKey: String
    let teamName: String
    /// Build 25: the team's id (its recent finished games' highlights come first on the server).
    var teamId: String = ""
    @State private var media = MediaStore.shared
    var body: some View {
        let key = MediaStore.teamKey(leagueKey, teamName)
        let list = Self.list(leagueKey: leagueKey, teamName: teamName, media)
        VStack(spacing: 0) {   // b25: a real view, so .task runs even while empty (an empty Group never runs it)
            if !list.isEmpty { VideoListCard(title: L.s("Videos"), videos: list) }
        }
        .task(id: key) {
            // b35b: a club's uploads change a few times a day — asked every 60 s while the tab is open (was 5 s).
            while !Task.isCancelled {
                await media.loadVideos(key: key, query: Self.query(leagueKey: leagueKey, teamName: teamName, teamId: teamId), ttl: 55)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

// Build 22: VideoListCard, the player slot and the embed live in App/Views/B22/VideoPlayer.swift (one player
// instance per card, clean switching; only videos that play in the app).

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
    /// Build 27 (owner IMG_9078 / IMG_9080, News screen): a section with nothing to show disappears — no "nothing"
    /// line, and its skeleton only for the first ~4 s (a league whose answer never comes is dropped, not left loading).
    var collapse = false
    /// b35 (owner: two skeletons stuck forever on News): set by the screen once its ~6 s window has passed; a section
    /// with nothing by then is removed. Held by the screen (a lazy row's own timer was lost when it was recycled).
    var expired = false
    /// b35: News screen — stories older than 3 days are dropped when the section has fresher ones.
    var freshOnly = false
    /// Build 41: the story already open above this card (article page → related news) is left out.
    var exclude: String? = nil
    @Environment(Router.self) private var router
    @State private var media = MediaStore.shared
    @State private var gaveUp = false
    @State private var shownOnce = false
    /// Stories from the last 3 days when there are any; otherwise the list as it is.
    static func fresh(_ list: [MediaNews]) -> [MediaNews] {
        let cut = Date().addingTimeInterval(-3 * 86400)
        let f = list.filter { ($0.published ?? .distantPast) >= cut }
        return f.isEmpty ? list : f
    }
    /// The newest story's date (nil when none has one).
    static func newest(_ list: [MediaNews]) -> Date? { list.compactMap(\.published).max() }

    static func key(_ leagueKey: String, _ names: [String], path: String = "x/news") -> String {
        "n|" + leagueKey + "|" + names.joined(separator: ",") + (path == "x/news" ? "" : "|" + path)
    }
    var body: some View {
        let key = Self.key(leagueKey, names, path: path)
        let all = freshOnly ? Self.fresh(media.news[key] ?? []) : (media.news[key] ?? [])
        let list = exclude.map { ex in all.filter { $0.id != ex } } ?? all
        VStack(spacing: 0) {   // b25: a real view, so .task runs even while empty
            if LegalData.on {
                // Build 45: no news source yet — a full News section (player page) keeps its place with the shared
                // "Not available yet" card; small add-on news rows (league / game / article pages) are left out.
                if !collapse { NotAvailableCard(title: title) }
            } else if list.isEmpty, collapse {
                if !media.hasAnswered(news: key) && !gaveUp && !expired {
                    SkeletonCard(lines: 3)
                }
            } else if list.isEmpty, let emptyText {
                // b36: the quiet line also after ~6 s without any answer (a skeleton never stays longer).
                if media.hasAnswered(news: key) || gaveUp {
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
                        // Build 41 (owner): a story opens our own article page, never the publisher's website.
                        Button { Haptics.select(); router.push(ArticleRef(news: n, leagueKey: leagueKey, names: names, path: path)) } label: { row(n) }
                            .buttonStyle(PressableRowStyle())
                        if n.id != list.prefix(limit).last?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
        }
        // b36: one ~6 s window per card, on the card itself (not on the skeleton, which is removed mid-wait).
        .task(id: key) {
            gaveUp = false
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { gaveUp = true }
        }
        .task(id: key) {
            if LegalData.on { return }   // build 45
            var q = ["league": leagueKey]
            for (i, n) in names.prefix(3).enumerated() { q[i == 0 ? "team" : i == 1 ? "team2" : "player"] = n }
            while !Task.isCancelled {
                await media.loadNews(key: key, query: q, path: path, ttl: 4.5)
                try? await Task.sleep(for: .seconds(5))
            }
        }
        // b36: the first list lands in one frame (no spring of 15 rows sliding in on a tab switch); later changes
        // still animate.
        .animation(shownOnce ? .spring(response: 0.4, dampingFraction: 0.85) : nil, value: list.map(\.id))
        .onChange(of: list.isEmpty, initial: true) { _, empty in if !empty, !shownOnce { DispatchQueue.main.async { shownOnce = true } } }
        .onChange(of: list.prefix(limit).map(\.id), initial: true) { _, _ in NewsThumbs.warm(list.prefix(limit + 4).compactMap(\.thumb)) }
        // b25c speed table: the News screen's own content signal (its 5 s refresh kept the network from ever going quiet)
        .onChange(of: list.isEmpty, initial: true) { _, empty in if !empty, path == "x/news/latest" { PerfNav.content("news") } }
    }
    private func row(_ n: MediaNews) -> some View {
        HStack(alignment: .top, spacing: 10.5) {
            VStack(alignment: .leading, spacing: 3.5) {
                Text(n.title).font(.rounded(15, .semibold)).foregroundStyle(DS.pearl).lineLimit(3).multilineTextAlignment(.leading)
                HStack(spacing: 5.5) {
                    Text(n.source).font(.rounded(12, .bold)).foregroundStyle(DS.mint)
                    if let d = n.published {
                        Text("·").foregroundStyle(DS.slate)
                        Text(NewsAge.text(d)).font(.rounded(12, .medium)).foregroundStyle(DS.slate)
                    }
                }
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let t = n.thumb {
                // Build 25 (owner IMG_9052): a 240 px JPEG from our server (~5–13 KB instead of the publisher's
                // 90–510 KB original), asked for at once at a fixed size (no wait for the first layout), the original
                // only as a fallback. Every list warms its thumbnails as soon as it arrives (NewsThumbs.warm).
                NewsThumbView(thumb: t)
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

/// Build 27 (owner IMG_9079: Ligue 1 rows showed empty grey boxes): a 240 px server copy, the original only as a
/// fallback; while it loads the slot is empty (no grey box), and a picture that can't load takes no room at all
/// (the headline then runs the full width).
struct NewsThumbView: View {
    let thumb: URL
    @State private var img: UIImage?
    @State private var failed = false
    var body: some View {
        let urls = NewsThumbs.urls(thumb)
        let ready = img ?? urls.lazy.compactMap { ImageCache.shared.cached($0, maxPixel: NewsThumbs.px) }.first
        Group {
            if let ready {
                Color.clear.overlay { Image(uiImage: ready).resizable().interpolation(.high).scaledToFill() }.clipped()
                    .frame(width: 75.5, height: 50.5).clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            } else if !failed {
                Color.clear.frame(width: 75.5, height: 50.5)
            }
        }
        .task(id: thumb) {
            guard ready == nil else { if B25Legacy.perf { PerfImg.mark(thumb, 0, kind: "news") }; return }
            let t0 = CACurrentMediaTime()
            for u in urls {
                if let x = await ImageCache.shared.image(u, maxPixel: NewsThumbs.px) {
                    if B25Legacy.perf { PerfImg.mark(thumb, CACurrentMediaTime() - t0, kind: "news") }
                    if !Task.isCancelled { img = x }   // b39: no fade
                    return
                }
                if Task.isCancelled { return }
            }
            if !Task.isCancelled { failed = true }
        }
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


/// Build 24 (owner IMG_9046, "4 days ago" on fresh stories): the age of a story, cut DOWN to whole units (3 d 19 h is
/// "3 days ago", 59 min is "59 minutes ago") in the app's own language, never the phone's. The system `.relative`
/// style rounded up across local calendar days and used the phone locale, so the app read older than the website
/// (which floors the same way as this). Recomputed on every redraw; a future time (clock skew) reads as "now".
enum NewsAge {
    private nonisolated(unsafe) static var cache: (String, RelativeDateTimeFormatter)?
    static func text(_ d: Date, now: Date = Date()) -> String {
        let s = max(0, now.timeIntervalSince(d))
        let code = L.language.code
        let f: RelativeDateTimeFormatter
        if let c = cache, c.0 == code { f = c.1 } else {
            f = RelativeDateTimeFormatter(); f.locale = L.language.locale; f.dateTimeStyle = .named; f.unitsStyle = .full
            f.calendar = Calendar(identifier: .gregorian)
            cache = (code, f)
        }
        let unit: Double = s < 60 ? 1 : s < 3600 ? 60 : s < 86400 ? 3600 : s < 7 * 86400 ? 86400 : 7 * 86400
        if s < 60 { return f.localizedString(fromTimeInterval: 0) }
        return f.localizedString(fromTimeInterval: -(s / unit).rounded(.down) * unit)
    }
}


/// Build 25: news thumbnails from our server at thumbnail size, warmed ahead.
enum NewsThumbs {
    static let px = 240
    nonisolated static func urls(_ t: URL) -> [URL] {
        if B25Legacy.on { return [t] }
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        guard let q = t.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed),
              let u = URL(string: RelayHost.primary + "x/thumb?w=240&u=" + q) else { return [t] }
        return [u, t]
    }
    /// Decode-ahead (memory + disk) of a list's thumbnails, 4 at a time, utility priority.
    nonisolated static func warm(_ thumbs: [URL]) {
        guard !B25Legacy.on, !thumbs.isEmpty else { return }
        let lists = thumbs.prefix(20).map(urls).filter { l in !l.contains { ImageCache.shared.cached($0, maxPixel: px) != nil } }
        guard !lists.isEmpty else { return }
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { g in
                for w in 0..<4 {
                    g.addTask { var i = w; while i < lists.count { for u in lists[i] { if await ImageCache.shared.image(u, maxPixel: px) != nil { break } }; i += 4 } }
                }
            }
        }
    }
}
