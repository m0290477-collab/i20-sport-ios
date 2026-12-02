import SwiftUI

/// "Customize Your Sports": followed leagues and teams on top (drag to reorder), everything else below.
/// Custom header and search field; no default navigation bar or grouped table chrome.
struct CustomizeView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    /// Set when shown as step 2 of onboarding (called instead of dismiss).
    var onFinish: (() -> Void)? = nil
    @State private var query = ""
    @State private var path: [LeagueDef] = []
    @Environment(\.i20InStack) private var inStack
    @Environment(\.i20Main) private var isMain
    @State private var showPlayers = false
    @State private var chevronTap = EditModeTap()
    @FocusState private var searching: Bool
    private var status: LeagueStatus { LeagueStatus.shared }

    private var filtered: [LeagueDef] {
        let q = query.lowercased()
        return store.prefs.orderedLeagues.compactMap(LeagueCatalog.league).filter {
            $0.nameEn.lowercased().contains(q) || $0.nameAr.contains(query) || $0.shortEn.lowercased().contains(q)
        }
    }

    private func finish() {
        store.prefs.onboarded = true
        if let onFinish { onFinish() } else { dismiss() }
    }

    var body: some View {
        @Bindable var store = store
        CustomizeStack(path: $path) {
            List {
                Section {
                    if query.isEmpty {
                        // Every league in one list. The drag handle on each row reorders directly (always in
                        // edit mode); the order drives Home and the menu.
                        ForEach(store.prefs.orderedLeagues, id: \.self) { k in
                            if let l = LeagueCatalog.league(k) { leagueRow(l).customRow() }
                        }
                        .onMove { store.moveLeague(from: $0, to: $1); Haptics.select() }
                        .deleteDisabled(true)
                    } else {
                        ForEach(filtered) { l in leagueRow(l).customRow() }
                    }
                } header: { sectionTitle(L.s("My Leagues")) }
                if query.isEmpty, !store.prefs.followedTeams.isEmpty {
                    Section {
                        ForEach(store.prefs.followedTeams) { t in
                            HStack(spacing: 12.5) {
                                StarBadge(on: true) {
                                    if let i = store.prefs.followedTeams.firstIndex(of: t) { store.prefs.followedTeams.remove(at: i) }
                                }
                                TeamLogo(url: t.logoURL, size: 30.5, fallbackText: t.abbreviation)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.name).font(.rounded(18, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                    Text(LeagueCatalog.league(t.leagueKey)?.name(L.language) ?? "").font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 3.5)
                            .customRow()
                        }
                        .onMove { store.prefs.followedTeams.move(fromOffsets: $0, toOffset: $1); Haptics.select() }
                        .deleteDisabled(true)
                    } header: { sectionTitle(L.s("My Teams")) }
                }
                if query.isEmpty {
                    Section {
                        ForEach(store.prefs.followedPlayers) { p in
                            HStack(spacing: 12.5) {
                                StarBadge(on: true) { withAnimation(Theme.spring) { store.togglePlayer(p) } }
                                PlayerAvatar(player: p, size: 34.5)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name).font(.rounded(18, .bold)).lineLimit(1)
                                    if let t = p.team { Text(t).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 3.5)
                            .customRow()
                        }
                        .onMove { store.prefs.followedPlayers.move(fromOffsets: $0, toOffset: $1); Haptics.select() }
                        .deleteDisabled(true)
                        Button { showPlayers = true } label: {
                            HStack(spacing: 12.5) {
                                I20Icon("plus", size: 14.5, weight: .heavy).foregroundStyle(.black)
                                    .frame(width: 36, height: 36).background(Circle().fill(Theme.brand))
                                Text(L.s("Add players")).font(.rounded(18, .bold))
                                Spacer()
                            }
                            .padding(.vertical, 3.5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .customRow()
                        .moveDisabled(true)
                    } header: { sectionTitle(L.s("Your Players")) }
                }
                Color.clear.frame(height: 54).listRowBackground(Color.clear).listRowSeparator(.hidden).moveDisabled(true)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(query.isEmpty ? .active : .inactive))
            .tint(Theme.tertiary)
            .background(alignment: .top) { ScreenBackground(tint: Theme.brand) }
            .safeAreaInset(edge: .top, spacing: 0) { header.pinnedTopBar() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SearchField(text: $query, prompt: L.s("Teams, leagues and more"), focused: $searching)
                    .padding(.horizontal, 14.5).padding(.bottom, 7.5).padding(.top, 5.5)
                .pinnedBottomBar()
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: LeagueDef.self) { TeamPicker(league: $0).detailScreen() }
        }
        .task { await status.refresh() }
        // Build 10: favourite players are picked in an inline bottom drawer (no sheet).
        .onChange(of: showPlayers) { _, on in
            guard on else { return }
            showPlayers = false
            DrawerCenter.shared.present(height: 0.86) { PlayerPickDrawer() }
        }
        .onDisappear { store.prefs.onboarded = true }
        .preferredColorScheme(.dark)
    }

    /// Teams of a league: pushed on the shell's stack when Customize is a main screen, on its own stack otherwise.
    private func openTeams(_ l: LeagueDef) {
        if inStack { router.push(l) } else { path.append(l) }
    }

    @ViewBuilder
    private var header: some View {
        if isMain {
            MainTitle(title: L.s("Customize"), glyph: "filter", tint: DS.mint,
                      subtitle: L.s("Star what you follow. Drag ≡ to set the order on Home and in the menu."), tip: .customize)
                .padding(.horizontal, 14.5)
        } else {
            sheetHeader
        }
    }

    private var sheetHeader: some View {
        VStack(spacing: 7.5) {
            HStack {
                if onFinish == nil {
                    CircleIconButton(systemImage: "gearshape.fill", size: 39.5) {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.showSettings = true }
                    }
                }
                Spacer()
                CircleIconButton(systemImage: "checkmark", filled: onFinish != nil, size: 39.5) { finish() }
            }
            Text(L.s("Customize Your Sports")).font(.rounded(28, .heavy)).multilineTextAlignment(.center)
            Text(L.s("Star what you follow. Drag ≡ to set the order on Home and in the menu."))
                .font(.rounded(15, .medium)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10.5)
        }
        .padding(.horizontal, 14.5).padding(.top, 7.5).padding(.bottom, 7.5)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.rounded(22, .heavy)).foregroundStyle(.white).textCase(nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10.5).padding(.bottom, 2)
    }

    private func leagueRow(_ l: LeagueDef) -> some View {
        let on = store.prefs.followedLeagues.contains(l.key)
        let sub: String? = status.offseason(l.key, store: store) ? L.s("Offseason") : LeagueStatus.sportTag(l)
        return HStack(spacing: 10.5) {
            StarBadge(on: on) { withAnimation(Theme.spring) { store.toggleLeague(l.key) } }
            LeagueLogo(league: l, size: 28.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.name(L.language)).font(.rounded(18, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if let sub { Text(sub).font(.rounded(13, .semibold)).foregroundStyle(Theme.tertiary) }
            }
            Spacer(minLength: 4)
            if l.sport.isTeamSport {
                Button { chevronTap.fire { openTeams(l) } } label: {
                    I20Icon("chevron.forward", size: 12.5, weight: .heavy).foregroundStyle(Theme.tertiary)
                        .frame(width: 36, height: 39.5).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded { chevronTap.fire { openTeams(l) } })
                .accessibilityLabel(L.f("%@ teams", l.name(L.language)))
            }
        }
        .padding(.vertical, 3.5)
    }
}

/// White disc with a black star when followed; dark disc with an outline star otherwise.
struct StarBadge: View {
    let on: Bool
    let action: () -> Void
    @State private var tap = EditModeTap()
    var body: some View {
        // Rows here live in an always-on List edit mode, which can swallow a Button's tap; the simultaneous
        // tap is the backup, de-duplicated so one tap never toggles twice.
        Button { tap.fire(action) } label: { StarDisc(on: on).frame(width: 39.5, height: 39.5).contentShape(Circle()) }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { tap.fire(action) })
            .accessibilityAddTraits(.isButton)
    }
}

/// One logical tap from a Button + simultaneous TapGesture pair (List edit mode drops one of them on some rows).
@MainActor final class EditModeTap {
    private var last = Date.distantPast
    func fire(_ action: () -> Void) {
        let now = Date()
        guard now.timeIntervalSince(last) > 0.35 else { return }
        last = now
        action()
    }
}

struct StarDisc: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "star.fill" : "star")
            .font(.system(size: 14.5, weight: .bold))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.6))
            .frame(width: 36, height: 36)
            .background(Circle().fill(on ? Color.white : Color.white.opacity(0.10)))
            .contentTransition(.symbolEffect(.replace))
    }
}

/// Capsule search field pinned to the bottom of a screen.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var focused: FocusState<Bool>.Binding
    var body: some View {
        HStack(spacing: 9) {
            I20Icon("magnifyingglass", size: 14.5, weight: .semibold).foregroundStyle(Theme.secondary)
            TextField(prompt, text: $text)
                .font(.rounded(17, .medium))
                .focused(focused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiary).frame(width: 36, height: 36).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.s("Clear"))
            }
        }
        .padding(.horizontal, 14.5).padding(.vertical, 10.5)
        .background(Capsule().fill(DS.s2))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
    }
}

/// Full-screen black background with a soft colour wash at the top.
struct ScreenBackground: View {
    var tint: Color
    @Environment(\.i20Main) private var isMain
    var body: some View {
        if isMain { Color.clear } else { wash }
    }
    private var wash: some View {
        LinearGradient(stops: [.init(color: tint.opacity(0.55), location: 0),
                               .init(color: tint.opacity(0.18), location: 0.25),
                               .init(color: .black, location: 0.5)],
                       startPoint: .top, endPoint: .bottom)
            .background(Color.black)
            .ignoresSafeArea()
    }
}

extension View {
    /// Transparent list row with a hairline separator, used instead of grouped table cells.
    func customRow() -> some View {
        self.listRowBackground(Color.clear)
            .listRowSeparatorTint(Theme.hairline)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }
}

/// A league's team list; tap anywhere on a row to follow.
struct TeamPicker: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let league: LeagueDef
    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        let teams = (store.teams[league.key] ?? []).filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        let tint = Color(hex: league.colorHex)
        List {
            Button { withAnimation(Theme.spring) { store.toggleLeague(league.key) } } label: {
                let on = store.prefs.followedLeagues.contains(league.key)
                HStack(spacing: 12.5) {
                    StarDisc(on: on)
                    Text(on ? L.s("Following") : L.s("Follow")).font(.rounded(19, .bold))
                    Spacer()
                }
                .padding(.vertical, 5.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .customRow()
            if store.teams[league.key] == nil {
                HStack { Spacer(); ProgressView().tint(.white); Spacer() }.padding(.vertical, 27).customRow()
            } else if teams.isEmpty {
                Text(L.s("No teams found")).font(.rounded(17, .semibold)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 27).customRow()
            }
            ForEach(teams) { t in
                Button { withAnimation(Theme.spring) { store.toggleTeam(t) } } label: {
                    let on = store.prefs.isFollowing(teamId: t.id, leagueKey: t.leagueKey)
                    HStack(spacing: 12.5) {
                        StarDisc(on: on)
                        TeamLogo(url: t.logoURL, size: 30.5, fallbackText: t.abbreviation)
                        Text(t.name).font(.rounded(18, .semibold)).lineLimit(1)
                        Spacer()
                    }
                    .padding(.vertical, 3.5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .customRow()
            }
            Color.clear.frame(height: 54).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(alignment: .top) { ScreenBackground(tint: tint) }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 9) {
                HStack {
                    CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }
                    Spacer()
                }
                HStack(spacing: 10.5) {
                    LeagueLogo(league: league, size: 36)
                    Text(league.name(L.language)).font(.rounded(28, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .padding(.horizontal, 14.5).padding(.top, 7.5).padding(.bottom, 7.5)
            .pinnedTopBar()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SearchField(text: $query, prompt: L.s("Search"), focused: $searching)
                .padding(.horizontal, 14.5).padding(.bottom, 7.5).padding(.top, 5.5)
                .pinnedBottomBar()
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await store.loadTeams(league.key) }
    }
}


/// Customize keeps its own stack only when it is not already inside one (onboarding cover vs. main screen).
private struct CustomizeStack<C: View>: View {
    @Binding var path: [LeagueDef]
    @Environment(\.i20InStack) private var inStack
    @ViewBuilder var content: () -> C
    var body: some View {
        if inStack {
            content()
        } else {
            NavigationStack(path: $path) { content() }
        }
    }
}


/// The onboarding players step inside a drawer: "Next/Done" closes the drawer.
struct PlayerPickDrawer: View {
    @Environment(\.i20DrawerClose) private var close
    var body: some View { PlayerPickStep(onBack: nil, onNext: { close() }) }
}
