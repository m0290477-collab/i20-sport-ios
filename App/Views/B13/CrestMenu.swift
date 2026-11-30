import SwiftUI

/// Build 13 (owner addition 5): long-press any crest → Follow / Alerts / Open (team page).
private struct CrestMenu: ViewModifier {
    let c: Competitor?
    let leagueKey: String
    let sport: Sport
    func body(content: Content) -> some View {
        if let c, sport.isTeamSport, !c.id.isEmpty, !RowExp.noCrestMenu {
            // Build 13 (scroll perf): nothing here reads the store; the menu items are their own view, built
            // only when the menu opens.
            content.contextMenu { CrestMenuItems(c: c, leagueKey: leagueKey) } preview: {
                VStack(spacing: 8) {
                    TeamLogo(url: c.logoURL, size: 72, fallbackText: c.abbreviation)
                    Text(c.displayName).font(.rounded(17, .heavy)).foregroundStyle(DS.pearl)
                }
                .padding(22).background(DS.night)
                .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
            }
        } else {
            content
        }
    }
}

private struct CrestMenuItems: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let c: Competitor
    let leagueKey: String
    var body: some View {
        let info = TeamInfo(id: c.id, leagueKey: leagueKey, name: c.name, shortName: c.shortName, abbreviation: c.abbreviation,
                            logoURL: c.logoURL, colorHex: c.colorHex, altColorHex: c.altColorHex, standingSummary: nil, record: nil)
        let following = store.prefs.isFollowing(teamId: c.id, leagueKey: leagueKey)
        Button { store.toggleTeam(info) } label: {
            Label(following ? L.f("Unfollow %@", c.displayShort) : L.f("Follow %@", c.displayShort),
                  systemImage: following ? "star.slash" : "star")
        }
        Button {
            Haptics.select()
            DrawerCenter.shared.present(height: 0.74) { NotifySheet(target: .team(info)) }
        } label: { Label(L.s("Alerts"), systemImage: "bell") }
        Button { router.push(TeamRef(leagueKey: leagueKey, teamId: c.id)) } label: {
            Label(L.f("Open %@", c.displayShort), systemImage: "shield.lefthalf.filled")
        }
    }
}

extension View {
    func crestMenu(_ c: Competitor?, leagueKey: String, sport: Sport) -> some View {
        modifier(CrestMenu(c: c, leagueKey: leagueKey, sport: sport))
    }
}
