import SwiftUI

/// Opens a player page from anywhere (lineup, box score, roster, search).
struct PlayerRef: Identifiable, Hashable { var id: String { leagueKey + "#" + athleteId }; let leagueKey: String; let athleteId: String; let name: String }

struct StatTable: Hashable { var labels: [String]; var rows: [(String, [String])]
    static func == (a: Self, b: Self) -> Bool { a.labels == b.labels && a.rows.map(\.0) == b.rows.map(\.0) }
    func hash(into h: inout Hasher) { h.combine(labels) }
}

struct PlayerProfile {
    var name: String; var jersey: String?; var position: String?; var team: String?; var teamLogo: URL?
    var nationality: String?; var flag: URL?; var age: Int?; var dob: String?; var birthPlace: String?
    var height: String?; var weight: String?; var hand: String?; var experience: String?; var draft: String?; var debut: String?
    var headshot: URL?; var teamColor: String?; var status: String?; var injury: String?; var injuryReturn: String?
    var seasons: StatTable?; var gamelog: StatTable?; var splits: StatTable?; var awards: [(String, String)] = []
}

enum PlayerService {
    static let web = "https://site.web.api.espn.com/apis/common/v3/sports"

    static func load(_ ref: PlayerRef) async -> PlayerProfile? {
        let base = "\(web)/\(ref.leagueKey)/athletes/\(ref.athleteId)"
        async let bioJ = fetch(base)
        async let ovJ = fetch(base + "/overview")
        async let glJ = fetch(base + "/gamelog")
        async let spJ = fetch(base + "/splits")
        guard let bio = await bioJ else { return nil }
        let a = bio["athlete"]
        var p = PlayerProfile(name: a["displayName"].string ?? ref.name)
        p.jersey = a["jersey"].string; p.position = a["position"]["displayName"].string
        p.team = a["team"]["displayName"].string; p.teamLogo = a["team"]["logos"][0]["href"].url ?? a["team"]["logo"].url
        p.nationality = a["citizenship"].string ?? a["flag"]["alt"].string; p.flag = a["flag"]["href"].url
        p.age = a["age"].int
        p.dob = Self.birthDate(a["dateOfBirth"].string, display: a["displayDOB"].string).map(GameText.longDate) ?? a["displayDOB"].string
        p.birthPlace = a["displayBirthPlace"].string
        p.teamColor = a["team"]["color"].string
        p.height = a["displayHeight"].string; p.weight = a["displayWeight"].string
        p.hand = a["hand"]["displayValue"].string ?? a["foot"]["displayValue"].string ?? a["bats"]["displayValue"].string
        p.experience = a["displayExperience"].string; p.draft = a["displayDraft"].string; p.debut = a["debutYear"].string
        p.headshot = a["headshot"]["href"].url
        p.status = a["status"]["name"].string
        let inj = a["injuries"][0]
        if inj.exists {
            // ESPN sends e.g. status "Out" + type "Back" (the body part): show "Out · Back injury".
            let part = L.isArabic ? nil : inj["details"]["type"].string.map { $0 + " " + L.s("injury") }
            p.injury = [inj["status"].string.map { L.s($0) }, part].compactMap { $0 }.joined(separator: " · ")
            p.injuryReturn = ESPNDate.parse(inj["details"]["returnDate"].string).map(GameText.shortDate)
        }
        if let ov = await ovJ {
            let s = ov["statistics"]
            p.seasons = StatTable(labels: s["labels"].array.compactMap(\.string),
                                  rows: s["splits"].array.map { ($0["displayName"].string ?? "", $0["stats"].array.compactMap(\.string)) })
            p.awards = ov["awards"].array.map { ($0["name"].string ?? "", $0["displayCount"].string ?? "") }
        }
        if let gl = await glJ {
            let labels = gl["labels"].array.compactMap(\.string)
            let meta = gl["events"].dict
            let evs = gl["seasonTypes"][0]["categories"].array.flatMap { $0["events"].array }.prefix(10)
            p.gamelog = StatTable(labels: labels, rows: evs.map { e in
                let id = e["eventId"].string ?? ""
                let m = meta[id]
                let opp = (m?["atVs"].string ?? "") + " " + (m?["opponent"]["abbreviation"].string ?? "")
                let res = (m?["gameResult"].string ?? "") + " " + (m?["score"].string ?? "")
                return ("\(opp) \(res)", e["stats"].array.compactMap(\.string))
            })
        }
        if let sp = await spJ {
            let labels = sp["labels"].array.compactMap(\.string)
            let rows = sp["splitCategories"][0]["splits"].array.map { ($0["displayName"].string ?? "", $0["stats"].array.compactMap(\.string)) }
            if !rows.isEmpty { p.splits = StatTable(labels: labels, rows: rows) }
        }
        return p
    }

    /// "1984-12-30T08:00Z" (ISO, minutes only) or "30/12/1984".
    static func birthDate(_ iso: String?, display: String?) -> Date? {
        let utc = TimeZone(identifier: "UTC")
        if let iso, iso.count >= 10 {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = utc
            f.dateFormat = "yyyy-MM-dd"
            if let d = f.date(from: String(iso.prefix(10))) { return d }
        }
        if let display {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = utc
            for fmt in ["d/M/yyyy", "M/d/yyyy"] { f.dateFormat = fmt; if let d = f.date(from: display) { return d } }
        }
        return nil
    }

    static func fetch(_ s: String) async -> J? {
        guard let u = URL(string: s), let (d, r) = try? await URLSession.shared.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? J(data: d)
    }
}

struct PlayerPageView: View {
    let ref: PlayerRef
    @State private var p: PlayerProfile?
    @State private var loaded = false
    @State private var compare: PlayerRef?
    @State private var photoURLs: [URL] = []
    @Environment(DataStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                if let p {
                    if let inj = p.injury {
                        Label(inj + (p.injuryReturn.map { " · \(L.s("Return")) \($0)" } ?? ""), systemImage: "cross.case.fill")
                            .font(.rounded(15, .semibold)).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading).card()
                    }
                    infoGrid(p)
                    if let s = p.seasons { table(L.s("Season"), s) }
                    if let g = p.gamelog, !g.rows.isEmpty { table(L.s("Last games"), g) }
                    if let s = p.splits { table(L.s("Splits"), s) }
                    if !p.awards.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L.s("Awards")).font(.rounded(18, .heavy))
                            ForEach(p.awards, id: \.0) { a in HStack { Text(a.1).font(.rounded(15, .bold)).frame(width: 36, alignment: .leading); Text(a.0).font(.rounded(15, .regular)) } }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).card()
                    }
                    Button { compare = ref } label: { Label(L.s("Compare with…"), systemImage: "arrow.left.arrow.right").frame(maxWidth: .infinity).card(padding: 12) }
                        .buttonStyle(.plain).font(.rounded(18, .heavy))
                } else if loaded {
                    EmptyCard(title: L.s("No stats yet")).card()
                } else {
                    SkeletonCard(lines: 3)
                    SkeletonCard(lines: 4)
                }
            }
            .padding(12)
        }
        .scrollIndicators(.hidden)
        .background(ScreenBackground(tint: Color(hex: p?.teamColor, fallback: Color(white: 0.3))))
        .pageChrome()
        .task {
            p = await PlayerService.load(ref); loaded = true
            photoURLs = ref.leagueKey.hasPrefix("soccer") ? await PlayerPhotos.shared.urls(name: p?.name ?? ref.name, espn: p?.headshot) : [p?.headshot].compactMap { $0 }
        }
        .sheet(item: $compare) { x in Group { PlayerCompareView(left: x) }.appDirection() }
    }

    private var header: some View {
        VStack(spacing: 8) {
            let d: CGFloat = 116
            ZStack {
                Circle().fill(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                CachedImage(urls: photoURLs, contentMode: .fill, fillAlignment: .top) {
                    Text(monogram).font(.rounded(36, .bold)).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.top, 6)
            }
            .frame(width: d, height: d)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5))
            .overlay(alignment: .bottomTrailing) {
                if let f = p?.flag {
                    CachedImage(f, contentMode: .fill) { Color.white.opacity(0.2) }
                        .frame(width: 26, height: 26)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                        .offset(x: -4, y: -4)
                }
            }
            .padding(.top, 52)
            Text(p?.name ?? ref.name).font(.rounded(26, .bold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            HStack(spacing: 6) {
                if let j = p?.jersey { Text("#\(j)").fontWeight(.bold) }
                if let pos = p?.position { Text(pos) }
                if let t = p?.team { TeamLogo(url: p?.teamLogo, size: 18); Text(t) }
            }
            .font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var monogram: String { (p?.name ?? ref.name).split(separator: " ").compactMap(\.first).prefix(2).map(String.init).joined() }

    private func infoGrid(_ p: PlayerProfile) -> some View {
        let items: [(String, String?)] = [(L.s("Age"), p.age.map(String.init)), (L.s("Born"), p.dob), (L.s("Birthplace"), p.birthPlace),
                                          (L.s("Nationality"), p.nationality), (L.s("Height"), p.height), (L.s("Weight"), p.weight),
                                          (L.s("Foot / hand"), p.hand), (L.s("Experience"), p.experience), (L.s("Draft"), p.draft), (L.s("Debut"), p.debut)]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
            ForEach(items.filter { $0.1 != nil }, id: \.0) { k, v in
                VStack(alignment: .leading, spacing: 2) {
                    Text(k).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary)
                    Text(v ?? "").font(.rounded(15, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .card()
    }

    private func table(_ title: String, _ t: StatTable) -> some View {
        let grid = Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 9) {
            GridRow { Text("").gridColumnAlignment(.leading); ForEach(t.labels, id: \.self) { Text($0).lineLimit(1).fixedSize() } }
                .font(.rounded(11, .semibold)).foregroundStyle(Theme.tertiary)
            ForEach(Array(t.rows.enumerated()), id: \.offset) { _, r in
                GridRow {
                    Text(r.0).lineLimit(1).frame(minWidth: 96, alignment: .leading)
                    ForEach(Array(r.1.enumerated()), id: \.offset) { _, v in Text(v).lineLimit(1).fixedSize() }
                }
                .font(.num(14, .regular)).monospacedDigit()
            }
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.rounded(17, .bold)).frame(maxWidth: .infinity, alignment: .leading)
            ViewThatFits(in: .horizontal) {
                grid
                ScrollView(.horizontal, showsIndicators: false) { grid.padding(.trailing, 16) }
                    .mask(HStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                    })
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// Side-by-side season comparison of two players from the same league (pick the second from the team lists).
struct PlayerCompareView: View {
    let left: PlayerRef
    @Environment(\.dismiss) private var dismiss
    @Environment(DataStore.self) private var store
    @State private var right: PlayerRef?
    @State private var a: PlayerProfile?
    @State private var b: PlayerProfile?
    @State private var query = ""
    @State private var candidates: [PlayerRef] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let right, let a, let b, let sa = a.seasons?.rows.first, let sb = b.seasons?.rows.first {
                        HStack { Text(a.name).font(.rounded(18, .heavy)); Spacer(); Text(b.name).font(.rounded(18, .heavy)) }
                        ForEach(Array((a.seasons?.labels ?? []).enumerated()), id: \.offset) { i, label in
                            let va = sa.1[safe: i] ?? "–", vb = (b.seasons?.labels.firstIndex(of: label)).flatMap { sb.1[safe: $0] } ?? "–"
                            let da = Double(va) ?? 0, db = Double(vb) ?? 0
                            HStack {
                                Text(va).fontWeight(da > db ? .heavy : .regular).foregroundStyle(da > db ? Theme.brand : .white)
                                Spacer(); Text(label).font(.rounded(12, .regular)).foregroundStyle(Theme.secondary); Spacer()
                                Text(vb).fontWeight(db > da ? .heavy : .regular).foregroundStyle(db > da ? Theme.brand : .white)
                            }
                            .monospacedDigit()
                        }
                        .card()
                        Button(L.s("Change")) { self.right = nil; _ = right }.font(.rounded(15, .regular))
                    } else {
                        TextField(L.s("Search players"), text: $query).padding(10).background(Capsule().fill(Color.white.opacity(0.1)))
                        ForEach(candidates.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }.prefix(60)) { c in
                            Button { right = c; Task { b = await PlayerService.load(c) } } label: { Text(c.name).frame(maxWidth: .infinity, alignment: .leading) }
                                .buttonStyle(.plain).padding(.vertical, 4)
                        }
                    }
                }
                .padding(14)
                .environment(\.layoutDirection, .leftToRight)
            }
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: L.s("Compare"), trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 44) { dismiss() }))
                    .pinnedTopBar()
            }
            .task {
                a = await PlayerService.load(left)
                // Candidates: rosters of followed teams in the same league + cached team pages.
                var list: [PlayerRef] = []
                for t in store.prefs.followedTeams where t.leagueKey == left.leagueKey {
                    await store.loadTeamPage(t.leagueKey, teamId: t.teamId)
                }
                for (k, page) in store.teamPagesSnapshot where k.hasPrefix(left.leagueKey + "#") {
                    list += page.roster.map { PlayerRef(leagueKey: left.leagueKey, athleteId: $0.id, name: $0.name) }
                }
                candidates = list.filter { $0.athleteId != left.athleteId }.sorted { $0.name < $1.name }
            }
        }
        .preferredColorScheme(.dark)
    }
}
