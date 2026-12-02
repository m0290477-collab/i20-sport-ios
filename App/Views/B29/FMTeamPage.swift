import SwiftUI

// Build 29 (owner item 9): every club has a page. A club the app's own leagues don't carry (a career club in Serie C,
// a transfer club abroad, a table row of a lower division) opens this generic page by the free data's team id:
// crest, league, coach, squad, last / next games, its table and ground — only what the data has, nothing invented.
// Data: relay `GET /pp/team?id=` (server/b29ids.js).

struct FMTeamRef: Hashable {
    let id: String
    let name: String
    var crest: URL? = nil
    var colorHex: String? = nil
}

@MainActor enum FMTeamCache {
    private(set) static var items: [String: J] = [:]
    /// b40 (audit): first-seen order, so the cache keeps the newest 30 clubs (it grew for the whole session).
    private static var order: [String] = []
    static func store(_ id: String, _ j: J) {
        if items[id] == nil { order.append(id) }
        items[id] = j
        while order.count > 30 { items[order.removeFirst()] = nil }
    }
}

struct FMTeamPage: View {
    let ref: FMTeamRef
    @State private var j: J?
    @State private var failed = false
    /// Perf-rocket3: one shared formatter for the games lists (the MCDate pattern — set up once, never
    /// mutated after). Every row used to allocate a fresh ISO8601DateFormatter on each body pass.
    nonisolated(unsafe) private static let isoDate = ISO8601DateFormatter()

    init(ref: FMTeamRef) {
        self.ref = ref
        // b39: memory, else the club's saved page (first frame filled; refreshed silently below).
        _j = State(initialValue: FMTeamCache.items[ref.id] ?? PP.peek("pp/team", ["id": ref.id]))
    }
    @MainActor private static var refreshed: Set<String> = []

    /// The colour the link knew wins, so the page never changes colour when its data lands (item 8 rule).
    private var tint: Color { Color(hex: ref.colorHex ?? j?["color"].string, fallback: Color(white: 0.16)) }
    private var crest: URL? { ref.crest ?? j?["crest"].url }
    private var name: String { j?["name"].string.flatMap { $0.isEmpty ? nil : $0 } ?? ref.name }

    var body: some View {
        ScrollView {
            VStack(spacing: 12.5) {
                hero
                if let j {
                    if let c = j["coach"]["id"].string, let n = j["coach"]["name"].string, !n.isEmpty { coachRow(id: c, name: n) }
                    games(j["last"].array, title: L.s("Last games"), symbol: "clock.arrow.circlepath")
                    games(j["next"].array, title: L.s("Upcoming"), symbol: "calendar")
                    table(j["table"])
                    squad(j["squad"].array)
                    venue(j["venue"])
                    if j["squad"].array.isEmpty && j["last"].array.isEmpty && j["next"].array.isEmpty && j["table"]["rows"].array.isEmpty {
                        EmptyCard(title: L.s("No stats yet")).card()
                    }
                } else if failed {
                    EmptyCard(title: L.s("No stats yet")).card()
                } else {
                    PPSkeleton(retry: { Task { await load() } })
                }
            }
            .padding(.horizontal, 10.5).padding(.top, 50.5).padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(ScreenBackground(tint: tint).ignoresSafeArea())
        .pageChrome(title: ref.name, crest: ref.crest)   // b37: shared collapsing top bar
        .task { if j == nil || !Self.refreshed.contains(ref.id) { await load() } }
        .task(id: j != nil) {
            // Item 7: the squad's first players are read ahead while the page is on screen.
            guard let j else { return }
            try? await Task.sleep(for: .milliseconds(600))
            await PlayerLoader.warm(j["squad"].array.flatMap { $0["players"].array }.compactMap(playerRef), limit: 12)
        }
    }

    private func load() async {
        if let r = await PP.get("pp/team", ["id": ref.id]), r["name"].string != nil {
            Self.refreshed.insert(ref.id)
            FMTeamCache.store(ref.id, r)
            if FMTeamCache.items.count > 40 { FMTeamCache.items = [ref.id: r] }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { j = r }
        } else if j == nil { failed = true }   // b39: a failed refresh keeps the saved page on screen
    }

    private func playerRef(_ p: J) -> PlayerRef? {
        guard let pid = p["id"].string, let pn = p["name"].string else { return nil }
        return PlayerRef(leagueKey: "soccer/fm", athleteId: "fm" + pid, name: pn, fmId: pid, photo: p["photo"].url,
                         tint: tint, team: name, teamLogo: crest, shirt: p["shirt"].string, position: p["pos"].string)
    }

    // MARK: parts

    private var hero: some View {
        let league = [j?["league"]["name"].string, j?["country"].string].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(spacing: 14.5) {
            TeamLogo(url: crest, size: 58, fallbackText: String(ref.name.prefix(3)))
                .frame(width: 74, height: 74)
                .background(Circle().fill(DS.s1))
                .overlay(Circle().strokeBorder(DS.hairline))
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.rounded(26, .heavy)).lineLimit(2).minimumScaleFactor(0.7)
                // Reserved line: the league arrives with the data without moving the header.
                Text(league.isEmpty ? " " : league).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(16.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 25.5, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.12)], startPoint: .topTrailing, endPoint: .bottomLeading))
        )
        .clipShape(RoundedRectangle(cornerRadius: 25.5, style: .continuous))
        .glassCard(radius: 25.5)
    }

    private func coachRow(id: String, name coach: String) -> some View {
        NavigationLink(value: InfoRef.coach(MCCoach(id: id, name: coach, age: nil, country: nil), team: name, teamLogo: crest, colorHex: ref.colorHex ?? j?["color"].string)) {
            HStack(spacing: 10.5) {
                PPFace(urls: [URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png")].compactMap { $0 }, name: coach, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L.s("Coach")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(coach).font(.rounded(16, .bold)).foregroundStyle(DS.pearl).lineLimit(1)
                }
                Spacer()
                Image(systemName: L.isArabic ? "chevron.left" : "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.tertiary)
            }
            .padding(14.5).contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
        .glassCard(radius: 19.5)
    }

    /// b40: each games list opens with its first 8; "Show all" lists the rest (keyed by the card's title).
    @State private var gamesOpen: Set<String> = []

    @ViewBuilder private func games(_ all: [J], title: String, symbol: String) -> some View {
        if !all.isEmpty {
            let open = gamesOpen.contains(title)
            let list = open ? all : Array(all.prefix(8))
            PPCard(symbol: symbol, title: title) {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.offset) { i, g in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        let date = g["date"].string.flatMap { Self.isoDate.date(from: $0) }
                        let oppId = g["opponentId"].string ?? ""
                        let row = HStack(spacing: 10.5) {
                            TeamLogo(url: g["opponentCrest"].url, size: 24, fallbackText: String((g["opponent"].string ?? "").prefix(3)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text((g["home"].bool == false ? "@ " : "") + (g["opponent"].string ?? "")).font(.rounded(15, .bold)).lineLimit(1)
                                Text([date.map { GameText.shortDate($0) }, g["tournament"].string].compactMap { $0 }.joined(separator: " · "))
                                    .font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(g["score"].string ?? date.map { GameText.time($0) } ?? "").font(.num(16, .heavy)).monospacedDigit()
                                .environment(\.layoutDirection, .leftToRight)
                        }
                        .frame(minHeight: 43.5).contentShape(Rectangle())
                        if oppId.isEmpty { row } else {
                            NavigationLink(value: FMTeamRef(id: oppId, name: g["opponent"].string ?? "", crest: g["opponentCrest"].url)) { row }
                                .buttonStyle(PressableRowStyle())
                        }
                    }
                    if !open, all.count > 8 {
                        Rectangle().fill(Theme.hairline).frame(height: 1)
                        ShowAllButton(more: all.count - 8) { gamesOpen.insert(title) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func table(_ t: J) -> some View {
        let rows = t["rows"].array
        if !rows.isEmpty {
            PPCard(symbol: "list.number", title: t["league"].string ?? L.s("Table")) {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                        let me = r["me"].bool == true
                        let line = HStack(spacing: 9) {
                            Text(r["rank"].string ?? "\(i + 1)").font(.num(13, .bold)).foregroundStyle(Theme.secondary).frame(width: 22, alignment: .leading)
                            TeamLogo(url: r["crest"].url, size: 19.5, fallbackText: "")
                            Text(r["name"].string ?? "").font(.rounded(14, me ? .heavy : .semibold)).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(r["played"].string ?? "").font(.num(13, .medium)).foregroundStyle(Theme.tertiary).frame(width: 26, alignment: .trailing)
                            Text(r["gd"].int.map { $0 > 0 ? "+\($0)" : "\($0)" } ?? "").font(.num(13, .medium)).foregroundStyle(Theme.tertiary).frame(width: 34, alignment: .trailing)
                            Text(r["pts"].string ?? "").font(.num(14, .heavy)).frame(width: 30, alignment: .trailing)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                        .padding(.vertical, 6.5).padding(.horizontal, 4)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(me ? tint.opacity(0.28) : .clear))
                        .contentShape(Rectangle())
                        if me || (r["id"].string ?? "").isEmpty { line } else {
                            NavigationLink(value: FMTeamRef(id: r["id"].string ?? "", name: r["name"].string ?? "", crest: r["crest"].url)) { line }
                                .buttonStyle(PressableRowStyle())
                        }
                    }
                }
            }
        }
    }

    /// b39 (owner: club pages heavy): the squad opens with its first 12 players; "Show all" lists the rest.
    @State private var squadAll = false
    private static let squadFirst = 12

    @ViewBuilder private func squad(_ groups: [J]) -> some View {
        if !groups.isEmpty {
            let total = groups.reduce(0) { $0 + $1["players"].array.count }
            let shown = ShowAll.groups(groups.map { ($0, $0["players"].array) }, first: Self.squadFirst, all: squadAll)
            PPCard(symbol: "person.3.fill", title: L.s("Squad")) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, pair in
                        let grp = pair.0
                        Text(L.s(grp["group"].string ?? "Squad")).overlineStyle().padding(.top, 9).padding(.bottom, 4.5)
                        ForEach(Array(pair.1.enumerated()), id: \.offset) { _, p in
                            if let r = playerRef(p), let pn = p["name"].string {
                                PlayerLink(ref: r) {
                                    HStack(spacing: 10.5) {
                                        PPFace(urls: [p["photo"].url].compactMap { $0 }, name: pn, size: 32.5)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(pn).font(.rounded(15, .semibold)).foregroundStyle(DS.pearl).lineLimit(1)
                                            Text([p["pos"].string, p["country"].string, p["age"].int.map { L.f("age %d", $0) }].compactMap { $0 }.joined(separator: " · "))
                                                .font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary).lineLimit(1)
                                        }
                                        Spacer()
                                        if let s = p["shirt"].string { Text("#\(s)").font(.rounded(15, .bold)).foregroundStyle(Theme.secondary) }
                                    }
                                    .padding(.vertical, 6).contentShape(Rectangle())
                                }
                            }
                        }
                    }
                    if !squadAll, total > Self.squadFirst {
                        ShowAllButton(more: total - Self.squadFirst) { squadAll = true }
                    }
                }
            }
        }
    }

    @ViewBuilder private func venue(_ v: J) -> some View {
        if let n = v["name"].string, !n.isEmpty {
            PPCard(symbol: "building.columns.fill", title: L.s("Stadium")) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(n).font(.rounded(16, .bold))
                    let sub = [v["city"].string, v["capacity"].int.map { NumberFormatter.localizedString(from: NSNumber(value: $0), number: .decimal) }].compactMap { $0 }.joined(separator: " · ")
                    if !sub.isEmpty { Text(sub).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
