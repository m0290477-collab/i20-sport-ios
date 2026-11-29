import SwiftUI

/// Predict game: pick scores for upcoming soccer matches, play in private leagues with friends.
/// Anonymous (nickname + 6-letter invite code), no money, no prizes. Exact score 3 points, right result 1.
@MainActor
@Observable
final class PredictStore {
    static let shared = PredictStore()
    struct League: Identifiable, Hashable { var id: String { code }; let code: String; let name: String; let members: Int }
    struct Row: Identifiable, Hashable { let id: String; let nick: String; let points: Int; let exact: Int; let played: Int }
    struct Pick: Hashable { let home: Int; let away: Int; let result: [Int]?; let points: Int? }

    private(set) var leagues: [League] = []
    private(set) var picks: [String: Pick] = [:]            // "league#eventId"
    private(set) var boards: [String: (rows: [Row], me: String)] = [:]
    var lastError: String?

    var nickname: String = AppGroup.defaults.string(forKey: "i20.nick") ?? "" {
        didSet { AppGroup.defaults.set(String(nickname.prefix(20)), forKey: "i20.nick") }
    }
    private var dev: String { RelayClient.shared.deviceId }
    static func key(_ g: Game) -> String { g.leagueKey + "#" + g.eventId }

    func refreshLeagues() async {
        guard let j = await RelayClient.shared.get("pl/mine", ["device": dev]) else { return }
        leagues = j["leagues"].array.map { League(code: $0["code"].string ?? "", name: $0["name"].string ?? "", members: $0["members"].int ?? 1) }
    }
    func create(name: String) async -> Bool {
        guard let j = await RelayClient.shared.post("pl/create", ["device": dev, "nick": nickname, "name": name]), j["code"].string != nil else {
            lastError = L.s("Couldn't create the league. Check your connection."); return false
        }
        await refreshLeagues(); return true
    }
    func join(code: String) async -> Bool {
        guard let j = await RelayClient.shared.post("pl/join", ["device": dev, "nick": nickname, "code": code.uppercased()]), j["code"].string != nil else {
            lastError = L.s("No league with that code."); return false
        }
        await refreshLeagues(); return true
    }
    func leave(_ code: String) async {
        _ = await RelayClient.shared.post("pl/leave", ["device": dev, "code": code])
        await refreshLeagues()
    }
    func board(_ code: String) async {
        guard let j = await RelayClient.shared.get("pl/board", ["device": dev, "code": code]) else { return }
        let rows = j["rows"].array.map { Row(id: $0["id"].string ?? UUID().uuidString, nick: $0["nick"].string ?? "", points: $0["points"].int ?? 0, exact: $0["exact"].int ?? 0, played: $0["played"].int ?? 0) }
        boards[code] = (rows, j["me"].string ?? "")
    }
    func loadPicks(_ games: [Game]) async {
        guard !games.isEmpty else { return }
        let keys = games.prefix(80).map(Self.key).joined(separator: ",")
        guard let j = await RelayClient.shared.get("predict", ["device": dev, "games": keys]) else { return }
        for (k, v) in j["picks"].dict {
            let p = v["pick"].array.compactMap(\.int)
            guard p.count == 2 else { continue }
            let r = v["result"].array.compactMap(\.int)
            picks[k] = Pick(home: p[0], away: p[1], result: r.count == 2 ? r : nil, points: v["points"].int)
        }
    }
    func save(_ g: Game, home: Int, away: Int) async -> Bool {
        let iso = ISO8601DateFormatter().string(from: g.date)
        guard await RelayClient.shared.post("predict", ["device": dev, "league": g.leagueKey, "eventId": g.eventId, "home": home, "away": away, "kickoff": iso]) != nil else {
            lastError = L.s("Picks close a minute before kick-off."); return false
        }
        picks[Self.key(g)] = Pick(home: home, away: away, result: nil, points: nil)
        return true
    }
}

struct PredictView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// v3: shown inside the Play tab (title + games row, no close button) instead of as a sheet.
    var embedded: Bool = false
    @State private var showQuiz = false
    enum Tab: Hashable { case picks, leagues }
    @State private var tab: Tab = .picks
    @State private var nickDraft = ""
    @State private var games: [Game] = []
    @State private var loading = true
    private var ps: PredictStore { PredictStore.shared }

    private var soccerLeagues: [String] {
        let all = Array(Set(store.prefs.followedLeagues + store.myTeamLeagues)).filter { $0.hasPrefix("soccer/") }
        return all.isEmpty ? ["soccer/eng.1", "soccer/esp.1", "soccer/uefa.champions"] : all
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                SheetHeader(title: L.s("Predict"), subtitle: L.s("Exact score 3 points, right result 1. Just for fun, no money."),
                            trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 40) { dismiss() }), info: .predict)
                if ps.nickname.isEmpty {
                    nicknameCard
                } else {
                    Segmented(items: [Tab.picks, .leagues], selection: $tab) { $0 == .picks ? L.s("My picks") : L.s("Leagues") }
                    if tab == .picks { picksList } else { PredictLeaguesView() }
                }
            }
            .padding(.horizontal, 14).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(NightBackground(glow: DS.lilac))
        .task { await loadGames() }
        .preferredColorScheme(.dark)
    }

    private var nicknameCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "person.crop.circle.badge.questionmark", tint: Theme.gold, title: L.s("Pick a nickname"))
            Text(L.s("Only members of your private leagues see it. No account, no email.")).font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
            StyledField(placeholder: L.s("Nickname"), text: $nickDraft)
            Button {
                let n = nickDraft.trimmingCharacters(in: .whitespaces)
                guard n.count >= 2 else { return }
                Haptics.select(); ps.nickname = n; nickDraft = ""
            } label: { PrimaryLabel(title: L.s("Continue")) }
            .buttonStyle(.plain)
            .disabled(nickDraft.trimmingCharacters(in: .whitespaces).count < 2)
        }
        .card(tint: Theme.gold.opacity(0.5))
    }

    @State private var focus: String?

    // Build 10 (approved P1): a stats strip, the next match as a big pick card, then the day's other games as
    // compact rows (tap one to pick it in the big card).
    @ViewBuilder
    private var picksList: some View {
        if loading && games.isEmpty { SkeletonCard(lines: 5) }
        else if games.isEmpty { EmptyCard(title: L.s("No upcoming matches"), subtitle: L.s("Follow a soccer league to predict its matches.")).card() }
        else {
            statsStrip
            let featured = games.first { $0.id == focus } ?? games.first { ps.picks[PredictStore.key($0)] == nil } ?? games[0]
            PredictRow(game: featured).id(featured.id)
            let rest = games.filter { $0.id != featured.id }
            if !rest.isEmpty {
                VStack(spacing: 0) {
                    HStack {
                        Text(L.f("Next games · %d of %d picked", games.filter { ps.picks[PredictStore.key($0)] != nil }.count, games.count))
                            .font(.rounded(13, .heavy)).foregroundStyle(Theme.secondary)
                        Spacer()
                    }
                    .padding(.bottom, 6)
                    let shown = Array(rest.prefix(20))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, g in
                        // Build 10: a day label ("Today", "Tomorrow", "Wed, Dec 2") wherever the day changes.
                        if i == 0 || !Calendar.current.isDate(shown[i - 1].date, inSameDayAs: g.date) {
                            Text(Self.dayLabel(g.date)).font(.rounded(12, .heavy)).foregroundStyle(Theme.gold)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, i == 0 ? 2 : 12).padding(.bottom, 4)
                        } else {
                            Rectangle().fill(Theme.hairline).frame(height: 1)
                        }
                        Button { withAnimation(Theme.ease) { focus = g.id }; Haptics.select() } label: { compactRow(g) }.buttonStyle(PressableRowStyle())
                    }
                }
                .padding(14).glassCard(radius: 24)
            }
        }
    }

    static func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return L.s("Today") }
        if cal.isDateInTomorrow(d) { return L.s("Tomorrow") }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(L.language.locale))
    }

    private var statsStrip: some View {
        let mine = ps.picks.values
        let week = games.filter { ps.picks[PredictStore.key($0)] != nil && $0.date < Date().addingTimeInterval(7 * 86400) }.count
        let pts = mine.compactMap(\.points).reduce(0, +), exact = mine.filter { $0.points == 3 }.count
        return HStack(spacing: 0) {
            stat("\(week)", L.s("Picked this week"))
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 34)
            stat("\(pts)", L.s("Points"))
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 34)
            stat("\(exact)", L.s("Exact scores"))
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 34)
            stat("\(ps.leagues.count)", L.s("Leagues"))
        }
        .padding(.vertical, 12).glassCard(radius: 22)
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.num(22, .heavy)).foregroundStyle(Theme.gold)
            Text(t).font(.rounded(11, .bold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    private func compactRow(_ g: Game) -> some View {
        let p = ps.picks[PredictStore.key(g)]
        return HStack(spacing: 8) {
            TeamLogo(url: g.home?.logoURL, size: 22, fallbackText: g.home?.abbreviation ?? "")
            Text(g.home?.displayShort ?? "").font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            Text(L.s("v")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            TeamLogo(url: g.away?.logoURL, size: 22, fallbackText: g.away?.abbreviation ?? "")
            Text(g.away?.displayShort ?? "").font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            Text(GameText.time(g.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            box(p.map { "\($0.home)" }); Text("–").foregroundStyle(Theme.tertiary); box(p.map { "\($0.away)" })
        }
        .frame(minHeight: 46).contentShape(Rectangle())
        .environment(\.layoutDirection, .leftToRight)
    }

    private func box(_ v: String?) -> some View {
        Text(v ?? "·").font(.num(16, .heavy)).frame(width: 30, height: 32)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(v == nil ? Color.white.opacity(0.18) : DS.mint.opacity(0.7), lineWidth: 1.5))
    }

    private func loadGames() async {
        loading = true
        await store.loadViews(leagues: soccerLeagues, day: .today)
        await store.loadViews(leagues: soccerLeagues, day: .upcoming)
        let cutoff = Date().addingTimeInterval(60)
        var list: [Game] = []
        for k in soccerLeagues {
            let today: [Game] = store.games(k, .today)
            let later: [Game] = store.games(k, .upcoming)
            list.append(contentsOf: today)
            list.append(contentsOf: later)
        }
        var seen = Set<String>()
        var out: [Game] = []
        for g in list where g.state == .pre && g.date > cutoff && g.home != nil && g.away != nil {
            if seen.insert(g.id).inserted { out.append(g) }
        }
        out.sort { $0.date < $1.date }
        games = Array(out.prefix(40))
        await ps.loadPicks(games)
        await ps.refreshLeagues()
        loading = false
    }
}

struct PredictRow: View {
    let game: Game
    @State private var home = 1
    @State private var away = 1
    @State private var busy = false
    private var ps: PredictStore { PredictStore.shared }
    var body: some View {
        let existing = ps.picks[PredictStore.key(game)]
        let mins = Int(game.date.timeIntervalSinceNow / 60)
        VStack(spacing: 14) {
            HStack {
                LeagueLogo(league: LeagueCatalog.league(game.leagueKey), size: 18)
                Text([LeagueCatalog.league(game.leagueKey)?.name(L.language), GameText.dayTime(game.date)].compactMap { $0 }.joined(separator: " · "))
                    .font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer()
                if mins < 180 {
                    Label(L.f("Locks in %@", mins >= 60 ? "\(mins / 60) h \(mins % 60) min" : "\(max(1, mins)) min"), systemImage: "clock")
                        .font(.rounded(12, .heavy)).foregroundStyle(Theme.live)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(Theme.live.opacity(0.14)))
                }
            }
            HStack(alignment: .center, spacing: 6) {
                side(game.home)
                HStack(spacing: 4) {
                    Stepper2(value: $home)
                    Text("–").font(.rounded(26, .heavy)).foregroundStyle(Theme.tertiary)
                    Stepper2(value: $away)
                }
                side(game.away)
            }
            .environment(\.layoutDirection, .leftToRight)
            Button {
                guard !busy else { return }
                busy = true; Haptics.select()
                Task { _ = await ps.save(game, home: home, away: away); busy = false }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: existing != nil ? "checkmark.circle.fill" : "paperplane.fill")
                    Text(existing.map { L.f("Saved %d–%d · Update", $0.home, $0.away) } ?? L.s("Save pick"))
                }
                .font(.rounded(16, .heavy)).foregroundStyle(existing != nil ? .white : .black)
                .frame(maxWidth: .infinity).frame(height: 46)
                .background(Capsule().fill(existing != nil ? Color.white.opacity(0.1) : Theme.brand))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(LinearGradient(colors: [Color(hex: game.home?.colorHex, fallback: DS.lilac).opacity(0.35), Color(hex: game.away?.colorHex, fallback: DS.lilac).opacity(0.35)], startPoint: .leading, endPoint: .trailing)))
        .glassCard(radius: 28)
        .onAppear { if let e = existing { home = e.home; away = e.away } }
        .onChange(of: existing) { _, e in if let e { home = e.home; away = e.away } }
    }
    private func side(_ c: Competitor?) -> some View {
        VStack(spacing: 6) {
            TeamLogo(url: c?.logoURL, size: 50, fallbackText: c?.abbreviation ?? "")
            Text(c?.displayShort ?? "").font(.rounded(15, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Compact − value + control in our style.
struct Stepper2: View {
    @Binding var value: Int
    var body: some View {
        VStack(spacing: 4) {
            Button { if value < 15 { value += 1; Haptics.select() } } label: { Image(systemName: "chevron.up").frame(width: 44, height: 26) }
            Text("\(value)").font(.num(30, .heavy)).monospacedDigit().frame(width: 44)
                .contentTransition(.numericText())
            Button { if value > 0 { value -= 1; Haptics.select() } } label: { Image(systemName: "chevron.down").frame(width: 44, height: 26) }
        }
        .font(.system(size: 14, weight: .heavy))
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

struct StyledField: View {
    let placeholder: String
    @Binding var text: String
    var body: some View {
        TextField(placeholder, text: $text)
            .font(.rounded(17, .semibold))
            .autocorrectionDisabled()
            .padding(.horizontal, 16).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
    }
}

struct PrimaryLabel: View {
    let title: String
    var tint: Color = Theme.brand
    var body: some View {
        Text(title).font(.rounded(16, .heavy)).foregroundStyle(.black)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(Capsule().fill(tint))
    }
}

struct PredictLeaguesView: View {
    @State private var newName = ""
    @State private var code = ""
    @State private var open: String?
    @State private var message: String?
    private var ps: PredictStore { PredictStore.shared }
    var body: some View {
        VStack(spacing: 12) {
            if ps.leagues.isEmpty {
                EmptyCard(title: L.s("No leagues yet"), subtitle: L.s("Start one and send the code to friends, or join with theirs.")).card()
            }
            ForEach(ps.leagues) { lg in
                VStack(alignment: .leading, spacing: 10) {
                    Button { withAnimation(Theme.ease) { open = open == lg.code ? nil : lg.code } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "trophy.fill").foregroundStyle(Theme.gold).font(.system(size: 18, weight: .bold))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(lg.name).font(.rounded(18, .heavy))
                                Text(L.f("%d players · code %@", lg.members, lg.code)).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            Image(systemName: open == lg.code ? "chevron.up" : "chevron.down").foregroundStyle(Theme.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if open == lg.code {
                        board(lg.code)
                        HStack(spacing: 8) {
                            ShareLink(item: L.f("Join my i20 Sport predict league \"%@\" with code %@", lg.name, lg.code)) {
                                Label(L.s("Invite"), systemImage: "square.and.arrow.up").font(.rounded(14, .heavy))
                                    .frame(maxWidth: .infinity).frame(height: 40).background(Capsule().fill(Theme.brand)).foregroundStyle(.black)
                            }
                            Button { Task { await ps.leave(lg.code) } } label: {
                                Text(L.s("Leave")).font(.rounded(14, .heavy)).frame(maxWidth: .infinity).frame(height: 40)
                                    .background(Capsule().fill(Color.white.opacity(0.1)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .card(tint: Theme.gold.opacity(0.35))
                .task(id: open == lg.code) { if open == lg.code { await ps.board(lg.code) } }
            }
            VStack(alignment: .leading, spacing: 10) {
                V2CardHeader(symbol: "plus.circle.fill", tint: Theme.brand, title: L.s("Start a league"))
                StyledField(placeholder: L.s("League name"), text: $newName)
                Button {
                    let n = newName.trimmingCharacters(in: .whitespaces); guard n.count >= 2 else { return }
                    Task { if await ps.create(name: n) { newName = ""; message = nil } else { message = ps.lastError } }
                } label: { PrimaryLabel(title: L.s("Create")) }
                .buttonStyle(.plain)
            }
            .card()
            VStack(alignment: .leading, spacing: 10) {
                V2CardHeader(symbol: "person.badge.plus", tint: Color(red: 0.4, green: 0.65, blue: 1), title: L.s("Join with a code"))
                StyledField(placeholder: "ABC123", text: $code)
                    .textInputAutocapitalization(.characters)
                Button {
                    let c = code.trimmingCharacters(in: .whitespaces); guard c.count == 6 else { return }
                    Task { if await ps.join(code: c) { code = ""; message = nil } else { message = ps.lastError } }
                } label: { PrimaryLabel(title: L.s("Join"), tint: Color(red: 0.4, green: 0.65, blue: 1)) }
                .buttonStyle(.plain)
            }
            .card()
            if let message { Text(message).font(.rounded(14, .semibold)).foregroundStyle(Theme.live) }
        }
        .task { await ps.refreshLeagues() }
    }

    @ViewBuilder
    private func board(_ code: String) -> some View {
        if let b = ps.boards[code] {
            VStack(spacing: 0) {
                ForEach(Array(b.rows.enumerated()), id: \.element.id) { i, r in
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.num(15, .heavy)).monospacedDigit().foregroundStyle(i == 0 ? Theme.gold : Theme.secondary).frame(width: 24)
                        Text(r.nick).font(.rounded(16, r.id == b.me ? .heavy : .semibold)).foregroundStyle(r.id == b.me ? Theme.brand : .white).lineLimit(1)
                        Spacer()
                        Text(L.f("%d exact", r.exact)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                        Text("\(r.points)").font(.num(18, .heavy)).monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                    .padding(.vertical, 8)
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
            }
        } else {
            SkeletonCard(lines: 3)
        }
    }
}
