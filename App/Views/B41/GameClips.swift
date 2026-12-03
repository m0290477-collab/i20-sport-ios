import SwiftUI
import AVKit

// MARK: - Build 41 game clips (owner, top priority: "the source has 6 clips for this game, the app shows none")
//
// The game's own official clips — the full highlight and one clip per goal — from the relay's /x/clips (which reads
// the game summary's video list and matches each goal clip to its scorer and minute). Every sport and league whose
// summary carries clips. Played inline by the system player (AVKit) — no web page, no outside link.
//  • Game page: after full time the full highlight is the hero; during play the newest clip ("Latest clip");
//    the other clips below, any length (build ≤ 40 dropped clips longer than 150 s).
//  • A play button on each goal row (Summary events / key moments) when that goal's clip is out.
//  • Re-checked every 30 s in the foreground while the game is live and for 3 h after full time.
//  • Team / league pages get the clips through /x/videos (the relay puts them first in those lists).

struct GameClip: Identifiable, Hashable {
    enum Kind: String { case full, goal, clip }
    let id: String
    let title: String
    let duration: Int
    let thumb: URL?
    let hls: URL?
    let mp4: URL?
    let published: Date?
    let kind: Kind
    let minute: Int?
    let scorer: String?
    let teamId: String?
    /// The adaptive stream when there is one (lighter on mobile data), else the file.
    var stream: URL? { hls ?? mp4 }
}

@MainActor
@Observable
final class ClipStore {
    static let shared = ClipStore()
    private(set) var clips: [String: [GameClip]] = [:]
    @ObservationIgnored private var fetched: [String: Date] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []
    /// Memory cap: the clips of the 40 most recently opened games.
    @ObservationIgnored private var order: [String] = []

    nonisolated static func key(_ g: Game) -> String { g.leagueKey + "|" + g.eventId }
    nonisolated static var cc: String? { Locale.current.region?.identifier }

    func load(_ g: Game, maxAge: TimeInterval) async {
        let k = Self.key(g)
        guard g.state == .live || g.state == .post, !inFlight.contains(k),
              Date().timeIntervalSince(fetched[k] ?? .distantPast) > maxAge else { return }
        inFlight.insert(k); defer { inFlight.remove(k) }
        var q = ["league": g.leagueKey, "event": g.eventId]
        if let c = Self.cc { q["cc"] = c }
        guard let j = await RelayClient.shared.get("x/clips", q) else { fetched[k] = Date().addingTimeInterval(-maxAge + 8); return }
        fetched[k] = Date()
        let list = Self.parse(j["clips"])
        if clips[k] != list { clips[k] = list }
        order.removeAll { $0 == k }; order.append(k)
        while order.count > 40 { let old = order.removeFirst(); clips[old] = nil; fetched[old] = nil }
    }

    nonisolated static func parse(_ a: J) -> [GameClip] {
        var seen = Set<String>()
        return a.array.compactMap { x -> GameClip? in
            guard let id = x["id"].string, let t = x["title"].string, !t.isEmpty, seen.insert(id).inserted else { return nil }
            let hls = x["hls"].url.flatMap { $0.scheme == "https" ? $0 : nil }, mp4 = x["mp4"].url.flatMap { $0.scheme == "https" ? $0 : nil }
            guard hls != nil || mp4 != nil else { return nil }
            let g = x["goal"]
            return GameClip(id: id, title: t, duration: x["dur"].int ?? 0, thumb: x["thumb"].url, hls: hls, mp4: mp4,
                            published: x["published"].string.flatMap { ISO8601DateFormatter.b41.date(from: $0) },
                            kind: GameClip.Kind(rawValue: x["kind"].string ?? "") ?? .clip,
                            minute: g["minute"].string.flatMap { Int($0.prefix { $0.isNumber }) },
                            scorer: g["scorer"].string, teamId: g["team"].string)
        }
    }

    /// The game's clips: the relay's list, else the clips the game JSON itself listed (offline / relay down).
    func forGame(_ g: Game, fallback: [VideoClip]?) -> [GameClip] {
        if let l = clips[Self.key(g)], !l.isEmpty { return l }
        var ids = Set<String>()
        return (fallback ?? []).compactMap { v -> GameClip? in
            guard (v.hls ?? v.mp4)?.scheme == "https", !v.title.isEmpty, ids.insert(v.id).inserted else { return nil }
            let full = v.title.range(of: "highlights", options: .caseInsensitive) != nil
            return GameClip(id: "ev" + v.id, title: v.title, duration: v.duration, thumb: v.thumbnail, hls: v.hls, mp4: v.mp4, published: nil,
                            kind: full ? .full : .clip, minute: nil, scorer: nil, teamId: nil)
        }
    }

    /// The clip of one goal: same minute (and scorer when both sides name one), else the scorer's surname in the title.
    func goalClip(_ g: Game, minute: Int?, scorer: String?, fallback: [VideoClip]? = nil) -> GameClip? {
        let list = forGame(g, fallback: fallback)
        guard !list.isEmpty else { return nil }
        let sur = scorer.map { Self.fold($0).split(separator: " ").last.map(String.init) ?? "" } ?? ""
        let goals = list.filter { $0.kind == .goal }
        if let m = minute {
            let same = goals.filter { $0.minute == m }
            if same.count == 1 { return same[0] }
            if let hit = same.first(where: { sur.count >= 3 && Self.fold($0.scorer ?? $0.title).contains(sur) }) { return hit }
        }
        guard sur.count >= 3 else { return nil }
        let named = list.filter { $0.kind != .full && Self.fold(($0.scorer ?? "") + " " + $0.title).contains(sur) }
        return named.count == 1 ? named[0] : named.first { $0.minute == nil && minute == nil }
    }

    nonisolated static func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    /// One loop per open game page: every 10 s while live, 30 s for 3 h after full time, then (b42, owner IMG_9195:
    /// late goal clips) every 5 min up to 24 h after kick-off; after that once.
    static func poll(_ g: Game) async {
        guard g.state == .live || g.state == .post else { return }
        while !Task.isCancelled {
            let age = Date().timeIntervalSince(g.date)
            let late = g.state == .post && age > 5.5 * 3600
            await shared.load(g, maxAge: g.isLive ? 8 : (late ? 280 : 25))
            if g.state == .post, age > 24 * 3600 { return }
            try? await Task.sleep(for: .seconds(g.isLive ? 10 : (late ? 300 : 30)))
            await DataStore.shared.waitForForeground()
        }
    }
}

extension ISO8601DateFormatter {
    nonisolated(unsafe) static let b41: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
}

extension View {
    /// Polls the game's clips from a view that is always there (the tab's stack); restarts when the state changes.
    func clipsPoll(_ game: Game) -> some View {
        task(id: ClipStore.key(game) + "|" + game.state.rawValue) { await ClipStore.poll(game) }
    }
}

// MARK: playback (one clip at a time, app-wide)

@MainActor
@Observable
final class ClipPlayback {
    static let shared = ClipPlayback()
    private(set) var player: AVPlayer?
    private(set) var currentId: String?

    func play(_ c: GameClip) {
        guard let u = c.stream else { return }
        YTPlayerModel.releaseActive()
        AudioSessionForVideo.activate()
        if currentId == c.id, let p = player { p.play(); return }
        player?.pause()
        let p = AVPlayer(url: u)
        p.automaticallyWaitsToMinimizeStalling = true
        player = p; currentId = c.id
        p.play()
    }
    func stop(_ id: String) {
        guard currentId == id else { return }
        stopAll()
    }
    func stopAll() {
        guard player != nil || currentId != nil else { return }
        player?.pause(); player = nil; currentId = nil
        AudioSessionForVideo.release()
    }
}

/// A 16:9 slot: the clip's picture with a play button, and the system player in place once tapped.
struct InlineClipSlot: View {
    let clip: GameClip
    var autoplay = false
    @State private var playback = ClipPlayback.shared
    var body: some View {
        ZStack {
            if playback.currentId == clip.id, let p = playback.player {
                InlineSystemPlayer(player: p)   // b42: system controls incl. full screen (owner IMG_9211)
            } else {
                Button {
                    Haptics.select()
                    playback.play(clip)
                } label: {
                    ZStack {
                        CachedImage(urls: [clip.thumb].compactMap { $0 }, contentMode: .fill, maxPixel: VideoThumbs.px(VideoThumbs.slotPoints)) { Rectangle().fill(Color.white.opacity(0.06)) }
                        Circle().fill(Color.black.opacity(0.55)).frame(width: 52, height: 52)
                            .overlay(Image(systemName: "play.fill").font(.system(size: 21, weight: .bold)).foregroundStyle(.white).offset(x: 1.5))
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if clip.duration > 0 {
                            Text(ESPNClipsCard.dur(clip.duration)).font(.num(11.5, .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5.5).padding(.vertical, 2).background(Capsule().fill(Color.black.opacity(0.65))).padding(7.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.s("Play") + ", " + clip.title)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
        .onAppear { if autoplay { playback.play(clip) } }
        .onDisappear { playback.stop(clip.id) }
    }
}

/// b43 item 7 (owner 18:40): the scores feed's own video files are not an official embed (App Store 5.2.2/5.2.3), so
/// they are switched off; videos come only from official channels in the embedded player. Flip to bring them back.
enum ClipsPolicy {
    static let feedVideos = false
}

/// The game page's clips card (every sport): hero slot + the other clips; nothing at all while there are none.
struct GameClipsCard: View {
    let game: Game
    var fallback: [VideoClip]? = nil
    /// b42 (owner IMG_9195: J. David's 88' goal had no video): every goal of the game, in order, so "More clips" lists
    /// each one — with its clip when the source has posted it, greyed "Video soon" until then (fills in by itself).
    var goals: [GoalEvent] = []
    @State private var store = ClipStore.shared
    @State private var selected: String?
    /// b43 (owner IMG_9216/9217): the official recap uploads that play in the app join this card (the separate
    /// "Highlights" card is gone on every sport). One in the slot at a time; the id here when it is.
    @State private var media = MediaStore.shared
    @State private var yt = YTPlayerModel()
    @State private var ytCurrent: String?

    var body: some View {
        // b43 item 7 (owner 18:40, App Store 5.2.2/5.2.3): only official league / club / competition uploads, played in
        // the official embedded player. The scores feed's own video files are off (ClipsPolicy); code kept.
        let list = ClipsPolicy.feedVideos ? store.forGame(game, fallback: fallback) : []
        // Recap uploads that play here (curated: one copy per clip, naming one of the two teams; refused embeds out).
        let ytAll = VideoListCard.playable(GameHighlightsCard.list(game, media), media)
        if !list.isEmpty || !ytAll.isEmpty || (game.state == .post && Self.stillExpected(game)) {
            // b43 (owner IMG_9215 / IMG_9216): after full time only a real match highlight leads — the game's own full
            // highlight (system player, its length known) first, else the official recap upload. A pundit / interview
            // clip never does. With none yet, the slot shows the greyed "Video soon" state (for a day after the game).
            let espnFull = list.first { $0.kind == .full }
            let liveHero: GameClip? = game.isLive ? Self.hero(list, game: game) : nil
            let ytHero: MediaVideo? = (espnFull == nil && liveHero == nil) ? ytAll.first : nil
            let picked: GameClip? = list.first { $0.id == selected }
            let ytSlot: MediaVideo? = ytCurrent.flatMap { id in ytAll.first { $0.id == id } } ?? (picked == nil ? ytHero : nil)
            let current: GameClip? = ytSlot != nil ? nil : (picked ?? espnFull ?? liveHero)
            let pendingHero: Bool = current == nil && ytSlot == nil && !game.isLive && Self.stillExpected(game)
            let isFullSlot: Bool = (current?.kind == .full) || (ytSlot != nil && ytSlot?.id == ytHero?.id) || pendingHero
            VStack(alignment: .leading, spacing: 10.5) {
                V2CardHeader(symbol: "play.rectangle.fill", tint: DS.coral,
                             title: game.isLive ? L.s("Latest clip") : (isFullSlot ? L.s("Full highlights") : L.s("Highlights")))
                if let v = ytSlot {
                    VideoSlot(video: v, model: yt, onPlay: { ClipPlayback.shared.stopAll(); yt.play(v.id) },
                              onFail: { _ in media.markNoEmbed(v.id); ytCurrent = nil })
                        .id("yt" + v.id)
                    Text(v.title).font(.rounded(14.5, .semibold)).foregroundStyle(DS.pearl).lineLimit(2)
                } else if let current {
                    InlineClipSlot(clip: current).id(current.id)
                    Text(current.title).font(.rounded(14.5, .semibold)).foregroundStyle(DS.pearl).lineLimit(2)
                } else if pendingHero {
                    PendingHighlightSlot(game: game)
                }
                let matched: [(GoalEvent, GameClip?)] = goals.map { g in
                    (g, ClipsPolicy.feedVideos ? store.goalClip(game, minute: Int(g.clock.prefix { $0.isNumber }), scorer: g.scorer, fallback: fallback) : nil)
                }.filter { $0.1 != nil || game.isLive || Self.stillExpected(game) }
                let used = Set(matched.compactMap { $0.1?.id })
                let rest = list.filter { $0.id != current?.id && !used.contains($0.id) }
                let ytRest = ytAll.filter { $0.id != ytSlot?.id }
                if !rest.isEmpty || !matched.isEmpty || !ytRest.isEmpty {
                    Text(L.s("More clips")).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).padding(.top, 2)
                    // Every goal in match order first.
                    ForEach(Array(matched.enumerated()), id: \.offset) { _, pair in
                        if let c = pair.1 {
                            if c.id != current?.id { clipButton(c) }
                        } else {
                            PendingGoalClipRow(goal: pair.0, team: game.competitors.first { $0.id == pair.0.teamId })
                        }
                    }
                    // b42 (owner IMG_9211: an interview tagged "Goal video · 71'"): only clips matched to a real goal of
                    // the game carry the goal tag; the rest are plain clips.
                    ForEach(rest.prefix(12)) { c in clipButton(c, goalTag: goals.isEmpty) }
                    // b43: the other recap uploads, plain rows; a tap plays it in the slot above.
                    ForEach(ytRest.prefix(4)) { v in
                        Button {
                            Haptics.select()
                            ClipPlayback.shared.stopAll()
                            selected = nil; ytCurrent = v.id
                            yt.play(v.id)
                        } label: { VideoRow(video: v) }
                        .buttonStyle(PressableRowStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
            .onDisappear { yt.release() }
            .onChange(of: ytAll.prefix(4).map(\.id), initial: true) { _, _ in EmbedCheck.check(Array(ytAll.prefix(4))) }
        }
    }

    private func clipButton(_ c: GameClip, goalTag: Bool = true) -> some View {
        Button {
            Haptics.select()
            selected = c.id
            ytCurrent = nil; yt.release()   // b43: one player at a time
            ClipPlayback.shared.play(c)
        } label: { ClipRow(clip: c, goalTag: goalTag) }
        .buttonStyle(PressableRowStyle())
    }

    /// b43: clips still worth waiting for — a game that ended less than a day ago (kick-off + 26 h).
    static func stillExpected(_ game: Game) -> Bool {
        game.state != .pre && Date().timeIntervalSince(game.date) < 26 * 3600
    }

    /// After full time the full highlight leads; during play the newest clip; else the first.
    static func hero(_ list: [GameClip], game: Game) -> GameClip? {
        guard !list.isEmpty else { return nil }
        if game.isLive { return list.max { ($0.published ?? .distantPast) < ($1.published ?? .distantPast) } ?? list.last }
        return list.first { $0.kind == .full } ?? list.first
    }
}

/// b42: a goal whose clip the source hasn't posted yet — greyed, "Video soon"; it turns into a playable row on its own.
/// b43 (owner IMG_9215: the empty grey boxes looked broken): the thumbnail is the scorer's photo (else the team crest)
/// on the team colour, dimmed, with a small clock badge — the same size as a real clip thumbnail.
struct PendingGoalClipRow: View {
    let goal: GoalEvent
    let team: Competitor?
    var body: some View {
        HStack(spacing: 9) {
            PendingThumb(name: goal.scorer, photo: goal.photoURL, team: team, width: 86.5, height: 48.5, radius: 7.5, badge: 15)
            VStack(alignment: .leading, spacing: 2) {
                Text(L.s("Goal video") + " · " + goal.clock).font(.rounded(12, .bold)).foregroundStyle(DS.slate)
                HStack(spacing: 5) {
                    if let team { TeamLogo(url: team.logoURL, size: 14, fallbackText: team.abbreviation) }
                    Text(goal.scorer).font(.rounded(14, .medium)).foregroundStyle(DS.mist).lineLimit(1)
                }
                Text(L.s("Video soon")).font(.rounded(11.5, .semibold)).foregroundStyle(DS.slate)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .combine)
    }
}

/// b43: the thumbnail of a clip that is not posted yet — team colour, the player's face (or the crest), dimmed, clock badge.
struct PendingThumb: View {
    let name: String?
    let photo: URL?
    let team: Competitor?
    let width: CGFloat
    let height: CGFloat
    var radius: CGFloat = 7.5
    var badge: CGFloat = 15
    var body: some View {
        let tint = Color(hex: team?.colorHex ?? "2A3036")
        ZStack {
            LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let name, !name.isEmpty {
                PlayerFaceAsync(name: name, number: "", color: tint, size: height * 0.82, espn: photo)
            } else if let team {
                TeamLogo(url: team.logoURL, size: height * 0.6, fallbackText: team.abbreviation)
            }
        }
        .frame(width: width, height: height)
        .saturation(0.35)
        .opacity(0.7)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            I20Icon("clock.fill", size: badge * 0.62, weight: .bold).foregroundStyle(DS.pearl)
                .frame(width: badge + 4, height: badge + 4)
                .background(Circle().fill(Color.black.opacity(0.7)))
                .padding(4)
        }
        .accessibilityHidden(true)
    }
}

/// b43: the Full highlights slot before the match highlight is posted — both crests on the game's colours, dimmed,
/// clock badge and "Video soon"; it turns into the player by itself when the clip lands.
struct PendingHighlightSlot: View {
    let game: Game
    var body: some View {
        let l = game.leftSide, r = game.rightSide
        ZStack {
            LinearGradient(colors: [Color(hex: l?.colorHex ?? "2A3036").opacity(0.5), Color(hex: r?.colorHex ?? "2A3036").opacity(0.5)],
                           startPoint: .leading, endPoint: .trailing)
            HStack(spacing: 26) {
                TeamLogo(url: l?.logoURL, size: 54, fallbackText: l?.abbreviation ?? "")
                TeamLogo(url: r?.logoURL, size: 54, fallbackText: r?.abbreviation ?? "")
            }
            .environment(\.layoutDirection, .leftToRight)
            .saturation(0.4).opacity(0.75)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 6) {
                I20Icon("clock.fill", size: 12, weight: .bold)
                Text(L.s("Video soon")).font(.rounded(13, .bold))
            }
            .foregroundStyle(DS.pearl)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().fill(Color.black.opacity(0.65)))
            .padding(9)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ClipRow: View {
    let clip: GameClip
    var goalTag: Bool = true
    var body: some View {
        HStack(spacing: 9) {
            CachedImage(urls: [clip.thumb].compactMap { $0 }, contentMode: .fill, maxPixel: VideoThumbs.px(86.5)) { Rectangle().fill(Color.white.opacity(0.06)) }
                .frame(width: 86.5, height: 48.5).clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .overlay(Image(systemName: "play.fill").font(.system(size: 12.0, weight: .bold)).foregroundStyle(.white))
                .overlay(alignment: .bottomTrailing) {
                    if clip.duration > 0 {
                        Text(ESPNClipsCard.dur(clip.duration)).font(.num(10.5, .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 4).padding(.vertical, 1.5).background(Capsule().fill(Color.black.opacity(0.65))).padding(3.5)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                if goalTag, clip.kind == .goal, let m = clip.minute {
                    Text(L.s("Goal video") + " · \(m)'").font(.rounded(12, .bold)).foregroundStyle(DS.mint)
                }
                Text(clip.title).font(.rounded(14, .medium)).foregroundStyle(DS.pearl).lineLimit(2).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// The small play button on a goal row: opens the goal's clip in a drawer with the system player (inline).
struct GoalClipButton: View {
    let game: Game
    let minute: Int?
    let scorer: String?
    var fallback: [VideoClip]? = nil
    @State private var store = ClipStore.shared
    var body: some View {
        if ClipsPolicy.feedVideos, let c = store.goalClip(game, minute: minute, scorer: scorer, fallback: fallback) {
            Button {
                Haptics.select()
                DrawerCenter.shared.present(height: 0.46, onClose: { ClipPlayback.shared.stop(c.id) }) { ClipDrawer(clip: c) }
            } label: {
                Image(systemName: "play.circle.fill").font(.system(size: TypeScale.snap(21), weight: .semibold))
                    .symbolRenderingMode(.palette).foregroundStyle(.white, DS.coral)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.s("Play goal video"))
        }
    }
}

struct ClipDrawer: View {
    let clip: GameClip
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            V2CardHeader(symbol: "soccerball", tint: DS.mint, title: clip.kind == .goal ? L.s("Goal video") : L.s("Highlights"))
            InlineClipSlot(clip: clip, autoplay: true)
            Text(clip.title).font(.rounded(15, .semibold)).foregroundStyle(DS.pearl).lineLimit(3)
            Spacer(minLength: 0)
        }
        .padding(14.5)
    }
}

/// A pushed clip (goal video / highlights alert): the system player inline in a drawer, without the web player.
@MainActor enum PushClip {
    static func present(id: String, title: String, stream: URL) {
        let c = GameClip(id: id, title: title, duration: 0, thumb: nil, hls: stream.pathExtension == "m3u8" ? stream : nil,
                         mp4: stream.pathExtension == "m3u8" ? nil : stream, published: nil, kind: .clip, minute: nil, scorer: nil, teamId: nil)
        DrawerCenter.shared.present(height: 0.46, onClose: { ClipPlayback.shared.stop(id) }) { ClipDrawer(clip: c) }
    }
}
