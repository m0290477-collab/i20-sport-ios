import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Natural-language search (build 12)
//
// "Real Madrid games this week", "مباريات ريال", "Salah goals": parsed ON THE PHONE into filters (team, player,
// league, day range, goals) over the search index and the loaded scoreboards. Rule-based first (instant, every
// phone); where Apple's on-device model is available it fills in what the rules could not place. Results inline.

struct NLFilter: Equatable {
    enum When: String, CaseIterable { case any, today, tomorrow, yesterday, thisWeek, nextWeek, lastWeek, weekend }
    var teamText: String?          // words naming a club
    var teamKeys: Set<String> = [] // folded English club keys (from Arabic names)
    var player: IndexPlayer?
    var league: String?
    var when: When = .any
    var goals = false
    var gamesWord = false

    /// Worth an answer block: a day range, a goals ask, or a "games" word with a subject.
    var meaningful: Bool {
        (when != .any || goals || gamesWord) && (teamText != nil || !teamKeys.isEmpty || player != nil || league != nil || when != .any)
    }

    var range: ClosedRange<Date>? {
        let cal = Calendar.current, now = Date(), d0 = cal.startOfDay(for: now)
        func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: d0)! }
        switch when {
        case .any: return nil
        case .today: return d0...day(1)
        case .tomorrow: return day(1)...day(2)
        case .yesterday: return day(-1)...d0
        case .thisWeek: return d0...day(7)
        case .nextWeek: return day(7)...day(14)
        case .lastWeek: return day(-7)...day(1)
        case .weekend:
            let wd = cal.component(.weekday, from: now)          // 1 = Sunday … 7 = Saturday
            let toSat = (7 - wd + 7) % 7
            let sat = wd == 1 ? day(-1) : day(toSat)
            return sat...cal.date(byAdding: .day, value: 2, to: sat)!
        }
    }
}

@MainActor
enum NLParser {
    private static let gamesWords = ["games", "game", "matches", "match", "fixtures", "fixture", "schedule", "results", "result", "scores",
                                     "مباريات", "مباراة", "ماتشات", "ماتش", "مباراه", "نتائج", "جدول", "لعب", "يلعب"]
    private static let goalWords = ["goals", "goal", "scored", "scorer", "اهداف", "أهداف", "هدف", "گولات", "كولات", "گول", "سجل"]
    private static let stop: Set<String> = ["the", "of", "for", "in", "on", "show", "me", "all", "next", "last", "this", "week", "today", "tonight",
                                            "tomorrow", "yesterday", "weekend", "what", "when", "is", "are", "who", "vs", "v",
                                            "في", "من", "على", "هذا", "هاذا", "الاسبوع", "الأسبوع", "اسبوع", "اليوم", "امس", "أمس", "البارحة", "باجر", "باچر",
                                            "بكرة", "بكره", "غدا", "غداً", "القادم", "الجاي", "الماضي", "عطلة", "نهاية", "شنو", "متى", "وين", "اريد", "أريد"]

    static func when(_ q: String) -> NLFilter.When {
        let s = " " + q + " "
        func has(_ ws: [String]) -> Bool { ws.contains { s.contains(" " + $0 + " ") || s.contains(" " + $0) && $0.contains(" ") } }
        if has(["next week", "الاسبوع القادم", "الأسبوع القادم", "الاسبوع الجاي", "الأسبوع الجاي"]) { return .nextWeek }
        if has(["last week", "الاسبوع الماضي", "الأسبوع الماضي"]) { return .lastWeek }
        if has(["this week", "هذا الاسبوع", "هذا الأسبوع", "هالاسبوع", "الاسبوع", "الأسبوع", "week"]) { return .thisWeek }
        if has(["weekend", "عطلة نهاية الاسبوع", "الويكند", "نهاية الاسبوع"]) { return .weekend }
        if has(["tomorrow", "غدا", "غداً", "باجر", "باچر", "بكرة", "بكره"]) { return .tomorrow }
        if has(["yesterday", "امس", "أمس", "البارحة"]) { return .yesterday }
        if has(["today", "tonight", "اليوم", "الليلة"]) { return .today }
        return .any
    }

    /// Rule-based parse (every phone, a few milliseconds).
    static func parse(_ raw: String) -> NLFilter {
        let q = raw.lowercased().trimmingCharacters(in: .whitespaces)
        var f = NLFilter()
        f.when = when(q)
        var words = q.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "?" || $0 == "؟" }).map(String.init)
        if words.contains(where: { w in goalWords.contains(w) }) { f.goals = true }
        if words.contains(where: { w in gamesWords.contains(w) }) { f.gamesWord = true }
        words.removeAll { gamesWords.contains($0) || goalWords.contains($0) || stop.contains($0) }
        // Arabic "ال" glued to a games word ("المباريات").
        words.removeAll { $0.hasPrefix("ال") && gamesWords.contains(String($0.dropFirst(2))) }
        let rest = words.joined(separator: " ")
        guard !rest.isEmpty else { return f }
        // A league by name.
        if let l = LeagueCatalog.all.first(where: { d in
            let en = d.nameEn.lowercased(), sh = d.shortEn.lowercased()
            return rest == en || rest == sh || (rest.count >= 4 && en.contains(rest)) || (!d.nameAr.isEmpty && TeamNames.foldArabic(d.nameAr).contains(TeamNames.foldArabic(rest)) && rest.count >= 3)
        }) { f.league = l.key; return f }
        if rest.unicodeScalars.contains(where: { (0x0600...0x06FF).contains($0.value) }) {
            f.teamKeys = TeamNames.keys(matchingArabic: rest)
            if f.teamKeys.isEmpty { f.teamText = rest }
        } else {
            // A player when the goals word is there or the index knows the name better than a club.
            let teams = SearchIndex.shared.searchTeams(rest, limit: 1)
            if f.goals || teams.isEmpty, let p = SearchIndex.shared.searchPlayers(rest, limit: 1).first { f.player = p }
            else { f.teamText = rest }
        }
        return f
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    @Generable
    struct Ask {
        @Guide(description: "Club or national team named in the request, in English, or empty")
        var team: String
        @Guide(description: "Player named in the request, in English, or empty")
        var player: String
        @Guide(description: "Competition named in the request, in English, or empty")
        var league: String
        @Guide(description: "Day range asked for", .anyOf(["any", "today", "tomorrow", "yesterday", "this week", "next week", "last week", "weekend"]))
        var when: String
        @Guide(description: "True when the request asks about goals or scorers")
        var goals: Bool
    }
    #endif

    /// On-device model parse (iOS 26 Apple Intelligence phones). Nil when unavailable or unsure.
    static func model(_ raw: String) async -> NLFilter? {
        guard MatchStory.modelReady else { return nil }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let s = LanguageModelSession(instructions: "Turn a sports-app search request (English or Arabic) into filters. Translate Arabic club and player names to their usual English names. Leave a field empty when it is not in the request.")
            guard let r = try? await s.respond(to: raw, generating: Ask.self, options: GenerationOptions(temperature: 0)) else { return nil }
            let a = r.content
            var f = NLFilter()
            f.goals = a.goals
            f.gamesWord = true
            f.when = ["today": .today, "tomorrow": .tomorrow, "yesterday": .yesterday, "this week": .thisWeek, "next week": .nextWeek,
                      "last week": .lastWeek, "weekend": .weekend][a.when] ?? .any
            if !a.league.isEmpty, let l = LeagueCatalog.all.first(where: { $0.nameEn.lowercased().contains(a.league.lowercased()) || $0.shortEn.lowercased() == a.league.lowercased() }) { f.league = l.key }
            if !a.player.isEmpty, let p = SearchIndex.shared.searchPlayers(a.player, limit: 1).first { f.player = p }
            if !a.team.isEmpty { f.teamText = a.team.lowercased() }
            return (f.player != nil || f.teamText != nil || f.league != nil) ? f : nil
        }
        #endif
        return nil
    }
}

extension MatchStory {
    /// The on-device model is there and ready (any language: the parse output is English filters).
    static var modelReady: Bool { modelOn }
}

/// Inline answer block at the top of Search.
struct NLSearchResults: View {
    let query: String
    @Binding var answered: Bool
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var filter = NLFilter()
    @State private var smart = false

    private func teamMatch(_ c: Competitor, _ f: NLFilter) -> Bool {
        if let p = f.player, let t = p.team { return SearchIndex.fold(c.name).contains(SearchIndex.fold(t)) || SearchIndex.fold(t).contains(SearchIndex.fold(c.name)) }
        if !f.teamKeys.isEmpty { return f.teamKeys.contains(TeamNames.key(c.name)) }
        if let t = f.teamText {
            let n = SearchIndex.fold(c.name), s = SearchIndex.fold(c.shortName), tf = SearchIndex.fold(t)
            return n.contains(tf) || s.contains(tf) || c.abbreviation.lowercased() == t
        }
        return true
    }

    private var games: [Game] {
        let f = filter
        guard f.meaningful else { return [] }
        var seen = Set<String>()
        let all = store.scoreboards.values.flatMap(\.games)
        let r = f.range
        return all.filter { g in
            (f.league == nil || g.leagueKey == f.league) &&
            (f.teamText == nil && f.teamKeys.isEmpty && f.player == nil || g.competitors.contains { teamMatch($0, f) }) &&
            (r == nil || r!.contains(g.date)) && seen.insert(g.id).inserted
        }
        .sorted { f.when == .lastWeek || f.when == .yesterday ? $0.date > $1.date : $0.date < $1.date }
        .prefix(30).map { $0 }
    }

    /// Goals by the asked player in games already loaded on this phone.
    private var goals: [(Game, GoalEvent)] {
        guard filter.goals, let p = filter.player else { return [] }
        let last = SearchIndex.fold(p.name).split(separator: " ").last.map(String.init) ?? ""
        guard last.count >= 3 else { return [] }
        var out: [(Game, GoalEvent)] = []
        for d in store.details.values {
            for e in d.goals ?? [] where !e.ownGoal && SearchIndex.fold(e.scorer).contains(last) { out.append((d.game, e)) }
        }
        return out.sorted { $0.0.date > $1.0.date }
    }

    private var title: String {
        var parts: [String] = []
        if let p = filter.player { parts.append(p.name) }
        if let t = filter.teamText { parts.append(t.capitalized) }
        if !filter.teamKeys.isEmpty { parts.append(query) }
        if let l = filter.league { parts.append(LeagueCatalog.league(l)?.name(L.language) ?? l) }
        let w: String? = switch filter.when {
        case .any: nil
        case .today: L.s("Today")
        case .tomorrow: L.s("Tomorrow")
        case .yesterday: L.s("Yesterday")
        case .thisWeek: L.s("This week")
        case .nextWeek: L.s("Next week")
        case .lastWeek: L.s("Last week")
        case .weekend: L.s("This weekend")
        }
        if let w { parts.append(w) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 0)   // keeps the view mounted (its task parses every query)
            if filter.meaningful || filter.player != nil && filter.goals {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7.5) {
                        I20Icon("sparkles", size: 12.0, weight: .bold).foregroundStyle(DS.lilac)
                        Text(title).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength: 0)
                    }
                    if let p = filter.player {
                        Button {
                            Haptics.select()
                            Task { if let ref = await PlayerSearch.profileRef(for: PlayerQuery.hit(p).followed) { router.push(ref) } }
                        } label: { FollowHitRow.Content(player: PlayerQuery.hit(p).followed) }
                            .buttonStyle(.plain)
                    }
                    if !goals.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(goals.prefix(12).enumerated()), id: \.offset) { _, x in
                                Button { router.open([x.0], at: x.0) } label: {
                                    HStack(spacing: 9) {
                                        Glyph(name: "soccer", size: 14.5).foregroundStyle(DS.mint)
                                        Text(x.1.clock).font(.num(14, .bold)).foregroundStyle(DS.pearl).frame(width: 43.5, alignment: .leading)
                                        Text(goalLine(x.0, x.1))
                                            .font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.75)
                                        Spacer(minLength: 0)
                                        Text(GameText.dayTime(x.0.date)).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(1)
                                    }
                                    .padding(.vertical, 8).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                    }
                    if !games.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(games) { g in
                                Button { router.open(games, at: g) } label: { GameRow(game: g, showLeagueLabel: true).equatable() }.buttonStyle(.plain)
                                Divider().overlay(Theme.hairline)
                            }
                        }
                    } else if goals.isEmpty, filter.player == nil {
                        Text(L.s("No games found")).font(.rounded(14, .medium)).foregroundStyle(Theme.tertiary).padding(.vertical, 5.5)
                    }
                }
                .card(tint: DS.lilac.opacity(0.25))
            }
        }
        .task(id: query) {
            // A fresh install downloads the search index first: wait for it briefly (names need it).
            if !SearchIndex.shared.isReady {
                SearchIndex.shared.warm()
                for _ in 0..<40 where !SearchIndex.shared.isReady { try? await Task.sleep(for: .milliseconds(100)) }
            }
            guard !Task.isCancelled else { return }
            let f = NLParser.parse(query)
            filter = f
            answered = f.meaningful
            await loadFor(f)
            // The model only where the rules could not place the subject, after a short pause (typing).
            let words = query.split(separator: " ").count
            guard words >= 2, f.player == nil, f.teamKeys.isEmpty, f.league == nil, MatchStory.modelReady else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let m = await NLParser.model(query), !Task.isCancelled else { return }
            filter = m
            answered = m.meaningful
            await loadFor(m)
        }
    }

    private func goalLine(_ g: Game, _ e: GoalEvent) -> String {
        let h: String = g.home?.displayShort ?? ""
        let a: String = g.away?.displayShort ?? ""
        return h + " \(e.homeScore)–\(e.awayScore) " + a
    }

    /// Makes sure the relevant scoreboards are loaded (yesterday / today / next 7 days).
    private func loadFor(_ f: NLFilter) async {
        guard f.meaningful || f.player != nil else { return }
        var leagues: [String] = []
        if let l = f.league { leagues = [l] }
        else if f.teamText != nil || f.player != nil || !f.teamKeys.isEmpty {
            for (k, ts) in store.teams where ts.contains(where: { t in
                let c = Competitor(id: t.id, name: t.name, shortName: t.shortName, abbreviation: t.abbreviation)
                return teamMatch(c, f)
            }) { leagues.append(k) }
            if leagues.isEmpty { leagues = store.prefs.homeLeagues.filter { $0.hasPrefix("soccer/") || f.player == nil } }
        } else { leagues = store.prefs.homeLeagues }
        for k in leagues.prefix(6) {
            for d in DayTab.allCases where store.scoreboard(k, d) == nil { await store.loadScoreboard(k, d) }
        }
    }
}
