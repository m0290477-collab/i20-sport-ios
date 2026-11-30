import SwiftUI

// MARK: - Build 14: who's hot this week (owner item 4)
//
// The in-form players of the last 7 days across the leagues on Home: football goals, basketball points (games
// where he led his team), hockey points, NFL big yardage days. Worked out in the background from the leagues'
// month scoreboards, cached for three hours; the card is a lazy child at the end of Home's Today list.

struct HotThisWeekCard: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    private var hot: HotStore { HotStore.shared }

    var body: some View {
        let list = hot.players
        Group {
            if !list.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        I20Icon("flame.fill", size: 16, weight: .bold).foregroundStyle(DS.coralText)
                        Text(L.s("Who's hot this week")).font(.system(size: 18, weight: .bold)).foregroundStyle(DS.pearl)
                        Spacer()
                        Text(L.s("Last 7 days")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DS.slate)
                    }
                    .padding(.bottom, 6)
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                        if i > 0 { Rectangle().fill(DS.separator).frame(height: 1) }
                        row(i + 1, p)
                    }
                }
                .padding(16)
                .background(CardBackground(tint: DS.coral, radius: 26))
                .padding(.top, 14)
            }
        }
    }

    private func row(_ n: Int, _ p: HotPlayer) -> some View {
        Button { open(p) } label: {
            HStack(spacing: 12) {
                Text("\(n)").font(.num(15, .heavy)).foregroundStyle(n == 1 ? DS.champagne : DS.slate).frame(width: 18)
                Group {
                    if p.leagueKey.hasPrefix("soccer/") {
                        PlayerFaceAsync(name: p.name, number: "", color: DS.s3, size: 44, espn: nil)
                    } else {
                        PlayerDot(urls: [p.headshot].compactMap { $0 }, number: "", color: DS.s3, size: 44, name: p.name)
                    }
                }
                .frame(width: 44, height: 44)
                .overlay(alignment: .bottomTrailing) {
                    TeamLogo(url: p.teamLogo, size: 18, fallbackText: "")
                        .padding(2).background(Circle().fill(DS.night)).offset(x: 4, y: 4)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.65)
                    Text([p.teamName, LeagueCatalog.league(p.leagueKey)?.name(L.language)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(big(p)).font(.num(19, .heavy)).foregroundStyle(DS.pearl).lineLimit(1)
                    Text(small(p)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.8)
                }
                .fixedSize()
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }

    /// The headline number: goals, points per game, points, yards.
    private func big(_ p: HotPlayer) -> String {
        switch p.kind {
        case "points": return String(format: "%.1f", p.total / Double(max(1, p.games)))
        default: return "\(Int(p.total))"
        }
    }

    private func small(_ p: HotPlayer) -> String {
        switch p.kind {
        case "goals": return p.games == 1 ? L.f("goals in %d game", p.games) : L.f("goals in %d games", p.games)
        case "points": return L.f("pts a game · %d games", p.games)
        case "hockeyPoints": return L.f("points in %d games", p.games)
        default:
            switch p.detail {
            case "passingYards": return L.s("passing yards")
            case "rushingYards": return L.s("rushing yards")
            default: return L.s("receiving yards")
            }
        }
    }

    private func open(_ p: HotPlayer) {
        Haptics.tap()
        guard let id = p.athleteId else { return }
        router.push(PlayerRef(leagueKey: p.leagueKey, athleteId: id, name: p.name))
    }
}
