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

    /// One loop per open game page: every 30 s (foreground) while live and for 3 h after full time, else once.
    static func poll(_ g: Game) async {
        guard g.state == .live || g.state == .post else { return }
        while !Task.isCancelled {
            await shared.load(g, maxAge: g.isLive ? 8 : 25)
            // Kick-off + ~2.5 h of play + 3 h: after that a finished game's clip list no longer changes.
            if g.state == .post, Date().timeIntervalSince(g.date) > 5.5 * 3600 { return }
            // b41 (owner 13:56): ~10 s while live, 30 s after full time.
            try? await Task.sleep(for: .seconds(g.isLive ? 10 : 30))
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
                VideoPlayer(player: p)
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

/// The game page's clips card (every sport): hero slot + the other clips; nothing at all while there are none.
struct GameClipsCard: View {
    let game: Game
    var fallback: [VideoClip]? = nil
    @State private var store = ClipStore.shared
    @State private var selected: String?
    var body: some View {
        let list = store.forGame(game, fallback: fallback)
        if let hero = Self.hero(list, game: game) {
            let current = list.first { $0.id == selected } ?? hero
            VStack(alignment: .leading, spacing: 10.5) {
                V2CardHeader(symbol: "play.rectangle.fill", tint: DS.coral,
                             title: game.isLive ? L.s("Latest clip") : (hero.kind == .full ? L.s("Full highlights") : L.s("Highlights")))
                InlineClipSlot(clip: current).id(current.id)
                Text(current.title).font(.rounded(14.5, .semibold)).foregroundStyle(DS.pearl).lineLimit(2)
                let rest = list.filter { $0.id != current.id }
                if !rest.isEmpty {
                    Text(L.s("More clips")).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).padding(.top, 2)
                    ForEach(rest.prefix(12)) { c in
                        Button {
                            Haptics.select()
                            selected = c.id
                            ClipPlayback.shared.play(c)
                        } label: { ClipRow(clip: c) }
                        .buttonStyle(PressableRowStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    /// After full time the full highlight leads; during play the newest clip; else the first.
    static func hero(_ list: [GameClip], game: Game) -> GameClip? {
        guard !list.isEmpty else { return nil }
        if game.isLive { return list.max { ($0.published ?? .distantPast) < ($1.published ?? .distantPast) } ?? list.last }
        return list.first { $0.kind == .full } ?? list.first
    }
}

struct ClipRow: View {
    let clip: GameClip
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
                if clip.kind == .goal, let m = clip.minute {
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
        if let c = store.goalClip(game, minute: minute, scorer: scorer, fallback: fallback) {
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
