import AVFoundation
import SwiftUI
import UIKit
import UserNotifications

// MARK: - Moment card: instant animated "clip" built from live event data (our own content)

struct Moment: Identifiable, Hashable {
    let id: String
    let title: String          // "GOAL" / "TOUCHDOWN" / "KO"
    let player: String
    let detail: String         // "68' · assist M. Ødegaard"
    let awayScore: String
    let homeScore: String
    let scoringHome: Bool
}

enum MomentFactory {
    /// Newest scoring moment from the play feed (all sports).
    static func latest(game g: Game, detail d: GameDetail?) -> Moment? {
        guard let d, let p = d.plays.first(where: \.isScoring) else { return nil }
        let title: String = switch g.sport {
        case .soccer: L.s("GOAL")
        case .football: p.text.lowercased().contains("field goal") ? L.s("FIELD GOAL") : L.s("TOUCHDOWN")
        case .hockey: L.s("GOAL")
        case .basketball: L.s("BUCKET")
        case .baseball: L.s("RUN")
        default: L.s("MOMENT")
        }
        let words = p.text.split(separator: " ")
        let player = g.sport == .soccer ? (d.scorers.values.flatMap { $0 }.last?.split(separator: " ").dropLast().joined(separator: " ") ?? "") : words.prefix(2).joined(separator: " ")
        return Moment(id: p.id, title: title, player: player, detail: "\(p.clock)", awayScore: p.awayScore.map(String.init) ?? g.away?.score ?? "",
                      homeScore: p.homeScore.map(String.init) ?? g.home?.score ?? "", scoringHome: p.teamId == g.home?.id)
    }
}

struct MomentCardView: View {
    let game: Game
    let moment: Moment
    var t: Double = 1        // animation progress 0…1 (driven live or by the video renderer)

    var body: some View {
        let ac = Color(hex: TeamColor.usable(game.away?.colorHex, game.away?.altColorHex))
        let hc = Color(hex: TeamColor.usable(game.home?.colorHex, game.home?.altColorHex))
        let scorer = moment.scoringHome ? hc : ac
        ZStack {
            LinearGradient(colors: [scorer, scorer.opacity(0.4), .black], startPoint: .top, endPoint: .bottom)
            // expanding rings
            ForEach(0..<3) { i in
                Circle().stroke(Color.white.opacity(0.25 * (1 - t)), lineWidth: 3)
                    .scaleEffect(0.3 + t * (1.2 + Double(i) * 0.4))
            }
            VStack(spacing: 14) {
                Text(moment.title).font(.system(size: 56, weight: .black)).fontWidth(.expanded)
                    .scaleEffect(0.6 + 0.4 * min(1, t * 2)).opacity(min(1, t * 3))
                TeamLogo(url: (moment.scoringHome ? game.home : game.away)?.logoURL, size: 90)
                    .opacity(min(1, max(0, t * 3 - 0.5)))
                Text(moment.player).font(.rounded(22, .bold)).opacity(min(1, max(0, t * 3 - 1)))
                Text(moment.detail).font(.rounded(18, .heavy)).foregroundStyle(.white.opacity(0.8)).opacity(min(1, max(0, t * 3 - 1.2)))
                HStack(spacing: 18) {
                    TeamLogo(url: game.away?.logoURL, size: 36)
                    Text("\(moment.awayScore) – \(moment.homeScore)").font(.system(size: 48, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                    TeamLogo(url: game.home?.logoURL, size: 36)
                }
                .opacity(min(1, max(0, t * 3 - 1.5)))
                HStack(spacing: 4) {
                    Image("BrandMark").resizable().frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 4))
                    Text("i20 Sport").font(.rounded(12, .bold))
                }
                .padding(.top, 10)
            }
            .foregroundStyle(.white)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Plays the moment card like a short clip, with share-as-video.
struct MomentPlayer: View {
    let game: Game
    let moment: Moment
    @State private var t: Double = 0
    @State private var exporting = false
    @State private var videoURL: URL?

    var body: some View {
        VStack(spacing: 12) {
            MomentCardView(game: game, moment: moment, t: t)
                .frame(height: 420)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .onTapGesture { replay() }
            HStack {
                Button { replay() } label: { Label(L.s("Replay"), systemImage: "arrow.counterclockwise") }
                Spacer()
                if let u = videoURL {
                    ShareLink(item: u) { Label(L.s("Share video"), systemImage: "square.and.arrow.up") }
                } else {
                    Button {
                        exporting = true
                        Task { videoURL = await MomentVideo.render(game: game, moment: moment); exporting = false }
                    } label: { Label(exporting ? "…" : L.s("Make video"), systemImage: "film") }
                    .disabled(exporting)
                }
            }
            .font(.rounded(15, .semibold))
        }
        .card()
        .onAppear { replay() }
    }

    private func replay() { t = 0; withAnimation(.easeOut(duration: 2.4)) { t = 1 } }
}

/// Renders the moment card animation to an MP4 (720×1280, 30 fps, 3 s) with AVAssetWriter.
enum MomentVideo {
    @MainActor static func render(game: Game, moment: Moment, seconds: Double = 3, fps: Int = 30) async -> URL? {
        let size = CGSize(width: 720, height: 1280)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("i20-moment-\(moment.id).mp4")
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        let frames = Int(seconds * Double(fps))
        for f in 0..<frames {
            let t = min(1, Double(f) / Double(frames) * 1.25)
            let r = ImageRenderer(content: MomentCardView(game: game, moment: moment, t: t).frame(width: size.width, height: size.height))
            r.scale = 1
            guard let cg = r.cgImage, let pool = adaptor.pixelBufferPool else { continue }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let buf = pb else { continue }
            CVPixelBufferLockBaseAddress(buf, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                   bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
                ctx.draw(cg, in: CGRect(origin: .zero, size: size))
            }
            CVPixelBufferUnlockBaseAddress(buf, [])
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(fps)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed ? url : nil
    }
}

/// Full-time stats recap: the key stats animate in one by one.
struct StatsRecap: View {
    let game: Game
    let stats: [TeamStat]
    let awayColor: Color
    let homeColor: Color
    @State private var shown = 0
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L.s("Stats recap"), systemImage: "sparkles").font(.rounded(18, .heavy))
            ForEach(Array(stats.prefix(6).enumerated()), id: \.offset) { i, s in
                StatBar(stat: s, awayColor: awayColor, homeColor: homeColor, flip: game.homeFirst)
                    .opacity(i < shown ? 1 : 0).offset(x: i < shown ? 0 : 30)
            }
        }
        .card()
        .task {
            for i in stride(from: 1, through: min(6, stats.count), by: 1) { try? await Task.sleep(for: .milliseconds(350)); withAnimation(.spring) { shown = i } }
        }
        .onTapGesture { shown = 0; Task { for i in stride(from: 1, through: min(6, stats.count), by: 1) { try? await Task.sleep(for: .milliseconds(300)); withAnimation(.spring) { shown = i } } } }
    }
}

// MARK: - Stream Delay Sync (nothing on screen gets ahead of your TV)

@MainActor
@Observable
final class StreamDelay {
    static let shared = StreamDelay()
    /// Seconds behind real time, per game id.
    var delays: [String: Double] = [:]
    @ObservationIgnored private var history: [String: [(Date, Game, GameDetail?)]] = [:]

    func delay(_ id: String) -> Double { delays[id] ?? 0 }

    /// Remember every fresh snapshot so we can show the one from `delay` seconds ago.
    func record(_ g: Game, _ d: GameDetail?) {
        // Build 14 (audit: up to 400 full details kept per game for everyone): only while a delay is set, and only
        // as far back as the delay needs.
        let s = delay(g.id)
        guard s > 0 else { if history[g.id] != nil { history[g.id] = nil }; return }
        var h = history[g.id] ?? []
        let keepFrom = Date().addingTimeInterval(-(s + 20))
        if let k = h.firstIndex(where: { $0.0 >= keepFrom }), k > 1 { h.removeFirst(k - 1) }
        h.append((Date(), g, d))
        if h.count > 400 { h.removeFirst(h.count - 400) }
        history[g.id] = h
    }

    func delayed(_ g: Game, _ d: GameDetail?) -> (Game, GameDetail?) {
        let s = delay(g.id); guard s > 0, let h = history[g.id] else { return (g, d) }
        let cutoff = Date().addingTimeInterval(-s)
        if let snap = h.last(where: { $0.0 <= cutoff }) { return (snap.1, snap.2) }
        return (h.first?.1 ?? g, h.first?.2 ?? d)
    }

    /// "Goal just happened on my TV": delay = time since the newest score change we saw.
    func calibrate(_ g: Game) {
        guard let h = history[g.id], let last = h.last else { return }
        let score = last.1.competitors.map { $0.score ?? "" }
        if let change = h.lastIndex(where: { $0.1.competitors.map { $0.score ?? "" } != score }), change + 1 < h.count {
            delays[g.id] = max(0, min(180, Date().timeIntervalSince(h[change + 1].0)))
        }
    }
}

struct StreamDelayControl: View {
    let game: Game
    @Bindable var delay = StreamDelay.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L.s("Stream delay"), systemImage: "tv.and.mediabox").font(.rounded(18, .heavy))
            HStack {
                Slider(value: Binding(get: { delay.delay(game.id) }, set: { delay.delays[game.id] = $0 }), in: 0...120, step: 1)
                Text("\(Int(delay.delay(game.id))) s").monospacedDigit().frame(width: 50)
            }
            Button { delay.calibrate(game); Haptics.select() } label: { Label(L.s("Goal just happened on my TV"), systemImage: "hand.tap") }
                .font(.rounded(15, .semibold))
        }
        .card()
    }
}

// MARK: - Time Machine (replay a finished game as if live)

struct TimeMachineView: View {
    let game: Game
    let detail: GameDetail
    @Environment(\.dismiss) private var dismiss
    @State private var minute: Double = 0
    @State private var speed: Double = 10
    @State private var running = false

    private var maxMinute: Double {
        let ms = detail.plays.compactMap { Self.minute(of: $0, sport: game.sport) }
        return max(ms.max() ?? 90, 1)
    }
    static func minute(of p: Play, sport: Sport) -> Double? {
        if sport == .soccer {
            let digits = p.clock.split(separator: "'").first.map { $0.split(separator: "+").map { Double($0) ?? 0 }.reduce(0, +) }
            return digits
        }
        // US sports: period length × completed periods + elapsed in current period (clock counts down).
        let len: Double = sport == .basketball ? 12 : sport == .football ? 15 : sport == .hockey ? 20 : 10
        let parts = p.clock.split(separator: ":").compactMap { Double($0) }
        let left = parts.count == 2 ? parts[0] + parts[1] / 60 : 0
        return Double((p.period ?? 1) - 1) * len + (len - left)
    }

    var body: some View {
        let ordered = detail.plays.reversed().filter { (Self.minute(of: $0, sport: game.sport) ?? 0) <= minute }
        let lastScore = ordered.last(where: { $0.awayScore != nil })
        let goals = game.sport == .soccer ? detail.plays.filter { $0.isScoring && (Self.minute(of: $0, sport: .soccer) ?? 999) <= minute } : []
        let homeGoals = goals.filter { $0.teamId == game.home?.id }.count, awayGoals = goals.count - homeGoals
        NavigationStack {
            VStack(spacing: 14) {
                HStack(spacing: 20) {
                    TeamLogo(url: game.away?.logoURL, size: 50)
                    Text(game.sport == .soccer ? "\(awayGoals) – \(homeGoals)" : "\(lastScore?.awayScore ?? 0) – \(lastScore?.homeScore ?? 0)")
                        .font(.system(size: 52, weight: .heavy)).fontWidth(.condensed).monospacedDigit().contentTransition(.numericText())
                    TeamLogo(url: game.home?.logoURL, size: 50)
                }
                Text("\(Int(minute))'").font(.num(20, .bold)).monospacedDigit()
                Slider(value: $minute, in: 0...maxMinute).tint(Theme.brand)
                Picker("", selection: $speed) { Text("1×").tag(1.0); Text("10×").tag(10.0); Text("60×").tag(60.0) }.pickerStyle(.segmented)
                Button { running.toggle() } label: { Label(running ? L.s("Pause") : L.s("Play"), systemImage: running ? "pause.fill" : "play.fill") }
                    .font(.rounded(18, .heavy)).foregroundStyle(.black).padding(.horizontal, 26).padding(.vertical, 10).background(Capsule().fill(.white))
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(ordered.reversed().prefix(40)) { p in
                            HStack(alignment: .top) {
                                Text(p.clock).font(.caption.monospacedDigit()).foregroundStyle(Theme.tertiary).frame(width: 46, alignment: .leading)
                                Text(p.text).font(.subheadline.weight(p.isScoring ? .bold : .regular))
                            }
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(.snappy, value: ordered.count)
                }
            }
            .padding(16)
            .environment(\.layoutDirection, .leftToRight)
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: L.s("Time Machine"), trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 44) { dismiss() }))
                    .pinnedTopBar()
            }
            .task(id: running) {
                // 1× = one game minute per real minute.
                while running && !Task.isCancelled && minute < maxMinute {
                    try? await Task.sleep(for: .milliseconds(250))
                    withAnimation(.linear(duration: 0.25)) { minute = min(maxMinute, minute + speed * 0.25 / 60) }
                }
                running = false
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Watch Party (emoji only)

struct WatchPartyBar: View {
    @Bindable var party = WatchParty.shared
    @State private var joinCode = ""
    private let emojis = ["⚽", "🔥", "😱", "👏", "😂", "💔", "🙌", "🎉"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L.s("Watch Party"), systemImage: "person.3.fill").font(.rounded(18, .heavy))
            if let code = party.code {
                HStack {
                    Text(code).font(.rounded(20, .heavy)).monospaced()
                    ShareLink(item: "i20 Sport watch party: \(code)") { Image(systemName: "square.and.arrow.up") }
                    Spacer()
                    Button(L.s("Leave")) { party.leave() }.font(.rounded(12, .regular))
                }
                HStack { ForEach(emojis, id: \.self) { e in Button(e) { party.send(e) }.font(.rounded(22, .regular)) } }
            } else {
                HStack {
                    Button(L.s("Start")) { _ = party.create() }.buttonStyle(.borderedProminent).tint(Theme.brand)
                    TextField(L.s("Code"), text: $joinCode).textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                    Button(L.s("Join")) { if joinCode.count == 6 { party.join(joinCode) } }
                }
            }
        }
        .card()
    }
}

/// Floating emoji bursts over the game page.
struct ReactionOverlay: View {
    let party = WatchParty.shared
    var body: some View {
        GeometryReader { geo in
            ForEach(party.bursts) { b in
                EmojiBurst(emoji: b.emoji).position(x: b.x * geo.size.width, y: geo.size.height - 80)
            }
        }
        .allowsHitTesting(false)
    }
}

struct EmojiBurst: View {
    let emoji: String
    @State private var up = false
    var body: some View {
        Text(emoji).font(.system(size: 44))
            .offset(y: up ? -320 : 0).opacity(up ? 0 : 1).scaleEffect(up ? 1.4 : 0.8)
            .onAppear { withAnimation(.easeOut(duration: 2)) { up = true } }
    }
}

// MARK: - While You Slept (morning summary notification)

enum WhileYouSlept {
    /// Schedules a daily local notification at `hour:minute`; the text is refreshed by background refresh.
    static func schedule(hour: Int, minute: Int, body: String) {
        let c = UNMutableNotificationContent()
        c.title = L.s("While You Slept")
        c.body = body
        c.userInfo = ["url": "i20sport://myteams"]
        var dc = DateComponents(); dc.hour = hour; dc.minute = minute
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "i20.wys", content: c,
                                                                     trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)))
    }

    /// "Real Madrid 2–1 Alavés · Lakers 98–104 Celtics" from yesterday's + overnight results of My Teams.
    @MainActor static func summary(_ store: DataStore) -> String {
        let games = (store.myTeamsGames(.yesterday) + store.myTeamsGames(.today)).filter { $0.state == .post && $0.date > Date().addingTimeInterval(-16 * 3600) }
        guard !games.isEmpty else { return L.s("No games for your teams overnight.") }
        return games.prefix(4).map { g in
            store.scoreHidden(g) ? "\(g.away?.shortName ?? "") – \(g.home?.shortName ?? "") (\(L.s("Score hidden")))"
                : "\(g.away?.shortName ?? "") \(g.away?.score ?? "")–\(g.home?.score ?? "") \(g.home?.shortName ?? "")"
        }.joined(separator: " · ")
    }
}

struct WhileYouSleptCard: View {
    @Environment(DataStore.self) private var store
    var body: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let text = WhileYouSlept.summary(store)
        if hour >= 5 && hour < 12, !store.prefs.followedTeams.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label(L.s("While You Slept"), systemImage: "moon.zzz.fill").font(.rounded(18, .heavy)).foregroundStyle(Theme.gold)
                Text(text).font(.rounded(15, .regular))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }
}
