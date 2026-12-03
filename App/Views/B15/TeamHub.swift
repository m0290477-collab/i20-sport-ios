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
    /// b43: the same transactions cut into cards (MoveCard43); nil from an older relay → the plain lines.
    var moves: [Move43]?

    static func supports(_ leagueKey: String) -> Bool { ["basketball/nba", "football/nfl", "hockey/nhl", "baseball/mlb"].contains(leagueKey) }
}

@MainActor
@Observable
final class TeamHubStore {
    static let shared = TeamHubStore()
    let hubs = Slices<TeamHub>()
    @ObservationIgnored private var fetchedAt: [String: Date] = [:]
    @ObservationIgnored private var inFlight: Set<String> = []

    /// b40 (owner: US team Stats tab opened on a skeleton): memory, else the saved hub, synchronously — the tab's
    /// first frame is filled; `load` refreshes it behind.
    func hub(_ leagueKey: String, _ teamId: String) -> TeamHub? {
        let k = leagueKey + "#" + teamId
        return hubs[k] ?? DiskCache.peek(TeamHub.self, key: "th|" + k)
    }

    func load(_ leagueKey: String, _ teamId: String) async {
        let k = leagueKey + "#" + teamId, dk = "th|" + k
        if hubs[k] == nil, let disk = await DiskCache.shared.read(TeamHub.self, key: dk) { hubs[k] = disk.value; fetchedAt[k] = disk.savedAt }
        // b43: a saved hub from before the move cards (no `moves`) is refreshed at once.
        guard Date().timeIntervalSince(fetchedAt[k] ?? .distantPast) > 1800 || (hubs[k] != nil && hubs[k]?.moves == nil), !inFlight.contains(k) else { return }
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
    private var hub: TeamHub? { TeamHubStore.shared.hub(leagueKey, teamId) }

    var body: some View {
        VStack(spacing: 12.5) {
            if let h = hub {
                standing(h)
                if !h.stats.isEmpty { stats(h) }
                if !h.leaders.isEmpty {
                    leaders(h)
                        // Item 7: the leaders' pages are read ahead while they are on screen.
                        .task(id: h.leaders.map(\.athleteId)) {
                            // b36 (owner IMG_9162: Stats tab "freezes a bit"): read ahead after the tab has settled, and
                            // fewer (the first 4 leaders), so it never competes with the tab's first frames.
                            try? await Task.sleep(for: .milliseconds(1500))
                            guard !Task.isCancelled else { return }
                            await PlayerLoader.warm(h.leaders.filter { !$0.athleteId.isEmpty }.map(leaderRef), limit: 4)
                        }
                }
                if !h.injuries.isEmpty { injuries(h) }
                if !h.transactions.isEmpty { moves(h) }
            } else if gaveUp {
                // b35 (owner: no perpetual skeletons): after ~6 s without an answer, one quiet line.
                EmptyCard(title: L.s("No stats yet")).card()
            } else {
                SkeletonCard(lines: 4)
            }
        }
        .task(id: teamId) { await TeamHubStore.shared.load(leagueKey, teamId) }
        .task(id: teamId) { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled, hub == nil { gaveUp = true } }
    }
    @State private var gaveUp = false

    private func header(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 7.5) {
            I20Icon(icon, size: 13.5, weight: .bold).foregroundStyle(color)
            Text(title).font(.rounded(18, .heavy))
            Spacer()
        }
    }

    @ViewBuilder
    private func standing(_ h: TeamHub) -> some View {
        let parts = [h.record, h.home.map { L.s("Home") + " " + $0 }, h.away.map { L.s("Away") + " " + $0 }].compactMap { $0 }
        if h.standing != nil || !parts.isEmpty {
            VStack(alignment: .leading, spacing: 7.5) {
                header(L.s("Standing"), "trophy.fill")
                if let s = h.standing { Text(s).font(.rounded(17, .bold)).foregroundStyle(DS.pearl) }
                if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.num(14, .semibold)).foregroundStyle(DS.mist) }
                if let st = h.streak, st != 0 {
                    let n = Int(abs(st))
                    Text(st > 0 ? L.f("Won %d in a row", n) : L.f("Lost %d in a row", n))
                        .font(.system(size: TypeScale.snap(12.0), weight: .bold)).foregroundStyle(st > 0 ? DS.mint : DS.coral)
                        .padding(.horizontal, 9).padding(.vertical, 4.5)
                        .background(Capsule().fill((st > 0 ? DS.mint : DS.coral).opacity(0.14)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    /// b36 (owner IMG_9162: the Season stats grid "freezes a bit"): every tile's texts and rank colour worked out once
    /// per hub (memo keyed by the stats), drawn in a plain fixed 3-column Grid (no lazy grid nested in the page's
    /// lazy stack, which re-measured while scrolling), each tile a fixed-height cell.
    struct Tile: Hashable, Identifiable {
        let id: String
        let value: String
        let short: String
        let rank: String?
        let tone: Int   // 1 top fifth, -1 bottom fifth, 0 middle
    }
    @MainActor private static var tileMemo: [Int: [Tile]] = [:]
    @MainActor static func tiles(_ stats: [TeamHub.Stat]) -> [Tile] {
        var hs = Hasher(); hs.combine(stats); hs.combine(L.language)
        let k = hs.finalize()
        if let hit = tileMemo[k] { return hit }
        let out = stats.map { s -> Tile in
            var rank: String?, tone = 0
            if let r = s.rank, let of = s.of {
                rank = L.f("%@ of %d", Ordinal.text(r), of)
                let fifth = max(1, of / 5)
                tone = r <= fifth ? 1 : (r > of - fifth ? -1 : 0)
            }
            return Tile(id: s.key, value: s.value, short: s.short, rank: rank, tone: tone)
        }
        if tileMemo.count > 24 { tileMemo.removeAll() }
        tileMemo[k] = out
        return out
    }

    private func stats(_ h: TeamHub) -> some View {
        let tiles = Self.tiles(h.stats)
        let rows = stride(from: 0, to: tiles.count, by: 3).map { Array(tiles[$0..<min($0 + 3, tiles.count)]) }
        return VStack(alignment: .leading, spacing: 9) {
            header(L.s("Season stats"), "chart.bar.fill")
            Grid(horizontalSpacing: 9, verticalSpacing: 9) {
                ForEach(rows, id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { t in StatTile(tile: t) }
                        ForEach(0..<(3 - row.count), id: \.self) { _ in Color.clear.frame(height: 1) }
                    }
                }
            }
            Text(L.s("Rank among the league's teams")).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.slate)
        }
        .card()
    }

    private struct StatTile: View, Equatable {
        let tile: Tile
        var body: some View {
            VStack(spacing: 3.5) {
                Text(tile.value).font(.num(22, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.6)
                Text(tile.short).font(.system(size: TypeScale.snap(12), weight: .bold)).foregroundStyle(DS.mist).lineLimit(1)
                if let r = tile.rank {
                    Text(r)
                        .font(.system(size: TypeScale.snap(12), weight: .semibold))
                        .foregroundStyle(tile.tone > 0 ? DS.mint : (tile.tone < 0 ? DS.coral : DS.slate))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 74).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.05)))
            .accessibilityElement(children: .combine)
        }
    }

    /// Build 29 (item 8): the team colour and position go with the link.
    private func leaderRef(_ l: TeamHub.Leader) -> PlayerRef {
        PlayerRef(leagueKey: leagueKey, athleteId: l.athleteId, name: l.name, photo: l.photo, tint: color, position: l.pos)
    }

    private func leaders(_ h: TeamHub) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            header(L.s("Team leaders"), "star.fill")
            ForEach(h.leaders) { l in
                Button {
                    router.push(leaderRef(l))
                } label: {
                    HStack(spacing: 10.5) {
                        BoxHeadshot(url: l.photo, jersey: nil, color: color).frame(width: 32.5, height: 32.5).scaleEffect(36 / 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.name).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                            Text(l.title).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.mist).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        Text(l.value).font(.num(l.value.count > 8 ? 13 : 18, .heavy)).foregroundStyle(DS.pearl).lineLimit(2)
                            .multilineTextAlignment(.trailing).minimumScaleFactor(0.7)
                    }
                    .padding(.vertical, 5.5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
            }
        }
        .card()
    }

    /// Build 42 (owner 14:34): the shared injuries look (Injuries42.swift), worst status first, return date in words.
    private func injuries(_ h: TeamHub) -> some View {
        let list = h.injuries.sorted { InjuryStatus.from($0.status).severity < InjuryStatus.from($1.status).severity }
        return VStack(alignment: .leading, spacing: 3.5) {
            header(L.s("Injuries"), "cross.case.fill")
            ForEach(list) { i in
                let row = InjuryRow42(name: i.name, position: i.pos, status: InjuryStatus.from(i.status),
                                      what: InjuryText.what([i.part, i.detail].compactMap { $0 }.joined(separator: " · ")),
                                      back: InjuryText.back(i.returnDate)) {
                    BoxHeadshot(url: i.photo, jersey: nil, color: color)
                }
                if let a = i.athleteId, !a.isEmpty {
                    PlayerLink(ref: PlayerRef(leagueKey: leagueKey, athleteId: a, name: i.name, photo: i.photo)) { row }
                } else { row }
            }
            InjuryLegend(statuses: list.map { InjuryStatus.from($0.status) })
        }
        .card()
    }

    @ViewBuilder private func moves(_ h: TeamHub) -> some View {
        let cards = h.recentMoves
        if !cards.isEmpty {
            // b43 (owner IMG_9213): cards with date, type chip, player faces and the other team's crest.
            VStack(alignment: .leading, spacing: 7.5) {
                header(L.s("Transactions"), "arrow.left.arrow.right")
                MovesList43(moves: cards, leagueKey: leagueKey, color: color, first: 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        } else {
            movesPlain(h)
        }
    }

    private func movesPlain(_ h: TeamHub) -> some View {
        VStack(alignment: .leading, spacing: 7.5) {
            header(L.s("Transactions"), "arrow.left.arrow.right")
            ForEach(h.transactions.prefix(8)) { m in
                VStack(alignment: .leading, spacing: 2) {
                    if let s = m.date, let d = MCDate.parse(s) { Text(GameText.shortDate(d)).font(.num(12, .bold)).foregroundStyle(DS.slate) }
                    Text(m.text).font(.system(size: TypeScale.snap(12), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 3.5)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    static let day: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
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
    /// b40: the first 12 moves per side, then "Show all".
    @State private var all = false
    private var c: TeamCentre? { CentreStore.shared.team(leagueKey, teamName) }

    var body: some View {
        VStack(spacing: 10.5) {
            Segmented(items: [true, false], selection: $incoming) { $0 ? L.s("Players in") : L.s("Players out") }
            if let c {
                let list = (c.transfers ?? []).filter { $0.incoming == incoming }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
                if list.isEmpty {
                    EmptyCard(title: L.s("No moves yet")).card()
                } else {
                    let shown = all ? list : Array(list.prefix(12))
                    VStack(spacing: 0) {
                        ForEach(shown) { t in
                            row(t)
                            if t.id != shown.last?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        }
                        if !all, list.count > 12 { ShowAllButton(more: list.count - 12) { all = true } }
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
    /// Build 19 (owner): fixed columns, one line each, nothing wraps. Left: photo | name / position · "Joined <date>".
    /// Right (right-aligned): fee / From|To crest club / "Until <year>". Fields the feed lacks are left out.
    private func row(_ t: TeamTransfer) -> some View {
        HStack(alignment: .center, spacing: 9) {
            Button {
                guard !t.playerId.isEmpty else { return }
                router.push(PlayerRef(leagueKey: leagueKey, athleteId: "fm" + t.playerId, name: t.name, fmId: t.playerId, photo: t.photo))
            } label: {
                HStack(spacing: 9) {
                    BoxHeadshot(url: t.photo, jersey: nil, color: color).scaleEffect(40 / 28).frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.name).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1).truncationMode(.tail)
                        let line2 = [t.position.flatMap { $0.isEmpty ? nil : $0 },
                                     t.date.map { L.f(t.incoming ? "Joined %@" : "Left %@", Self.fullDate($0)) }].compactMap { $0 }.joined(separator: " · ")
                        if !line2.isEmpty {
                            Text(line2).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.85)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableRowStyle())
            .layoutPriority(1)
            VStack(alignment: .trailing, spacing: 3.0) {
                Text(t.feeText).font(.num(15, .heavy)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(t.loan ? Color(red: 0.55, green: 0.7, blue: 1) : t.free ? Theme.secondary : Theme.gold)
                if !t.club.isEmpty {
                    Button { Links.team(t.club, leagueKey: nil, fmId: t.clubId, crest: t.crest, store: store, router: router) } label: {
                        HStack(spacing: 3.5) {
                            Text(t.incoming ? L.s("From") : L.s("To")).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate)
                            TeamLogo(url: t.crest, size: 13.5, fallbackText: String(t.club.prefix(3)))
                            Text(Self.shortClub(t.club)).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1).truncationMode(.tail)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())
                }
                if let y = t.until.flatMap({ Int($0.prefix(4)) }) {
                    Text(L.f("Until %@", Self.year(y))).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
                }
            }
            .frame(width: 115.5, alignment: .trailing)
        }
        .padding(.vertical, 7.5)
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = L.isArabic ? Locale(identifier: "ar_IQ") : (L.language.resolved == .english ? Locale(identifier: "en_GB") : L.language.locale)
        f.setLocalizedDateFormatFromTemplate("dMMMyyyy")
        return f
    }()
    static func fullDate(_ d: Date) -> String { dateFmt.string(from: d) }
    static func year(_ y: Int) -> String {
        let f = NumberFormatter(); f.usesGroupingSeparator = false
        f.locale = L.isArabic ? Locale(identifier: "ar_IQ") : (L.language.resolved == .english ? Locale(identifier: "en_GB") : L.language.locale)
        return f.string(from: NSNumber(value: y)) ?? String(y)
    }
    /// "Brighton & Hove Albion" -> "Brighton": the first word(s) up to 14 characters, never the suffixes.
    static func shortClub(_ n: String) -> String {
        guard n.count > 14 else { return n }
        let drop: Set<String> = ["FC", "AFC", "CF", "SC", "&", "and"]
        var out = ""
        for w in n.split(separator: " ").map(String.init) where !drop.contains(w) {
            let next = out.isEmpty ? w : out + " " + w
            if next.count > 14 { break }
            out = next
        }
        return out.isEmpty ? String(n.prefix(14)) : out
    }
}


/// b35 (owner: never contradict the Overview): a US team's Transfers tab — the same league transactions (signed,
/// waived, traded) its Stats hub lists, in full, newest first.
struct TeamMovesTab: View {
    let leagueKey: String
    let teamId: String
    let color: Color
    @State private var gaveUp = false
    private var hub: TeamHub? { TeamHubStore.shared.hub(leagueKey, teamId) }

    var body: some View {
        Group {
            if let h = hub, !h.recentMoves.isEmpty {
                // b43 (owner IMG_9213): the shared move cards, last 6 months, newest first.
                VStack(alignment: .leading, spacing: 7.5) {
                    HStack(spacing: 7.5) {
                        I20Icon("arrow.left.arrow.right", size: 13.5, weight: .bold).foregroundStyle(color)
                        Text(L.s("Transactions")).font(.rounded(17, .bold))
                    }
                    MovesList43(moves: h.recentMoves, leagueKey: leagueKey, color: color, first: 15)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            } else if let h = hub, !h.transactions.isEmpty {
                VStack(alignment: .leading, spacing: 7.5) {
                    HStack(spacing: 7.5) {
                        I20Icon("arrow.left.arrow.right", size: 13.5, weight: .bold).foregroundStyle(color)
                        Text(L.s("Transactions")).font(.rounded(17, .bold))
                    }
                    ForEach(h.transactions) { m in
                        VStack(alignment: .leading, spacing: 2) {
                            if let s = m.date, let d = MCDate.parse(s) { Text(GameText.shortDate(d)).font(.num(12, .bold)).foregroundStyle(DS.slate) }
                            Text(m.text).font(.system(size: TypeScale.snap(13), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 3.5)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            } else if hub == nil && !gaveUp {
                SkeletonCard(lines: 4)
            }
        }
        .task(id: teamId) { await TeamHubStore.shared.load(leagueKey, teamId) }
        .task(id: teamId) { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { gaveUp = true } }
    }
}
