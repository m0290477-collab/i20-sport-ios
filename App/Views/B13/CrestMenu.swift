import SwiftUI

/// Build 13 (owner addition 5): long-press any crest → Follow / Alerts / Open (team page).
private struct CrestMenu: ViewModifier {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    let c: Competitor?
    let leagueKey: String
    let sport: Sport
    func body(content: Content) -> some View {
        if let c, sport.isTeamSport, !c.id.isEmpty {
            let info = TeamInfo(id: c.id, leagueKey: leagueKey, name: c.name, shortName: c.shortName, abbreviation: c.abbreviation,
                                logoURL: c.logoURL, colorHex: c.colorHex, altColorHex: c.altColorHex, standingSummary: nil, record: nil)
            let following = store.prefs.isFollowing(teamId: c.id, leagueKey: leagueKey)
            content.contextMenu {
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
            } preview: {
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

extension View {
    func crestMenu(_ c: Competitor?, leagueKey: String, sport: Sport) -> some View {
        modifier(CrestMenu(c: c, leagueKey: leagueKey, sport: sport))
    }
}
