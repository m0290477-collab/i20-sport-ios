import EventKit
import SwiftUI
import UIKit
import UserNotifications

// MARK: - Share score card (rendered image → system share sheet: Messages, WhatsApp, Instagram/Snapchat Stories…)

struct ShareCardView: View {
    let game: Game
    var body: some View {
        let ac = Color(hex: TeamColor.usable(game.away?.colorHex, game.away?.altColorHex))
        let hc = Color(hex: TeamColor.usable(game.home?.colorHex, game.home?.altColorHex))
        VStack(spacing: 22) {
            Text(LeagueCatalog.league(game.leagueKey)?.name(L.language) ?? "").font(.system(size: 30, weight: .semibold)).opacity(0.8)
            HStack(spacing: 30) {
                side(game.away)
                Text(game.state == .pre ? "vs" : "\(game.away?.score ?? "0")  –  \(game.home?.score ?? "0")")
                    .font(.system(size: 110, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                side(game.home)
            }
            Text(game.state == .pre ? GameText.dayTime(game.date) : GameText.status(game)).font(.system(size: 36, weight: .bold))
            HStack(spacing: 6) {
                Text("i20").font(.system(size: 34, weight: .black, design: .rounded)).foregroundStyle(Theme.brand)
                Text("Sport").font(.system(size: 34, weight: .semibold, design: .rounded))
            }
            .padding(.top, 30)
        }
        .foregroundStyle(.white)
        .padding(60)
        .frame(width: 1080, height: 1920)
        .background(LinearGradient(colors: [ac, ac.opacity(0.5), hc.opacity(0.5), hc], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Color.black.opacity(0.25)))
        .environment(\.layoutDirection, .leftToRight)
    }
    private func side(_ c: Competitor?) -> some View {
        VStack(spacing: 14) {
            if let u = c?.logoURL, let img = ImageCache.shared.cached(u) {
                Image(uiImage: img).resizable().scaledToFit().frame(width: 180, height: 180)
            } else {
                Circle().fill(.white.opacity(0.2)).frame(width: 180, height: 180)
            }
            Text(c?.shortName ?? "").font(.system(size: 34, weight: .bold)).lineLimit(1)
        }
        .frame(width: 260)
    }
}

enum ShareCard {
    /// Renders the 1080×1920 (Stories-sized) card. Logos come from the in-memory image cache,
    /// so they are already loaded when the user is looking at the game.
    @MainActor static func render(_ g: Game) -> UIImage? {
        let r = ImageRenderer(content: ShareCardView(game: g))
        r.scale = 1
        return r.uiImage
    }
}

struct ShareCardButton: View {
    let game: Game
    let hidden: Bool
    var body: some View {
        if !hidden, let img = ShareCard.render(game) {
            let image = Image(uiImage: img)
            ShareLink(item: image, preview: SharePreview("i20 Sport", image: image)) {
                Image(systemName: "photo.on.rectangle.angled").font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34).background(Circle().fill(.white.opacity(0.15)))
            }
        }
    }
}

// MARK: - Head-to-head + form (pre-match; ESPN seasonseries "head-to-head" + lastFiveGames)

struct HeadToHeadCard: View {
    let game: Game
    let detail: GameDetail
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.s("Head to Head")).font(.rounded(18, .heavy))
            if let s = detail.seriesSummary { Text(s).font(.subheadline).foregroundStyle(Theme.secondary) }
            if let form = detail.form {
                ForEach([game.away, game.home].compactMap { $0 }) { c in
                    if let f = form[c.id], !f.isEmpty {
                        HStack(spacing: 6) {
                            TeamLogo(url: c.logoURL, size: 18)
                            Text(c.abbreviation).font(.caption.weight(.bold)).frame(width: 40, alignment: .leading)
                            ForEach(Array(f.enumerated()), id: \.offset) { _, ch in
                                Text(String(ch)).font(.caption2.weight(.heavy)).frame(width: 20, height: 20)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(ch == "W" ? Color.green.opacity(0.7) : ch == "L" ? Color.red.opacity(0.7) : Color.gray.opacity(0.6)))
                            }
                        }
                    }
                }
            }
            ForEach(detail.previousMeetings.prefix(5)) { m in
                HStack {
                    Text(GameText.shortDate(m.date)).font(.caption).foregroundStyle(Theme.tertiary).frame(width: 90, alignment: .leading)
                    Text(m.competitors.map { "\($0.abbreviation) \($0.score ?? "")" }.joined(separator: " – ")).font(.subheadline).monospacedDigit()
                    Spacer()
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
            e.title = "\(g.away?.shortName ?? "") vs \(g.home?.shortName ?? "")"
            e.startDate = g.date
            e.endDate = g.date.addingTimeInterval(g.sport == .soccer ? 2 * 3600 : 3 * 3600)
            e.timeZone = .current
            e.location = g.venue
            e.notes = [LeagueCatalog.league(g.leagueKey)?.nameEn, g.broadcast.map { "TV: \($0)" }, "i20 Sport"].compactMap { $0 }.joined(separator: "\n")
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
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Called when a followed live game's score changes. Spoiler mode wins: no alert for hidden teams.
    static func notify(_ g: Game, prefs: UserPrefs) {
        guard !prefs.hidesScore(for: g), let a = g.away, let h = g.home else { return }
        let c = UNMutableNotificationContent()
        c.title = L.s("Goal!") + " · " + (LeagueCatalog.league(g.leagueKey)?.name(L.language) ?? "")
        c.body = "\(a.shortName) \(a.score ?? "0") – \(h.score ?? "0") \(h.shortName) · \(GameText.status(g))"
        c.sound = .default
        c.threadIdentifier = g.id
        c.userInfo = ["url": "i20sport://game?league=\(g.leagueKey)&event=\(g.eventId)"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(g.id)-\(a.score ?? "")-\(h.score ?? "")", content: c, trigger: nil))
    }
}

/// Shown when the last refresh failed: data on screen comes from the offline cache.
struct OfflineBanner: View {
    var body: some View {
        Label(L.s("Offline — showing saved scores"), systemImage: "wifi.slash")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.orange.opacity(0.35)))
    }
}
