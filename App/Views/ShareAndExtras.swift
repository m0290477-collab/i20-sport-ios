import EventKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Share score card (rendered image → system share sheet: Messages, WhatsApp, Instagram/Snapchat Stories…)

struct ShareCardView: View {
    let game: Game
    let leftLogo: UIImage?
    let rightLogo: UIImage?
    let scorersLeft: [String]
    let scorersRight: [String]
    let stats: [(String, String, String)]      // label, left, right

    var body: some View {
        let lc = Color(hex: TeamColor.usable(game.leftSide?.colorHex, game.leftSide?.altColorHex))
        let rc = Color(hex: TeamColor.usable(game.rightSide?.colorHex, game.rightSide?.altColorHex))
        let pre = game.state == .pre || game.state == .postponed
        VStack(spacing: 0) {
            VStack(spacing: 3.5) {
                Text(LeagueCatalog.league(game.leagueKey)?.name(L.language) ?? "").font(.system(size: 15.0, weight: .bold, design: .rounded))
                if let sub = [GameText.note(game), game.venue].compactMap({ $0 }).filter({ !$0.isEmpty }).first {
                    Text(sub).font(.system(size: 10.5, weight: .semibold, design: .rounded)).opacity(0.7).lineLimit(1)
                }
            }
            .padding(.top, 30.5)
            Spacer(minLength: 18)
            HStack(alignment: .center, spacing: 0) {
                side(game.leftSide, leftLogo)
                VStack(spacing: 5.5) {
                    if pre {
                        Text(GameText.time(game.date)).font(.system(size: 30.5, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(GameText.shortDate(game.date)).font(.system(size: 12.5, weight: .semibold, design: .rounded)).opacity(0.75)
                    } else {
                        GameText.toneScore(game, hidden: false, base: .white)   // build 13: winner bright, loser dimmed
                            .font(.system(size: 57.5, weight: .heavy, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        Text(GameText.status(game)).font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .padding(.horizontal, 9).padding(.vertical, 3.5)
                            .background(Capsule().fill(game.isLive ? Theme.live : Color.white.opacity(0.18)))
                    }
                }
                .frame(width: 117)
                side(game.rightSide, rightLogo)
            }
            if !pre, !(scorersLeft.isEmpty && scorersRight.isEmpty) {
                HStack(alignment: .top, spacing: 0) {
                    Text(scorersLeft.prefix(4).joined(separator: "\n")).frame(maxWidth: .infinity)
                    I20Icon(game.sport == .soccer ? "soccerball" : "star.fill", size: 9, weight: .bold).opacity(0.6).frame(width: 27)
                    Text(scorersRight.prefix(4).joined(separator: "\n")).frame(maxWidth: .infinity)
                }
                .font(.system(size: 10.5, weight: .semibold, design: .rounded)).multilineTextAlignment(.center).opacity(0.9)
                .padding(.top, 14.5).padding(.horizontal, 9)
            }
            if !pre, !stats.isEmpty {
                VStack(spacing: 8) {
                    ForEach(Array(stats.prefix(3).enumerated()), id: \.offset) { _, st in
                        HStack {
                            Text(st.1).frame(width: 54, alignment: .leading)
                            Text(st.0).font(.system(size: 10.5, weight: .semibold, design: .rounded)).opacity(0.7).frame(maxWidth: .infinity)
                            Text(st.2).frame(width: 54, alignment: .trailing)
                        }
                        .font(.system(size: 13.5, weight: .heavy, design: .rounded)).monospacedDigit()
                    }
                }
                .padding(12.5)
                .background(RoundedRectangle(cornerRadius: 16.5, style: .continuous).fill(Color.black.opacity(0.28)))
                .padding(.horizontal, 19.5).padding(.top, 16.5)
            }
            Spacer(minLength: 18)
            HStack(spacing: 4.5) {
                I20Logotype(size: 19.5)
                Text("Sports").font(.system(size: 19.5, weight: .heavy, design: .rounded))
            }
            .padding(.bottom, 27)
        }
        .foregroundStyle(.white)
        .frame(width: 324, height: 540)
        .background {
            ZStack {
                LinearGradient(colors: [lc, lc.opacity(0.75), rc.opacity(0.75), rc], startPoint: .topLeading, endPoint: .bottomTrailing)
                LinearGradient(colors: [Color.black.opacity(0.05), Color.black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color.white.opacity(0.16), .clear], center: .init(x: 0.5, y: 0.35), startRadius: 4, endRadius: 260)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func side(_ c: Competitor?, _ img: UIImage?) -> some View {
        VStack(spacing: 9) {
            ZStack {
                Circle().fill(Color.white.opacity(0.10)).frame(width: 93.5, height: 93.5)
                if let img {
                    Image(uiImage: img).resizable().scaledToFit().frame(width: 73.5, height: 73.5)
                        .shadow(color: .black.opacity(0.35), radius: 7.5, y: 3)
                } else {
                    Text(c?.abbreviation ?? "").font(.system(size: 23.5, weight: .heavy, design: .rounded))
                }
            }
            Text(c?.displayShort ?? "").font(.system(size: 15.0, weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            if let r = c?.record, !r.isEmpty { Text(r).font(.system(size: 10.5, weight: .semibold, design: .rounded)).opacity(0.65) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The score card as a shareable PNG, rendered only when the share sheet asks for it.
struct ScoreCardImage: Transferable {
    let game: Game
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            let img = await ShareCard.render(item.game)
            return img?.pngData() ?? Data()
        }
    }
}

enum ShareCard {
    /// Loads both crests first (memory/disk cache, network if needed), then renders the 360×600 pt card at 3× (1080×1800).
    @MainActor static func render(_ g: Game) async -> UIImage? {
        async let l = logo(g.leftSide?.logoURL)
        async let r = logo(g.rightSide?.logoURL)
        let (li, ri) = await (l, r)
        let d = DataStore.shared.details[g.id]
        var sl = d?.scorers[g.leftSide?.id ?? ""] ?? []
        var sr = d?.scorers[g.rightSide?.id ?? ""] ?? []
        // Build 13 (owner addition 6): soccer scorers from the match centre when the scoreboard has none.
        if sl.isEmpty, sr.isEmpty, g.sport == .soccer, let mc = MatchCenterStore.shared.data[g.id] {
            for e in mc.events where e.type == "Goal" {
                let line = (e.player.map { n in n.split(separator: " ").last.map(String.init) ?? n } ?? "") + " \(e.minute)'"
                    + (e.ownGoal ? " (OG)" : e.penalty ? " (P)" : "")
                if e.isHome == g.homeFirst { sl.append(line) } else { sr.append(line) }
            }
        }
        var stats: [(String, String, String)] = []
        for st in (d?.teamStats ?? []).prefix(4) where stats.count < 3 {
            let left = StatFormat.value(g.homeFirst ? st.home : st.away, stat: st)
            let right = StatFormat.value(g.homeFirst ? st.away : st.home, stat: st)
            stats.append((StatFormat.label(st), left, right))
        }
        let view = ShareCardView(game: g, leftLogo: li, rightLogo: ri, scorersLeft: sl, scorersRight: sr, stats: stats)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage
    }

    private static func logo(_ url: URL?) async -> UIImage? {
        for u in TeamLogo.candidates(url) {
            if let m = ImageCache.shared.cached(u) { return m }
            if let m = await ImageCache.shared.image(u) { return m }
        }
        return nil
    }

    /// Short share text, no link.
    @MainActor static func text(_ g: Game, hidden: Bool) -> String {
        let a = g.leftSide?.shortName ?? "", h = g.rightSide?.shortName ?? ""
        if g.state == .pre || hidden { return "\(a) vs \(h) · \(GameText.dayTime(g.date))" }
        return "\(a) \(g.leftSide?.score ?? "") – \(g.rightSide?.score ?? "") \(h) · \(GameText.status(g))"
    }
}

// MARK: - Head-to-head + form (pre-match; ESPN seasonseries "head-to-head" + lastFiveGames)

struct HeadToHeadCard: View {
    let game: Game
    let detail: GameDetail
    /// Build 19 (owner, IMG_8966): never an empty "Head to Head" card.
    static func hasContent(_ d: GameDetail) -> Bool {
        d.seriesSummary?.isEmpty == false || !d.previousMeetings.isEmpty || (d.form?.values.contains { !$0.isEmpty } ?? false)
    }
    var body: some View {
        if Self.hasContent(detail) { card }
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            Text(L.s("Head to Head")).font(.rounded(19, .heavy))
            if let s = detail.seriesSummary { Text(s).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary) }
            if let form = detail.form {
                ForEach([game.leftSide, game.rightSide].compactMap { $0 }) { c in
                    if let f = form[c.id], !f.isEmpty {
                        HStack(spacing: 7.5) {
                            TeamLogo(url: c.logoURL, size: 19.5, fallbackText: c.abbreviation)
                            Text(c.abbreviation).font(.rounded(14, .bold)).frame(width: 37.5, alignment: .leading)
                            Spacer(minLength: 0)
                            ForEach(Array(f.enumerated()), id: \.offset) { _, ch in
                                Text(String(ch)).font(.rounded(12, .heavy)).frame(width: 21.5, height: 21.5)
                                    .foregroundStyle(.white)
                                    .background(RoundedRectangle(cornerRadius: 6.0, style: .continuous)
                                        .fill(ch == "W" ? Color(red: 0.13, green: 0.62, blue: 0.36) : ch == "L" ? Color(red: 0.78, green: 0.22, blue: 0.22) : Color.white.opacity(0.22)))
                            }
                        }
                    }
                }
            }
            if !detail.previousMeetings.isEmpty {
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 2)
                ForEach(detail.previousMeetings.prefix(5)) { m in
                    let lt = GameText.tone(m.leftSide, in: m), rt = GameText.tone(m.rightSide, in: m)
                    // Build 19 (owner, IMG_8964): fixed columns — date | abbr + crest | score | crest + abbr. The score
                    // column fits 3–3 digits ("103–110"); a meeting still to come shows its time, never "0–0".
                    HStack(spacing: 5.5) {
                        Text(GameText.shortDate(m.date)).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(m.leftSide?.abbreviation ?? "").font(.rounded(14, lt.weight(.semibold))).opacity(lt.opacity)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(width: 39.5, alignment: .trailing)
                        TeamLogo(url: m.leftSide?.logoURL, size: 18, fallbackText: m.leftSide?.abbreviation ?? "").frame(width: 19.5)
                        Group {
                            if m.state == .pre {
                                Text(GameText.time(m.date)).font(.rounded(14, .bold)).foregroundStyle(Theme.secondary)
                            } else {
                                ToneScore(text: "\(m.leftSide?.score ?? "")–\(m.rightSide?.score ?? "")", size: 14.5, tones: lt == .plain ? nil : (lt, rt))
                            }
                        }
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                        .frame(width: 77.5)
                        TeamLogo(url: m.rightSide?.logoURL, size: 18, fallbackText: m.rightSide?.abbreviation ?? "").frame(width: 19.5)
                        Text(m.rightSide?.abbreviation ?? "").font(.rounded(14, rt.weight(.semibold))).opacity(rt.opacity)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(width: 39.5, alignment: .leading)
                    }
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - Calendar (EventKit, write-only, user's local time zone)

enum FixtureCalendar {
    /// Adds upcoming games to the default calendar. Returns how many were added.
    static func add(_ games: [Game], teamName: String) async -> Int {
        let store = EKEventStore()
        guard (try? await store.requestWriteOnlyAccessToEvents()) == true else { return 0 }
        var n = 0
        for g in games where g.state == .pre && g.date > Date() {
            let e = EKEvent(eventStore: store)
            e.title = "\(g.leftSide?.shortName ?? "") vs \(g.rightSide?.shortName ?? "")"
            e.startDate = g.date
            e.endDate = g.date.addingTimeInterval(g.sport == .soccer ? 2 * 3600 : 3 * 3600)
            e.timeZone = .current
            e.location = g.venue
            e.notes = [LeagueCatalog.league(g.leagueKey)?.nameEn, "i24 Sports"].compactMap { $0 }.joined(separator: "\n")
            e.calendar = store.defaultCalendarForNewEvents
            e.url = URL(string: "i20sport://game?league=\(g.leagueKey)&event=\(g.eventId)")
            if (try? store.save(e, span: .thisEvent, commit: false)) != nil { n += 1 }
        }
        try? store.commit()
        return n
    }
}

// MARK: - Goal-only local notifications (from polling; no push server)

enum GoalAlerts {
    /// Called when a followed live game's score changes. Spoiler mode wins: no alert for hidden teams.
    static func notify(_ g: Game, prefs: UserPrefs) {
        guard !prefs.hidesScore(for: g), let a = g.leftSide, let h = g.rightSide else { return }
        let c = UNMutableNotificationContent()
        c.title = L.s("Goal!") + " · " + (Rivalry.of(g).map { "👑 " + $0.name } ?? LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "")
        c.body = "\(a.shortName) \(a.score ?? "0") – \(h.score ?? "0") \(h.shortName) · \(GameText.status(g))"
        c.sound = .default
        c.threadIdentifier = g.id
        c.userInfo = ["url": "i20sport://game?league=\(g.leagueKey)&event=\(g.eventId)"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(g.id)-\(a.score ?? "")-\(h.score ?? "")", content: c, trigger: nil))
    }
}

