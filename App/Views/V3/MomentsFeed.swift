import SwiftUI

// MARK: - Moments section (v3 tab): key plays from today's games across the user's leagues, newest first.
// Same cards and preset reactions as the game page's Moments tab (no free text). Light on heat: at most
// eight games are read, and only live games refresh (every 30 s while this section is on screen).

struct MomentsFeedView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    enum Filter: String, CaseIterable, Hashable { case forYou, live, goals, big }
    @State private var filter: Filter = .forYou
    @State private var loadedOnce = false
    /// Build 13 (owner, IMG_8922): every chip's list is built once per data change, off the main thread;
    /// a chip tap only swaps which ready list is drawn.
    @State private var buckets: Buckets = .init()
    private var moments: MomentsStore { MomentsStore.shared }

    fileprivate struct Buckets { var all: [Item] = []; var lists: [Filter: [Item]] = [:]; var ready = false }

    /// Today's started games from Home leagues + followed teams (followed first, live first), capped at 8.
    private var games: [Game] {
        let leagues = Array(Set(store.prefs.homeLeagues + store.myTeamLeagues))
        var seen = Set<String>()
        var all: [Game] = []
        for k in leagues {
            for g in store.games(k, .today) where g.state == .live || g.state == .post {
                if g.sport.isTeamSport, seen.insert(g.id).inserted { all.append(g) }
            }
        }
        func rank(_ g: Game) -> Int {
            let followed = g.competitors.contains { store.prefs.isFollowing(teamId: $0.id, leagueKey: g.leagueKey) }
            return (g.isLive ? 0 : 2) + (followed ? 0 : 1)
        }
        return Array(all.sorted { rank($0) == rank($1) ? $0.date > $1.date : rank($0) < rank($1) }.prefix(8))
    }

    fileprivate struct Item: Identifiable, @unchecked Sendable { let game: Game; let moment: KeyMoment; var id: String { game.id + "|" + moment.id } }

    /// Build 11 (owner, IMG_8902): each chip really filters.
    /// For you = games of followed teams (followed leagues when no team is followed) · Live = games in progress · Goals = scoring plays of
    /// every sport · Big plays = touchdowns, field goals, turnovers, long gains, red cards, penalties, VAR, late or
    /// lead-changing scores.
    /// Your teams' games; with no team followed, your leagues' games.
    private func followed(_ g: Game) -> Bool {
        if store.prefs.followedTeams.isEmpty { return store.prefs.followedLeagues.contains(g.leagueKey) }
        return g.competitors.contains { store.prefs.isFollowing(teamId: $0.id, leagueKey: g.leagueKey) }
    }

    /// What the lists depend on: games (score/state), each game's data size, and what is followed.
    private var signature: String {
        var parts: [String] = []
        for g in games {
            let mc = MatchCenterStore.shared.data[g.id]?.events.count ?? -1
            let d = store.details[g.id]?.plays.count ?? -1
            parts.append("\(g.id):\(g.state.rawValue):\(g.competitors.map { $0.score ?? "" }.joined(separator: "-")):\(mc):\(d)")
        }
        parts.append(store.prefs.followedTeams.map(\.teamId).joined(separator: ","))
        parts.append(store.prefs.followedLeagues.joined(separator: ","))
        return parts.joined(separator: "|")
    }

    private func rebuild() async {
        let gs = games
        let inputs = gs.map { ($0, MatchCenterStore.shared.data[$0.id], store.details[$0.id], followed($0)) }
        let built: Buckets = await Task.detached(priority: .userInitiated) {
            var all: [Item] = [], mine: Set<String> = []
            for (g, mc, d, f) in inputs {
                for m in KeyMoments.build(game: g, mc: mc, detail: d, includeBig: true) {
                    all.append(Item(game: g, moment: m))
                }
                if f { mine.insert(g.id) }
            }
            var b = Buckets(all: all, ready: true)
            b.lists[.forYou] = all.filter { mine.contains($0.game.id) }
            b.lists[.live] = all.filter { $0.game.isLive }
            b.lists[.goals] = all.filter { $0.moment.scoring }
            b.lists[.big] = all.filter { $0.moment.big }
            return b
        }.value
        buckets = built
    }

    private var emptyTitle: String {
        switch filter {
        case .forYou: L.s("Nothing from your teams yet")
        case .live: L.s("No live games right now")
        case .goals: L.s("No goals yet today")
        case .big: L.s("No big plays yet today")
        }
    }

    @Namespace private var chipNS

    private func chip(_ f: Filter, _ title: String, dot: Bool = false) -> some View {
        let on = filter == f
        return Button {
            guard !on else { return }
            Haptics.select()
            filter = f
        } label: {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 15, weight: .semibold)).transaction { $0.animation = nil }
                if dot { LiveDot(size: 6) }
            }
            .foregroundStyle(on ? DS.night : DS.mist)
            .padding(.horizontal, 15).frame(height: 36)
            .background {
                if on { Capsule().fill(DS.pearl).matchedGeometryEffect(id: "chip", in: chipNS) }
                else { Capsule().fill(Color.white.opacity(0.06)).overlay(Capsule().strokeBorder(DS.hairline)) }
            }
            .contentShape(Capsule())
            .scaleEffect(on ? 1 : 0.97)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func cards(_ list: [Item], key: String) -> some View {
        ForEach(Array(list.enumerated()), id: \.element.id) { i, it in
            VStack(alignment: .leading, spacing: 8) {
                // One game header per run of cards from the same game.
                if i == 0 || list[i - 1].game.id != it.game.id {
                    Button { Haptics.select(); router.open(games.filter { $0.leagueKey == it.game.leagueKey }, at: it.game) } label: {
                        MomentGameLine(game: it.game)
                    }
                    .buttonStyle(PressableRowStyle())
                    .padding(.top, i == 0 ? 2 : 10)
                }
                MomentCard(game: it.game, moment: it.moment, state: moments.state(it.game),
                           homeColor: color(it.game.home), awayColor: color(it.game.away))
            }
        }
    }

    var body: some View {
        let all = buckets.all
        let list = buckets.lists[filter] ?? []
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                SectionTitle(overline: L.s("Today"), title: L.s("Moments"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip(.forYou, L.s("For you"))
                        chip(.live, L.s("Live"), dot: games.contains(where: \.isLive))
                        chip(.goals, L.s("Goals"))
                        chip(.big, L.s("Big plays"))
                    }
                    .animation(.spring(response: 0.34, dampingFraction: 0.82), value: filter)
                    .padding(.vertical, 2)
                }
                .padding(.bottom, 6)   // build 13: the first game line gets its own space under the chips
                if list.isEmpty && all.isEmpty && (!loadedOnce || !buckets.ready) && !games.isEmpty {
                    SkeletonCard(lines: 4)
                    SkeletonCard(lines: 4)
                } else if list.isEmpty {
                    // Never an empty screen: say why, then today's other moments.
                    VStack(spacing: 8) {
                        Glyph(name: "moments", size: 30).foregroundStyle(DS.lilac)
                        Text(all.isEmpty ? L.s("No key moments yet") : emptyTitle)
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(DS.pearl).multilineTextAlignment(.center)
                        Text(all.isEmpty ? L.s("Goals, red cards and big plays from today's games appear here as cards you can react to.")
                                         : L.s("Here are today's other moments."))
                            .font(.system(size: 14.5, weight: .medium)).foregroundStyle(DS.mist).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, all.isEmpty ? 40 : 22).padding(.horizontal, 20)
                    .background(CardBackground(tint: DS.lilac, radius: DS.R.card))
                    if !all.isEmpty { cards(all, key: "all") }
                } else {
                    cards(list, key: filter.rawValue)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .background(NightBackground(glow: DS.lilac))
        .ballRefreshable { await load(force: true) }
        .task(id: signature) { await rebuild() }
        .task {
            #if DEBUG
            if let f = UserDefaults.standard.string(forKey: "mfilter").flatMap(Filter.init(rawValue:)) { filter = f }
            #endif
            // Today's boards first (usually already cached by Scores), then each game's moments.
            let leagues = Array(Set(store.prefs.homeLeagues + store.myTeamLeagues))
            await store.loadViews(leagues: leagues, day: .today)
            await load(force: false)
            loadedOnce = true
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30 * Heat.factor))
                await DataStore.shared.waitForForeground()
                guard !Task.isCancelled, games.contains(where: \.isLive) else { continue }
                await load(force: false, liveOnly: true)
            }
        }
    }

    private func color(_ c: Competitor?) -> Color { Color(hex: TeamColor.usable(c?.colorHex, c?.altColorHex)) }

    private func load(force: Bool, liveOnly: Bool = false) async {
        let pick = games.filter { !liveOnly || $0.isLive }
        await withTaskGroup(of: Void.self) { group in
            for g in pick {
                group.addTask { @MainActor in
                    if g.sport == .soccer { await MatchCenterStore.shared.load(g) } else { await DataStore.shared.loadDetail(g, force: force) }
                    await MomentsStore.shared.load(g, force: force)
                }
            }
        }
    }
}

/// The game a moment belongs to: crests, score, minute — taps through to the game.
struct MomentGameLine: View {
    @Environment(DataStore.self) private var store
    let game: Game
    var body: some View {
        let hidden = store.scoreHidden(game)
        HStack(spacing: 8) {
            TeamLogo(url: game.leftSide?.logoURL, size: 20, fallbackText: game.leftSide?.abbreviation ?? "")
            let lt = hidden ? ResultTone.plain : GameText.tone(game.leftSide, in: game), rt = hidden ? ResultTone.plain : GameText.tone(game.rightSide, in: game)
            Text(game.leftSide?.abbreviation ?? "").font(.system(size: 13.5, weight: lt.weight(.semibold))).opacity(lt.opacity)
            (hidden ? Text("–") : GameText.toneScore(game, hidden: false, sep: " – ", base: DS.pearl, sepColor: DS.slate))
                .font(.num(14, .bold)).monospacedDigit()
            Text(game.rightSide?.abbreviation ?? "").font(.system(size: 13.5, weight: rt.weight(.semibold))).opacity(rt.opacity)
            TeamLogo(url: game.rightSide?.logoURL, size: 20, fallbackText: game.rightSide?.abbreviation ?? "")
            Spacer(minLength: 6)
            if game.isLive { LivePill(text: GameText.status(game), size: 12) }
            else { Text(GameText.status(game)).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.slate) }
            Glyph(name: "chev", size: 14).foregroundStyle(DS.slate)
        }
        .foregroundStyle(DS.mist)
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 12).frame(height: 38)
        .background(Capsule().fill(Color.white.opacity(0.05)).overlay(Capsule().strokeBorder(DS.hairline)))
    }
}
