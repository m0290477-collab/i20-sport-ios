import SwiftUI
import WebKit
import AVFoundation

// MARK: - Build 22 video player (owner bug report on build 21: "the video doesn't play, and tapping another video
// changes it in an ugly way")
//
// Why build 21 failed:
//  • The embed page created YouTube's player without autoplay, so the first tap only swapped our thumbnail for
//    YouTube's own (a second play button), and with no audio session set the app stayed in the default
//    `soloAmbient` category — with the ringer switch on silent the video ran without sound.
//  • Any player error (embedding disabled by the channel = 101/150, removed = 100, referrer / config = 152/153,
//    API not loaded = "load") silently BLOCKED the video: it vanished from the list, the card re-laid-out under
//    the finger and the next video jumped into the slot.
//  • Tapping another video moved it to the top slot, rebuilt the slot (`.id`) with a brand-new WKWebView and the
//    list below reshuffled (the tapped row left, the old one came back) — the "ugly" change.
// Now: one WKWebView per card, created on the first play and kept; another video is loaded into the same player
// (`loadVideoById`) under a cross-fading thumbnail + spinner until it really plays; the 16:9 slot and the list
// never change size or order (the current row is marked "Now playing"); the player autoplays, inline, with the
// `.playback` audio session; b35: a video that cannot play here leaves the list (no YouTube hand-off) instead of a dead
// player or a vanishing row. The relay's https embed page stays the document (allowed origin + referrer for
// YouTube); our script takes over its player set-up (autoplay, enablejsapi, origin) before the API loads.

@MainActor
@Observable
final class YTPlayerModel {
    enum Phase: Equatable { case idle, loading, playing, paused, ended, failed(String) }
    var phase: Phase = .idle
    /// The video the slot shows (thumbnail / player).
    private(set) var videoId: String?
    /// The webview exists (first play happened).
    private(set) var started = false
    @ObservationIgnored weak var web: WKWebView?
    @ObservationIgnored var ready = false
    @ObservationIgnored private var watchdog: Task<Void, Never>?

    /// Build 25c (owner: light media): one player in the whole app. Starting this one tears down any other card's
    /// player (its WKWebView is removed; that card goes back to its thumbnail).
    private static weak var active: YTPlayerModel?

    /// Game-page stutter fix (item 3): the one playing player in the app is torn down (its WKWebView removed, the
    /// card back on its thumbnail) the moment a game page starts closing or the user navigates away, instead of
    /// staying alive under the transition until `onDisappear` fires at its end.
    static func releaseActive() {
        guard let a = active, a.started || a.phase != .idle else { return }
        a.release()
        active = nil
    }

    /// Pauses the playing video (no teardown) when a pull-to-close starts; it may still spring back.
    static func pauseActive() {
        guard let a = active, a.phase == .playing || a.phase == .loading else { return }
        a.web?.evaluateJavaScript("window.__i24pause && window.__i24pause()") { _, _ in }
    }
    func release() {
        stop()
        started = false; ready = false
        if case .idle = phase {} else { phase = .idle }
    }

    func play(_ id: String) {
        if let other = Self.active, other !== self { other.release() }
        Self.active = self
        AudioSessionForVideo.activate()
        let switching = videoId != nil && videoId != id
        videoId = id
        phase = .loading
        if !started { started = true }   // the representable loads the page with this id
        else if let web, ready {
            // Same player: the next video replaces the current one (no second webview, no reload).
            web.evaluateJavaScript("window.__i24load && window.__i24load('\\(id)')") { _, _ in }
        } else if let web { YTWebView.load(web, id) }
        _ = switching
        armWatchdog()
    }

    /// Build 25: show the "plays only on YouTube" state for a video known not to embed (no player started).
    /// Build 26: "known" = no playback was tried, so it is never reported to the relay as a new failure.
    func markNoEmbed(_ id: String) { videoId = id; watchdog?.cancel(); phase = .failed("known") }

    /// Thumbnail only (no player yet) — e.g. the first video of a list before any tap.
    func show(_ id: String) { if !started { videoId = id } }

    func stop() {
        web?.evaluateJavaScript("window.__i24stop && window.__i24stop()") { _, _ in }
        watchdog?.cancel()
    }

    func message(_ m: String) {
        if m == "ready" {
            ready = true
            // Autoplay on the user's tap: start it from here too (covers the embed page's own player).
            web?.evaluateJavaScript("window.__i24play && window.__i24play()") { _, _ in }
            return
        }
        #if DEBUG
        if m.hasPrefix("error") || m == "state:1" { print("VIDEO \(videoId ?? "-") \(m == "state:1" ? "playing" : m)"); fflush(stdout) }
        #endif
        if m.hasPrefix("error") {
            watchdog?.cancel()
            phase = .failed(String(m.dropFirst(6)))
            return
        }
        guard m.hasPrefix("state:"), let n = Int(m.dropFirst(6)) else { return }
        switch n {
        case 1: phase = .playing; watchdog?.cancel()
        case 2: if phase == .playing { phase = .paused }
        case 0: phase = .ended
        default: break   // -1 unstarted, 3 buffering, 5 cued: keep the cover + spinner until it plays
        }
    }

    /// No "playing" within 12 s (autoplay refused, slow network): lift the cover so YouTube's own play button shows.
    private func armWatchdog() {
        watchdog?.cancel()
        watchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard let self, !Task.isCancelled, self.phase == .loading else { return }
            self.phase = .paused
        }
    }
}

enum AudioSessionForVideo {
    /// Video sound plays even with the ringer switch on silent (like YouTube / Safari).
    @MainActor static func activate() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .moviePlayback, options: [])
        try? s.setActive(true)
    }
    @MainActor static func release() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
    }
}

/// The YouTube player (one WKWebView). Loads the relay's https embed page; our user script replaces its player
/// set-up with autoplay + JS control.
struct YTWebView: UIViewRepresentable {
    let model: YTPlayerModel

    static func url(_ id: String) -> URL? {
        var c = URLComponents(url: RelayClient.shared.base.appendingPathComponent("embed"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "v", value: id)]
        return c?.url
    }
    static func load(_ w: WKWebView, _ id: String) { if let u = url(id) { w.load(URLRequest(url: u)) } }

    private static let script = """
    (function(){
      function post(m){try{window.webkit.messageHandlers.i20.postMessage(m)}catch(e){}}
      var vid=(new URLSearchParams(location.search)).get('v');
      window.__i24p=null;
      window.onYouTubeIframeAPIReady=function(){
        window.__i24p=new YT.Player('p',{host:'https://www.youtube-nocookie.com',videoId:vid,
          playerVars:{playsinline:1,autoplay:1,rel:0,modestbranding:1,enablejsapi:1,fs:1,origin:location.origin},
          events:{onReady:function(e){post('ready');try{e.target.playVideo()}catch(x){}},
                  onError:function(e){post('error:'+e.data)},
                  onStateChange:function(e){post('state:'+e.data)}}});
      };
      // The page's own player (if the API won the race) still takes commands through its iframe (enablejsapi).
      function cmd(f,a){var i=document.querySelector('iframe');if(i&&i.contentWindow){i.contentWindow.postMessage(JSON.stringify({event:'command',func:f,args:a||[]}),'*');return true}return false}
      window.__i24play=function(){try{if(window.__i24p&&window.__i24p.playVideo){window.__i24p.playVideo()}else{cmd('playVideo')}}catch(e){}};
      window.__i24load=function(id){
        if(window.__i24p&&window.__i24p.loadVideoById){window.__i24p.loadVideoById({videoId:id});}
        else if(!cmd('loadVideoById',[id])){location.replace(location.pathname+'?v='+encodeURIComponent(id));}
      };
      window.__i24stop=function(){try{if(window.__i24p&&window.__i24p.stopVideo){window.__i24p.stopVideo()}else{cmd('stopVideo')}}catch(e){}};
      window.__i24pause=function(){try{if(window.__i24p&&window.__i24p.pauseVideo){window.__i24p.pauseVideo()}else{cmd('pauseVideo')}}catch(e){}};
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.isElementFullscreenEnabled = true   // b25: the player's own fullscreen button works
        cfg.websiteDataStore = .nonPersistent()
        cfg.userContentController.add(context.coordinator, name: "i20")
        cfg.userContentController.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.isOpaque = false; w.backgroundColor = .black; w.scrollView.isScrollEnabled = false
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.navigationDelegate = context.coordinator; w.uiDelegate = context.coordinator
        model.web = w
        if let id = model.videoId { Self.load(w, id) }
        return w
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.evaluateJavaScript("window.__i24stop && window.__i24stop()") { _, _ in }
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "i20")
        uiView.configuration.userContentController.removeAllUserScripts()
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
        Task { @MainActor in AudioSessionForVideo.release() }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let model: YTPlayerModel
        init(model: YTPlayerModel) { self.model = model }
        func userContentController(_ u: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let s = message.body as? String else { return }
            Task { @MainActor in self.model.message(s) }
        }
        private static let allowed = ["srv.irqus.com", "i24i.com", "youtube.com", "youtube-nocookie.com", "ytimg.com", "googlevideo.com", "google.com", "gstatic.com", "doubleclick.net", "googleapis.com"]
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = a.request.url else { return decisionHandler(.cancel) }
            let host = url.host ?? ""
            if url.scheme == "about" || url.scheme == "data" { return decisionHandler(.allow) }
            let ok = Self.allowed.contains { host == $0 || host.hasSuffix("." + $0) }
            let main = a.targetFrame?.isMainFrame ?? true
            // Our embed page is the only top document; the player's own frames load inside it. b35 (owner: no outside
            // links): a tap that would leave the player (YouTube logo, title) does nothing — the app is never left.
            if main && host != "i24i.com" && host != "srv.irqus.com" { return decisionHandler(.cancel) }
            decisionHandler(ok ? .allow : .cancel)
        }
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            return nil   // b35: no new windows, no hand-off to YouTube / Safari
        }
        func webView(_ w: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { Task { @MainActor in self.model.message("error:net") } }
        func webView(_ w: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code == NSURLErrorCancelled { return }
            Task { @MainActor in self.model.message("error:net") }
        }
    }
}

/// The fixed 16:9 slot: thumbnail + play button before the first tap; then the one player, covered by the current
/// video's thumbnail + spinner until it plays (cross-fade); a network error offers Try again.
struct VideoSlot: View {
    let video: MediaVideo
    let model: YTPlayerModel
    let onPlay: () -> Void
    /// Build 25: an embed refused to play (code) — the card swaps in another playable video when it has one.
    var onFail: (String) -> Void = { _ in }

    var body: some View {
        let covered: Bool = {
            switch model.phase { case .idle, .loading, .failed: return true; default: return false }
        }()
        ZStack {
            Color.black
            if model.started { YTWebView(model: model) }
            if covered || !model.started {
                ZStack {
                    CachedImage(urls: VideoThumbs.urls(video.thumb, points: VideoThumbs.slotPoints), contentMode: .fill,
                                maxPixel: VideoThumbs.px(VideoThumbs.slotPoints)) { Rectangle().fill(Color.white.opacity(0.06)) }
                        .id(video.id)
                        .transition(.opacity)
                    switch model.phase {
                    case .loading:
                        Color.black.opacity(0.25)
                        ProgressView().controlSize(.large).tint(.white).accessibilityLabel(L.s("Loading video"))
                    case .failed(let code) where code == "net":
                        // b35 (owner: no outside links): only a network failure shows a choice here — try again in the
                        // app. A video whose channel blocks embedding leaves the list (the card plays the next one).
                        Color.black.opacity(0.6)
                        Button { Haptics.select(); onPlay() } label: {
                            Text(L.s("Try again"))
                                .font(.rounded(13.5, .bold)).foregroundStyle(.black)
                                .padding(.horizontal, 14).frame(height: 34).background(Capsule().fill(Color.white))
                        }
                        .buttonStyle(.plain)
                    case .failed:
                        Color.black.opacity(0.25)
                    default:
                        Button { Haptics.select(); onPlay() } label: {
                            Circle().fill(Color.black.opacity(0.55)).frame(width: 54, height: 54)
                                .overlay(Image(systemName: "play.fill").font(.system(size: 21.5, weight: .bold)).foregroundStyle(.white).offset(x: 2))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L.f("Play %@", video.title))
                    }
                }
                .transition(.opacity)
                .allowsHitTesting(model.phase != .loading)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
        .animation(.easeInOut(duration: 0.22), value: model.phase)
        .animation(.easeInOut(duration: 0.22), value: video.id)
        .onChange(of: model.phase) { _, ph in
            // The tap that started it gets the video: an embed error opens the in-app watch page right away.
            // Build 26: "known" (already marked, nothing was tried) is neither reported nor swapped again, so one
            // real failure can't fan out into a report for every video of the list.
            if case .failed(let code) = ph, code != "net", code != "known" {
                MediaStore.shared.reportUnplayable(video.id, code: code)
                MediaStore.shared.markNoEmbed(video.id)
                onFail(code)
            }
        }
    }

}

/// A card of videos: the slot on top (one player), the current title (always two lines tall), then every video in
/// a fixed order with the current one marked — tapping a row plays it in the same player; nothing moves.
struct VideoListCard: View {
    let title: String
    /// QA `-playseq`: Home's highlights card never takes part (it sits behind game / team pages).
    var qaSeq: Bool = true
    @State private var model = YTPlayerModel()
    @State private var current: MediaVideo?

    @State private var swapped = false
    @State private var media = MediaStore.shared
    /// b35 (owner: "plays only on YouTube" breaks the no-outside-links rule): only videos that play inside the app are
    /// listed — the relay's embeddable flag, minus any this phone saw refuse; the rest never show.
    private var videos: [MediaVideo] { VideoListCard.playable(input, media) }
    static func playable(_ list: [MediaVideo], _ media: MediaStore) -> [MediaVideo] {
        list.filter { $0.embed && !media.noEmbed.contains($0.id) }
    }
    private let input: [MediaVideo]
    /// b35 (owner: a black tile with only a play button): the card shows once its first video's picture is decoded;
    /// until then nothing (or, on a Videos tab, a skeleton of the card).
    @State private var thumbReady = false
    private let skeleton: Bool
    init(title: String, videos: [MediaVideo], qaSeq: Bool = true, skeleton: Bool = false) {
        self.title = title; self.input = videos; self.qaSeq = qaSeq; self.skeleton = skeleton
    }

    /// Build 25: the embed of `failed` refused — play the next video of this card that can play here, in the same
    /// tile; when there is none the player is torn down (b35: no YouTube hand-off).
    /// Build 26: at most 2 automatic swaps per card; a network that YouTube refuses for every video (a data-centre
    /// VPN gets its bot wall = error 150 everywhere) stops on the labelled choice instead of failing down the list.
    @State private var swaps = 0
    private func swap(from failed: MediaVideo) {
        swaps += 1
        // Build 26 (owner: "before Build 25 these videos played in the app"): Build 24 opened YouTube's own mobile
        // page in the in-app sheet the moment an embed refused, so the clip still played inside the app. Build 25
        // stopped on a "plays only on YouTube" overlay instead — the regression. With no playable copy left, the
        // in-app sheet opens again (the overlay stays under it as the way back in).
        guard swaps <= 2, let next = videos.first(where: { $0.id != failed.id }) else {
            // Nothing else plays here: the player is torn down and the card shows its list (or leaves, when empty).
            model.release(); current = nil; return
        }
        current = next; swapped = true
        model.play(next.id)
    }

    var body: some View {
        if let cur = current.flatMap({ c in videos.first { $0.id == c.id } }) ?? videos.first {
            if thumbReady || Self.thumbCached(cur) { card(cur) }
            else {
                Group { if skeleton { SkeletonCard(lines: 3) } else { Color.clear.frame(height: 0) } }
                    .task(id: cur.id) {
                        let urls = VideoThumbs.urls(cur.thumb, points: VideoThumbs.slotPoints)
                        let px = VideoThumbs.px(VideoThumbs.slotPoints)
                        for u in urls { if await ImageCache.shared.image(u, maxPixel: px) != nil { break } }
                        thumbReady = true   // shown either way after the try (a missing picture never hides real videos)
                    }
            }
        }
    }

    private static func thumbCached(_ v: MediaVideo) -> Bool {
        let px = VideoThumbs.px(VideoThumbs.slotPoints)
        return VideoThumbs.urls(v.thumb, points: VideoThumbs.slotPoints).contains { ImageCache.shared.cached($0, maxPixel: px) != nil }
    }

    @ViewBuilder private func card(_ cur: MediaVideo) -> some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "play.rectangle.fill", tint: DS.coral, title: title)
            VideoSlot(video: cur, model: model, onPlay: { model.play(cur.id) }, onFail: { _ in swap(from: cur) })
            if swapped {
                Text(L.s("That clip only plays on YouTube, so another clip is playing here"))
                    .font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
                    .transition(.opacity)
            } else if cur.fallback {
                Text(L.s("Alternative clip — the official one only plays on YouTube"))
                    .font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
                    .transition(.opacity)
            }
            Text(cur.title).font(.rounded(15, .semibold)).foregroundStyle(DS.pearl)
                .lineLimit(2, reservesSpace: true)
                .animation(nil, value: cur.id)
            if videos.count > 1 {
                ForEach(videos) { v in
                    let on = v.id == cur.id
                    Button {
                        guard !on else { return }
                        Haptics.select()
                        current = v; swapped = false; swaps = 0
                        model.play(v.id)
                    } label: {
                        HStack(spacing: 9) {
                            CachedImage(urls: VideoThumbs.urls(v.thumb, points: 86.5), contentMode: .fill,
                                        maxPixel: VideoThumbs.px(86.5)) { Rectangle().fill(Color.white.opacity(0.06)) }
                                .frame(width: 86.5, height: 48.5).clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).strokeBorder(on ? DS.coral : .clear, lineWidth: 2))
                                .overlay(Image(systemName: on ? "waveform" : "play.fill").font(.system(size: 12.0, weight: .bold)).foregroundStyle(.white))
                            VStack(alignment: .leading, spacing: 2) {
                                if on { Text(L.s("Now playing")).font(.rounded(11.5, .heavy)).foregroundStyle(DS.coral) }
                                Text(v.title).font(.rounded(14, .medium)).foregroundStyle(DS.pearl).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(height: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onDisappear { model.release() }
        .onChange(of: input.prefix(6).map(\.id), initial: true) { _, _ in
            VideoThumbs.warm(input.prefix(6).map(\.thumb), slotFirst: current == nil)
        }
        #if DEBUG
        // QA (`-playseq YES`): the first card on screen plays its first three videos in a row, 10 s apart.
        .task {
            guard qaSeq, UserDefaults.standard.bool(forKey: "playseq"), !PlaySeq.claimed else { return }
            PlaySeq.claimed = true
            try? await Task.sleep(for: .seconds(4))
            for v in videos.prefix(3) {
                current = v; model.play(v.id)
                try? await Task.sleep(for: .seconds(10))
            }
        }
        #endif
    }
}

#if DEBUG
@MainActor enum PlaySeq { static var claimed = false }
#endif

/// Build 21 name kept for the push-alert player sheet: autoplays one video in the same slot.
struct YouTubeEmbed: View {
    let videoId: String
    @State private var model = YTPlayerModel()
    var body: some View {
        VideoSlot(video: MediaVideo(id: videoId, title: "", channel: nil, published: nil, thumb: URL(string: "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg")),
                  model: model, onPlay: { model.play(videoId) }, onFail: { _ in model.release() })
            .onAppear { model.play(videoId) }
            .onDisappear { model.release() }
    }
}




/// Build 25c (owner: light media app-wide): YouTube thumbnails come from our relay (`/x/thumb`, 16:9, JPEG) at the
/// width they are drawn (points × screen scale, in the relay's buckets 160 … 640), with YouTube's own copy only as the
/// fallback. A list row (86 pt) gets a ~6 KB 320 px picture instead of the 480 × 360 hqdefault (~20–40 KB, letterboxed).
enum VideoThumbs {
    nonisolated static let buckets = [160, 240, 320, 480, 640]
    @MainActor static var slotPoints: CGFloat {
        let w = (UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.width }.first ?? 402)
        return max(200, w - 32)
    }
    @MainActor static var scale: CGFloat { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.scale }.first ?? 3 }
    @MainActor static func px(_ points: CGFloat) -> Int {
        let want = Int((points * scale).rounded(.up))
        return buckets.first { $0 >= want } ?? 640
    }
    nonisolated static func relayURL(_ t: URL, px: Int) -> URL? {
        guard t.host == "i.ytimg.com", t.path.hasPrefix("/vi") else { return nil }
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        guard let q = t.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let w = buckets.first { $0 >= px } ?? 640
        return URL(string: RelayHost.primary + "x/thumb?ar=16x9&w=\(w)&u=" + q)
    }
    @MainActor static func urls(_ thumb: URL?, points: CGFloat) -> [URL] {
        guard let t = thumb else { return [] }
        if B25Legacy.on { return [t] }
        guard let r = relayURL(t, px: px(points)) else { return [t] }
        return [r, t]
    }
    /// Decode-ahead of a card's first thumbnails (the slot picture + the row pictures), utility priority.
    @MainActor static func warm(_ thumbs: [URL?], slotFirst: Bool) {
        guard !B25Legacy.on else { return }
        let rowPx = px(86.5), slotPx = px(slotPoints)
        var jobs: [([URL], Int)] = []
        for (i, t) in thumbs.enumerated() {
            if i == 0 && slotFirst { jobs.append((urls(t, points: slotPoints), slotPx)) }
            jobs.append((urls(t, points: 86.5), rowPx))
        }
        let todo = jobs.filter { j in !j.0.isEmpty && !j.0.contains { ImageCache.shared.cached($0, maxPixel: j.1) != nil } }
        guard !todo.isEmpty else { return }
        Task.detached(priority: .utility) {
            for (l, p) in todo { for u in l { if await ImageCache.shared.image(u, maxPixel: p) != nil { break } } }
        }
    }
}
