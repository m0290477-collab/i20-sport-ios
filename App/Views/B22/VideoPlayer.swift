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
    /// The slot shows the player (first play happened on this card).
    private(set) var started = false
    @ObservationIgnored private var watchdog: Task<Void, Never>?

    /// Build 25c (owner: light media): one player in the whole app. Starting this one tears down any other card's
    /// player (that card goes back to its thumbnail). b35b (owner: freezing): the app also owns ONE WKWebView
    /// (`YTShared`) that moves into whichever card plays — no web view (and no web content process) is created per
    /// card or per clip, and a clip switch is a `loadVideoById` on the page that is already loaded.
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
        YTShared.shared.js("window.__i24pause && window.__i24pause()")
    }
    func release() {
        stop()
        if YTShared.shared.owner === self { YTShared.shared.owner = nil }
        if started { started = false }
        if case .idle = phase {} else { phase = .idle }
    }

    func play(_ id: String) {
        ClipPlayback.shared.stopAll()   // b41: one video at a time (a game clip in the system player stops)
        if let other = Self.active, other !== self { other.release() }
        Self.active = self
        AudioSessionForVideo.activate()
        videoId = id
        phase = .loading
        if !started { started = true }   // the slot's representable attaches the shared web view and loads this id
        else if YTShared.shared.owner === self { YTShared.shared.load(id) }
        armWatchdog()
    }

    /// Build 25: show the "plays only on YouTube" state for a video known not to embed (no player started).
    /// Build 26: "known" = no playback was tried, so it is never reported to the relay as a new failure.
    func markNoEmbed(_ id: String) { videoId = id; watchdog?.cancel(); phase = .failed("known") }

    /// Thumbnail only (no player yet) — e.g. the first video of a list before any tap.
    func show(_ id: String) { if !started { videoId = id } }

    func stop() {
        if YTShared.shared.owner === self { YTShared.shared.js("window.__i24stop && window.__i24stop()") }
        watchdog?.cancel()
    }

    func message(_ m: String) {
        if m == "ready" {
            // Autoplay on the user's tap: start it from here too (covers the embed page's own player).
            YTShared.shared.js("window.__i24play && window.__i24play()")
            return
        }
        #if DEBUG
        if m.hasPrefix("error") || m == "state:1" { print("VIDEO \(videoId ?? "-") \(m == "state:1" ? "playing" : m)"); fflush(stdout) }
        #endif
        if m.hasPrefix("error") {
            watchdog?.cancel()
            let f = Phase.failed(String(m.dropFirst(6)))
            if phase != f { phase = f }
            return
        }
        guard m.hasPrefix("state:"), let n = Int(m.dropFirst(6)) else { return }
        switch n {
        case 1: if phase != .playing { phase = .playing }; watchdog?.cancel()
        case 2: if phase == .playing { phase = .paused }
        case 0: if phase != .ended { phase = .ended }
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

/// b35b (owner: freezing when opening / switching videos): `AVAudioSession.setCategory` / `setActive` are blocking
/// IPC calls into the media server (tens to hundreds of ms) — they now run on their own serial queue, never on the
/// main thread, in the order they were asked.
enum AudioSessionForVideo {
    private static let queue = DispatchQueue(label: "i24.video.audio", qos: .userInitiated)
    /// Video sound plays even with the ringer switch on silent (like YouTube / Safari).
    static func activate() {
        queue.async {
            let s = AVAudioSession.sharedInstance()
            try? s.setCategory(.playback, mode: .moviePlayback, options: [])
            try? s.setActive(true)
        }
    }
    static func release() {
        queue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
        }
    }
}

/// b35b: the app's one YouTube web view. Created on the first play, then moved between cards (a card's slot hosts it
/// while that card plays). Leaving a card stops the video and detaches the view; after ~45 s with no card showing
/// it, the page is unloaded (memory back) — the next play loads it again.
@MainActor
final class YTShared {
    static let shared = YTShared()
    private(set) var web: WKWebView?
    /// The card whose player the web view is (messages go to it).
    weak var owner: YTPlayerModel?
    /// The embed page is loaded and its player said "ready" (a new clip is a `loadVideoById`, no page load).
    private var ready = false
    private var idle: Task<Void, Never>?
    /// WebKit's delegate callbacks (a plain object, as in build 22), forwarded here on the main actor.
    private let delegate = YTDelegate()
    private var fsObservation: NSKeyValueObservation?

    private func make() -> WKWebView {
        if let web { return web }
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.isElementFullscreenEnabled = true   // b25: the player's own fullscreen button works
        cfg.websiteDataStore = .nonPersistent()
        cfg.userContentController.add(delegate, name: "i20")
        cfg.userContentController.addUserScript(WKUserScript(source: YTWebView.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.isOpaque = false; w.backgroundColor = .black; w.scrollView.isScrollEnabled = false
        w.scrollView.contentInsetAdjustmentBehavior = .never
        w.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        w.navigationDelegate = delegate; w.uiDelegate = delegate
        // b42 (owner IMG_9211): the web player's full screen turns to landscape too, and back to portrait after.
        fsObservation = w.observe(\.fullscreenState, options: [.new]) { wv, _ in
            let on = wv.fullscreenState == .inFullscreen || wv.fullscreenState == .enteringFullscreen
            Task { @MainActor in if OrientationGate.videoFullScreen != on { OrientationGate.update(fullScreen: on) } }
        }
        web = w
        return w
    }

    /// The card `model` shows the player in `container`: the one web view moves there and plays the model's clip.
    func attach(_ model: YTPlayerModel, to container: UIView) {
        idle?.cancel()
        let w = make()
        owner = model
        if w.superview !== container {
            w.removeFromSuperview()
            w.frame = container.bounds
            container.addSubview(w)
        }
        if let id = model.videoId { load(id) }
    }

    /// The slot in `container` left the screen: only when it still hosts the web view (another card may have taken it).
    func detach(from container: UIView) {
        guard let w = web, w.superview === container else { return }
        js("window.__i24stop && window.__i24stop()")
        w.removeFromSuperview()
        owner = nil
        idle?.cancel()
        idle = Task { @MainActor [weak self] in
            // Audio back to ambient only when no card took the player in the meantime.
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, !Task.isCancelled, self.web?.superview == nil else { return }
            AudioSessionForVideo.release()
            try? await Task.sleep(for: .seconds(45))
            guard !Task.isCancelled, let w = self.web, w.superview == nil else { return }
            w.stopLoading()
            w.loadHTMLString("", baseURL: nil)
            self.ready = false
        }
    }

    func load(_ id: String) {
        guard let w = web else { return }
        if ready { js("window.__i24load && window.__i24load('\(id)')") }
        else { YTWebView.load(w, id) }
    }

    func js(_ code: String) { web?.evaluateJavaScript(code) { _, _ in } }

    func message(_ s: String) {
        if s == "ready" { ready = true }
        owner?.message(s)
    }
    func pageChanged() { ready = false }
}

/// WebKit callbacks for the shared player (navigation limited to our embed page and YouTube's own frames).
final class YTDelegate: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    func userContentController(_ u: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let s = message.body as? String else { return }
        Task { @MainActor in YTShared.shared.message(s) }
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
        if main { Task { @MainActor in YTShared.shared.pageChanged() } }   // a new embed page reports ready again
        decisionHandler(ok ? .allow : .cancel)
    }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil   // b35: no new windows, no hand-off to YouTube / Safari
    }
    func webView(_ w: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        Task { @MainActor in YTShared.shared.message("error:net") }
    }
    func webView(_ w: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        Task { @MainActor in YTShared.shared.message("error:net") }
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        // The web content process was killed (memory): the page is gone; the next play loads it again.
        Task { @MainActor in YTShared.shared.pageChanged(); YTShared.shared.message("error:net") }
    }
}

/// The slot's host for the shared YouTube web view (a plain container; the web view moves in and out).
struct YTWebView: UIViewRepresentable {
    let model: YTPlayerModel

    static func url(_ id: String) -> URL? {
        var c = URLComponents(url: RelayClient.shared.base.appendingPathComponent("embed"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "v", value: id)]
        return c?.url
    }
    @MainActor static func load(_ w: WKWebView, _ id: String) { if let u = url(id) { w.load(URLRequest(url: u)) } }

    static let script = """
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

    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: .zero)
        v.backgroundColor = .black
        v.clipsToBounds = true
        YTShared.shared.attach(model, to: v)
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
    static func dismantleUIView(_ uiView: UIView, coordinator: Void) {
        MainActor.assumeIsolated { YTShared.shared.detach(from: uiView) }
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

/// b35b (owner: "repetition"): one list rule for every video surface (game, team, league / Home).
///  • only clips that play inside the app: the relay's `embeddable` flag (false = gone), minus any this phone saw
///    refuse, minus any YouTube's public oEmbed check says can't be embedded (see `EmbedCheck`);
///  • one copy per clip: the same id, the same title once folded (case, accents, punctuation, "| Full Game
///    Highlights", dates), or a near-identical title;
///  • one recap per game: a game's list keeps one "full game highlights" style recap (the league's and the club's
///    uploads of the same game are the same thing); a team's list keeps one per ~12 h (the league's and the club's uploads land within hours; back-to-back games are ~24 h apart);
///  • relevance: a game's list only clips naming one of its two teams (title or channel); a team's list only clips
///    naming the team. A title in a non-Latin script (Arabic) can't be checked and is kept.
@MainActor
enum VideoCuration {
    enum Scope {
        case game(home: String?, away: String?)
        case team(String)
        case league
    }

    /// Results by input (clip ids + titles, scope, cap, and the phone's refused-clip sets): view bodies ask for the
    /// same list on every redraw (a team page's tab bar during a scroll), so the matching runs once per change.
    private static var memo: [Int: [MediaVideo]] = [:]
    static func curate(_ raw: [MediaVideo], scope: Scope, media: MediaStore, cap: Int) -> [MediaVideo] {
        var h = Hasher()
        for v in raw { h.combine(v.id); h.combine(v.title); h.combine(v.embed) }
        switch scope {
        case .game(let a, let b): h.combine(0); h.combine(a); h.combine(b)
        case .team(let n): h.combine(1); h.combine(n)
        case .league: h.combine(2)
        }
        h.combine(cap); h.combine(media.noEmbed.count); h.combine(media.blocked.count)
        let mk = h.finalize()
        if let hit = memo[mk] { return hit }
        let out = curateCore(raw, scope: scope, media: media, cap: cap)
        if memo.count > 64 { memo.removeAll() }
        memo[mk] = out
        return out
    }
    private static func curateCore(_ raw: [MediaVideo], scope: Scope, media: MediaStore, cap: Int) -> [MediaVideo] {
        var out: [MediaVideo] = []
        var ids = Set<String>()
        var keys: [Set<String>] = []
        var recapAt: [Date?] = []
        let isGame: Bool = { if case .game = scope { return true }; return false }()
        let isTeam: Bool = { if case .team = scope { return true }; return false }()
        for v in raw {
            guard out.count < cap else { break }
            guard !v.title.isEmpty, v.embed, !media.noEmbed.contains(v.id), !media.blocked.contains(v.id),
                  ids.insert(v.id).inserted else { continue }
            switch scope {
            case .game(let h, let a):
                let names = [h, a].compactMap { $0 }.filter { !$0.isEmpty }
                if !names.isEmpty, !names.contains(where: { mentions($0, v) }) { continue }
            case .team(let n):
                if !mentions(n, v) { continue }
            case .league: break
            }
            let k = key(v.title)
            if !k.isEmpty, keys.contains(where: { similar($0, k) }) { continue }
            if isRecap(v.title) {
                if isGame, recapAt.count > 0 { continue }
                if isTeam, let d = v.published,
                   recapAt.contains(where: { r in r.map { abs($0.timeIntervalSince(d)) < 12 * 3600 } ?? false }) { continue }
                recapAt.append(v.published)
            }
            keys.append(k)
            out.append(v)
        }
        return out
    }

    // MARK: relevance
    private static let generic: Set<String> = ["united", "city", "real", "club", "sporting", "athletic", "atletico",
        "football", "olympique", "racing", "deportivo", "union", "town", "rovers", "county", "wanderers", "albion",
        "inter", "manchester", "madrid", "milan", "sport", "sports", "team", "the"]
    private static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
    }
    private static func hasLatin(_ s: String) -> Bool {
        s.unicodeScalars.contains { $0.isASCII && CharacterSet.letters.contains($0) }
    }
    /// The clip names the team: its full name, or its last word ("Pacers", "Biskra") when that word is distinctive,
    /// in the title or as the uploading channel (a club's own channel).
    static func mentions(_ team: String, _ v: MediaVideo) -> Bool {
        let n = fold(team).trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return true }
        let t = fold(v.title), c = fold(v.channel ?? "")
        if !hasLatin(v.title) { return true }
        if t.contains(n) || (!c.isEmpty && (c.contains(n) || n.contains(c) && c.count >= 5)) { return true }
        for nick in nicknames(n) {
            let re = "\\b" + NSRegularExpression.escapedPattern(for: nick) + "\\b"
            if t.range(of: re, options: .regularExpression) != nil || c.range(of: re, options: .regularExpression) != nil { return true }
        }
        return false
    }
    /// Short names titles use: the last word when distinctive ("Pacers", "Biskra"), else the name without its generic
    /// words ("Newcastle", "West Ham"), plus the handful of well-known forms no rule finds ("Man Utd", "PSG").
    private static func nicknames(_ n: String) -> [String] {
        var out = aliases[n] ?? []
        let words = n.split(whereSeparator: { $0 == " " }).map(String.init)
        if let last = words.last, last.count >= 4, !generic.contains(last) { out.append(last) }
        else {
            let core = words.filter { !generic.contains($0) && $0.count > 2 && $0 != "fc" && $0 != "afc" }.joined(separator: " ")
            if core.count >= 4 { out.append(core) }
        }
        return out
    }
    private static let aliases: [String: [String]] = [
        "manchester united": ["man utd", "man united"], "manchester city": ["man city"],
        "tottenham hotspur": ["spurs", "tottenham"], "paris saint-germain": ["psg", "paris sg"],
        "wolverhampton wanderers": ["wolves"], "brighton & hove albion": ["brighton"],
        "bayern munich": ["bayern"], "borussia dortmund": ["dortmund", "bvb"],
        "atletico madrid": ["atletico", "atleti"], "internazionale": ["inter"], "inter milan": ["inter"],
        "ac milan": ["milan"], "barcelona": ["barca"], "philadelphia 76ers": ["sixers"],
        "cleveland cavaliers": ["cavs"], "portland trail blazers": ["blazers"], "minnesota timberwolves": ["wolves"],
    ]

    // MARK: duplicates
    private static let stop: Set<String> = ["highlights", "highlight", "full", "game", "match", "official", "extended",
        "video", "hd", "4k", "the", "vs", "v", "at", "and", "of", "in", "a", "|", "resumen", "resume", "ملخص",
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec"]
    private static var keyMemo: [String: Set<String>] = [:]
    /// The title's meaningful words (folded, no punctuation / filler / dates / years).
    static func key(_ title: String) -> Set<String> {
        if let k = keyMemo[title] { return k }
        let f = fold(title)
        let words = f.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { w in
            guard !w.isEmpty, !stop.contains(w) else { return false }
            if let n = Int(w), n >= 1900, n <= 2100 { return false }   // years
            return true
        }
        let k = Set(words)
        if keyMemo.count > 600 { keyMemo.removeAll() }
        keyMemo[title] = k
        return k
    }
    private static func similar(_ a: Set<String>, _ b: Set<String>) -> Bool {
        if a == b { return true }
        let small = min(a.count, b.count)
        guard small >= 3 else { return false }
        // Nearly the same words (a title carried over with a different suffix / punctuation / channel tag).
        return Double(a.intersection(b).count) / Double(a.union(b).count) >= 0.8
    }
    private static let recapWords = ["highlights", "highlight", "resumen", "resume", "melhores momentos", "sintesi",
                                     "zusammenfassung", "ملخص", "extended"]
    /// A whole-game recap (as opposed to one player's or one moment's clip).
    static func isRecap(_ title: String) -> Bool {
        let t = fold(title)
        guard recapWords.contains(where: { t.contains($0) }) else { return false }
        if t.contains("full game") || t.contains("game highlights") || t.contains("match highlights") || t.contains("ملخص") { return true }
        // One player's clip ("Kevin Durant (15 points) Highlights vs. Lakers") is not the game's recap.
        if t.range(of: "\\(\\d+|\\b(points|pts|rebounds|assists|saves)\\b", options: .regularExpression) != nil { return false }
        if t.range(of: "\\b(vs?|at|contre|contra)\\b\\.?", options: .regularExpression) != nil { return true }
        return t.range(of: "\\d+\\s*[-–:]\\s*\\d+", options: .regularExpression) != nil
    }
}

/// b35b: clips the relay hasn't marked embeddable yet are asked once (per session) through YouTube's public oEmbed
/// endpoint — a 401 / 403 means the channel turned embedding off (it would only play on YouTube), a 404 that it is
/// gone — and leave every list before anyone taps them. Background, a few at a time, no main-thread work.
@MainActor
enum EmbedCheck {
    private static var asked = Set<String>()
    static func check(_ list: [MediaVideo]) {
        let todo = list.prefix(10).filter { !$0.embedChecked && asked.insert($0.id).inserted }.map(\.id)
        guard !todo.isEmpty else { return }
        Task.detached(priority: .utility) {
            await withTaskGroup(of: (String, Int).self) { g in
                for id in todo {
                    g.addTask {
                        var c = URLComponents(string: "https://www.youtube.com/oembed")
                        c?.queryItems = [URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=" + id), URLQueryItem(name: "format", value: "json")]
                        guard let u = c?.url else { return (id, 0) }
                        var r = URLRequest(url: u); r.timeoutInterval = 6
                        let code = ((try? await URLSession.shared.data(for: r))?.1 as? HTTPURLResponse)?.statusCode ?? 0
                        return (id, code)
                    }
                }
                for await r in g {
                    let id = r.0, code = r.1
                    if code == 401 || code == 403 || code == 404 { await MainActor.run { MediaStore.shared.markNoEmbed(id) } }
                }
            }
        }
    }
}

/// A card of videos: the slot on top (one player) with the playing clip's title, then the OTHER clips (b35b: the
/// clip in the slot is never repeated as a row) — tapping a row plays it in the same player and the clip that was
/// playing goes back to its place in the list.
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
    static func playable(_ list: [MediaVideo], _ media: MediaStore) -> [MediaVideo] {
        list.filter { $0.embed && !media.noEmbed.contains($0.id) }
    }
    /// Already curated by the surface (`VideoCuration`).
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
    /// VPN gets its bot wall = error 150 everywhere) stops instead of failing down the list.
    @State private var swaps = 0
    private func swap(from failed: MediaVideo, in videos: [MediaVideo]) {
        swaps += 1
        guard swaps <= 2, let next = videos.first(where: { $0.id != failed.id }) else {
            // Nothing else plays here: the player is torn down and the card shows its list (or leaves, when empty).
            model.release(); current = nil; return
        }
        current = next; swapped = true
        model.play(next.id)
    }

    var body: some View {
        let videos = Self.playable(input, media)
        if let cur = current.flatMap({ c in videos.first { $0.id == c.id } }) ?? videos.first {
            if thumbReady || Self.thumbCached(cur) { card(cur, videos) }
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

    @ViewBuilder private func card(_ cur: MediaVideo, _ videos: [MediaVideo]) -> some View {
        let rest = videos.filter { $0.id != cur.id }
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "play.rectangle.fill", tint: DS.coral, title: title)
            VideoSlot(video: cur, model: model, onPlay: { model.play(cur.id) }, onFail: { _ in swap(from: cur, in: videos) })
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
            ForEach(rest) { v in
                Button {
                    Haptics.select()
                    var t = Transaction(); t.disablesAnimations = true   // rows swap in place, no list animation
                    withTransaction(t) { current = v; swapped = false; swaps = 0 }
                    model.play(v.id)
                } label: { VideoRow(video: v) }
                .buttonStyle(PressableRowStyle())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onDisappear { model.release() }
        .onChange(of: videos.prefix(6).map(\.id), initial: true) { _, _ in
            VideoThumbs.warm(videos.prefix(6).map(\.thumb), slotFirst: current == nil)
            EmbedCheck.check(videos)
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

/// One list row (its own small view: a row only redraws when its own clip changes).
struct VideoRow: View {
    let video: MediaVideo
    var body: some View {
        HStack(spacing: 9) {
            CachedImage(urls: VideoThumbs.urls(video.thumb, points: 86.5), contentMode: .fill,
                        maxPixel: VideoThumbs.px(86.5)) { Rectangle().fill(Color.white.opacity(0.06)) }
                .frame(width: 86.5, height: 48.5).clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .overlay(Image(systemName: "play.fill").font(.system(size: 12.0, weight: .bold)).foregroundStyle(.white))
            Text(video.title).font(.rounded(14, .medium)).foregroundStyle(DS.pearl).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(height: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L.f("Play %@", video.title))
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
    /// b35b: read once (they were looked up through every connected scene on each row's every redraw).
    @MainActor private static var screenW: CGFloat?
    @MainActor private static var screenScale: CGFloat?
    @MainActor static var slotPoints: CGFloat {
        if screenW == nil { screenW = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.bounds.width }.first }
        return max(200, (screenW ?? 402) - 32)
    }
    @MainActor static var scale: CGFloat {
        if screenScale == nil { screenScale = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.scale }.first }
        return screenScale ?? 3
    }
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
