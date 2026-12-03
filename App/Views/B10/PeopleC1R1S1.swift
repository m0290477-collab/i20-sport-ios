import SwiftUI

// MARK: - Build 10: coach (C1), referee (R1) and stadium (S1) pages in the P2 visual language.
// Referee season numbers are our own sums over the league's finished games (computed and cached on the relay).

private struct PeopleHero<Badge: View>: View {
    let photo: [URL]
    let name: String
    let line: String
    let tint: Color
    var chips: [(String, URL?)] = []
    var onLine: (() -> Void)? = nil
    @ViewBuilder var badge: () -> Badge
    var body: some View {
        HStack(alignment: .center, spacing: 14.5) {
            ZStack(alignment: .bottomTrailing) {
                PPFace(urls: photo, name: name, size: 100.5, ring: tint)
                badge()
            }
            VStack(alignment: .leading, spacing: 7.5) {
                Text(name).font(.rounded(28, .heavy)).lineLimit(2).minimumScaleFactor(0.6)
                Button { onLine?() } label: {
                    Text(line).font(.rounded(15, .bold)).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain).disabled(onLine == nil)
                FlowRow(spacing: 5.5) { ForEach(Array(chips.enumerated()), id: \.offset) { PPChip(text: $0.element.0, flag: $0.element.1) } }
            }
            Spacer(minLength: 0)
        }
        .padding(14.5)
        .background(RoundedRectangle(cornerRadius: 25.5, style: .continuous).fill(LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .glassCard(radius: 25.5)
    }
}

// MARK: Coach C1

struct CoachPage: View {
    let coach: MCCoach
    let team: String
    let logo: URL?
    let color: Color
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var j: J?
    @State private var loaded = false

    var body: some View { VStack(spacing: 12.5) { content }.task { await load() } }

    @ViewBuilder private var content: some View {
        let born = PP.day(j?["born"].string)
        let age = PP.age(born) ?? coach.age
        PeopleHero(photo: [j?["photo"].url, j?["wikiPhoto"].url].compactMap { $0 }, name: j?["name"].string ?? coach.name,
                   line: L.s("Head coach") + " · " + (j?["team"]["name"].string ?? team), tint: color,
                   chips: [(coach.country ?? j?["country"]["name"].string).map { (L.s($0), nil) }, age.map { a in (born.map { L.f("%d · born %@", a, PP.dayText($0)) } ?? "\(a)", nil) }].compactMap { $0 },
                   onLine: { Links.team(j?["team"]["name"].string ?? team, leagueKey: nil, fmId: j?["team"]["id"].string, crest: logo ?? j?["team"]["crest"].url, store: store, router: router) }) {
            TeamLogo(url: logo ?? j?["team"]["crest"].url, size: 27, fallbackText: "").padding(3.5).background(Circle().fill(Color.black.opacity(0.7)))
        }
        if let j {
            record(j)
            recent(j)
            history(j)
            TrophyCard(items: j["trophies"].array)
            if let bio = j["bio"].string, !L.isArabic {
                PPCard(symbol: "text.quote", title: L.s("About")) { Text(bio).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        } else if !loaded { PPSkeleton() }
        else { EmptyCard(title: L.s("No more details yet")).card() }
    }

    init(coach: MCCoach, team: String, logo: URL?, color: Color) {
        self.coach = coach; self.team = team; self.logo = logo; self.color = color
        // b39: the coach's saved page draws in the first frame; the relay refresh replaces it silently.
        let saved = coach.id.flatMap { PP.peek("pp/coach", ["id": $0]) } ?? PP.peek("pp/coach", ["name": coach.name, "team": team])
        _j = State(initialValue: saved)
        _loaded = State(initialValue: saved != nil)
    }

    private func load() async {
        var r: J? = nil
        if let id = coach.id { r = await PP.get("pp/coach", ["id": id]) }
        if r == nil { r = await PP.get("pp/coach", ["name": coach.name, "team": team]) }
        if let r { j = r }
        loaded = true
    }

    @ViewBuilder private func record(_ j: J) -> some View {
        let c = j["record"]["current"]
        if let m = c["matches"].int, m > 0 {
            let w = c["wins"].int ?? 0, d = c["draws"].int ?? 0, l = c["losses"].int ?? 0
            PPCard(symbol: "chart.bar.fill", title: L.s("Record here"), trailing: c["team"].string) {
                VStack(spacing: 9) {
                    HStack(spacing: 7.5) {
                        PPTile(value: "\(m)", label: L.s("Games"))
                        PPTile(value: "\(w)", label: L.s("Wins"))
                        PPTile(value: "\(d)", label: L.s("Draws"))
                        PPTile(value: "\(l)", label: L.s("Losses"))
                    }
                    ResultBar(home: w, draw: d, away: l, labels: (L.s("Won"), L.s("Drawn"), L.s("Lost")))
                    if let p = c["ppg"].double { Text(L.f("%@ points per game", String(format: "%.2f", p))).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
    }

    @ViewBuilder private func recent(_ j: J) -> some View {
        let games = j["recent"].array.prefix(6)
        if !games.isEmpty {
            let t = j["team"]["name"].string ?? team
            PPCard(symbol: "calendar", title: L.s("Last games"), trailing: L.f("%@ score first", t)) {
                VStack(spacing: 0) {
                    ForEach(Array(games.enumerated()), id: \.offset) { i, g in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        let gf = g["gf"].int ?? 0, ga = g["ga"].int ?? 0
                        PPGameRow(date: PP.iso(g["date"].string), crest: g["opponentCrest"].url, opponent: g["opponent"].string ?? "", home: g["home"].bool, extra: g["league"].string.map(L.s),
                                  score: "\(gf)–\(ga)", pill: (gf > ga ? L.s("W") : gf == ga ? L.s("D") : L.s("L"), gf > ga ? Color(red: 0.3, green: 0.85, blue: 0.5) : gf == ga ? Color.white.opacity(0.6) : Color(red: 1, green: 0.42, blue: 0.35))) {
                            Links.game(date: PP.iso(g["date"].string), team: t, opponent: g["opponent"].string, leagueKey: PP.leagueKey(named: g["league"].string), store: store, router: router)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func history(_ j: J) -> some View {
        let h = j["record"]["history"].array.filter { ($0["matches"].int ?? 0) > 0 }
        let steps = h.isEmpty ? j["coachCareer"].array : h
        if !steps.isEmpty {
            PPCard(symbol: "arrow.triangle.turn.up.right.diamond.fill", title: L.s("Managerial career")) {
                VStack(spacing: 0) {
                    ForEach(Array(steps.prefix(10).enumerated()), id: \.offset) { i, s in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        let name = s["team"].string ?? ""
                        let yrs = [PP.year(s["start"].string), s["end"].string == nil ? L.s("now") : PP.year(s["end"].string)].compactMap { $0 }.joined(separator: " – ")
                        let sub = s["matches"].int.map { m in L.f("%d games · %d%% won", m, Int((Double(s["wins"].int ?? 0) / Double(max(m, 1)) * 100).rounded())) }
                        let tid = s["teamId"].string, crest = s["crest"].url
                        PPCareerRow(crest: crest, team: name, years: [yrs, sub].compactMap { $0 }.joined(separator: " · "), value: nil, unit: "",
                                    action: Links.canOpenTeam(fmId: tid, crest: crest) ? { Links.team(name, leagueKey: nil, fmId: tid, crest: crest, store: store, router: router) } : nil)
                    }
                }
            }
        }
    }
}

/// Three-part result bar (home win · draw · away win, or won · drawn · lost) with percentages.
struct ResultBar: View {
    let home: Int, draw: Int, away: Int
    var labels: (String, String, String) = (L.s("Home win"), L.s("Draw"), L.s("Away win"))
    private var total: Int { max(1, home + draw + away) }
    private var parts: [(Int, Color)] {
        [(home, Color(red: 0.3, green: 0.88, blue: 0.62)), (draw, Color(white: 0.7)), (away, Color(red: 0.45, green: 0.72, blue: 1))]
    }
    private func pct(_ v: Int) -> Int { Int((Double(v) / Double(total) * 100).rounded()) }
    private func segWidth(_ v: Int, _ full: CGFloat) -> CGFloat {
        let raw: CGFloat = full * CGFloat(v) / CGFloat(total) - 2
        let floor: CGFloat = v > 0 ? 34 : 0
        return max(floor, raw)
    }
    @ViewBuilder private func segment(_ p: (Int, Color), _ full: CGFloat) -> some View {
        if p.0 > 0 {
            Text("\(pct(p.0))%").font(.num(15, .heavy)).foregroundStyle(.black)
                .frame(width: segWidth(p.0, full), height: 28)
                .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(p.1))
        }
    }
    private func keyItem(_ i: Int, _ label: String, _ n: Int) -> some View {
        HStack(spacing: 4.5) {
            Circle().fill(parts[i].1).frame(width: 8, height: 8)
            Text("\(label) \(n)").lineLimit(1).minimumScaleFactor(0.8)
        }
    }
    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                HStack(spacing: 3.0) {
                    segment(parts[0], geo.size.width)
                    segment(parts[1], geo.size.width)
                    segment(parts[2], geo.size.width)
                }
            }
            .frame(height: 28)
            HStack(spacing: 12.5) {
                keyItem(0, labels.0, home)
                Spacer(minLength: 0)
                keyItem(1, labels.1, draw)
                Spacer(minLength: 0)
                keyItem(2, labels.2, away)
            }
            .font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: Referee R1

struct RefereePage: View {
    let ref: MCReferee
    let league: String
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var j: J?
    @State private var loaded = false
    @State private var tries = 0

    init(ref: MCReferee, league: String) { self.ref = ref; self.league = league }

    var body: some View { VStack(spacing: 12.5) { content }.task { await load() } }

    @ViewBuilder private var content: some View {
        let s = j?["stats"]
        let leagueName = LeagueCatalog.league(league)?.name(L.language) ?? s?["league"].string
        PeopleHero(photo: [j?["photo"].url].compactMap { $0 }, name: ref.name, line: [L.s("Referee"), leagueName].compactMap { $0 }.joined(separator: " · "), tint: Theme.gold,
                   chips: [ref.country.map { (L.s($0), nil) }].compactMap { $0 }) { EmptyView() }
        if let s, (s["games"].int ?? 0) > 0 {
            PPCard(symbol: "chart.bar.fill", title: L.s("This season"), trailing: [leagueName, LeagueSeason.display(s["season"].string) ?? LeagueSeason.label(league)].compactMap { $0 }.joined(separator: " ")) {
                HStack(spacing: 7.5) {
                    PPTile(value: "\(s["games"].int ?? 0)", label: L.s("Games"))
                    PPTile(value: "\(s["yellows"].int ?? 0)", label: L.s("Yellow cards"))
                    PPTile(value: "\(s["reds"].int ?? 0)", label: L.s("Red cards"))
                    PPTile(value: "\(s["penalties"].int ?? 0)", label: L.s("Penalties given"))
                }
            }
            perGame(s)
            recent(s)
            PPCard(symbol: "waveform.path.ecg", title: L.s("Results in his games")) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(L.f("%@ · %d games", ref.name, s["games"].int ?? 0)).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary)
                    ResultBar(home: s["results"]["home"].int ?? 0, draw: s["results"]["draw"].int ?? 0, away: s["results"]["away"].int ?? 0)
                    Text(L.f("All referees · %d games", s["leagueGames"].int ?? 0)).font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).padding(.top, 3.5)
                    ResultBar(home: s["leagueResults"]["home"].int ?? 0, draw: s["leagueResults"]["draw"].int ?? 0, away: s["leagueResults"]["away"].int ?? 0)
                }
            }
        } else if !loaded || j?["building"].bool == true {
            PPSkeleton()
            if j?["building"].bool == true { Text(L.s("Adding up this season's games…")).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary) }
        } else {
            // No league sums (cup or a league we do not add up): the game's own numbers.
            RefereeCard(ref: ref)
        }
        if let bio = j?["bio"].string, !L.isArabic {
            PPCard(symbol: "text.quote", title: L.s("About")) { Text(bio).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }

    func load() async {
        while tries < 6 {
            tries += 1
            j = await PP.get("pp/referee", ["name": ref.name, "key": league])
            loaded = true
            if j?["building"].bool != true { break }
            try? await Task.sleep(for: .seconds(8))
        }
    }

    @ViewBuilder private func perGame(_ s: J) -> some View {
        let rows: [(String, String, Double?, Double?)] = [(L.s("Yellow cards"), "yellows", s["perGame"]["yellows"].double, s["leagueAvg"]["yellows"].double),
            (L.s("Fouls"), "fouls", s["perGame"]["fouls"].double, s["leagueAvg"]["fouls"].double),
            (L.s("Penalties"), "penalties", s["perGame"]["penalties"].double, s["leagueAvg"]["penalties"].double),
            (L.s("Red cards"), "reds", s["perGame"]["reds"].double, s["leagueAvg"]["reds"].double)]
        PPCard(symbol: "slider.horizontal.3", title: L.s("Per game vs the league"), trailing: L.f("%d league games", s["leagueGames"].int ?? 0)) {
            VStack(spacing: 10.5) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                    if let a = r.2, let b = r.3 {
                        let top = max(a, b, 0.01) * 1.15
                        HStack(spacing: 9) {
                            Text(r.0).font(.rounded(15, .bold)).frame(width: 93.5, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
                            VStack(alignment: .leading, spacing: 3.5) {
                                GeometryReader { g in Capsule().fill(Theme.gold).frame(width: max(6, g.size.width * a / top)) }.frame(height: 8)
                                GeometryReader { g in Capsule().fill(Color.white.opacity(0.25)).frame(width: max(6, g.size.width * b / top)) }.frame(height: 8)
                            }
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(fmt(a, r.1)).font(.num(16, .heavy))
                                Text(fmt(b, r.1)).font(.num(12, .semibold)).foregroundStyle(Theme.tertiary)
                            }
                            .frame(width: 46.5, alignment: .trailing)
                        }
                    }
                }
                HStack(spacing: 12.5) {
                    Label(ref.name, systemImage: "capsule.fill").foregroundStyle(Theme.gold)
                    Label(L.s("League average"), systemImage: "capsule.fill").foregroundStyle(Theme.tertiary)
                    Spacer()
                }
                .font(.rounded(12, .semibold)).imageScale(.small)
                if let a = s["perGame"]["yellows"].double, let b = s["leagueAvg"]["yellows"].double {
                    Text(a < b * 0.85 ? L.s("Shows fewer cards than most") : a > b * 1.15 ? L.s("Quick to show cards") : L.s("About average with cards"))
                        .font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func fmt(_ v: Double, _ k: String) -> String { k == "fouls" ? String(format: "%.1f", v) : String(format: "%.2f", v) }

    @ViewBuilder private func recent(_ s: J) -> some View {
        let games = s["recent"].array.prefix(6)
        if !games.isEmpty {
            PPCard(symbol: "calendar", title: L.s("Recent games"), trailing: L.s("cards shown")) {
                VStack(spacing: 0) {
                    ForEach(Array(games.enumerated()), id: \.offset) { i, g in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        Button { Links.game(date: PP.iso(g["date"].string), team: g["home"].string, opponent: g["away"].string, leagueKey: league, store: store, router: router) } label: {
                            HStack(spacing: 7.5) {
                                Text(PP.iso(g["date"].string).map { $0.formatted(.dateTime.day().month(.abbreviated).locale(L.language.locale)) } ?? "").font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).frame(width: 41.5, alignment: .leading)
                                TeamLogo(url: g["homeCrest"].url, size: 19.5, fallbackText: "")
                                Text(TeamNames.compact(g["home"].string ?? "")).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(g["hs"].int ?? 0)–\(g["as"].int ?? 0)").font(.num(15, .heavy))
                                Text(TeamNames.compact(g["away"].string ?? "")).font(.rounded(14, .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .trailing)
                                TeamLogo(url: g["awayCrest"].url, size: 19.5, fallbackText: "")
                                HStack(spacing: 3.0) {
                                    RoundedRectangle(cornerRadius: 2).fill(Theme.gold).frame(width: 9, height: 12.5)
                                    Text("\(g["yellows"].int ?? 0)").font(.num(14, .heavy))
                                    if (g["reds"].int ?? 0) > 0 { RoundedRectangle(cornerRadius: 2).fill(Theme.live).frame(width: 9, height: 12.5); Text("\(g["reds"].int ?? 0)").font(.num(14, .heavy)) }
                                }
                                .frame(width: 39.5, alignment: .trailing)
                            }
                            .frame(minHeight: 41.5).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                }
                .environment(\.layoutDirection, .leftToRight)
            }
        }
    }
}

// MARK: Stadium S1

struct VenuePage: View {
    let info: MCInfo
    let weather: MCWeather?
    let home: String?
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var j: J?
    @State private var loaded = false

    private var leagueKey: String? {
        guard let h = home.map(SearchIndex.fold) else { return nil }
        return store.teams.values.flatMap { $0 }.first { SearchIndex.fold($0.name) == h && $0.leagueKey.hasPrefix("soccer/") }?.leagueKey
    }

    init(info: MCInfo, weather: MCWeather?, home: String?) { self.info = info; self.weather = weather; self.home = home }

    var body: some View { VStack(spacing: 12.5) { content }.task { await load() } }

    @ViewBuilder private var content: some View {
        let v = j?["venue"]
        VStack(alignment: .leading, spacing: 7.5) {
            ZStack(alignment: .bottomLeading) {
                if let p = j?["photo"].url {
                    CachedImage(p, contentMode: .fill, maxPixel: 960) { StadiumArt().padding(27) }   // b29: 960 px server-resized mirror (was 1100 → 1280 copy)
                        .frame(height: 180).frame(maxWidth: .infinity).clipped()
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom))
                } else {
                    StadiumArt().frame(height: 135).padding(.horizontal, 36).padding(.top, 18).frame(maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 3.5) {
                    Text(v?["name"].string ?? info.venue ?? L.s("Venue")).font(.rounded(28, .heavy)).lineLimit(2).minimumScaleFactor(0.6)
                    Text([v?["city"].string ?? info.city, info.country.map { L.s($0) }].compactMap { $0 }.joined(separator: ", ")).font(.rounded(15, .bold)).foregroundStyle(Theme.secondary)
                }
                .padding(14.5)
            }
            if let h = home {
                Button { Links.team(h, leagueKey: leagueKey, store: store, router: router) } label: {
                    HStack(spacing: 7.5) {
                        TeamLogo(url: j?["team"]["crest"].url, size: 21.5, fallbackText: "")
                        Text(L.f("Home of %@", h)).font(.rounded(15, .bold))
                        I20Icon("chevron.forward", size: 10, weight: .heavy).foregroundStyle(Theme.tertiary)
                    }
                    .padding(.horizontal, 14.5).padding(.bottom, 12.5).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: 25.5, style: .continuous))
        .glassCard(radius: 25.5)
        facts(v)
        if let w = weather {
            PPCard(symbol: "cloud.sun.fill", title: L.s("Weather at kick-off")) {
                HStack(spacing: 7.5) {
                    PPTile(value: "\(Int(w.temp.rounded()))°C", label: L.s("Temperature"))
                    if let d = w.desc, !d.isEmpty { PPTile(value: L.s(d.capitalized), label: L.s("Conditions")) }
                    if let hm = w.humidity { PPTile(value: "\(hm)%", label: L.s("Humidity")) }
                    if let wind = w.wind { PPTile(value: String(format: "%.0f m/s", wind), label: L.s("Wind")) }
                }
            }
        }
        games
        if let a = j?["about"].string, !L.isArabic {
            PPCard(symbol: "text.quote", title: L.s("About")) { Text(a).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        if !loaded { PPSkeleton() }
    }

    func load() async {
        j = await PP.get("pp/venue", ["key": leagueKey ?? "", "team": home ?? "", "name": info.venue ?? ""])
        loaded = true
    }

    private static func venueTiles(cap: Int?, attendance: Int?, opened: Int?, surface: String?) -> [(String, String)] {
        var out: [(String, String)] = []
        if let c = cap { out.append((c.formatted(), L.s("Capacity"))) }
        if let a = attendance {
            var label: String = L.s("Attendance")
            if let c = cap {
                let pct: Int = Int(Double(a) / Double(max(c, 1)) * 100)
                label = L.f("Attendance · %d%% full", pct)
            }
            out.append((a.formatted(), label))
        }
        if let o = opened { out.append(("\(o)", L.s("Opened"))) }
        if let sf = surface { out.append((L.s(sf.capitalized), L.s("Surface"))) }
        return out
    }

    @ViewBuilder private func facts(_ v: J?) -> some View {
        let cap = v?["capacity"].int ?? info.capacity
        let tiles: [(String, String)] = Self.venueTiles(cap: cap, attendance: info.attendance,
                                                        opened: v?["opened"].int, surface: v?["surface"].string ?? info.surface)
        if !tiles.isEmpty {
            PPCard(symbol: "building.columns.fill", title: L.s("Stadium")) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7.5), GridItem(.flexible(), spacing: 7.5)], spacing: 7.5) {
                    ForEach(Array(tiles.enumerated()), id: \.offset) { PPTile(value: $0.element.0, label: $0.element.1) }
                }
            }
        }
    }

    @ViewBuilder private var games: some View {
        let last = j?["last"].array ?? [], next = j?["upcoming"].array ?? []
        if !last.isEmpty || !next.isEmpty {
            PPCard(symbol: "calendar", title: L.s("Games here"), trailing: home) {
                VStack(spacing: 0) {
                    ForEach(Array(next.prefix(2).enumerated()), id: \.offset) { _, g in
                        PPGameRow(date: PP.iso(g["date"].string), crest: g["opponentCrest"].url, opponent: g["opponent"].string ?? "", extra: L.s("Next"),
                                  score: PP.iso(g["date"].string).map { GameText.time($0) } ?? "") {
                            Links.game(date: PP.iso(g["date"].string), team: home, opponent: g["opponent"].string, leagueKey: leagueKey, store: store, router: router)
                        }
                        Rectangle().fill(Theme.hairline).frame(height: 1)
                    }
                    ForEach(Array(last.prefix(5).enumerated()), id: \.offset) { i, g in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        PPGameRow(date: PP.iso(g["date"].string), crest: g["opponentCrest"].url, opponent: g["opponent"].string ?? "",
                                  score: (g["score"].string ?? "").replacingOccurrences(of: " - ", with: "–")) {
                            Links.game(date: PP.iso(g["date"].string), team: home, opponent: g["opponent"].string, leagueKey: leagueKey, store: store, router: router)
                        }
                    }
                }
            }
        }
    }
}
/// Our own stadium drawing (no photo in the free data).
struct StadiumArt: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let bowl = Path(ellipseIn: CGRect(x: 0, y: h * 0.18, width: w, height: h * 0.78))
            ctx.fill(bowl, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<5 {
                let inset = CGFloat(i) * w * 0.035
                let r = CGRect(x: inset, y: h * 0.18 + inset * 0.55, width: w - inset * 2, height: h * 0.78 - inset * 1.1)
                ctx.stroke(Path(ellipseIn: r), with: .color(.white.opacity(0.12)), lineWidth: 1)
            }
            let pitch = CGRect(x: w * 0.27, y: h * 0.42, width: w * 0.46, height: h * 0.3)
            ctx.fill(Path(roundedRect: pitch, cornerRadius: 5.5), with: .linearGradient(Gradient(colors: [Theme.brand.opacity(0.9), Theme.brand.opacity(0.55)]), startPoint: CGPoint(x: 0, y: pitch.minY), endPoint: CGPoint(x: 0, y: pitch.maxY)))
            ctx.stroke(Path(roundedRect: pitch, cornerRadius: 5.5), with: .color(.white.opacity(0.7)), lineWidth: 1)
            var mid = Path(); mid.move(to: CGPoint(x: pitch.midX, y: pitch.minY)); mid.addLine(to: CGPoint(x: pitch.midX, y: pitch.maxY))
            ctx.stroke(mid, with: .color(.white.opacity(0.7)), lineWidth: 1)
            ctx.stroke(Path(ellipseIn: CGRect(x: pitch.midX - pitch.height * 0.18, y: pitch.midY - pitch.height * 0.18, width: pitch.height * 0.36, height: pitch.height * 0.36)), with: .color(.white.opacity(0.7)), lineWidth: 1)
            for x in [w * 0.12, w * 0.88] {
                var m = Path(); m.move(to: CGPoint(x: x, y: h * 0.32)); m.addLine(to: CGPoint(x: x, y: 0))
                ctx.stroke(m, with: .color(.white.opacity(0.35)), lineWidth: 2)
                ctx.fill(Path(ellipseIn: CGRect(x: x - 5, y: -2, width: 9, height: 5.5)), with: .color(Theme.gold.opacity(0.9)))
            }
        }
        .accessibilityHidden(true)
    }
}

