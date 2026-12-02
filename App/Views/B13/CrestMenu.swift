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
                CrestMenuPreview(c: c)
            }
        } else {
            content
        }
    }
}

/// Build 14 (NHL Upcoming scroll, measured): the long-press preview is built with every row, so it must not load
/// anything. It was a 72 pt TeamLogo — an image request and a 480 px decode per crest for a view nobody sees until a
/// long press. Now it draws the crest already in memory (the row's own) and the name; nothing is fetched.
private struct CrestMenuPreview: View {
    let c: Competitor
    var body: some View {
        VStack(spacing: 7.5) {
            if let img = TeamLogo.candidates(c.logoURL).lazy.compactMap({ ImageCache.shared.cached($0, maxPixel: 160) }).first {
                Image(uiImage: img).resizable().interpolation(.high).scaledToFit().frame(width: 64.5, height: 64.5)
            } else {
                Circle().fill(Color.white.opacity(0.12)).frame(width: 64.5, height: 64.5)
                    .overlay(Text(c.abbreviation.prefix(3)).font(.system(size: TypeScale.snap(18), weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.9)))
            }
            Text(c.displayName).font(.rounded(17, .heavy)).foregroundStyle(DS.pearl)
        }
        .padding(19.5).background(DS.night)
        .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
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
