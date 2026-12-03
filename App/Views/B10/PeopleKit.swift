import SwiftUI

// MARK: - Build 10 people pages: shared kit (data loading, links, hero, chips, rows)
//
// Data comes from the relay's /pp routes (one call per page, cached there). Nothing names a source.
// Dates of birth and contract ends arrive as date-only strings ("1990-11-07") and are shown as written:
// parsed and formatted in UTC, never shifted into the phone's zone (the old one-day-early bug).

extension Notification.Name {
    /// b39: a people page's saved answer was refreshed in the background (object = the page's id).
    static let i20PeopleFresh = Notification.Name("i20PeopleFresh")
}

enum PP {
    static func get(_ path: String, _ q: [String: String]) async -> J? {
        // Perf-rocket: two attempts, not three. RelayClient.get already retries a busy (503) relay up to 4 times
        // with its own back-off inside each attempt, so a third outer attempt only stretched the failure path of
        // every people page (player / team / coach) by another relay round trip plus a 1.2 s sleep; the success
        // path is unchanged.
        for attempt in 0..<2 {
            if let j = await RelayClient.shared.get(path, q, timeout: 10), j.exists, j["error"].string == nil {
                save(path, q, j)
                return j
            }
            if attempt == 0 { try? await Task.sleep(for: .milliseconds(500)) }
        }
        return nil
    }

    // MARK: b39 (owner: player / club pages slow to open) — every /pp answer is kept on disk per id, so the next open
    // (this session or after a relaunch) draws the page from it in the first frame and refreshes it silently.

    static func diskKey(_ path: String, _ q: [String: String]) -> String {
        "pp|" + path + "|" + q.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value }.joined(separator: "&")
    }
    @MainActor private static var memo: [String: J] = [:]
    @MainActor private static var memoMiss: Set<String> = []
    /// b40 (audit): insertion order for `memo`, so a long session keeps the newest 120 answers instead of every
    /// player / club / coach page ever opened (each is a full relay answer).
    @MainActor private static var memoOrder: [String] = []
    @MainActor private static func memoPut(_ k: String, _ j: J) {
        if memo[k] == nil { memoOrder.append(k) }
        memo[k] = j
        memoMiss.remove(k)
        while memoOrder.count > 120 { memo[memoOrder.removeFirst()] = nil }
    }

    /// The last saved answer (any age), synchronous: memory first, then the disk copy (read once per session).
    @MainActor static func peek(_ path: String, _ q: [String: String]) -> J? {
        if LegalData.relayBlocked(path) { return nil }   // build 45
        let k = diskKey(path, q)
        if let j = memo[k] { return j }
        if memoMiss.contains(k) { return nil }
        guard let raw = DiskCache.peekRaw(k), let j = try? J(data: raw.data), j.exists, j["error"].string == nil else {
            memoMiss.insert(k); return nil
        }
        memoPut(k, j)
        return j
    }

    private static func save(_ path: String, _ q: [String: String], _ j: J) {
        let k = diskKey(path, q)
        Task { @MainActor in memoPut(k, j) }
        Task.detached(priority: .utility) {
            guard let raw = j.raw, JSONSerialization.isValidJSONObject(raw),
                  let d = try? JSONSerialization.data(withJSONObject: raw) else { return }
            DiskCache.writeRaw(d, key: k)
        }
    }

    private static let dayIn: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    /// "1990-11-07" → Date at UTC midnight (format it with `dayText`, which is also UTC).
    static func day(_ s: String?) -> Date? { s.flatMap { dayIn.date(from: String($0.prefix(10))) } }
    static func dayText(_ d: Date, year: Bool = true) -> String {
        let f = DateFormatter(); f.locale = L.language.locale; f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate(year ? "d MMM yyyy" : "d MMM")
        return f.string(from: d)
    }
    /// "June 2029" in the app's language (date-only field, so UTC).
    static func monthYear(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = L.language.locale; f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return f.string(from: d)
    }
    static func age(_ born: Date?) -> Int? {
        guard let born else { return nil }
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        return c.dateComponents([.year], from: born, to: Date()).year
    }
    /// Perf-rocket3: shared formatters (the MCDate pattern — set up once, never mutated after, so the
    /// parses stay thread-safe). PP.iso runs inside row bodies across the people pages, sometimes twice
    /// for the same row, and an ISO8601DateFormatter allocation per call was pure body cost.
    nonisolated(unsafe) private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    nonisolated(unsafe) private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()
    static func iso(_ s: String?) -> Date? {
        guard let s else { return nil }
        return isoFrac.date(from: s) ?? isoPlain.date(from: s)
    }
    static func year(_ s: String?) -> String? { s.map { String($0.prefix(4)) } }

    /// FotMob competition id → our league key (for links from people pages).
    static let fmLeagues: [String: String] = ["47": "soccer/eng.1", "87": "soccer/esp.1", "55": "soccer/ita.1", "54": "soccer/ger.1", "53": "soccer/fra.1",
        "42": "soccer/uefa.champions", "73": "soccer/uefa.europa", "130": "soccer/usa.1", "536": "soccer/ksa.1", "57": "soccer/ned.1", "61": "soccer/por.1",
        "48": "soccer/eng.2", "230": "soccer/mex.1", "132": "soccer/eng.fa", "133": "soccer/eng.league_cup"]
    static func leagueKey(named name: String?) -> String? {
        guard let n = name.map(SearchIndex.fold), !n.isEmpty else { return nil }
        return LeagueCatalog.all.first { SearchIndex.fold($0.name(.english)) == n }?.key
    }
}

/// Opens a team or a game from a name/date (people pages carry free-data ids, the app's pages use the scoreboard's).
@MainActor
enum Links {
    /// Build 29 (item 9): the free data's team id inside one of its crest URLs (…/teamlogo/<id>.png).
    static func fmTeamId(crest: URL?) -> String? {
        guard let s = crest?.absoluteString, let r = s.range(of: #"teamlogo/(\d+)(_[a-z]+)?\.png"#, options: .regularExpression) else { return nil }
        let id = s[r].dropFirst("teamlogo/".count).prefix { $0.isNumber }
        return id.isEmpty ? nil : String(id)
    }

    /// A club row from the free data can open a page when it carries the data's team id (directly or in its crest).
    /// Rows without one are drawn as plain text (no chevron, no tap) rather than as links that dead-end.
    static func canOpenTeam(fmId: String?, crest: URL?) -> Bool {
        (fmId.map { !$0.isEmpty && $0.allSatisfy(\.isNumber) } ?? false) || fmTeamId(crest: crest) != nil
    }

    /// Opens a club: our own team page when one of our leagues has it (by name), else — build 29, item 9 — the
    /// generic club page by the free data's team id (`fmId`, or the id inside its crest URL), so every club the data
    /// knows opens a page. Only a club with neither ends on the "not available" note.
    static func team(_ name: String?, leagueKey: String?, fmId: String? = nil, crest: URL? = nil, store: DataStore, router: Router) {
        guard let name, !name.isEmpty else { return }
        let fid = (fmId.flatMap { $0.isEmpty || !$0.allSatisfy(\.isNumber) ? nil : $0 }) ?? fmTeamId(crest: crest)
        Haptics.tap()
        Task { @MainActor in
            if let k = leagueKey, store.teams[k] == nil { await store.loadTeams(k) }
            let f = SearchIndex.fold(name)
            @MainActor func find() -> TeamInfo? {
                let pools = (leagueKey.flatMap { store.teams[$0] } ?? []) + store.teams.values.flatMap { $0 }
                return pools.first { SearchIndex.fold($0.name) == f || SearchIndex.fold($0.shortName) == f }
                    ?? pools.first { let a = SearchIndex.fold($0.name); return a.count > 3 && (a.contains(f) || f.contains(a)) }
            }
            var hit = find()
            if hit == nil {
                // Clubs from the free football data (transfers, careers): look through the followed and the big leagues.
                let big = ["soccer/eng.1", "soccer/esp.1", "soccer/ita.1", "soccer/ger.1", "soccer/fra.1", "soccer/por.1", "soccer/ned.1",
                           "soccer/usa.1", "soccer/ksa.1", "soccer/tur.1", "soccer/eng.2", "soccer/bra.1", "soccer/sco.1", "soccer/bel.1"]
                let keys = (store.prefs.followedLeagues.filter { $0.hasPrefix("soccer/") } + big).filter { store.teams[$0] == nil }
                await withTaskGroup(of: Void.self) { g in for k in Set(keys).prefix(18) { g.addTask { await store.loadTeams(k) } } }
                hit = find()
            }
            if let hit { router.push(TeamRef(leagueKey: hit.leagueKey, teamId: hit.id)) }
            else if let fid { router.push(FMTeamRef(id: fid, name: name, crest: crest)) }
            else { ToastCenter.shared.show(L.s("Team page not available yet"), symbol: "shield.lefthalf.filled", anchor: .center) }
        }
    }

    /// The game of `team` vs `opponent` on `date` (±1 day): pushed as a game page.
    static func game(date: Date?, team: String?, opponent: String?, leagueKey: String?, store: DataStore, router: Router) {
        guard let date, let opponent else { return }
        Haptics.tap()
        Task {
            let keys = [leagueKey].compactMap { $0 } + store.prefs.homeLeagues.filter { $0.hasPrefix("soccer/") && $0 != leagueKey }.prefix(6)
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd"
            let o = SearchIndex.fold(opponent), t = team.map(SearchIndex.fold)
            func ok(_ c: Competitor) -> Bool { let n = SearchIndex.fold(c.name), s = SearchIndex.fold(c.shortName); return n.contains(o) || o.contains(n) || s == o }
            for k in keys {
                for off in [0, -1, 1] {
                    let d = f.string(from: date.addingTimeInterval(Double(off) * 86400))
                    guard let sb = try? await ESPNClient.shared.scoreboardOne(k, dates: d) else { continue }
                    if let g = sb.games.first(where: { g in g.competitors.contains(where: ok) && (t == nil || g.competitors.contains { c in let n = SearchIndex.fold(c.name); return n.contains(t!) || t!.contains(n) || SearchIndex.fold(c.shortName) == t! }) }) {
                        router.push(g); return
                    }
                }
            }
            ToastCenter.shared.show(L.s("Game page not available"), symbol: "sportscourt.fill", anchor: .center)
        }
    }
}

/// Round face photo with a soft ring (face-aware framing comes from CachedImage .fill/.top).
struct PPFace: View {
    let urls: [URL]
    let name: String
    var size: CGFloat = 39.5
    var ring: Color = Color.white.opacity(0.25)
    var body: some View {
        // b39: decoded at the size it is drawn from the first frame (was measured after layout, so even a photo already
        // in memory waited a frame or two and popped in).
        CachedImage(urls: urls, contentMode: .fill, fillAlignment: .top, maxPixel: ImageCache.pixels(forSide: size)) {
            Circle().fill(LinearGradient(colors: [ring.opacity(0.6), DS.s3], startPoint: .top, endPoint: .bottom))
                .overlay(Text(PlayerAvatar.initials(name)).font(.rounded(size / DS.k * 0.34, .heavy)).foregroundStyle(.white.opacity(0.9)))
        }
        .frame(width: size, height: size)
        .background(Circle().fill(DS.s2))
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(ring, lineWidth: max(1.5, size / 40)))
        .accessibilityHidden(true)
    }
}

/// Glass chip used in heroes ("🇪🇸 Spain", "36 · born 7 Nov 1990").
struct PPChip: View {
    let text: String
    var flag: URL? = nil
    var body: some View {
        HStack(spacing: 5.5) {
            if let flag { CachedImage(flag, contentMode: .fill) { Color.white.opacity(0.2) }.frame(width: 16.5, height: 16.5).clipShape(Circle()) }
            Text(text).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 10).frame(height: 27)
        .i20Glass(Capsule())
    }
}

/// Simple wrapping layout for chips.
struct FlowRow: Layout {
    var spacing: CGFloat = 7.5
    /// b41 (owner IMG_9187): rows start at this screen edge (under a card's left / right team); nil = the language's
    /// reading start, as before.
    var edge: HorizontalEdge? = nil
    /// b41: a chip wider than the row is offered the row's width (its text wraps inside it) instead of running past
    /// the card's edge and being cut.
    private func size(_ s: LayoutSubview, _ w: CGFloat) -> CGSize {
        let ideal = s.sizeThatFits(.unspecified)
        guard ideal.width > w, w > 0 else { return ideal }
        return s.sizeThatFits(ProposedViewSize(width: w, height: nil))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for s in subviews {
            let z = size(s, w)
            if x > 0, x + z.width > w { x = 0; y += row + spacing; row = 0 }
            x += z.width + spacing; row = max(row, z.height)
        }
        return CGSize(width: w, height: y + row)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        let fromRight = edge.map { $0 == .trailing } ?? L.isArabic
        for s in subviews {
            let z = size(s, b.width)
            if x > 0, x + z.width > b.width { x = 0; y += row + spacing; row = 0 }
            let px = fromRight ? b.maxX - x - z.width : b.minX + x
            s.place(at: CGPoint(x: px, y: b.minY + y), proposal: ProposedViewSize(z))
            x += z.width + spacing; row = max(row, z.height)
        }
    }
}

/// Card shell for every people-page section: glass card, icon + title + quiet trailing line.
struct PPCard<Content: View>: View {
    let symbol: String
    let title: String
    var trailing: String? = nil
    var tint: Color = DS.mint
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10.5) {
            // A long trailing note goes on its own line under the title, so the title never truncates (build 10).
            let longNote = (trailing?.count ?? 0) > 18
            HStack(spacing: 9) {
                I20Icon(symbol, size: 15.0, weight: .bold).foregroundStyle(tint)
                Text(title).font(.rounded(19, .heavy)).lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                Spacer(minLength: 6)
                if let trailing, !longNote { Text(trailing).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75) }
            }
            if let trailing, longNote {
                Text(trailing).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(2)
                    .padding(.top, -6)
            }
            content()
        }
        .padding(14.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 23.5)
    }
}

/// One "last games" row: date · crest + opponent (H/A, extra) · score · trailing pill. Taps open the game.
struct PPGameRow: View {
    let date: Date?
    let crest: URL?
    let opponent: String
    var home: Bool? = nil
    var extra: String? = nil
    let score: String
    var pill: (String, Color)? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Text(date.map { $0.formatted(.dateTime.day().month(.abbreviated).locale(L.language.locale)) } ?? "").font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary)
                    .frame(width: 46.5, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                TeamLogo(url: crest, size: 23.5, fallbackText: String(opponent.prefix(3)))
                VStack(alignment: .leading, spacing: 1) {
                    // Build 13: the opponent is dimmed when it lost (the score reads "ours–theirs").
                    let opp = ResultTone.pair(text: score).1
                    Text(opponent).font(.rounded(16, opp == .loss ? .semibold : .bold)).lineLimit(1).minimumScaleFactor(0.8).opacity(opp.opacity)
                    let sub = [home.map { $0 ? L.s("Home") : L.s("Away") }, extra].compactMap { $0 }.joined(separator: " · ")
                    if !sub.isEmpty { Text(sub).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1) }
                }
                Spacer(minLength: 6)
                ToneScore(text: score, size: 15.0)
                if let pill {
                    Text(pill.0).font(.num(14, .heavy)).foregroundStyle(.black).frame(minWidth: 34.5).padding(.vertical, 3.5)
                        .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(pill.1))
                }
            }
            .frame(minHeight: 41.5).contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }

    static func ratingColor(_ r: Double) -> Color {
        switch r {
        case 8...: Color(red: 0.25, green: 0.55, blue: 1.0)
        case 7..<8: Color(red: 0.30, green: 0.85, blue: 0.45)
        case 6..<7: Color(red: 0.98, green: 0.78, blue: 0.25)
        default: Color(red: 1.0, green: 0.42, blue: 0.35)
        }
    }
}

/// A number tile with a plain label.
struct PPTile: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3.0) {
            Text(label).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(2).minimumScaleFactor(0.8)
            Text(value).font(.num(24, .heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, minHeight: 57.5, alignment: .topLeading)
        .padding(10.5)
        .background(RoundedRectangle(cornerRadius: 14.5, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

/// Our own trophy tile (illustrated cup, never an official trophy design).
struct PPTrophy: View {
    let name: String
    let years: String
    var count: Int = 1
    var body: some View {
        VStack(spacing: 4.5) {
            ZStack(alignment: .topTrailing) {
                // Build 11: the real trophy's photo on its dark tile; our icon when there is no free photo.
                if let asset = TrophyPhotos.asset(for: name) {
                    Image(asset).resizable().scaledToFill()
                        .frame(width: 57.5, height: 57.5)
                        .clipShape(RoundedRectangle(cornerRadius: 12.5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12.5, style: .continuous).strokeBorder(Theme.gold.opacity(0.22), lineWidth: 0.7))
                        .accessibilityHidden(true)
                } else {
                    I20Icon("trophy.fill", size: 23.5, weight: .bold).foregroundStyle(LinearGradient(colors: [Theme.gold, Color(red: 0.8, green: 0.6, blue: 0.2)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 57.5, height: 57.5)
                        .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color(red: 21/255, green: 25/255, blue: 27/255)))
                }
                if count > 1 { Text("×\(count)").font(.num(11, .heavy)).padding(.horizontal, 4.5).padding(.vertical, 1).background(Capsule().fill(Color.black.opacity(0.75))).offset(x: 7.5, y: -4.5) }
            }
            Text(L.s(name)).font(.rounded(12, .bold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Text(years).font(.num(11, .semibold)).foregroundStyle(Theme.gold).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 118.5, alignment: .top)
        .padding(.vertical, 7.5).padding(.horizontal, 3.5)
        .background(RoundedRectangle(cornerRadius: 14.5, style: .continuous).fill(Color.white.opacity(0.05)))
    }
    /// "2015/2016" → "16"; several seasons → "11 · 13 · 16" (at most 4, then "+n"). Build 11: only the years are
    /// read from a season label, so "2018 UAE" / "2017 Japan" (Club World Cup hosts) give "17 · 18", never "apan".
    static func years(_ seasons: [String]) -> String {
        func yearsIn(_ s: String) -> [Int] {
            guard let r = try? NSRegularExpression(pattern: "(18|19|20)\\d{2}") else { return [] }
            return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).flatMap { Int(s[$0]) } }
        }
        // A "2015/2016" season ends in its last year; a single year is that year.
        let ends = seasons.compactMap { yearsIn($0).last }.sorted()
        guard !ends.isEmpty else { return seasons.prefix(2).joined(separator: " · ") }
        if ends.count == 1 { return String(ends[0]) }
        let ys = ends.map { String(format: "%02d", $0 % 100) }
        return ys.prefix(4).joined(separator: " · ") + (ys.count > 4 ? " +\(ys.count - 4)" : "")
    }
}

/// Career line: crest, team, years, apps.
struct PPCareerRow: View {
    let crest: URL?
    let team: String
    let years: String
    let value: String?
    let unit: String
    /// Nil = the club has no page anywhere: a plain row, not a button.
    let action: (() -> Void)?
    init(crest: URL?, team: String, years: String, value: String?, unit: String, action: (() -> Void)?) {
        self.crest = crest; self.team = team; self.years = years; self.value = value; self.unit = unit; self.action = action
    }
    var body: some View {
        if let action {
            Button(action: action) { rowBody }.buttonStyle(PressableRowStyle())
        } else {
            rowBody
        }
    }
    private var rowBody: some View {
            HStack(spacing: 10.5) {
                TeamLogo(url: crest, size: 27, fallbackText: String(team.prefix(3)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(team).font(.rounded(16, .bold)).lineLimit(1)
                    Text(years).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer()
                if let value {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(value).font(.num(18, .heavy)).monospacedDigit()
                        Text(unit).font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
                    }
                }
            }
            .frame(minHeight: 43.5).contentShape(Rectangle())
    }
}

/// Skeletons for a people page while it loads (capped: the page shows what it has after a few seconds).
struct PPSkeleton: View {
    /// Build 19 (P0: player pages stuck on placeholders): the skeleton never stays more than ~3 s. After that it
    /// gives way to a plain note (and a retry when the page passes one), while loading carries on behind.
    var retry: (() -> Void)? = nil
    /// b36: how long the skeleton may stay (the player page passes a longer window that covers its automatic retry).
    var seconds: Double = 3
    @State private var expired = false
    var body: some View {
        Group {
            if expired {
                EmptyCard(title: L.s("Details aren't available right now"), subtitle: L.s("We'll show them as soon as they arrive."),
                          buttonTitle: retry == nil ? nil : L.s("Try again"), action: retry).card()
            } else {
                VStack(spacing: 10.5) { SkeletonCard(lines: 3); SkeletonCard(lines: 4); SkeletonCard(lines: 3) }
            }
        }
        .task { try? await Task.sleep(for: .seconds(seconds)); expired = true }
    }
}
