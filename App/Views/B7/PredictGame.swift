import SwiftUI

/// Predict game: pick scores for upcoming soccer matches. Anonymous, no money, no prizes. Exact score 3 points,
/// right result 1. Build 18 (owner): no friends leagues / leaderboard until the server has real players.
@MainActor
@Observable
final class PredictStore {
    static let shared = PredictStore()
    struct Pick: Hashable { let home: Int; let away: Int; let result: [Int]?; let points: Int? }

    private(set) var picks: [String: Pick] = [:]            // "league#eventId"
    var lastError: String?

    /// Shown as the initials on the menu's avatar (set in earlier builds for private leagues).
    var nickname: String = AppGroup.defaults.string(forKey: "i20.nick") ?? "" {
        didSet { AppGroup.defaults.set(String(nickname.prefix(20)), forKey: "i20.nick") }
    }
    private var dev: String { RelayClient.shared.deviceId }
    static func key(_ g: Game) -> String { g.leagueKey + "#" + g.eventId }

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
    @State private var games: [Game] = []
    @State private var loading = true
    private var ps: PredictStore { PredictStore.shared }

    private var soccerLeagues: [String] {
        let all = Array(Set(store.prefs.followedLeagues + store.myTeamLeagues)).filter { $0.hasPrefix("soccer/") }
        return all.isEmpty ? ["soccer/eng.1", "soccer/esp.1", "soccer/uefa.champions"] : all
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10.5) {
                SheetHeader(title: L.s("Predict"), subtitle: L.s("Exact score 3 points, right result 1. Just for fun, no money."),
                            trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 36) { dismiss() }), info: .predict)
                picksList
            }
            .padding(.horizontal, 12.5).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background(NightBackground(glow: DS.lilac))
        .task { await loadGames() }
        .preferredColorScheme(.dark)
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
                    .padding(.bottom, 5.5)
                    let shown = Array(rest.prefix(20))
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, g in
                        // Build 10: a day label ("Today", "Tomorrow", "Wed, Dec 2") wherever the day changes.
                        if i == 0 || !Calendar.current.isDate(shown[i - 1].date, inSameDayAs: g.date) {
                            Text(Self.dayLabel(g.date)).font(.rounded(12, .heavy)).foregroundStyle(Theme.gold)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, i == 0 ? 2 : 12).padding(.bottom, 3.5)
                        } else {
                            Rectangle().fill(Theme.hairline).frame(height: 1)
                        }
                        Button { withAnimation(Theme.ease) { focus = g.id }; Haptics.select() } label: { compactRow(g) }.buttonStyle(PressableRowStyle())
                    }
                }
                .padding(12.5).glassCard(radius: 21.5)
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
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 30.5)
            stat("\(pts)", L.s("Points"))
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 30.5)
            stat("\(exact)", L.s("Exact scores"))
        }
        .padding(.vertical, 10.5).glassCard(radius: 19.5)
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
        return HStack(spacing: 7.5) {
            TeamLogo(url: g.home?.logoURL, size: 19.5, fallbackText: g.home?.abbreviation ?? "")
            Text(g.home?.displayShort ?? "").font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            Text(L.s("v")).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            TeamLogo(url: g.away?.logoURL, size: 19.5, fallbackText: g.away?.abbreviation ?? "")
            Text(g.away?.displayShort ?? "").font(.rounded(15, .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            Text(GameText.time(g.date)).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
            box(p.map { "\($0.home)" }); Text("–").foregroundStyle(Theme.tertiary); box(p.map { "\($0.away)" })
        }
        .frame(minHeight: 41.5).contentShape(Rectangle())
        .environment(\.layoutDirection, .leftToRight)
    }

    private func box(_ v: String?) -> some View {
        Text(v ?? "·").font(.num(16, .heavy)).frame(width: 27, height: 28.5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(v == nil ? Color.white.opacity(0.18) : DS.mint.opacity(0.7), lineWidth: 1.5))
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
        VStack(spacing: 12.5) {
            HStack {
                LeagueLogo(league: LeagueCatalog.league(game.leagueKey), size: 16.5)
                Text([LeagueCatalog.league(game.leagueKey)?.name(L.language), GameText.dayTime(game.date)].compactMap { $0 }.joined(separator: " · "))
                    .font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer()
                if mins < 180 {
                    Label(L.f("Locks in %@", mins >= 60 ? "\(mins / 60) h \(mins % 60) min" : "\(max(1, mins)) min"), systemImage: "clock")
                        .font(.rounded(12, .heavy)).foregroundStyle(Theme.live)
                        .padding(.horizontal, 7.5).padding(.vertical, 3.5).background(Capsule().fill(Theme.live.opacity(0.14)))
                }
            }
            HStack(alignment: .center, spacing: 5.5) {
                side(game.home)
                HStack(spacing: 3.5) {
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
                HStack(spacing: 5.5) {
                    Image(systemName: existing != nil ? "checkmark.circle.fill" : "paperplane.fill")
                    Text(existing.map { L.f("Saved %d–%d · Update", $0.home, $0.away) } ?? L.s("Save pick"))
                }
                .font(.rounded(16, .heavy)).foregroundStyle(existing != nil ? .white : .black)
                .frame(maxWidth: .infinity).frame(height: 41.5)
                .background(Capsule().fill(existing != nil ? Color.white.opacity(0.1) : Theme.brand))
            }
            .buttonStyle(.plain)
        }
        .padding(14.5)
        .background(RoundedRectangle(cornerRadius: 25.5, style: .continuous).fill(LinearGradient(colors: [Color(hex: game.home?.colorHex, fallback: DS.lilac).opacity(0.35), Color(hex: game.away?.colorHex, fallback: DS.lilac).opacity(0.35)], startPoint: .leading, endPoint: .trailing)))
        .glassCard(radius: 25.5)
        .onAppear { if let e = existing { home = e.home; away = e.away } }
        .onChange(of: existing) { _, e in if let e { home = e.home; away = e.away } }
    }
    private func side(_ c: Competitor?) -> some View {
        VStack(spacing: 5.5) {
            TeamLogo(url: c?.logoURL, size: 45, fallbackText: c?.abbreviation ?? "")
            Text(c?.displayShort ?? "").font(.rounded(15, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Compact − value + control in our style.
struct Stepper2: View {
    @Binding var value: Int
    var body: some View {
        VStack(spacing: 3.5) {
            Button { if value < 15 { value += 1; Haptics.select() } } label: { Image(systemName: "chevron.up").frame(width: 39.5, height: 23.5) }
            Text("\(value)").font(.num(30, .heavy)).monospacedDigit().frame(width: 39.5)
                .contentTransition(.numericText())
            Button { if value > 0 { value -= 1; Haptics.select() } } label: { Image(systemName: "chevron.down").frame(width: 39.5, height: 23.5) }
        }
        .font(.system(size: 12.5, weight: .heavy))
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

struct StyledField: View {
    let placeholder: String
    @Binding var text: String
    var body: some View {
        TextField(placeholder, text: $text)
            .font(.rounded(17, .semibold))
            .autocorrectionDisabled()
            .padding(.horizontal, 14.5).frame(height: 43.5)
            .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 12.5, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
    }
}

struct PrimaryLabel: View {
    let title: String
    var tint: Color = Theme.brand
    var body: some View {
        Text(title).font(.rounded(16, .heavy)).foregroundStyle(.black)
            .frame(maxWidth: .infinity).frame(height: 41.5)
            .background(Capsule().fill(tint))
    }
}
