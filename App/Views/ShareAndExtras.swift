import EventKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Share score card (rendered image → system share sheet: Messages, WhatsApp, Instagram/Snapchat Stories…)

struct ShareCardView: View {
    let game: Game
    var body: some View {
        let ac = Color(hex: TeamColor.usable(game.leftSide?.colorHex, game.leftSide?.altColorHex))
        let hc = Color(hex: TeamColor.usable(game.rightSide?.colorHex, game.rightSide?.altColorHex))
        VStack(spacing: 22) {
            Text(LeagueCatalog.league(game.leagueKey)?.name(L.language) ?? "").font(.system(size: 30, weight: .semibold)).opacity(0.8)
            HStack(spacing: 30) {
                side(game.leftSide)
                Text(game.state == .pre ? "vs" : "\(game.leftSide?.score ?? "0")  –  \(game.rightSide?.score ?? "0")")
                    .font(.system(size: 110, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                side(game.rightSide)
            }
            Text(game.state == .pre ? GameText.dayTime(game.date) : GameText.status(game)).font(.system(size: 36, weight: .bold))
            HStack(spacing: 6) {
                I20Logotype(size: 34)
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

/// The score card as a shareable PNG, rendered only when the share sheet asks for it.
struct ScoreCardImage: Transferable {
    let game: Game
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            let data: Data? = await MainActor.run { ShareCard.render(item.game)?.pngData() }
            return data ?? Data()
        }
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
        VStack(alignment: .leading, spacing: 12) {
            Text(L.s("Head to Head")).font(.rounded(19, .heavy))
            if let s = detail.seriesSummary { Text(s).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary) }
            if let form = detail.form {
                ForEach([game.leftSide, game.rightSide].compactMap { $0 }) { c in
                    if let f = form[c.id], !f.isEmpty {
                        HStack(spacing: 8) {
                            TeamLogo(url: c.logoURL, size: 22, fallbackText: c.abbreviation)
                            Text(c.abbreviation).font(.rounded(14, .bold)).frame(width: 42, alignment: .leading)
                            Spacer(minLength: 0)
                            ForEach(Array(f.enumerated()), id: \.offset) { _, ch in
                                Text(String(ch)).font(.rounded(12, .heavy)).frame(width: 24, height: 24)
                                    .foregroundStyle(.white)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(ch == "W" ? Color(red: 0.13, green: 0.62, blue: 0.36) : ch == "L" ? Color(red: 0.78, green: 0.22, blue: 0.22) : Color.white.opacity(0.22)))
                            }
                        }
                    }
                }
            }
            if !detail.previousMeetings.isEmpty {
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 2)
                ForEach(detail.previousMeetings.prefix(5)) { m in
                    HStack(spacing: 8) {
                        Text(GameText.shortDate(m.date)).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary)
                            .frame(width: 92, alignment: .leading)
                        Spacer(minLength: 0)
                        Text(m.leftSide?.abbreviation ?? "").font(.rounded(14, .bold)).frame(width: 40, alignment: .trailing)
                        TeamLogo(url: m.leftSide?.logoURL, size: 20, fallbackText: m.leftSide?.abbreviation ?? "")
                        Text("\(m.leftSide?.score ?? "") – \(m.rightSide?.score ?? "")").font(.rounded(16, .heavy)).monospacedDigit()
                            .frame(width: 58)
                        TeamLogo(url: m.rightSide?.logoURL, size: 20, fallbackText: m.rightSide?.abbreviation ?? "")
                        Text(m.rightSide?.abbreviation ?? "").font(.rounded(14, .bold)).frame(width: 40, alignment: .leading)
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
            e.notes = [LeagueCatalog.league(g.leagueKey)?.nameEn, "i20 Sport"].compactMap { $0 }.joined(separator: "\n")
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
        guard !prefs.hidesScore(for: g), let a = g.leftSide, let h = g.rightSide else { return }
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
