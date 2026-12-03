import SwiftUI

// MARK: - Build 43 (owner IMG_9214, 18:10–18:14): the Trophy cabinet, redesigned for every sport
//
// One shared cabinet for football (club + national-team titles from the player profile) and the US leagues
// (NBA / NFL / MLB / NHL awards from the athlete overview). No trophy photos: every row carries the same clean vector
// medallion (one gold style, one size), its symbol chosen by the kind of title, with the sport's own mark beside it.
// Rows are grouped Continental · League · Cup · International · Individual, sorted by importance, each with a count
// pill and its seasons as full chips ("2007/08" for a split season, "2014" for a one-year competition). The card shows
// the first 6; "Show all (N)" pushes the full cabinet page (no sheet). Only what the source lists is drawn: a kind with
// no rows is left out, and nothing is ever filled in.

enum TrophyKind: Int, CaseIterable, Hashable {
    case continental, league, cup, international, individual

    var title: String {
        switch self {
        case .continental: L.b43("tc.", "Continental")
        case .league: L.b43("tc.", "League")
        case .cup: L.b43("tc.", "Cups")
        case .international: L.b43("tc.", "International")
        case .individual: L.b43("tc.", "Individual awards")
        }
    }
}

enum TrophySport: Hashable {
    case football, basketball, americanFootball, baseball, hockey, other

    static func of(_ leagueKey: String?) -> TrophySport {
        let k = leagueKey ?? ""
        if k.hasPrefix("soccer") { return .football }
        if k.hasPrefix("basketball") { return .basketball }
        if k.hasPrefix("football") { return .americanFootball }
        if k.hasPrefix("baseball") { return .baseball }
        if k.hasPrefix("hockey") { return .hockey }
        return .other
    }

    /// The sport's own mark (SF Symbols, vector).
    var symbol: String {
        switch self {
        case .football: "soccerball"
        case .basketball: "basketball.fill"
        case .americanFootball: "football.fill"
        case .baseball: "baseball.fill"
        case .hockey: "hockey.puck.fill"
        case .other: "sportscourt.fill"
        }
    }

    /// NBA / NHL seasons run across two years; the source names them by the year they end in.
    var splitSeasons: Bool { self == .basketball || self == .hockey }
}

struct TrophyRow: Identifiable, Hashable {
    var id: String { name + "|" + String(kind.rawValue) }
    let name: String
    let count: Int
    /// Full season labels, newest first ("2007/08", "2014").
    let seasons: [String]
    let kind: TrophyKind
    /// Higher = more important inside its kind.
    let weight: Int
    /// Club(s) it was won with, when the source names them.
    let teams: [String]

    /// The medallion's symbol for this kind of title.
    var symbol: String {
        let n = name.lowercased()
        switch kind {
        case .continental: return n.contains("world") || n.contains("intercontinental") ? "globe.europe.africa.fill" : "star.circle.fill"
        case .league: return "trophy.fill"
        case .cup: return n.contains("super") || n.contains("shield") || n.contains("supercop") ? "shield.fill" : "rosette"
        case .international: return "flag.fill"
        case .individual:
            if n.contains("mvp") || n.contains("most valuable") || n.contains("hart") || n.contains("ballon") { return "crown.fill" }
            if n.contains("all-") || n.contains("all ") || n.contains("team") || n.contains("pro bowl") || n.contains("all-star") { return "star.fill" }
            return "medal.fill"
        }
    }
}

enum TrophyCabinetData {
    /// "2007/2008" → "2007/08", "2017 UAE" → "2017", "2023" → "2023". For split-season US leagues a bare year is the
    /// season's end: 2020 → "2019/20".
    static func season(_ raw: String, split: Bool = false) -> String {
        let s = raw.trimmingCharacters(in: .whitespaces)
        guard let r = try? NSRegularExpression(pattern: "(18|19|20)\\d{2}") else { return s }
        let ys = r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { Range($0.range, in: s).flatMap { Int(s[$0]) } }
        if ys.count >= 2, ys[ys.count - 1] == ys[0] + 1 { return String(format: "%d/%02d", ys[0], ys[ys.count - 1] % 100) }
        if let y = ys.first {
            // "2007/08" written short by the source stays as it is
            if let m = s.range(of: "^\\d{4}[/-]\\d{2}$", options: .regularExpression) { return String(s[m]).replacingOccurrences(of: "-", with: "/") }
            return split ? String(format: "%d/%02d", y - 1, y % 100) : String(y)
        }
        return s
    }

    static func endYear(_ label: String) -> Int {
        guard let r = try? NSRegularExpression(pattern: "\\d{2,4}") else { return 0 }
        let parts = r.matches(in: label, range: NSRange(label.startIndex..., in: label)).compactMap { Range($0.range, in: label).flatMap { Int(label[$0]) } }
        guard let first = parts.first else { return 0 }
        if parts.count >= 2, let last = parts.last, last < 100 { return (first / 100) * 100 + last }
        return parts.last ?? first
    }

    // MARK: classification

    private static func has(_ n: String, _ words: [String]) -> Bool { words.contains { n.contains($0) } }

    /// Football competition → kind + weight. National-team titles by name (the source does not flag them).
    static func football(_ name: String) -> (TrophyKind, Int) {
        let n = name.lowercased()
        if has(n, ["ballon", "golden boot", "golden ball", "player of the", "best player", "fifa the best", "top scorer", "golden shoe", "pichichi", "team of the"]) { return (.individual, 80) }
        if has(n, ["club world cup", "intercontinental"]) { return (.continental, 90) }
        if has(n, ["champions league", "libertadores", "afc champions", "caf champions", "concacaf champions", "champions cup"]) && !n.contains("international champions cup") {
            return (.continental, n.contains("arab") ? 70 : 100)
        }
        if has(n, ["europa league", "uefa cup", "sudamericana", "confederation cup", "caf confederation"]) { return (.continental, 80) }
        if has(n, ["conference league", "cup winners", "recopa", "afc cup"]) { return (.continental, 72) }
        if (n.contains("super cup") && has(n, ["uefa", "caf", "recopa"])) || n == "uefa super cup" { return (.continental, 65) }
        if has(n, ["world cup", "euro", "european championship", "copa américa", "copa america", "nations league", "africa cup", "africa cup of nations", "asian cup",
                   "gold cup", "olympic", "confederations cup", "finalissima", "arab cup", "gulf cup", "u20", "u-20", "u21", "u-21", "u17", "u-17", "u19", "u-19"]) {
            if n.contains("world cup") && !has(n, ["u20", "u-20", "u17", "u-17"]) { return (.international, 100) }
            if has(n, ["euro", "european championship", "copa am", "africa cup", "asian cup"]) && !has(n, ["u21", "u-21", "u19", "u-19", "u17", "u-17"]) { return (.international, 95) }
            if n.contains("olympic") { return (.international, 85) }
            if n.contains("nations league") { return (.international, 75) }
            if has(n, ["u20", "u-20", "u21", "u-21", "u17", "u-17", "u19", "u-19"]) { return (.international, 40) }
            return (.international, 60)
        }
        if n.contains("international champions cup") { return (.cup, 10) }
        if has(n, ["super cup", "supercup", "supercopa", "supercoppa", "supercoupe", "supercupa", "shield", "trophée des champions", "community", "süper kupa", "super kupa"]) { return (.cup, 40) }
        if has(n, ["efl cup", "league cup", "carabao", "coupe de la ligue", "taça da liga"]) { return (.cup, 50) }
        if has(n, ["cup", "copa", "coppa", "pokal", "coupe", "taça", "kupa", "beker", "kupası", "trophy"]) { return (.cup, 60) }
        let top5 = ["premier league", "laliga", "la liga", "serie a", "bundesliga", "ligue 1"]
        if n == "premier league" || has(n, top5.filter { $0 != "premier league" }) { return (.league, 90) }
        return (.league, 70)
    }

    /// US award → kind + weight. Championships (when the source lists them) are League titles; everything else is an
    /// individual honour.
    static func us(_ name: String) -> (TrophyKind, Int) {
        let n = name.lowercased()
        if n.contains("champion") && !n.contains("championship game mvp") && !n.contains("mvp") { return (.league, 100) }
        if n.contains("super bowl mvp") || n.contains("finals mvp") || n.contains("conn smythe") || n.contains("world series mvp") { return (.individual, 95) }
        if n == "mvp" || n.contains("nba mvp") || n.contains("nfl mvp") || n.contains("most valuable") || n.contains("hart memorial") { return (.individual, 100) }
        if has(n, ["player of the year", "cy young", "art ross", "ted lindsay", "vezina", "norris", "defensive player", "hank aaron", "rocket richard", "maurice richard"]) { return (.individual, 85) }
        if has(n, ["1st team", "first team", "first all-star"]) { return (.individual, 80) }
        if has(n, ["2nd team", "second team", "second all-star"]) { return (.individual, 72) }
        if has(n, ["3rd team", "third team"]) { return (.individual, 68) }
        if has(n, ["all-star mvp", "cup mvp"]) { return (.individual, 64) }
        if has(n, ["all-star", "pro bowl", "silver slugger", "gold glove"]) { return (.individual, 62) }
        if has(n, ["rookie"]) { return (.individual, 55) }
        return (.individual, 50)
    }

    /// Football: the player-profile titles (one row per competition, all clubs merged by the relay; an older relay
    /// answer with one row per club is merged here too).
    static func rows(football items: [J]) -> [TrophyRow] {
        var merged: [String: (name: String, seasons: [String], teams: [String])] = [:]
        var keys: [String] = []
        for t in items {
            let name = t["name"].string ?? ""
            guard !name.isEmpty else { continue }
            let k = name.lowercased() + (t["coach"].bool == true ? "|c" : "")
            if merged[k] == nil { merged[k] = (name, [], []); keys.append(k) }
            for s in t["seasons"].array.compactMap(\.string) where !(merged[k]!.seasons.contains(s)) { merged[k]!.seasons.append(s) }
            let teams = t["teams"].array.compactMap { $0["name"].string } + [t["team"].string].compactMap { $0 }
            for tm in teams where !(merged[k]!.teams.contains(tm)) { merged[k]!.teams.append(tm) }
        }
        return keys.compactMap { k -> TrophyRow? in
            guard let m = merged[k], !m.seasons.isEmpty else { return nil }
            let (kind, w) = football(m.name)
            let labels = unique(m.seasons.map { season($0) }).sorted { endYear($0) > endYear($1) }
            return TrophyRow(name: m.name, count: labels.count, seasons: labels, kind: kind, weight: w, teams: m.teams)
        }
        .sorted(by: order(_:_:))
    }

    /// US leagues: the athlete overview's awards (name + seasons).
    static func rows(us awards: [(String, [String], String)], sport: TrophySport) -> [TrophyRow] {
        awards.compactMap { a -> TrophyRow? in
            let labels = unique(a.1.map { season($0, split: sport.splitSeasons) }).sorted { endYear($0) > endYear($1) }
            let n = labels.isEmpty ? Int(a.2.filter(\.isNumber)) ?? 0 : labels.count
            guard !a.0.isEmpty, n > 0 else { return nil }
            let (kind, w) = us(a.0)
            return TrophyRow(name: a.0, count: n, seasons: labels, kind: kind, weight: w, teams: [])
        }
        .sorted(by: order(_:_:))
    }

    static func order(_ a: TrophyRow, _ b: TrophyRow) -> Bool {
        if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
        if a.weight != b.weight { return a.weight > b.weight }
        if a.count != b.count { return a.count > b.count }
        return a.name < b.name
    }

    static func groups(_ rows: [TrophyRow]) -> [(TrophyKind, [TrophyRow])] {
        TrophyKind.allCases.compactMap { k in
            let r = rows.filter { $0.kind == k }
            return r.isEmpty ? nil : (k, r)
        }
    }

    private static func unique(_ xs: [String]) -> [String] { var seen = Set<String>(); return xs.filter { seen.insert($0).inserted } }
}

/// The one medallion every title uses: same size, same gold, a vector symbol, the sport's mark on its corner.
struct TrophyMedallion: View {
    let symbol: String
    let sport: TrophySport
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(red: 0.24, green: 0.20, blue: 0.11), Color(red: 0.12, green: 0.10, blue: 0.06)], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(LinearGradient(colors: [Theme.gold.opacity(0.85), Theme.gold.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [Color(red: 1.0, green: 0.88, blue: 0.55), Theme.gold], startPoint: .top, endPoint: .bottom))
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: sport.symbol)
                .font(.system(size: size * 0.2, weight: .bold)).foregroundStyle(DS.pearl)
                .frame(width: size * 0.36, height: size * 0.36)
                .background(Circle().fill(Color(red: 0.09, green: 0.11, blue: 0.12)))
                .overlay(Circle().strokeBorder(Theme.gold.opacity(0.35), lineWidth: 0.6))
                .offset(x: 3, y: 3)
        }
        .accessibilityHidden(true)
    }
}

/// One title: medallion · name (+ clubs) · count pill, then the season chips.
struct TrophyRowView: View {
    let row: TrophyRow
    let sport: TrophySport
    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            TrophyMedallion(symbol: row.symbol, sport: sport)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L.s(row.name)).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if row.teams.count > 1 {
                            Text(row.teams.joined(separator: " · ")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    Spacer(minLength: 6)
                    Text("×\(row.count)").font(.num(13, .heavy)).monospacedDigit().foregroundStyle(Color.black)
                        .padding(.horizontal, 8).padding(.vertical, 2.5)
                        .background(Capsule().fill(Theme.gold))
                        .environment(\.layoutDirection, .leftToRight)
                        .fixedSize()
                        .accessibilityLabel(row.count == 1 ? L.s("1 title") : L.f("%d titles", row.count))
                }
                if !row.seasons.isEmpty {
                    FlowRow(spacing: 5) {
                        ForEach(row.seasons, id: \.self) { s in
                            Text(s).font(.num(12, .bold)).monospacedDigit().foregroundStyle(Theme.gold)
                                .padding(.horizontal, 7).padding(.vertical, 2.5)
                                .background(Capsule().fill(Theme.gold.opacity(0.12)))
                                .overlay(Capsule().strokeBorder(Theme.gold.opacity(0.28), lineWidth: 0.6))
                                .environment(\.layoutDirection, .leftToRight)
                                .fixedSize()
                        }
                    }
                }
            }
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The rows of a cabinet, grouped by kind with a small header per group.
struct TrophyGroupsView: View {
    let groups: [(TrophyKind, [TrophyRow])]
    let sport: TrophySport
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(groups.enumerated()), id: \.offset) { gi, g in
                Text(L.isArabic ? g.0.title : g.0.title.uppercased())
                    .font(.system(size: TypeScale.snap(11.5), weight: .semibold)).tracking(L.isArabic ? 0 : 1.0)
                    .foregroundStyle(Theme.gold.opacity(0.85))
                    .padding(.top, gi == 0 ? 0 : 8)
                ForEach(Array(g.1.enumerated()), id: \.element.id) { i, r in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 51) }
                    TrophyRowView(row: r, sport: sport)
                }
            }
        }
    }
}

/// Pushed page with the whole cabinet (no sheet).
struct TrophyCabinetRoute: Hashable {
    let player: String
    let rows: [TrophyRow]
    let sport: TrophySport
}

struct TrophyCabinetPage: View {
    let route: TrophyCabinetRoute
    var body: some View {
        let total = route.rows.reduce(0) { $0 + $1.count }
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.s("Trophy cabinet")).font(.rounded(24, .heavy)).foregroundStyle(DS.pearl)
                    Text([route.player, total == 1 ? L.s("1 title") : L.f("%d titles", total)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 4)
                TrophyGroupsView(groups: TrophyCabinetData.groups(route.rows), sport: route.sport)
                    .padding(14.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(radius: 23.5)
            }
            .padding(.horizontal, 10.5)
            .padding(.top, 54)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .pageChrome(title: L.s("Trophy cabinet"))
    }
}

/// The cabinet card on a player page: first 6 rows (grouped), then "Show all (N)" → the full page.
struct TrophyCabinetCard: View {
    let rows: [TrophyRow]
    let sport: TrophySport
    var player: String = ""
    static let first = 6
    @Environment(Router.self) private var router
    var body: some View {
        if !rows.isEmpty {
            let total = rows.reduce(0) { $0 + $1.count }
            PPCard(symbol: "trophy.fill", title: L.s("Trophy cabinet"), trailing: total == 1 ? L.s("1 title") : L.f("%d titles", total), tint: Theme.gold) {
                VStack(spacing: 0) {
                    TrophyGroupsView(groups: TrophyCabinetData.groups(Array(rows.prefix(Self.first))), sport: sport)
                    if rows.count > Self.first {
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.top, 4)
                        Button {
                            Haptics.select()
                            router.push(TrophyCabinetRoute(player: player, rows: rows, sport: sport))
                        } label: {
                            HStack(spacing: 6) {
                                Text(L.b43f("tc.", "Show all (%d)", rows.count)).font(.rounded(14, .bold))
                                I20Icon(L.isArabic ? "chevron.left" : "chevron.right", size: 11, weight: .bold)
                            }
                            .foregroundStyle(Theme.gold)
                            .frame(maxWidth: .infinity).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
