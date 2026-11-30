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

/// Build 14 (owner: player page blank for ~1 s): profiles seen this session, so a revisit draws in its first frame.
@MainActor enum PlayerPageCache {
    static var items: [String: (PlayerProfile?, FMProfile?, [URL])] = [:]
}

struct PlayerPageView: View {
    let ref: PlayerRef
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var espn: PlayerProfile?
    @State private var fm: FMProfile?
    @State private var loaded = false
    @State private var photoURLs: [URL] = []

    init(ref: PlayerRef) {
        self.ref = ref
        let hit = PlayerPageCache.items[ref.id]
        _espn = State(initialValue: hit?.0)
        _fm = State(initialValue: hit?.1)
        _loaded = State(initialValue: hit != nil)
        _photoURLs = State(initialValue: hit?.2 ?? (ref.photo.map { [$0] } ?? []))
    }

    private var isSoccer: Bool { ref.leagueKey.hasPrefix("soccer") }
    private var tint: Color {
        Color(hex: fm?.j["team"]["color"].string?.replacingOccurrences(of: "#", with: "") ?? espn?.teamColor, fallback: Color(white: 0.16))
    }
    private var leagueKey: String? {
        if ref.leagueKey.hasPrefix("soccer/") && ref.leagueKey != "soccer/fm" { return ref.leagueKey }
        return fm.flatMap { PP.fmLeagues[$0.j["league"]["id"].string ?? ""] ?? PP.leagueKey(named: $0.j["league"]["name"].string) }
    }

    var body: some View { PerfHooks.body("player") { bodyCore } }

    @ViewBuilder private var bodyCore: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 14) {
                hero
                if let fm {
                    injury
                    SeasonStoryCard(fm: fm)
                    StrengthsCard(fm: fm)
                    FormCard(fm: fm, team: fm.j["team"]["name"].string, leagueKey: leagueKey)
                    RadarCard(fm: fm, tint: tint)
                    if fm.keeper, !fm.j["shotsFaced"].array.isEmpty { ShotsFacedCard(shots: fm.j["shotsFaced"].array) }
                    LastGamesCard(fm: fm, leagueKey: leagueKey)
                    TrophyCard(items: fm.j["trophies"].array).id("trophies")
                    CareerCard(fm: fm, leagueKey: leagueKey)
                    ValueCard(values: fm.j["values"].array, tint: tint)
                } else if let espn {
                    injury
                    ESPNStoryCard(p: espn)
                    if let g = espn.gamelog, !g.rows.isEmpty { ESPNGamesCard(t: g, leagueKey: ref.leagueKey, team: espn.team) }
                    if let s = espn.seasons, !s.rows.isEmpty { ESPNTableCard(title: L.s("Seasons"), symbol: "calendar", t: s) }
                    if let s = espn.splits, !s.rows.isEmpty { ESPNTableCard(title: L.s("Splits"), symbol: "chart.bar.fill", t: s) }
                    if !espn.awards.isEmpty {
                        PPCard(symbol: "trophy.fill", title: L.s("Trophy cabinet"), trailing: L.f("%d titles", espn.awards.count), tint: Theme.gold) {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                                ForEach(espn.awards.prefix(12), id: \.0) { a in PPTrophy(name: a.0, years: a.1) }
                            }
                        }
                    }
                } else if loaded {
                    EmptyCard(title: L.s("No stats yet")).card()
                } else {
                    PPSkeleton()
                }
                if loaded, fm != nil || espn != nil { compareButton }
            }
            .padding(.horizontal, 12).padding(.top, 56).padding(.bottom, 40)
        }
        #if DEBUG
        .task(id: loaded) {
            guard loaded, UserDefaults.standard.string(forKey: "pscroll") == "trophies" else { return }
            try? await Task.sleep(for: .seconds(2))
            withAnimation(nil) { proxy.scrollTo("trophies", anchor: .top) }
        }
        #endif
        }
        .scrollIndicators(.hidden)
        .background(ScreenBackground(tint: tint).ignoresSafeArea())
        .pageChrome()
        .onAppear { PerfNav.appeared("player"); if loaded { PerfNav.content("player") } }
        .onChange(of: loaded) { _, v in if v { PerfNav.content("player") } }
        #if DEBUG
        .onAppear { PerfProbe.endAfterFrame("player_first_ms") }
        #endif
        .task { if PlayerPageCache.items[ref.id] == nil { await load() } }
    }

    private func load() async {
        async let e: PlayerProfile? = ref.athleteId.hasPrefix("fm") ? nil : PlayerService.load(ref)
        var f: J? = nil
        if isSoccer {
            if let id = ref.fmId { f = await PP.get("pp/player", ["id": id]) }
            if f == nil {
                let idx = SearchIndex.shared.player(named: ref.name, team: nil)
                if let id = idx?.id { f = await PP.get("pp/player", ["id": id]) }
            }
        }
        let espnP = await e
        if f == nil, isSoccer { f = await PP.get("pp/player", ["name": espnP?.name ?? ref.name, "team": espnP?.team ?? ""]) }
        espn = espnP
        if let f, f["name"].string != nil { fm = FMProfile(j: f) }
        loaded = true
        var urls: [URL] = []
        if let u = fm?.j["photo"].url { urls.append(u) }
        if isSoccer { urls += await PlayerPhotos.shared.urls(name: fm?.name ?? espn?.name ?? ref.name, espn: espn?.headshot) }
        else if let h = espn?.headshot { urls.append(h) }
        if let p = ref.photo, urls.isEmpty { urls.append(p) }
        photoURLs = urls.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        if fm != nil || espn != nil { PlayerPageCache.items[ref.id] = (espn, fm, photoURLs) }
    }

    // MARK: hero

    private var name: String { fm?.name ?? espn?.name ?? ref.name }

    private var hero: some View {
        let teamName = fm?.j["team"]["name"].string ?? espn?.team
        let crest = fm?.j["team"]["crest"].url ?? espn?.teamLogo
        let league = fm?.j["league"]["name"].string
        let shirt = fm?.j["shirt"].int.map(String.init) ?? espn?.jersey
        let born = PP.day(fm?.j["born"].string)
        let bornText = born.map { PP.dayText($0) } ?? espn?.dob
        let age = PP.age(born) ?? espn?.age
        let position = fm?.j["position"]["label"].string.map(L.s) ?? espn?.position
        let contract = PP.day(fm?.j["contractEnd"].string).map { L.f("contract to %@", PP.monthYear($0)) }
        // Build 13 (owner, IMG_8923): smaller head-and-shoulders photo in the card's top-trailing corner, fading
        // into the card, never under the text; the shirt number small and fully inside the card's padding.
        let photoW: CGFloat = 128, photoH: CGFloat = 146
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 10) {
                    if let shirt {
                        Text(shirt).font(.num(34, .heavy)).foregroundStyle(.white.opacity(0.28))
                            .lineLimit(1).fixedSize()
                            .accessibilityLabel(L.f("Shirt %@", shirt))
                    }
                    Spacer(minLength: 0)
                    if let teamName {
                        Button { Links.team(teamName, leagueKey: leagueKey ?? (isSoccer ? nil : ref.leagueKey), store: store, router: router) } label: {
                            HStack(spacing: 6) {
                                TeamLogo(url: crest, size: 22, fallbackText: "")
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
                CachedImage(urls: photoURLs, contentMode: .fill, fillAlignment: .top, maxPixel: 600) { Color.clear }
                    .frame(width: photoW, height: photoH)
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.28), .init(color: .black, location: 1)],
                                         startPoint: L.isArabic ? .trailing : .leading, endPoint: L.isArabic ? .leading : .trailing))
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
            .frame(height: photoH + 4)
            Text(name).font(.rounded(32, .heavy)).lineLimit(2).minimumScaleFactor(0.6)
            Text([position, contract].compactMap { $0 }.joined(separator: " · ")).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary).lineLimit(2)
            FlowRow(spacing: 6) {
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
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.12)], startPoint: .topTrailing, endPoint: .bottomLeading))
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .glassCard(radius: 28)
    }

    @ViewBuilder private var injury: some View {
        if let t = fm?.j["injury"]["text"].string ?? espn?.injury {
            let back = PP.day(fm?.j["injury"]["back"].string).map { PP.dayText($0) } ?? espn?.injuryReturn
            Label(t + (back.map { " · \(L.s("Return")) \($0)" } ?? ""), systemImage: "cross.case.fill")
                .font(.rounded(15, .semibold)).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).glassCard(radius: 20)
        }
    }

    private var compareButton: some View {
        Button {
            let left = CompareSide(name: name, fmId: fm?.id, espn: espn == nil ? nil : ref, team: fm?.j["team"]["name"].string ?? espn?.team,
                                   photo: photoURLs.first, position: fm?.j["position"]["key"].string)
            DrawerCenter.shared.present(height: 0.86) { CompareDrawer(left: left, leftFM: fm, leftESPN: espn, sportKey: ref.leagueKey) }
        } label: {
            Label(L.s("Compare with…"), systemImage: "arrow.left.arrow.right")
                .font(.rounded(17, .heavy)).frame(maxWidth: .infinity).frame(height: 54)
                .i20Glass(Capsule(), tint: DS.emerald.opacity(0.4), interactive: true)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Soccer sections

struct SeasonStoryCard: View {
    let fm: FMProfile
    var body: some View {
        let lines = Self.lines(fm)
        if !lines.isEmpty {
            PPCard(symbol: "sparkles", title: L.s("Season story"), trailing: storyTrailing) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                        HStack(alignment: .top, spacing: 10) {
                            I20Icon(l.0, size: 13, weight: .bold).foregroundStyle(l.2)
                                .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(l.2.opacity(0.16)))
                            Text(l.1).font(.rounded(16, .semibold)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        if i < lines.count - 1 { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 38) }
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
                FlowRow(spacing: 8) {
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
        return HStack(spacing: 6) {
            Text(L.s(x["title"].string ?? "")).font(.rounded(14, .bold)).lineLimit(1)
            Text(good ? L.f("top %d%%", max(1, 100 - p)) : L.f("bottom %d%%", max(1, p)))
                .font(.num(12, .heavy)).foregroundStyle(.black)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(Capsule().fill(good ? Color(red: 0.3, green: 0.85, blue: 0.5) : Color(red: 1, green: 0.55, blue: 0.4)))
        }
        .padding(.horizontal, 10).frame(height: 34)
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
                HStack(spacing: 8) {
                    ForEach(Array(games.enumerated()), id: \.offset) { _, g in
                        Button { Links.game(date: PP.iso(g["date"].string), team: team, opponent: g["opponent"].string, leagueKey: leagueKey, store: store, router: router) } label: {
                            VStack(spacing: 6) {
                                TeamLogo(url: g["opponentCrest"].url, size: 30, fallbackText: String((g["opponent"].string ?? "").prefix(3)))
                                let r = g["rating"].double ?? 0
                                Text(String(format: "%.1f", r)).font(.num(15, .heavy)).foregroundStyle(.black).frame(width: 44, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(PPGameRow.ratingColor(r)))
                                Text(result(g)).font(.rounded(11, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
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
                VStack(spacing: 8) {
                    RadarShape(values: items.map { Double($0["pct"].int ?? 0) / 100 }, labels: items.map { L.s($0["title"].string ?? "") }, pcts: items.map { $0["pct"].int ?? 0 }, tint: tint,
                               showPlayer: showPlayer, showAverage: showAverage)
                        .frame(height: 230)
                        .animation(.easeOut(duration: 0.2), value: showPlayer)
                        .animation(.easeOut(duration: 0.2), value: showAverage)
                    HStack(spacing: 8) {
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
            HStack(spacing: 6) {
                Capsule().stroke(color, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : []))
                    .background(Capsule().fill(dashed ? Color.clear : color.opacity(on ? 0.5 : 0)))
                    .frame(width: 16, height: 8)
                Text(title).font(.rounded(12.5, .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(on ? DS.pearl : DS.slate)
            .padding(.horizontal, 10).padding(.vertical, 7)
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
                    .frame(width: 92)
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
            VStack(spacing: 8) {
                GeometryReader { geo in
                    let w = geo.size.width, h = geo.size.height
                    ZStack(alignment: .topLeading) {
                        Path { p in p.move(to: CGPoint(x: 4, y: h)); p.addLine(to: CGPoint(x: 4, y: 4)); p.addLine(to: CGPoint(x: w - 4, y: 4)); p.addLine(to: CGPoint(x: w - 4, y: h)) }
                            .stroke(Color.white.opacity(0.85), lineWidth: 4)
                        Rectangle().fill(Color.white.opacity(0.25)).frame(height: 1).offset(y: h - 1)
                        ForEach(Array(shots.enumerated()), id: \.offset) { _, s in
                            let x = ((s["x"].double ?? 34) - 30.34) / 7.32, y = (s["y"].double ?? 0) / 2.44
                            Circle().fill(s["goal"].bool == true ? Color(red: 1, green: 0.35, blue: 0.3) : Color(red: 0.3, green: 0.85, blue: 0.5))
                                .frame(width: 10, height: 10)
                                .position(x: 4 + CGFloat(min(1.05, max(-0.05, x))) * (w - 8), y: h - CGFloat(min(1.1, max(0, y))) * (h - 8))
                        }
                    }
                }
                .frame(height: 120)
                .padding(.horizontal, 20)
                .environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 16) {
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
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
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
                        PPCareerRow(crest: c["crest"].url, team: team, years: yrs, value: c["apps"].int.map(String.init),
                                    unit: i >= clubs.count ? L.s("caps") : L.s("games")) {
                            Links.team(team, leagueKey: i == 0 ? leagueKey : nil, store: store, router: router)
                        }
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
                VStack(alignment: .leading, spacing: 8) {
                    Chart {
                        ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                            AreaMark(x: .value("d", p.0), y: .value("v", p.1)).foregroundStyle(LinearGradient(colors: [DS.mint.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                            LineMark(x: .value("d", p.0), y: .value("v", p.1)).foregroundStyle(DS.mint).lineStyle(StrokeStyle(lineWidth: 2.5))
                        }
                    }
                    .chartYAxis(.hidden)
                    .frame(height: 140)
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
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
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
                    HStack(spacing: 10) {
                        Text(r.0).font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 6)
                        Text(zip(t.labels, r.1).prefix(3).map { "\($0.1) \(StatNames.plain($0.0).lowercased())" }.joined(separator: " · "))
                            .font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(minHeight: 44)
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
                Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 9) {
                    GridRow { Text("").gridColumnAlignment(.leading); ForEach(t.labels, id: \.self) { Text(StatNames.plain($0)).lineLimit(2).frame(maxWidth: 64).fixedSize(horizontal: false, vertical: true) } }
                        .font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
                    ForEach(Array(t.rows.suffix(8).enumerated()), id: \.offset) { _, r in
                        GridRow {
                            Text(r.0).lineLimit(1).frame(minWidth: 90, alignment: .leading)
                            ForEach(Array(r.1.enumerated()), id: \.offset) { _, v in Text(v).lineLimit(1).fixedSize() }
                        }
                        .font(.num(14, .semibold)).monospacedDigit()
                    }
                }
                .padding(.trailing, 12)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

// MARK: - Compare (inline drawer, wired to the search index; suggestions before typing)

struct CompareSide: Hashable {
    var name: String
    var fmId: String?
    var espn: PlayerRef?
    var team: String?
    var photo: URL?
    var position: String?
}

struct CompareDrawer: View {
    let left: CompareSide
    let leftFM: FMProfile?
    let leftESPN: PlayerProfile?
    let sportKey: String
    @Environment(DataStore.self) private var store
    @State private var typed = ""
    @State private var query = PlayerQuery()
    @State private var right: CompareSide?
    @State private var rightFM: FMProfile?
    @State private var rightESPN: PlayerProfile?
    @State private var roster: [PlayerRef] = []
    @FocusState private var focused: Bool

    private var soccer: Bool { sportKey.hasPrefix("soccer") }

    var body: some View {
        VStack(spacing: 0) {
            DrawerTitle(title: L.s("Compare"), subtitle: right == nil ? L.f("%@ vs …", left.name) : L.f("%@ vs %@", left.name, right!.name),
                        trailing: right == nil ? nil : AnyView(Button(L.s("Change")) { right = nil; rightFM = nil; rightESPN = nil }.font(.rounded(16, .heavy)).foregroundStyle(DS.mint)))
            if let right { result(right) } else { picker }
        }
        .task { if !soccer { await loadRoster() } }
    }

    private var picker: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                I20Icon("magnifyingglass", size: 16, weight: .semibold).foregroundStyle(Theme.secondary)
                TextField(L.s("Search any player"), text: $typed).font(.rounded(17, .semibold)).autocorrectionDisabled().textInputAutocapitalization(.words).focused($focused)
                if query.pending { ProgressView().controlSize(.small).tint(.white) }
            }
            .padding(.horizontal, 14).frame(height: 48)
            .i20Glass(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 14)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    let q = typed.trimmingCharacters(in: .whitespaces)
                    if soccer {
                        let list: [PlayerQuery.Hit] = q.count >= 2 ? query.hits : suggestions
                        if q.count < 2 { Text(L.s("Suggestions")).font(.rounded(14, .heavy)).foregroundStyle(Theme.secondary).padding(.vertical, 6) }
                        ForEach(list.filter { $0.id != left.fmId }) { h in
                            Button { pick(CompareSide(name: h.name, fmId: h.id, espn: nil, team: h.team, photo: h.photoURL, position: h.pos)) } label: { row(h.name, h.team, h.photoURL) }
                                .buttonStyle(PressableRowStyle())
                        }
                        if q.count >= 2, query.hits.isEmpty, !query.pending { Text(L.s("No players found")).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).padding(.vertical, 8) }
                    } else {
                        let list = roster.filter { q.count < 2 || $0.name.localizedCaseInsensitiveContains(q) }.prefix(60)
                        if roster.isEmpty { ForEach(0..<4, id: \.self) { _ in SkeletonRow() } }
                        ForEach(Array(list)) { r in
                            Button { pick(CompareSide(name: r.name, fmId: nil, espn: r, team: nil, photo: nil, position: nil)) } label: { row(r.name, nil, nil) }.buttonStyle(PressableRowStyle())
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .task(id: typed) { if soccer { await query.run(typed, timeout: 3) } }
    }

    /// Before typing: players of the same position from the same club and the top of the index.
    private var suggestions: [PlayerQuery.Hit] {
        SearchIndex.shared.warm()
        let pos = left.position.map { $0.hasPrefix("keeper") ? "k" : nil } ?? nil
        let all = SearchIndex.shared.players
        let sameTeam = all.filter { $0.team != nil && $0.team == left.team && $0.name != left.name }.prefix(4)
        let top = all.filter { pos == nil || $0.pos == pos }.sorted { $0.rank < $1.rank }.prefix(16)
        var seen = Set<String>()
        return (Array(sameTeam) + Array(top)).filter { seen.insert($0.id).inserted }.prefix(18).map(PlayerQuery.hit)
    }

    private func row(_ name: String, _ team: String?, _ photo: URL?) -> some View {
        HStack(spacing: 12) {
            PPFace(urls: photo.map { [$0] } ?? [], name: name, size: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.rounded(16, .bold)).lineLimit(1)
                if let team { Text(team).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1) }
            }
            Spacer()
            I20Icon("chevron.forward", size: 12, weight: .heavy).foregroundStyle(Theme.tertiary)
        }
        .frame(minHeight: 54).contentShape(Rectangle())
    }

    private func pick(_ s: CompareSide) {
        Haptics.select(); focused = false
        right = s
        Task {
            if let id = s.fmId, let j = await PP.get("pp/player", ["id": id]) { rightFM = FMProfile(j: j) }
            if let r = s.espn { rightESPN = await PlayerService.load(r) }
        }
    }

    @ViewBuilder private func result(_ r: CompareSide) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    side(left.name, left.photo); Spacer(); Text(L.s("vs")).font(.rounded(15, .heavy)).foregroundStyle(Theme.tertiary); Spacer(); side(r.name, r.photo ?? rightFM?.j["photo"].url)
                }
                let rows = compareRows
                if rows.isEmpty { PPSkeleton() }
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, x in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        let a = Double(x.1.replacingOccurrences(of: ",", with: "")) ?? 0, b = Double(x.2.replacingOccurrences(of: ",", with: "")) ?? 0
                        let flip = StrengthsCard.lowIsGood(x.3)
                        HStack {
                            Text(x.1).font(.num(17, .heavy)).foregroundStyle((flip ? a < b : a > b) ? DS.mint : .white).frame(width: 70, alignment: .leading)
                            Spacer(); Text(x.0).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center); Spacer()
                            Text(x.2).font(.num(17, .heavy)).foregroundStyle((flip ? b < a : b > a) ? DS.mint : .white).frame(width: 70, alignment: .trailing)
                        }
                        .frame(minHeight: 40)
                    }
                }
                .padding(14).glassCard(radius: 22)
                .environment(\.layoutDirection, .leftToRight)
            }
            .padding(.horizontal, 14).padding(.bottom, 20)
        }
    }

    private func side(_ name: String, _ photo: URL?) -> some View {
        VStack(spacing: 6) {
            PPFace(urls: photo.map { [$0] } ?? [], name: name, size: 64)
            Text(name).font(.rounded(14, .heavy)).lineLimit(2).multilineTextAlignment(.center).frame(width: 120)
        }
    }

    /// (label, left, right, key)
    private var compareRows: [(String, String, String, String)] {
        if let a = leftFM, let b = rightFM {
            let keys = a.keeper && b.keeper
                ? ["saves", "save_percentage", "goals_conceded", "goals_prevented", "clean_sheet_team_title", "long_ball_succeeeded_accuracy"]
                : ["goals", "assists", "expected_goals", "expected_assists", "shots", "chances_created", "successful_passes_accuracy", "dribbles_succeeded", "duel_won_percent", "recoveries"]
            let top: [(String, String, String, String)] = ["rating", "matches_uppercase", "minutes_played"].compactMap { k in
                guard let x = a.j["top"].array.first(where: { $0["key"].string == k }), let y = b.j["top"].array.first(where: { $0["key"].string == k }) else { return nil }
                return (L.s(x["title"].string ?? k), x["value"].string ?? "–", y["value"].string ?? "–", k)
            }
            return top + keys.compactMap { k in
                guard let x = a.item(k) else { return nil }
                return (L.s(x["title"].string ?? k), x["value"].string ?? "–", b.val(k) ?? "–", k)
            }
        }
        if let a = leftESPN?.seasons, let b = rightESPN?.seasons, let ra = a.rows.last, let rb = b.rows.last {
            return a.labels.enumerated().map { i, l in (StatNames.plain(l), ra.1[safe: i] ?? "–", b.labels.firstIndex(of: l).flatMap { rb.1[safe: $0] } ?? "–", l) }
        }
        return []
    }

    private func loadRoster() async {
        var list: [PlayerRef] = []
        for t in store.prefs.followedTeams where t.leagueKey == sportKey { await store.loadTeamPage(t.leagueKey, teamId: t.teamId) }
        for (k, page) in store.teamPagesSnapshot where k.hasPrefix(sportKey + "#") {
            list += page.roster.map { PlayerRef(leagueKey: sportKey, athleteId: $0.id, name: $0.name) }
        }
        roster = list.filter { $0.athleteId != left.espn?.athleteId }.sorted { $0.name < $1.name }
    }
}
