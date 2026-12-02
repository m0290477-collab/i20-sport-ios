import SwiftUI
import Charts

// MARK: - Build 10: ONE player profile (approved design P2) for every player in every sport
//
// Soccer: the relay's /pp/player (season story, strengths, form with ratings, radar, shots faced for keepers,
// last games, trophy cabinet, career, estimated value). Other sports: the athlete feed laid out in the same
// visual language (hero, season story from the season line with plain labels, last games, seasons, awards).
// Every crest, name and row taps through. Compare opens as an inline drawer.

struct FMProfile {
    let j: J
    var name: String { j["name"].string ?? "" }
    var id: String { j["id"].string ?? "" }
    var keeper: Bool { j["keeper"].bool == true }
    /// Build 13: keepers and defenders. Clean sheets / goals conceded mean nothing for a midfielder or a forward.
    var defensive: Bool {
        if keeper { return true }
        let txt = [j["position"]["key"].string, j["position"]["label"].string, j["traits"]["title"].string]
            .compactMap { $0?.lowercased() }.joined(separator: " ")
        return ["back", "defender", "keeper", "goalkeeper", "sweeper"].contains { txt.contains($0) }
    }
    /// Team-defence stats only shown for defensive players.
    static func defenceOnly(_ k: String) -> Bool { k.contains("clean_sheet") || k.hasPrefix("goals_conceded") }
    var season: [J] { j["season"].array }
    func item(_ key: String) -> J? { season.first { $0["key"].string == key } }
    func val(_ key: String) -> String? { item(key)?["value"].string }
    func pct(_ key: String) -> Int? { item(key)?["pct"].int }
}

/// One cached profile, in two stages (owner-approved profile split): stage 1 carries what the page's
/// first paint needs (identity + core facts), stage 2 completes it (details + resolved photos).
/// `complete` is the flag the old single tuple could only encode by its presence; an entry is now
/// stored twice — once per stage — and the loader, the page's init seed and its load-skip test all
/// read the staged form.
struct PlayerPageEntry {
    var espn: PlayerProfile?
    var fm: FMProfile?
    var urls: [URL]
    var complete: Bool
}

/// Build 14 (owner: player page blank for ~1 s): profiles seen this session, so a revisit draws in its first frame.
@MainActor enum PlayerPageCache {
    static var items: [String: PlayerPageEntry] = [:]
    /// Perf-rocket: recency order for `items` (oldest first). The old cap wiped the whole cache down to the newest
    /// entry once 80 profiles had been opened, so every revisit after that was a cold network load again; now only
    /// the stalest entries are trimmed and the cap still holds at 80.
    static var order: [String] = []
    static func store(_ id: String, _ v: PlayerPageEntry) {
        items[id] = v
        order.removeAll { $0 == id }
        order.append(id)
        while items.count > 80, let old = order.first, old != id {
            order.removeFirst()
            items[old] = nil
        }
    }
}

/// Build 29 (item 7): one loader for the player page and for read-ahead. A team page warms the players it lists
/// (bounded, low priority, cancelled when it leaves), so a tap usually finds the page's data already in memory; a tap
/// during a read-ahead waits for that same read instead of starting a second one.
@MainActor enum PlayerLoader {
    private static var stage1Tasks: [String: Task<Void, Never>] = [:]
    private static var stage2Tasks: [String: Task<Void, Never>] = [:]
    /// Soccer only: the athlete-feed side-load, started with stage 1 and collected by stage 2 (or by the
    /// stage-1 name fallback). A soccer page no longer waits for its ≈510 KB before painting: the feed
    /// only fills fallback slots there (flag, weight / experience / draft chips, headshot candidate).
    private static var espnWork: [String: Task<PlayerProfile?, Never>] = [:]
    /// Read, found nothing (so the page shows "No stats yet" at once instead of a second try).
    static var empty: Set<String> = []

    /// Stage 1: returns as soon as a stage-1 entry (or a complete one, or a known empty) exists.
    static func get(_ ref: PlayerRef) async {
        if PlayerPageCache.items[ref.id] != nil || empty.contains(ref.id) { return }
        if let t = stage1Tasks[ref.id] { await t.value; return }
        let t = Task { @MainActor in await fetchStage1(ref) }
        stage1Tasks[ref.id] = t
        await t.value
        stage1Tasks[ref.id] = nil
    }

    /// b36 (owner recording 22:10, Awards → player: header + skeletons for seconds, sometimes "Details aren't
    /// available"): a light stage-1 read ahead for rows on screen (Awards winners). No ESPN side-load (that waits for
    /// a tap), never marks a player empty, one read at a time; a tap joins a read already running.
    private static var prefetchQueue: [PlayerRef] = []
    private static var prefetching = false
    static func prefetch(_ ref: PlayerRef) {
        guard !Heat.constrained, PlayerPageCache.items[ref.id] == nil, stage1Tasks[ref.id] == nil,
              !prefetchQueue.contains(where: { $0.id == ref.id }) else { return }
        prefetchQueue.append(ref)
        // b39: rows on screen read ahead (lineups, squads, leaders); only the newest 30 wait in line.
        if prefetchQueue.count > 30 { prefetchQueue.removeFirst(prefetchQueue.count - 30) }
        guard !prefetching else { return }
        prefetching = true
        Task { @MainActor in
            while !prefetchQueue.isEmpty {
                let r = prefetchQueue.removeFirst()
                if PlayerPageCache.items[r.id] != nil { continue }
                if let t = stage1Tasks[r.id] { await t.value; continue }
                let t = Task { @MainActor in await fetchStage1(r, light: true) }
                stage1Tasks[r.id] = t
                await t.value
                stage1Tasks[r.id] = nil
                try? await Task.sleep(for: .milliseconds(150))
            }
            prefetching = false
        }
    }

    /// Stage 2: completes a stage-1 entry in place. No-op when the entry is already complete or the
    /// read is known empty; a page (or a warmer) already finishing the same player is joined, not duplicated.
    static func finish(_ ref: PlayerRef) async {
        if PlayerPageCache.items[ref.id]?.complete == true || empty.contains(ref.id) { return }
        if let t = stage2Tasks[ref.id] { await t.value; return }
        let t = Task { @MainActor in await fetchStage2(ref) }
        stage2Tasks[ref.id] = t
        await t.value
        stage2Tasks[ref.id] = nil
    }

    /// Warms up to `limit` players, one after another with a short gap (relay / source friendly). Stops when the
    /// calling task is cancelled (the list left the screen). Skips Low Power / hot phones. Read-ahead still
    /// warms the COMPLETE profile (both stages), so a tap on a warmed player lands finished, as before.
    static func warm(_ refs: [PlayerRef], limit: Int = 12) async {
        guard !Heat.constrained else { return }
        for r in refs.prefix(limit) {
            if Task.isCancelled { return }
            if PlayerPageCache.items[r.id]?.complete == true || empty.contains(r.id) || stage1Tasks[r.id] != nil { continue }
            await get(r)
            await finish(r)
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    /// b39: the player's last saved profile (soccer, by free-data id) as a stage-1 entry, or nil.
    /// b40: other sports too — the saved bio answer (one small file) as a stage-1 entry.
    static func diskEntry(_ ref: PlayerRef) -> PlayerPageEntry? {
        if !ref.leagueKey.hasPrefix("soccer") {
            guard let core = PlayerService.peekCore(ref) else { return nil }
            var urls: [URL] = []
            if let h = core.headshot { urls.append(h) }
            if urls.isEmpty, let p = ref.photo { urls.append(p) }
            return PlayerPageEntry(espn: core, fm: nil, urls: urls, complete: false)
        }
        guard let id = ref.fmId, let f = PP.peek("pp/player", ["id": id]), f["name"].string != nil else { return nil }
        var urls: [URL] = []
        if let u = f["photo"].url { urls.append(u) }
        if urls.isEmpty, let p = ref.photo { urls.append(p) }
        return PlayerPageEntry(espn: nil, fm: FMProfile(j: f), urls: urls, complete: false)
    }

    /// b39: one silent relay refresh per player per session for a profile drawn from its saved copy; the page
    /// repaints in place when it lands (no skeleton, no fade).
    private static var revalidated: Set<String> = []
    static func revalidate(_ ref: PlayerRef) {
        guard !revalidated.contains(ref.id) else { return }
        if !ref.leagueKey.hasPrefix("soccer") {
            // b40: other sports — one fresh bio read; stage 2 reads the details from their own saved copies
            // (each refreshed in the background when older than 30 minutes).
            revalidated.insert(ref.id)
            Task { @MainActor in
                guard let core = await PlayerService.refreshCore(ref), var e = PlayerPageCache.items[ref.id] else { return }
                if e.complete, let old = e.espn {
                    var c = core; c.seasons = old.seasons; c.gamelog = old.gamelog; c.splits = old.splits; c.awards = old.awards
                    e.espn = c
                } else { e.espn = core }
                if let h = core.headshot, !e.urls.contains(h) { e.urls.insert(h, at: 0) }
                PlayerPageCache.store(ref.id, e)
                NotificationCenter.default.post(name: .i20PeopleFresh, object: ref.id)
            }
            return
        }
        guard let id = ref.fmId else { return }
        revalidated.insert(ref.id)
        Task { @MainActor in
            guard let f = await PP.get("pp/player", ["id": id]), f["name"].string != nil,
                  var e = PlayerPageCache.items[ref.id] else { return }
            e.fm = FMProfile(j: f)
            if let u = f["photo"].url, !e.urls.contains(u) { e.urls.insert(u, at: 0) }
            PlayerPageCache.store(ref.id, e)
            NotificationCenter.default.post(name: .i20PeopleFresh, object: ref.id)
        }
    }

    private static func dedup(_ urls: [URL]) -> [URL] { urls.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    /// Collects the soccer side-load started by stage 1, once.
    private static func takeEspn(_ ref: PlayerRef) async -> PlayerProfile? {
        guard let t = espnWork[ref.id] else { return nil }
        let p = await t.value
        espnWork[ref.id] = nil
        return p
    }

    private static func fetchStage1(_ ref: PlayerRef, light: Bool = false) async {
        let isSoccer = ref.leagueKey.hasPrefix("soccer")
        if isSoccer {
            if !light, !ref.athleteId.hasPrefix("fm"), espnWork[ref.id] == nil {
                espnWork[ref.id] = Task { @MainActor in await PlayerService.load(ref) }
            }
            // b39: a saved answer paints at once; the relay refresh runs behind it (revalidate).
            if let e = diskEntry(ref) { PlayerPageCache.store(ref.id, e); revalidate(ref); return }
            var f: J? = nil
            if let id = ref.fmId { f = await PP.get("pp/player", ["id": id]) }
            if f == nil {
                let idx = SearchIndex.shared.player(named: ref.name, team: nil)
                // Perf-rocket: the on-device index is built from the same source, so when it resolves to the very
                // id that just failed, asking again only repeats a full PP.get retry cycle before the name
                // fallback below can run. A different id is still tried, exactly as before.
                if let id = idx?.id, id != ref.fmId { f = await PP.get("pp/player", ["id": id]) }
            }
            if let f, f["name"].string != nil {
                // Stage 1 paints from the relay answer alone: the profile plus the payload's own photo.
                // The feed profile and the resolved photo list follow in stage 2.
                var urls: [URL] = []
                if let u = f["photo"].url { urls.append(u) }
                if urls.isEmpty, let p = ref.photo { urls.append(p) }
                PlayerPageCache.store(ref.id, PlayerPageEntry(espn: nil, fm: FMProfile(j: f), urls: urls, complete: false))
                revalidated.insert(ref.id)   // b39: just read from the relay — no second read this session
                return
            }
            // No relay answer by id: the name attempt wants the feed's canonical name, so this rarer
            // path stays one-step (exactly the old fetch) and lands complete.
            // b36: a light read-ahead stops here (the tap does the full read); a full read starts the side-load if
            // the read-ahead skipped it.
            if light { return }
            if !ref.athleteId.hasPrefix("fm"), espnWork[ref.id] == nil {
                espnWork[ref.id] = Task { @MainActor in await PlayerService.load(ref) }
            }
            let espnP = await takeEspn(ref)
            if f == nil { f = await PP.get("pp/player", ["name": espnP?.name ?? ref.name, "team": espnP?.team ?? ref.team ?? ""]) }
            var fm: FMProfile? = nil
            if let f, f["name"].string != nil { fm = FMProfile(j: f) }
            var urls: [URL] = []
            if let u = fm?.j["photo"].url { urls.append(u) }
            urls += await PlayerPhotos.shared.urls(name: fm?.name ?? espnP?.name ?? ref.name, espn: espnP?.headshot)
            if let p = ref.photo, urls.isEmpty { urls.append(p) }
            if fm != nil || espnP != nil {
                PlayerPageCache.store(ref.id, PlayerPageEntry(espn: espnP, fm: fm, urls: dedup(urls), complete: true))
            } else { empty.insert(ref.id) }
            return
        }
        // Other sports: stage 1 is the bio answer alone (every hero fact lives in it); the three detail
        // answers are stage 2. A failed bio read is the old load's failure too — the read is empty.
        // b40: a saved bio paints at once; one silent refresh runs behind it.
        if let e = diskEntry(ref) { PlayerPageCache.store(ref.id, e); revalidate(ref); return }
        guard let core = await PlayerService.loadCore(ref) else { if !light { empty.insert(ref.id) }; return }
        revalidated.insert(ref.id)   // b40: just read from the network — no second read this session
        var urls: [URL] = []
        if let h = core.headshot { urls.append(h) }
        if urls.isEmpty, let p = ref.photo { urls.append(p) }
        PlayerPageCache.store(ref.id, PlayerPageEntry(espn: core, fm: nil, urls: urls, complete: false))
    }

    private static func fetchStage2(_ ref: PlayerRef) async {
        guard var entry = PlayerPageCache.items[ref.id], !entry.complete else { return }
        if ref.leagueKey.hasPrefix("soccer") {
            // b36: stage 1 may have been a light read-ahead (no side-load started) — start it now.
            if !ref.athleteId.hasPrefix("fm"), espnWork[ref.id] == nil {
                espnWork[ref.id] = Task { @MainActor in await PlayerService.load(ref) }
            }
            let espnP = await takeEspn(ref)
            if let espnP { entry.espn = espnP }
            // Photos follow: the resolved list (index / FotMob / the feed's headshot) replaces the
            // stage-1 list when it has anything, built in the same order the one-step load built it.
            var urls: [URL] = []
            if let u = entry.fm?.j["photo"].url { urls.append(u) }
            urls += await PlayerPhotos.shared.urls(name: entry.fm?.name ?? espnP?.name ?? ref.name, espn: espnP?.headshot)
            if let p = ref.photo, urls.isEmpty { urls.append(p) }
            urls = dedup(urls)
            if !urls.isEmpty { entry.urls = urls }
        } else if let core = entry.espn {
            entry.espn = await PlayerService.loadDetails(ref, core)
        }
        entry.complete = true
        PlayerPageCache.store(ref.id, entry)
    }
}

struct PlayerPageView: View {
    let ref: PlayerRef
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var espn: PlayerProfile?
    @State private var fm: FMProfile?
    @State private var loaded = false
    /// Profile split: stage 2 has landed (details + resolved photos). Seeded from the cache entry, so a
    /// revisit of a completed profile never re-enters the staged path.
    @State private var complete = false
    @State private var photoURLs: [URL] = []
    @State private var showSigning = false
    /// Build 18: his signing when he joined a club in the last 30 days (relay data).
    private var signing: Signing? { Signings.shared.lookup(fm?.name ?? espn?.name ?? ref.name, team: fm?.j["team"]["name"].string ?? espn?.team) }

    init(ref: PlayerRef) {
        self.ref = ref
        var hit = PlayerPageCache.items[ref.id]
        // b39: first open after a relaunch draws the saved profile in the first frame (refreshed silently).
        if hit == nil, let e = PlayerLoader.diskEntry(ref) { PlayerPageCache.store(ref.id, e); hit = e }
        _espn = State(initialValue: hit?.espn)
        _fm = State(initialValue: hit?.fm)
        _loaded = State(initialValue: hit != nil || PlayerLoader.empty.contains(ref.id))
        _complete = State(initialValue: hit?.complete ?? false)
        _photoURLs = State(initialValue: hit?.urls ?? (ref.photo.map { [$0] } ?? []))
    }

    private var isSoccer: Bool { ref.leagueKey.hasPrefix("soccer") }
    /// b34: his ESPN id when the page was opened by one (Awards lookups); free-data ids ("fm…") are not ESPN ids.
    private var espnId: String? { ref.athleteId.allSatisfy(\.isNumber) && !ref.athleteId.isEmpty ? ref.athleteId : nil }
    private var tint: Color {
        // Build 29 (item 8): the colour the tapped row knew wins, so the header never changes colour when data lands.
        if let t = ref.tint { return t }
        return Color(hex: fm?.j["team"]["color"].string?.replacingOccurrences(of: "#", with: "") ?? espn?.teamColor, fallback: Color(white: 0.16))
    }
    /// When the page appeared (item 32: data landing mid-push waits for the push to settle).
    @State private var appearedAt = Date()
    private var leagueKey: String? {
        // b34: "soccer/all" (a page opened from Awards by ESPN id) names no league — the profile's own league is used.
        if ref.leagueKey.hasPrefix("soccer/") && ref.leagueKey != "soccer/fm" && ref.leagueKey != "soccer/all" { return ref.leagueKey }
        return fm.flatMap { PP.fmLeagues[$0.j["league"]["id"].string ?? ""] ?? PP.leagueKey(named: $0.j["league"]["name"].string) }
    }

    var body: some View { PerfHooks.body("player") { bodyCore } }

    @ViewBuilder private var bodyCore: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 12.5) {
                hero
                if showSigning, let s = signing {
                    SigningDetail(signing: s, showTitle: true).padding(14.5).glassCard(radius: 19.5)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                if let fm {
                    injury
                    SeasonStoryCard(fm: fm)
                    StrengthsCard(fm: fm)
                    FormCard(fm: fm, team: fm.j["team"]["name"].string, leagueKey: leagueKey)
                    RadarCard(fm: fm, tint: tint)
                    if fm.keeper, !fm.j["shotsFaced"].array.isEmpty { ShotsFacedCard(shots: fm.j["shotsFaced"].array) }
                    LastGamesCard(fm: fm, leagueKey: leagueKey)
                    TrophyCard(items: fm.j["trophies"].array).id("trophies")
                    PlayerAwardsCard(espn: espnId, name: fm.name).id("awards")
                    CareerCard(fm: fm, leagueKey: leagueKey)
                    ValueCard(values: fm.j["values"].array, tint: tint)
                    NewsCard(leagueKey: leagueKey ?? ref.leagueKey, names: [fm.name], title: L.s("News"))
                } else if let espn {
                    injury
                    // Profile split: while stage 2 fetches the detail answers, the sections area keeps
                    // the page's loading shape; the details replace it as one fade when they land.
                    if !complete { PPSkeleton(seconds: 9) }
                    ESPNStoryCard(p: espn)
                    if let g = espn.gamelog, !g.rows.isEmpty { ESPNGamesCard(t: g, leagueKey: leagueKey ?? ref.leagueKey, team: espn.team) }
                    if let s = espn.seasons, !s.rows.isEmpty { ESPNTableCard(title: L.s("Seasons"), symbol: "calendar", t: s) }
                    if let s = espn.splits, !s.rows.isEmpty { ESPNTableCard(title: L.s("Splits"), symbol: "chart.bar.fill", t: s) }
                    NewsCard(leagueKey: leagueKey ?? ref.leagueKey, names: [espn.name], title: L.s("News"))
                    if isSoccer { PlayerAwardsCard(espn: espnId, name: espn.name).id("awards") }
                    if !espn.awards.isEmpty {
                        PPCard(symbol: "trophy.fill", title: L.s("Trophy cabinet"), trailing: L.f("%d titles", espn.awards.count), tint: Theme.gold) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7.5), count: 3), spacing: 7.5) {
                                ForEach(espn.awards.prefix(12), id: \.0) { a in PPTrophy(name: a.0, years: a.1) }
                            }
                        }
                    }
                } else if loaded {
                    EmptyCard(title: L.s("No stats yet")).card()
                } else {
                    PPSkeleton(retry: { Task { await load() } }, seconds: 9)
                }
            }
            .padding(.horizontal, 10.5).padding(.top, 50.5).padding(.bottom, 36)
        }
        #if DEBUG
        .task(id: loaded) {
            guard loaded, let to = UserDefaults.standard.string(forKey: "pscroll"), to == "trophies" || to == "awards" else { return }
            try? await Task.sleep(for: .seconds(to == "awards" ? 4 : 2))
            withAnimation(nil) { proxy.scrollTo(to, anchor: .top) }
        }
        #endif
        }
        .scrollIndicators(.hidden)
        .modifier(DebugScrollY())
        .background(ScreenBackground(tint: tint).ignoresSafeArea())
        .pageChrome(title: name)   // b37: shared collapsing top bar, the player name fades in
        .onAppear { appearedAt = Date(); PerfNav.appeared("player"); if loaded { PerfNav.content("player") } }
        .onChange(of: loaded) { _, v in if v { PerfNav.content("player") } }
        #if DEBUG
        .onAppear { PerfProbe.endAfterFrame("player_first_ms") }
        #endif
        .task {
            PlayerLoader.revalidate(ref)
            if PlayerPageCache.items[ref.id]?.complete != true { await load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .i20PeopleFresh)) { n in
            if (n.object as? String) == ref.id { apply() }
        }
    }

    private func load() async {
        PlayerLoader.empty.remove(ref.id)   // a retry reads again
        await PlayerLoader.get(ref)
        // b36 (owner: "Details aren't available" on Julián Quiñones, fine on Try again): one automatic second read
        // before the page ever shows the note.
        if PlayerPageCache.items[ref.id] == nil {
            PlayerLoader.empty.remove(ref.id)
            try? await Task.sleep(for: .milliseconds(400))
            await PlayerLoader.get(ref)
        }
        // Profile split: stage 1 (identity + core facts) paints first; stage 2 then completes the page
        // as one fade. Each paint keeps item 32's rule — content that lands while the page is still
        // sliding in waits for the slide to finish, never swapped mid-push.
        await settle()
        apply()
        guard PlayerPageCache.items[ref.id]?.complete != true, !PlayerLoader.empty.contains(ref.id) else { return }
        await PlayerLoader.finish(ref)
        await settle()
        apply()
    }

    /// Item 32: the push-settle wait before a paint.
    private func settle() async {
        let since = Date().timeIntervalSince(appearedAt)
        if since < 0.42 { try? await Task.sleep(for: .milliseconds(Int((0.42 - since) * 1000))) }
    }

    /// Paints whatever stage the cache currently holds, as one fade.
    private func apply() {
        let hit = PlayerPageCache.items[ref.id]
        // b39 (owner: no fades): content lands in place in one frame.
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            espn = hit?.espn
            fm = hit?.fm
            if let u = hit?.urls, !u.isEmpty { photoURLs = u }
            if let c = hit?.complete { complete = c }
            loaded = true
        }
    }

    // MARK: hero

    private var name: String { fm?.name ?? espn?.name ?? ref.name }
    /// b35: the tapped row's photo first when it asked to be kept (same picture outside and inside).
    private var heroPhotos: [URL] {
        guard ref.keepPhoto, let p = ref.photo else { return photoURLs }
        return [p] + photoURLs.filter { $0 != p }
    }

    private var hero: some View {
        // Item 8: until the data lands the header uses what the tapped row knew (club, crest, shirt, position).
        let teamName = fm?.j["team"]["name"].string ?? espn?.team ?? ref.team
        let crest = fm?.j["team"]["crest"].url ?? espn?.teamLogo ?? ref.teamLogo
        let league = fm?.j["league"]["name"].string
        let shirt = fm?.j["shirt"].int.map(String.init) ?? espn?.jersey ?? ref.shirt
        let born = PP.day(fm?.j["born"].string)
        let bornText = born.map { PP.dayText($0) } ?? espn?.dob
        let age = PP.age(born) ?? espn?.age
        let position = fm?.j["position"]["label"].string.map(L.s) ?? espn?.position ?? ref.position
        let contract = PP.day(fm?.j["contractEnd"].string).map { L.f("contract to %@", PP.monthYear($0)) }
        // Build 13 (owner, IMG_8923): smaller head-and-shoulders photo in the card's top-trailing corner, fading
        // into the card, never under the text; the shirt number small and fully inside the card's padding.
        let photoW: CGFloat = 115.5, photoH: CGFloat = 131.5
        return VStack(alignment: .leading, spacing: 7.5) {
            HStack(alignment: .bottom, spacing: 7.5) {
                VStack(alignment: .leading, spacing: 9) {
                    if let shirt {
                        Text(shirt).font(.num(34, .heavy)).foregroundStyle(.white.opacity(0.28))
                            .lineLimit(1).fixedSize()
                            .accessibilityLabel(L.f("Shirt %@", shirt))
                    }
                    Spacer(minLength: 0)
                    if let teamName {
                        Button { Links.team(teamName, leagueKey: leagueKey ?? (isSoccer ? nil : ref.leagueKey), fmId: fm?.j["team"]["id"].string, crest: crest, store: store, router: router) } label: {
                            HStack(spacing: 5.5) {
                                TeamLogo(url: crest, size: 19.5, fallbackText: "")
                                Text([TeamNames.display(teamName), league].compactMap { $0 }.joined(separator: " · ")).font(.rounded(15, .bold))
                                    .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(L.s("Opens the team"))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                CachedImage(urls: heroPhotos, contentMode: .fill, fillAlignment: .top, maxPixel: 400) { Color.clear }.plainFraming()   // b29: 131 pt × 3, resized (was the full 600 px PNG)
                    .frame(width: photoW, height: photoH)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.28), .init(color: .black, location: 1)],
                                         startPoint: L.isArabic ? .trailing : .leading, endPoint: L.isArabic ? .leading : .trailing))
                    .padding(.top, 3.5)
                    .accessibilityHidden(true)
            }
            .frame(height: photoH + 4)
            // Build 18: NEW when he joined his club in the last 30 days (tap = the details below the header).
            HStack(alignment: .firstTextBaseline, spacing: 7.5) {
                Text(name).font(.rounded(32, .heavy)).lineLimit(2).minimumScaleFactor(0.6)
                if signing != nil {
                    Button { withAnimation(Theme.ease) { showSigning.toggle() }; Haptics.select() } label: {
                        Text(L.s("NEW")).font(.system(size: TypeScale.snap(12), weight: .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 6.0).padding(.vertical, 3.0).background(Capsule().fill(DS.mint))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.s("New signing"))
                }
            }
            // Item 8: the line keeps its height while empty, so position / contract arriving never moves the chips.
            let posLine = [position, contract].compactMap { $0 }.joined(separator: " · ")
            Text(posLine.isEmpty ? " " : posLine).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary).lineLimit(2)
            FlowRow(spacing: 5.5) {
                if let c = fm?.j["country"]["name"].string ?? espn?.nationality { PPChip(text: L.s(c), flag: espn?.flag) }
                if let age { PPChip(text: bornText.map { L.f("%d · born %@", age, $0) } ?? "\(age)") }
                if let h = fm?.j["height"].string ?? espn?.height { PPChip(text: h) }
                if let w = espn?.weight, fm == nil { PPChip(text: w) }
                if let foot = fm?.j["foot"].string { PPChip(text: L.f("%@ foot", L.s(foot))) }
                else if let hand = espn?.hand { PPChip(text: L.s(hand)) }
                if let x = espn?.experience, fm == nil { PPChip(text: x) }
                if let d = espn?.draft, fm == nil { PPChip(text: d) }
            }
        }
        .padding(.horizontal, 16.5).padding(.top, 14.5).padding(.bottom, 16.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 25.5, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.12)], startPoint: .topTrailing, endPoint: .bottomLeading))
        )
        .clipShape(RoundedRectangle(cornerRadius: 25.5, style: .continuous))
        .glassCard(radius: 25.5)
    }

    @ViewBuilder private var injury: some View {
        if let t = fm?.j["injury"]["text"].string ?? espn?.injury {
            let back = PP.day(fm?.j["injury"]["back"].string).map { PP.dayText($0) } ?? espn?.injuryReturn
            Label(t + (back.map { " · \(L.s("Return")) \($0)" } ?? ""), systemImage: "cross.case.fill")
                .font(.rounded(15, .semibold)).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                .padding(12.5).glassCard(radius: 18)
        }
    }
}

// MARK: - Soccer sections

struct SeasonStoryCard: View {
    let fm: FMProfile
    var body: some View {
        let lines = Self.lines(fm)
        if !lines.isEmpty {
            PPCard(symbol: "sparkles", title: L.s("Season story"), trailing: storyTrailing) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                        HStack(alignment: .top, spacing: 9) {
                            I20Icon(l.0, size: 12.0, weight: .bold).foregroundStyle(l.2)
                                .frame(width: 25.5, height: 25.5).background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(l.2.opacity(0.16)))
                            Text(l.1).font(.rounded(16, .semibold)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        if i < lines.count - 1 { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 34.5) }
                    }
                }
            }
        }
    }
    private var storyTrailing: String? {
        let l = fm.j["league"]
        guard let n = l["name"].string else { return nil }
        let m = l["stats"].array.first { $0["key"].string == "matches_uppercase" }?["value"].string
        return [L.s(n), l["season"].string?.replacingOccurrences(of: "/20", with: "/"), m.map { L.f("%@ games", $0) }].compactMap { $0 }.joined(separator: " · ")
    }

    static func lines(_ fm: FMProfile) -> [(String, String, Color)] {
        var out: [(String, String, Color)] = []
        let good = Color(red: 0.3, green: 0.85, blue: 0.5), bad = Color(red: 1, green: 0.42, blue: 0.35), neutral = DS.mint
        func tone(_ p: Int?) -> Color { guard let p else { return neutral }; return p >= 60 ? good : p <= 25 ? bad : neutral }
        func rank(_ p: Int?) -> String? {
            guard let p else { return nil }
            if p >= 90 { return L.s("top 10%") } ; if p >= 75 { return L.s("top 25%") }
            if p <= 10 { return L.s("bottom 10%") }; if p <= 25 { return L.s("bottom 25%") }
            return nil
        }
        if fm.keeper {
            if let v = fm.val("saves") { out.append(("hand.raised.fill", [L.f("%@ saves", v), rank(fm.pct("saves"))].compactMap { $0 }.joined(separator: " — "), tone(fm.pct("saves")))) }
            if let v = fm.val("save_percentage") { out.append(("shield.fill", [L.f("Stops %@%% of shots on target", v), rank(fm.pct("save_percentage"))].compactMap { $0 }.joined(separator: " — "), tone(fm.pct("save_percentage")))) }
            if let v = fm.val("goals_prevented"), let d = Double(v) {
                out.append(("chart.bar.fill", d >= 0 ? L.f("Kept out about %@ more goals than expected", String(format: "%.1f", d)) : L.f("Let in about %@ more goals than expected", String(format: "%.1f", -d)), d >= 0 ? good : bad))
            }
            if fm.defensive, let v = fm.val("clean_sheet_team_title") ?? fm.val("clean_sheet"), v != "0" { out.append(("lock.shield.fill", L.f("%@ clean sheets", v), good)) }
        } else {
            let g = fm.val("goals"), a = fm.val("assists")
            if let g, let a { out.append(("soccerball", L.f("%@ goals and %@ assists", g, a), tone(fm.pct("goals")))) }
            if let x = fm.val("expected_goals"), let g, let xd = Double(x), let gd = Double(g), xd > 0.5 {
                let diff = gd - xd
                out.append(("scope", abs(diff) < 0.6 ? L.f("Scoring as expected (xG %@)", x) : diff > 0 ? L.f("%@ more goals than his chances suggest", String(format: "%.1f", diff)) : L.f("%@ fewer goals than his chances suggest", String(format: "%.1f", -diff)), diff >= 0 ? good : bad))
            }
            if let c = fm.val("chances_created"), c != "0" { out.append(("wand.and.stars", [L.f("%@ chances created", c), rank(fm.pct("chances_created"))].compactMap { $0 }.joined(separator: " — "), tone(fm.pct("chances_created")))) }
            if let p = fm.val("successful_passes_accuracy") { out.append(("arrow.triangle.branch", [L.f("Passes reach a team-mate %@%% of the time", p), rank(fm.pct("successful_passes_accuracy"))].compactMap { $0 }.joined(separator: " — "), tone(fm.pct("successful_passes_accuracy")))) }
            if let d = fm.val("duel_won_percent") { out.append(("figure.soccer", [L.f("Wins %@%% of his duels", d), rank(fm.pct("duel_won_percent"))].compactMap { $0 }.joined(separator: " — "), tone(fm.pct("duel_won_percent")))) }
        }
        let recent = fm.j["recent"].array.filter { $0["bench"].bool != true }.prefix(5)
        if recent.count >= 3 {
            let rated = recent.compactMap { r -> (Double, String)? in guard let x = r["rating"].double, x > 0 else { return nil }; return (x, r["opponent"].string ?? "") }
            if fm.keeper {
                let conceded = recent.compactMap { $0["ga"].int }.reduce(0, +)
                let best = rated.max { $0.0 < $1.0 }
                out.append(("calendar", L.f("Last %d games: %d conceded", recent.count, conceded) + (best.map { " · " + L.f("best night %@ vs %@", String(format: "%.1f", $0.0), $0.1) } ?? ""), neutral))
            } else {
                let goals = recent.compactMap { $0["goals"].int }.reduce(0, +), ast = recent.compactMap { $0["assists"].int }.reduce(0, +)
                let best = rated.max { $0.0 < $1.0 }
                out.append(("calendar", L.f("Last %d games: %d goals, %d assists", recent.count, goals, ast) + (best.map { " · " + L.f("best night %@ vs %@", String(format: "%.1f", $0.0), $0.1) } ?? ""), neutral))
            }
        }
        return Array(out.prefix(5))
    }
}

struct StrengthsCard: View {
    let fm: FMProfile
    var body: some View {
        let items = fm.season.filter { $0["pct"].int != nil && $0["format"].string != nil
            && (fm.defensive || !FMProfile.defenceOnly($0["key"].string ?? "")) }
        // Discipline/mistake counts ("top 1% for yellow cards" = almost none) read like the opposite: never a strength chip.
        let strong = items.filter { ($0["pct"].int ?? 0) >= 80 && !Self.lowIsGood($0["key"].string ?? "") }.sorted { ($0["pct"].int ?? 0) > ($1["pct"].int ?? 0) }.prefix(4)
        let weak = items.filter { ($0["pct"].int ?? 100) <= 15 && !Self.lowIsGood($0["key"].string ?? "") }.prefix(3)
        if !strong.isEmpty || !weak.isEmpty {
            PPCard(symbol: "slider.horizontal.3", title: L.s("Strengths & weak spots"), trailing: versus) {
                FlowRow(spacing: 7.5) {
                    ForEach(Array(strong.enumerated()), id: \.offset) { chip($0.element, good: true) }
                    ForEach(Array(weak.enumerated()), id: \.offset) { chip($0.element, good: false) }
                }
            }
        }
    }
    private var versus: String? { StrengthsCardTitle.versus(fm) }
    static func lowIsGood(_ k: String) -> Bool { ["yellow_cards", "red_cards", "fouls", "dispossessed", "dribbled_past", "goals_conceded", "goals_conceded_while_on_pitch", "expected_goals_against_while_on_pitch", "penalty_goals_conceded", "error_led_to_goal"].contains(k) }
    private func chip(_ x: J, good: Bool) -> some View {
        let p = x["pct"].int ?? 0
        return HStack(spacing: 5.5) {
            Text(L.s(x["title"].string ?? "")).font(.rounded(14, .bold)).lineLimit(1)
            Text(good ? L.f("top %d%%", max(1, 100 - p)) : L.f("bottom %d%%", max(1, p)))
                .font(.num(12, .heavy)).foregroundStyle(.black)
                .padding(.horizontal, 6.0).padding(.vertical, 3.0)
                .background(Capsule().fill(good ? Color(red: 0.3, green: 0.85, blue: 0.5) : Color(red: 1, green: 0.55, blue: 0.4)))
        }
        .padding(.horizontal, 9).frame(height: 30.5)
        .fixedSize()   // build 13: never "Tackles top…"
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder((good ? Color(red: 0.3, green: 0.85, blue: 0.5) : Color(red: 1, green: 0.55, blue: 0.4)).opacity(0.45)))
    }
}

struct FormCard: View {
    let fm: FMProfile
    let team: String?
    let leagueKey: String?
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        let games = Array(fm.j["recent"].array.filter { ($0["rating"].double ?? 0) > 0 }.prefix(5).reversed())
        if games.count >= 2 {
            PPCard(symbol: "flame.fill", title: L.f("Form · last %d ratings", games.count), trailing: L.s("oldest → newest")) {
                HStack(spacing: 7.5) {
                    ForEach(Array(games.enumerated()), id: \.offset) { _, g in
                        Button { Links.game(date: PP.iso(g["date"].string), team: team, opponent: g["opponent"].string, leagueKey: leagueKey, store: store, router: router) } label: {
                            VStack(spacing: 5.5) {
                                TeamLogo(url: g["opponentCrest"].url, size: 27, fallbackText: String((g["opponent"].string ?? "").prefix(3)))
                                let r = g["rating"].double ?? 0
                                Text(String(format: "%.1f", r)).font(.num(15, .heavy)).foregroundStyle(.black).frame(width: 39.5, height: 23.5)
                                    .background(RoundedRectangle(cornerRadius: 6.0, style: .continuous).fill(PPGameRow.ratingColor(r)))
                                Text(result(g)).font(.rounded(11, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.05)))
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
            }
        }
    }
    private func result(_ g: J) -> String {
        let gf = g["gf"].int ?? 0, ga = g["ga"].int ?? 0
        let r = gf > ga ? L.s("W") : gf == ga ? L.s("D") : L.s("L")
        return "\(r) \(gf)–\(ga) · " + ((g["home"].bool ?? false) ? L.s("H") : L.s("A"))
    }
}

struct RadarCard: View {
    let fm: FMProfile
    let tint: Color
    /// Build 11 (owner, IMG_8918): the legend chips are real toggles for the two polygons.
    @State private var showPlayer = true
    @State private var showAverage = true
    var body: some View {
        let items = fm.j["traits"]["items"].array
        if items.count >= 4 {
            PPCard(symbol: "hexagon", title: L.s("How he compares"), trailing: StrengthsCardTitle.versus(fm)) {
                VStack(spacing: 7.5) {
                    RadarShape(values: items.map { Double($0["pct"].int ?? 0) / 100 }, labels: items.map { L.s($0["title"].string ?? "") }, pcts: items.map { $0["pct"].int ?? 0 }, tint: tint,
                               showPlayer: showPlayer, showAverage: showAverage)
                        .frame(height: 207)
                        .animation(.easeOut(duration: 0.2), value: showPlayer)
                        .animation(.easeOut(duration: 0.2), value: showAverage)
                    HStack(spacing: 7.5) {
                        legendChip(fm.name, on: showPlayer, color: DS.mint, dashed: false) { showPlayer.toggle() }
                        legendChip(L.s("Average for the position"), on: showAverage, color: DS.mist, dashed: true) { showAverage.toggle() }
                    }
                }
            }
        }
    }
}

extension RadarCard {
    /// A legend chip that shows / hides its polygon; highlighted when on, text fits (scales, two lines at most).
    fileprivate func legendChip(_ title: String, on: Bool, color: Color, dashed: Bool, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.select(); action() } label: {
            HStack(spacing: 5.5) {
                Capsule().stroke(color, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : []))
                    .background(Capsule().fill(dashed ? Color.clear : color.opacity(on ? 0.5 : 0)))
                    .frame(width: 14.5, height: 7.5)
                Text(title).font(.rounded(12.5, .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(on ? DS.pearl : DS.slate)
            .padding(.horizontal, 9).padding(.vertical, 6.0)
            .frame(maxWidth: .infinity)
            .background(Capsule().fill(on ? color.opacity(0.16) : Color.white.opacity(0.04)))
            .overlay(Capsule().strokeBorder(on ? color.opacity(0.45) : DS.hairline, lineWidth: 0.8))
            .opacity(on ? 1 : 0.7)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}

enum StrengthsCardTitle {
    static func versus(_ fm: FMProfile) -> String? {
        guard let t = fm.j["traits"]["title"].string else { return nil }
        let v = t.replacingOccurrences(of: "Stats compared to", with: "vs")
        if L.isArabic, L.s(v) == v { return L.s("vs players in his position") }
        return L.s(v)
    }
}

struct RadarShape: View {
    static func point(_ i: Int, _ v: Double, n: Int, c: CGPoint, r: CGFloat) -> CGPoint {
        let a: Double = -Double.pi / 2 + Double(i) * 2 * Double.pi / Double(max(n, 1))
        let dx: CGFloat = CGFloat(cos(a) * v) * r
        let dy: CGFloat = CGFloat(sin(a) * v) * r
        return CGPoint(x: c.x + dx, y: c.y + dy)
    }
    let values: [Double]
    let labels: [String]
    let pcts: [Int]
    let tint: Color
    var showPlayer = true
    var showAverage = true
    var body: some View {
        GeometryReader { geo in
            let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let r = min(geo.size.width, geo.size.height) / 2 - 34
            let n = values.count
            let pt: (Int, Double) -> CGPoint = { i, v in RadarShape.point(i, v, n: n, c: c, r: r) }
            ZStack {
                ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { s in
                    Path { p in for i in 0..<n { i == 0 ? p.move(to: pt(i, s)) : p.addLine(to: pt(i, s)) }; p.closeSubpath() }
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                }
                Path { p in for i in 0..<n { i == 0 ? p.move(to: pt(i, 0.5)) : p.addLine(to: pt(i, 0.5)) }; p.closeSubpath() }
                    .stroke(DS.mist, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .opacity(showAverage ? 1 : 0)
                Group {
                    Path { p in for i in 0..<n { i == 0 ? p.move(to: pt(i, max(0.04, values[i]))) : p.addLine(to: pt(i, max(0.04, values[i]))) }; p.closeSubpath() }
                        .fill(DS.mint.opacity(0.28))
                    Path { p in for i in 0..<n { i == 0 ? p.move(to: pt(i, max(0.04, values[i]))) : p.addLine(to: pt(i, max(0.04, values[i]))) }; p.closeSubpath() }
                        .stroke(DS.mint, lineWidth: 2)
                }
                .opacity(showPlayer ? 1 : 0)
                ForEach(0..<n, id: \.self) { i in
                    VStack(spacing: 0) {
                        Text(labels[i]).font(.rounded(11, .bold)).lineLimit(2).multilineTextAlignment(.center)
                        Text(L.f("better than %d%%", pcts[i])).font(.rounded(10, .semibold)).foregroundStyle(Theme.gold)
                    }
                    .frame(width: 82.5)
                    .position(pt(i, 1.27))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .combine)
    }
}

struct ShotsFacedCard: View {
    let shots: [J]
    var body: some View {
        let saved = shots.filter { $0["goal"].bool != true }.count, goals = shots.count - saved
        PPCard(symbol: "soccerball", title: L.s("Shots he faced"), trailing: L.s("where they crossed the line")) {
            VStack(spacing: 7.5) {
                GeometryReader { geo in
                    let w = geo.size.width, h = geo.size.height
                    ZStack(alignment: .topLeading) {
                        Path { p in p.move(to: CGPoint(x: 4, y: h)); p.addLine(to: CGPoint(x: 4, y: 4)); p.addLine(to: CGPoint(x: w - 4, y: 4)); p.addLine(to: CGPoint(x: w - 4, y: h)) }
                            .stroke(Color.white.opacity(0.85), lineWidth: 4)
                        Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1).offset(y: h - 1)
                        ForEach(Array(shots.enumerated()), id: \.offset) { _, s in
                            let x = ((s["x"].double ?? 34) - 30.34) / 7.32, y = (s["y"].double ?? 0) / 2.44
                            Circle().fill(s["goal"].bool == true ? Color(red: 1, green: 0.35, blue: 0.3) : Color(red: 0.3, green: 0.85, blue: 0.5))
                                .frame(width: 9, height: 9)
                                .position(x: 4 + CGFloat(min(1.05, max(-0.05, x))) * (w - 8), y: h - CGFloat(min(1.1, max(0, y))) * (h - 8))
                        }
                    }
                }
                .frame(height: 108)
                .padding(.horizontal, 18)
                .environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 14.5) {
                    Label(L.f("Saved · %d", saved), systemImage: "circle.fill").foregroundStyle(Color(red: 0.3, green: 0.85, blue: 0.5))
                    Label(L.f("Goal · %d", goals), systemImage: "circle.fill").foregroundStyle(Color(red: 1, green: 0.35, blue: 0.3))
                }
                .font(.rounded(13, .bold)).imageScale(.small)
            }
        }
    }
}

struct LastGamesCard: View {
    let fm: FMProfile
    let leagueKey: String?
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        let games = fm.j["recent"].array.prefix(8)
        if !games.isEmpty {
            let team = fm.j["team"]["name"].string
            PPCard(symbol: "calendar", title: L.s("Last games"), trailing: team.map { L.f("%@ score first", $0) }) {
                VStack(spacing: 0) {
                    ForEach(Array(games.enumerated()), id: \.offset) { i, g in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        let r = g["rating"].double ?? 0
                        PPGameRow(date: PP.iso(g["date"].string), crest: g["opponentCrest"].url, opponent: g["opponent"].string ?? "",
                                  home: g["home"].bool, extra: extra(g), score: "\(g["gf"].int ?? 0)–\(g["ga"].int ?? 0)",
                                  pill: r > 0 ? (String(format: "%.1f", r), PPGameRow.ratingColor(r)) : nil) {
                            Links.game(date: PP.iso(g["date"].string), team: team, opponent: g["opponent"].string, leagueKey: leagueKey, store: store, router: router)
                        }
                    }
                }
            }
        }
    }
    private func extra(_ g: J) -> String? {
        if g["bench"].bool == true { return L.s("on the bench") }
        if fm.keeper { return L.f("%d against", g["ga"].int ?? 0) }
        var s: [String] = []
        if let n = g["goals"].int, n > 0 { s.append(n == 1 ? L.s("1 goal") : L.f("%d goals", n)) }
        if let n = g["assists"].int, n > 0 { s.append(n == 1 ? L.s("1 assist") : L.f("%d assists", n)) }
        if let m = g["minutes"].int, s.isEmpty { s.append(L.f("%d min", m)) }
        return s.joined(separator: " · ")
    }
}

struct TrophyCard: View {
    let items: [J]
    var body: some View {
        if !items.isEmpty {
            let total = items.compactMap { $0["won"].int }.reduce(0, +)
            PPCard(symbol: "trophy.fill", title: L.s("Trophy cabinet"), trailing: total == 1 ? L.s("1 title") : L.f("%d titles", total), tint: Theme.gold) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7.5), count: 3), spacing: 7.5) {
                    ForEach(Array(items.prefix(12).enumerated()), id: \.offset) { _, t in
                        PPTrophy(name: t["name"].string ?? "", years: PPTrophy.years(t["seasons"].array.compactMap(\.string)), count: t["won"].int ?? 1)
                    }
                }
            }
        }
    }
}

struct CareerCard: View {
    let fm: FMProfile
    let leagueKey: String?
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    var body: some View {
        let clubs = fm.j["career"].array, nat = fm.j["national"].array.filter { $0["apps"].int ?? 0 > 0 }.prefix(2)
        if !clubs.isEmpty {
            PPCard(symbol: "arrow.triangle.turn.up.right.diamond.fill", title: L.s("Career"), trailing: clubs.first?["how"].string.map { L.s($0) }) {
                VStack(spacing: 0) {
                    ForEach(Array((clubs + nat).enumerated()), id: \.offset) { i, c in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        let team = c["team"].string ?? ""
                        let yrs = [PP.year(c["start"].string), c["active"].bool == true ? L.s("now") : PP.year(c["end"].string)].compactMap { $0 }.joined(separator: " – ")
                        // Build 29 (item 9): opened by the club's id in the data, so lower-division and foreign clubs
                        // open too; a row without any id stays plain text.
                        let tid = c["teamId"].string, crest = c["crest"].url
                        PPCareerRow(crest: crest, team: team, years: yrs, value: c["apps"].int.map(String.init),
                                    unit: i >= clubs.count ? L.s("caps") : L.s("games"),
                                    action: Links.canOpenTeam(fmId: tid, crest: crest) ? {
                                        Links.team(team, leagueKey: i == 0 ? leagueKey : nil, fmId: tid, crest: crest, store: store, router: router)
                                    } : nil)
                    }
                }
            }
        }
    }
}

struct ValueCard: View {
    let values: [J]
    let tint: Color
    var body: some View {
        let pts = values.compactMap { v -> (Date, Double)? in guard let d = PP.day(v["date"].string), let x = v["value"].double else { return nil }; return (d, x / 1_000_000) }
        if pts.count >= 3, let peak = pts.max(by: { $0.1 < $1.1 }), let now = pts.last {
            PPCard(symbol: "chart.line.uptrend.xyaxis", title: L.s("Estimated value"), trailing: "\(Calendar.current.component(.year, from: pts[0].0)) – " + L.s("today")) {
                VStack(alignment: .leading, spacing: 7.5) {
                    Chart {
                        ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                            AreaMark(x: .value("d", p.0), y: .value("v", p.1)).foregroundStyle(LinearGradient(colors: [DS.mint.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("d", p.0), y: .value("v", p.1)).foregroundStyle(DS.mint).lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                    }
                    .chartYAxis(.hidden)
                    .frame(height: 126)
                    .environment(\.layoutDirection, .leftToRight)
                    HStack {
                        Text(L.f("Peak €%@m · %@", String(format: "%.1f", peak.1), peak.0.formatted(.dateTime.month(.abbreviated).year().locale(L.language.locale)))).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary)
                        Spacer()
                        Text(L.f("€%@m now", String(format: "%.1f", now.1))).font(.rounded(15, .heavy))
                    }
                }
            }
        }
    }
}

// MARK: - Other sports (athlete feed) in the same language

struct ESPNStoryCard: View {
    let p: PlayerProfile
    var body: some View {
        if let s = p.seasons, let row = s.rows.last, !row.1.isEmpty {
            // Points first (they were cut off by the 8-tile limit), then the feed's order; 9 tiles fill the 3-column grid.
            let all = Array(zip(s.labels, row.1))
            let pairs = Array((all.filter { $0.0 == "GP" } + all.filter { $0.0 == "PTS" } + all.filter { $0.0 != "GP" && $0.0 != "PTS" }).prefix(9))
            // The feed's last row can be the career total: title it so ("Season story · Career" read wrong).
            let career = row.0.lowercased().contains("career")
            PPCard(symbol: "sparkles", title: career ? L.s("Career in numbers") : L.s("Season story"), trailing: career ? nil : row.0) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7.5), GridItem(.flexible(), spacing: 7.5), GridItem(.flexible(), spacing: 7.5)], spacing: 7.5) {
                    ForEach(Array(pairs.enumerated()), id: \.offset) { _, x in PPTile(value: x.1, label: StatNames.label(x.0, value: x.1)) }
                }
            }
        }
    }
}

/// Plain labels for the short column codes of the athlete feed ("PTS" → "Points").
enum StatNames {
    static let map: [String: String] = ["GP": "Games", "GS": "Starts", "MIN": "Minutes", "PTS": "Points", "REB": "Rebounds", "AST": "Assists", "STL": "Steals", "BLK": "Blocks",
        "TO": "Turnovers", "FG%": "Field goal %", "3P%": "3-point %", "FT%": "Free throw %", "FG": "Field goals", "3PT": "3-pointers", "FT": "Free throws", "PF": "Fouls",
        "G": "Goals", "A": "Assists", "+/-": "Plus/minus", "PIM": "Penalty minutes", "SOG": "Shots on goal", "S%": "Shot %", "PPG": "Power-play goals", "GAA": "Goals against avg",
        "SV%": "Save %", "SV": "Saves", "W": "Wins", "L": "Losses", "OTL": "OT losses", "SO": "Shutouts", "AVG": "Batting avg", "HR": "Home runs", "RBI": "Runs batted in",
        "R": "Runs", "H": "Hits", "SB": "Stolen bases", "OBP": "On-base %", "SLG": "Slugging", "OPS": "OPS", "ERA": "ERA", "WHIP": "WHIP", "K": "Strikeouts", "IP": "Innings",
        "BB": "Walks", "YDS": "Yards", "TD": "Touchdowns", "INT": "Interceptions", "CMP": "Completions", "ATT": "Attempts", "REC": "Receptions", "CAR": "Carries",
        "SACK": "Sacks", "TOT": "Tackles", "QBR": "QBR", "RTG": "Passer rating", "YC": "Yellow cards", "RC": "Red cards", "SH": "Shots", "ST": "Shots on target", "OR": "Off. rebounds", "DR": "Def. rebounds"]
    static func plain(_ s: String) -> String { L.s(map[s] ?? s) }
    /// Decimal values of counting stats are per-game averages in the athlete feed ("MIN 37.6"): say so.
    static let perGame: [String: String] = ["MIN": "Minutes per game", "PTS": "Points per game", "REB": "Rebounds per game", "AST": "Assists per game",
        "STL": "Steals per game", "BLK": "Blocks per game", "TO": "Turnovers per game", "PF": "Fouls per game", "OR": "Off. rebounds per game", "DR": "Def. rebounds per game"]
    static func label(_ s: String, value: String) -> String {
        if value.contains("."), let pg = perGame[s] { return L.s(pg) }
        return plain(s)
    }
}

struct ESPNGamesCard: View {
    let t: StatTable
    let leagueKey: String
    let team: String?
    var body: some View {
        PPCard(symbol: "calendar", title: L.s("Last games")) {
            VStack(spacing: 0) {
                ForEach(Array(t.rows.prefix(8).enumerated()), id: \.offset) { i, r in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    HStack(spacing: 9) {
                        Text(r.0).font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 6)
                        Text(zip(t.labels, r.1).prefix(3).map { "\($0.1) \(StatNames.plain($0.0).lowercased())" }.joined(separator: " · "))
                            .font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(minHeight: 39.5)
                }
            }
        }
    }
}

struct ESPNTableCard: View {
    let title: String
    let symbol: String
    let t: StatTable
    var body: some View {
        PPCard(symbol: symbol, title: title) {
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .trailing, horizontalSpacing: 12.5, verticalSpacing: 8) {
                    GridRow { Text("").gridColumnAlignment(.leading); ForEach(t.labels, id: \.self) { Text(StatNames.plain($0)).lineLimit(2).frame(maxWidth: 57.5).fixedSize(horizontal: false, vertical: true) } }
                        .font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
                    ForEach(Array(t.rows.suffix(8).enumerated()), id: \.offset) { _, r in
                        GridRow {
                            Text(r.0).lineLimit(1).frame(minWidth: 81, alignment: .leading)
                            ForEach(Array(r.1.enumerated()), id: \.offset) { _, v in Text(v).lineLimit(1).fixedSize() }
                        }
                        .font(.num(14, .semibold)).monospacedDigit()
                    }
                }
                .padding(.trailing, 10.5)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}
