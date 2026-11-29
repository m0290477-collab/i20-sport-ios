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
    private var moments: MomentsStore { MomentsStore.shared }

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

    private struct Item: Identifiable { let game: Game; let moment: KeyMoment; var id: String { game.id + "|" + moment.id } }

    private var items: [Item] {
        var out: [Item] = []
        for g in games {
            if filter == .live && !g.isLive { continue }
            let list = KeyMoments.build(game: g, mc: MatchCenterStore.shared.data[g.id], detail: store.details[g.id])
            for m in list {
                switch filter {
                case .goals: if !(m.kind == .goal || m.kind == .penalty || m.kind == .ownGoal || m.kind == .score) { continue }
                case .big: if !(m.kind == .red || m.kind == .missedPenalty || m.kind == .video || m.kind == .score) { continue }
                default: break
                }
                out.append(Item(game: g, moment: m))
            }
        }
        // Live games' moments first, then by minute (newest first inside a game, as built).
        return out
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                SectionTitle(overline: L.s("Today"), title: L.s("Moments"))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        DSChip(title: L.s("For you"), selected: filter == .forYou) { filter = .forYou }
                        DSChip(title: L.s("Live"), selected: filter == .live, dot: games.contains(where: \.isLive)) { filter = .live }
                        DSChip(title: L.s("Goals"), selected: filter == .goals) { filter = .goals }
                        DSChip(title: L.s("Big plays"), selected: filter == .big) { filter = .big }
                    }
                }
                let list = items
                if list.isEmpty {
                    if !loadedOnce && !games.isEmpty {
                        SkeletonCard(lines: 4)
                        SkeletonCard(lines: 4)
                    } else {
                        VStack(spacing: 10) {
                            Glyph(name: "moments", size: 34).foregroundStyle(DS.lilac)
                            Text(filter == .live ? L.s("No live games right now") : L.s("No key moments yet"))
                                .font(.system(size: 18, weight: .semibold)).foregroundStyle(DS.pearl)
                            Text(L.s("Goals, red cards and big plays from today's games appear here as cards you can react to."))
                                .font(.system(size: 15, weight: .medium)).foregroundStyle(DS.mist).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 40).padding(.horizontal, 20)
                        .background(CardBackground(tint: DS.lilac, radius: DS.R.card))
                    }
                } else {
                    ForEach(list) { it in
                        VStack(alignment: .leading, spacing: 8) {
                            Button { Haptics.select(); router.open(games.filter { $0.leagueKey == it.game.leagueKey }, at: it.game) } label: {
                                MomentGameLine(game: it.game)
                            }
                            .buttonStyle(PressableRowStyle())
                            MomentCard(game: it.game, moment: it.moment, state: moments.state(it.game),
                                       homeColor: color(it.game.home), awayColor: color(it.game.away))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .background(NightBackground(glow: DS.lilac))
        .ballRefreshable { await load(force: true) }
        .task {
            // Today's boards first (usually already cached by Scores), then each game's moments.
            let leagues = Array(Set(store.prefs.homeLeagues + store.myTeamLeagues))
            await store.loadViews(leagues: leagues, day: .today)
            await load(force: false)
            loadedOnce = true
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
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
            Text(game.leftSide?.abbreviation ?? "").font(.system(size: 13.5, weight: .semibold))
            Text(hidden ? "–" : "\(game.leftSide?.score ?? "0") – \(game.rightSide?.score ?? "0")")
                .font(.num(14, .bold)).monospacedDigit()
            Text(game.rightSide?.abbreviation ?? "").font(.system(size: 13.5, weight: .semibold))
            TeamLogo(url: game.rightSide?.logoURL, size: 20, fallbackText: game.rightSide?.abbreviation ?? "")
            Spacer(minLength: 6)
            if game.isLive { LivePill(text: GameText.status(game), size: 12) }
            else { Text(GameText.status(game)).font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.slate) }
            Glyph(name: "chev", size: 14).foregroundStyle(DS.slate)
        }
        .foregroundStyle(DS.mist)
        .environment(\.layoutDirection, .leftToRight)
        .padding(.horizontal, 4)
    }
}
