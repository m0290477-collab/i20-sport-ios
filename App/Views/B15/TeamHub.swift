import SwiftUI

// MARK: - Build 15: team page sections served ready-to-draw by the relay

/// US team hub (NFL / NBA / NHL / MLB): season stats with the team's league rank, team leaders, standing, injuries,
/// recent transactions. Worked out on the relay (`/x/teamhub`); the phone keeps a disk copy and only draws it.
struct TeamHub: Codable, Hashable {
    struct Stat: Codable, Hashable, Identifiable { var id: String { key }; var key: String; var short: String; var title: String; var value: String; var rank: Int?; var of: Int? }
    struct Leader: Codable, Hashable, Identifiable { var id: String { title + athleteId }; var title: String; var short: String; var value: String; var athleteId: String; var name: String; var photo: URL?; var pos: String? }
    struct Injury: Codable, Hashable, Identifiable { var id: String { name + status }; var name: String; var athleteId: String?; var pos: String?; var photo: URL?; var status: String; var part: String?; var detail: String?; var returnDate: String? }
    struct Move: Codable, Hashable, Identifiable { var id: String { (date ?? "") + text }; var date: String?; var text: String }
    var standing: String?
    var record: String?
    var home: String?
    var away: String?
    var streak: Double?
    var stats: [Stat]
    var leaders: [Leader]
    var injuries: [Injury]
    var transactions: [Move]

    static func supports(_ leagueKey: String) -> Bool { ["basketball/nba", "football/nfl", "hockey/nhl", "baseball/mlb"].contains(leagueKey) }
}

@MainActor
@Observable
final class TeamHubStore {
    static let shared = TeamHubStore()
    let hubs = Slices<TeamHub>()
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []

    func load(_ leagueKey: String, _ teamId: String) async {
        let k = leagueKey + "#" + teamId, dk = "th|" + k
        if hubs[k] == nil, let disk = await DiskCache.shared.read(TeamHub.self, key: dk) { hubs[k] = disk.value; fetchedAt[k] = disk.savedAt }
        guard Date().timeIntervalSince(fetchedAt[k] ?? .distantPast) > 1800, !inFlight.contains(k) else { return }
        inFlight.insert(k); defer { inFlight.remove(k) }
        guard let j = await RelayClient.shared.get("x/teamhub", ["league": leagueKey, "team": teamId], timeout: 20) else { return }
        // Decoded straight into the model (same field names as the relay answer), off the main thread.
        guard let raw = try? JSONSerialization.data(withJSONObject: j.raw ?? [:]) else { return }
        let hub = await Task.detached(priority: .userInitiated) { try? JSONDecoder().decode(TeamHub.self, from: raw) }.value
        guard let hub else { return }
        fetchedAt[k] = Date()
        if hubs[k] != hub { hubs[k] = hub }
        await DiskCache.shared.write(hub, key: dk)
    }
}

struct TeamHubSection: View {
    let leagueKey: String
    let teamId: String
    let color: Color
    @Environment(Router.self) private var router
    private var hub: TeamHub? { TeamHubStore.shared.hubs[leagueKey + "#" + teamId] }

    var body: some View {
        VStack(spacing: 14) {
            if let h = hub {
                standing(h)
                if !h.stats.isEmpty { stats(h) }
                if !h.leaders.isEmpty { leaders(h) }
                if !h.injuries.isEmpty { injuries(h) }
                if !h.transactions.isEmpty { moves(h) }
            } else {
                SkeletonCard(lines: 4)
            }
        }
        .task(id: teamId) { await TeamHubStore.shared.load(leagueKey, teamId) }
    }

    private func header(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            I20Icon(icon, size: 15, weight: .bold).foregroundStyle(color)
            Text(title).font(.rounded(18, .heavy))
            Spacer()
        }
    }

    @ViewBuilder
    private func standing(_ h: TeamHub) -> some View {
        let parts = [h.record, h.home.map { L.s("Home") + " " + $0 }, h.away.map { L.s("Away") + " " + $0 }].compactMap { $0 }
        if h.standing != nil || !parts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                header(L.s("Standing"), "trophy.fill")
                if let s = h.standing { Text(s).font(.rounded(17, .bold)).foregroundStyle(DS.pearl) }
                if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.num(14, .semibold)).foregroundStyle(DS.mist) }
                if let st = h.streak, st != 0 {
                    let n = Int(abs(st))
                    Text(st > 0 ? L.f("Won %d in a row", n) : L.f("Lost %d in a row", n))
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(st > 0 ? DS.mint : DS.coral)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill((st > 0 ? DS.mint : DS.coral).opacity(0.14)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func stats(_ h: TeamHub) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header(L.s("Season stats"), "chart.bar.fill")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(h.stats) { s in
                    VStack(spacing: 4) {
                        Text(s.value).font(.num(22, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.6)
                        Text(s.short).font(.system(size: 12, weight: .bold)).foregroundStyle(DS.mist).lineLimit(1)
                        if let r = s.rank, let of = s.of {
                            Text(L.f("%@ of %d", Ordinal.string(r), of))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(r <= max(1, of / 5) ? DS.mint : (r > of - max(1, of / 5) ? DS.coral : DS.slate))
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
                    .accessibilityElement(children: .combine)
                }
            }
            Text(L.s("Rank among the league's teams")).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.slate)
        }
        .card()
    }

    private func leaders(_ h: TeamHub) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            header(L.s("Team leaders"), "star.fill")
            ForEach(h.leaders) { l in
                Button {
                    router.push(PlayerRef(leagueKey: leagueKey, athleteId: l.athleteId, name: l.name, photo: l.photo))
                } label: {
                    HStack(spacing: 12) {
                        BoxHeadshot(url: l.photo, jersey: nil, color: color).frame(width: 36, height: 36).scaleEffect(36 / 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.name).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                            Text(l.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.mist).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(l.value).font(.num(l.value.count > 8 ? 13 : 18, .heavy)).foregroundStyle(DS.pearl).lineLimit(2)
                            .multilineTextAlignment(.trailing).minimumScaleFactor(0.7)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
            }
        }
        .card()
    }

    private func injuries(_ h: TeamHub) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            header(L.s("Injuries"), "cross.case.fill")
            ForEach(h.injuries) { i in
                HStack(spacing: 12) {
                    BoxHeadshot(url: i.photo, jersey: nil, color: color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i.name + (i.pos.map { " · " + $0 } ?? "")).font(.rounded(15, .semibold)).foregroundStyle(DS.pearl).lineLimit(1)
                        let what = [i.part, i.detail].compactMap { $0 }.joined(separator: " · ")
                        if !what.isEmpty { Text(what).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.mist).lineLimit(1) }
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(i.status).font(.system(size: 13, weight: .bold)).foregroundStyle(i.status.lowercased().contains("out") ? DS.coral : Theme.gold)
                        if let r = i.returnDate, let d = Self.day.date(from: r) {
                            Text(L.f("Back %@", GameText.shortDate(d))).font(.system(size: 11.5, weight: .medium)).foregroundStyle(DS.slate)
                        }
                    }
                }
                .padding(.vertical, 5)
            }
        }
        .card()
    }

    private func moves(_ h: TeamHub) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(L.s("Transactions"), "arrow.left.arrow.right")
            ForEach(h.transactions.prefix(8)) { m in
                VStack(alignment: .leading, spacing: 2) {
                    if let s = m.date, let d = MCDate.parse(s) { Text(GameText.shortDate(d)).font(.num(12, .bold)).foregroundStyle(DS.slate) }
                    Text(m.text).font(.system(size: 14, weight: .medium)).foregroundStyle(DS.pearl.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
}

enum Ordinal {
    private static let f: NumberFormatter = { let f = NumberFormatter(); f.numberStyle = .ordinal; return f }()
    static func string(_ n: Int) -> String {
        f.locale = L.language.locale
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

/// Build 15 (owner: "every club needs its own transfers"): players in and out with photo, the other club's crest,
/// fee / Free / Loan and date. Tap a player for his page.
struct TeamTransfersSection: View {
    let leagueKey: String
    let teamName: String
    let color: Color
    @Environment(Router.self) private var router
    @Environment(DataStore.self) private var store
    @State private var incoming = true
    private var c: TeamCentre? { CentreStore.shared.team(leagueKey, teamName) }

    var body: some View {
        VStack(spacing: 12) {
            Segmented(items: [true, false], selection: $incoming) { $0 ? L.s("Players in") : L.s("Players out") }
            if let c {
                let list = (c.transfers ?? []).filter { $0.incoming == incoming }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
                if list.isEmpty {
                    EmptyCard(title: L.s("No moves yet")).card()
                } else {
                    VStack(spacing: 0) {
                        ForEach(list) { t in
                            row(t)
                            if t.id != list.last?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                    }
                    .card(padding: 12)
                }
            } else {
                SkeletonCard(lines: 4)
            }
        }
        .task { await CentreStore.shared.loadTeam(leagueKey, name: teamName) }
    }

    /// Player part opens his profile; the other club (crest + name) opens that club's team page.
    private func row(_ t: TeamTransfer) -> some View {
        HStack(spacing: 12) {
            Button {
                guard !t.playerId.isEmpty else { return }
                router.push(PlayerRef(leagueKey: leagueKey, athleteId: "fm" + t.playerId, name: t.name, fmId: t.playerId, photo: t.photo))
            } label: {
                HStack(spacing: 12) {
                    BoxHeadshot(url: t.photo, jersey: nil, color: color).scaleEffect(40 / 28).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.name).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                        if let p = t.position, !p.isEmpty { Text(p).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DS.slate) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
            VStack(alignment: .trailing, spacing: 4) {
                Button { Links.team(t.club, leagueKey: nil, store: store, router: router) } label: {
                    HStack(spacing: 5) {
                        Text(t.incoming ? L.s("From") : L.s("To")).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DS.slate)
                        TeamLogo(url: t.crest, size: 16, fallbackText: String(t.club.prefix(3)))
                        Text(t.club).font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
                HStack(spacing: 6) {
                    if let d = t.date { Text(GameText.shortDate(d)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(DS.slate) }
                    Text(t.feeText).font(.num(15, .heavy)).monospacedDigit()
                        .foregroundStyle(t.loan ? Color(red: 0.55, green: 0.7, blue: 1) : t.free ? Theme.secondary : Theme.gold)
                }
            }
            .frame(maxWidth: 170, alignment: .trailing)
        }
        .padding(.vertical, 8)
    }
}
