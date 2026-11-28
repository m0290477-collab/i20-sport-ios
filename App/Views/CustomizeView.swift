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
    @State private var editMode: EditMode = .inactive
    @FocusState private var searching: Bool

    private var groups: [(String, [LeagueDef])] {
        let q = query.lowercased()
        let list = LeagueCatalog.all.filter {
            !store.prefs.followedLeagues.contains($0.key) &&
            (q.isEmpty || $0.nameEn.lowercased().contains(q) || $0.nameAr.contains(query) || $0.shortEn.lowercased().contains(q))
        }
        var order: [String] = []
        for l in list where !order.contains(l.group) { order.append(l.group) }
        return order.map { g in (g, list.filter { $0.group == g }) }
    }

    private func finish() {
        store.prefs.onboarded = true
        if let onFinish { onFinish() } else { dismiss() }
    }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                if query.isEmpty, !store.prefs.followedLeagues.isEmpty {
                    Section {
                        ForEach(store.prefs.followedLeagues, id: \.self) { k in
                            if let l = LeagueCatalog.league(k) {
                                NavigationLink(value: l) { leagueRow(l) }.customRow()
                            }
                        }
                        .onMove { store.prefs.followedLeagues.move(fromOffsets: $0, toOffset: $1); Haptics.select() }
                        .onDelete { store.prefs.followedLeagues.remove(atOffsets: $0) }
                    } header: { sectionTitle(L.s("My Leagues"), reorder: true) }
                }
                if query.isEmpty, !store.prefs.followedTeams.isEmpty {
                    Section {
                        ForEach(store.prefs.followedTeams) { t in
                            HStack(spacing: 14) {
                                StarBadge(on: true) {
                                    if let i = store.prefs.followedTeams.firstIndex(of: t) { store.prefs.followedTeams.remove(at: i) }
                                }
                                TeamLogo(url: t.logoURL, size: 34, fallbackText: t.abbreviation)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.name).font(.rounded(19, .bold)).lineLimit(1)
                                    Text(LeagueCatalog.league(t.leagueKey)?.name(L.language) ?? "").font(.rounded(14, .semibold)).foregroundStyle(Theme.tertiary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 6)
                            .customRow()
                        }
                        .onMove { store.prefs.followedTeams.move(fromOffsets: $0, toOffset: $1); Haptics.select() }
                        .onDelete { store.prefs.followedTeams.remove(atOffsets: $0) }
                    } header: { sectionTitle(L.s("My Teams"), reorder: false) }
                }
                ForEach(groups, id: \.0) { g in
                    Section {
                        ForEach(g.1) { l in NavigationLink(value: l) { leagueRow(l) }.customRow() }
                    } header: { sectionTitle(g.0 == "Soccer" ? L.s("More to Follow") : L.s(g.0), reorder: false) }
                }
                Color.clear.frame(height: 60).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, $editMode)
            .background(alignment: .top) { ScreenBackground(tint: Theme.brand) }
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                SearchField(text: $query, prompt: L.s("Teams, Leagues, and More"), focused: $searching)
                    .padding(.horizontal, 16).padding(.bottom, 8).padding(.top, 6)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.92), .black], startPoint: .top, endPoint: .bottom)
                        .padding(.top, -44)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: LeagueDef.self) { TeamPicker(league: $0) }
        }
        .onDisappear { store.prefs.onboarded = true }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                if onFinish == nil {
                    CircleIconButton(systemImage: "gearshape.fill", size: 44) {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.showSettings = true }
                    }
                }
                Spacer()
                CircleIconButton(systemImage: "checkmark", filled: onFinish != nil, size: 44) { finish() }
            }
            Text(L.s("Customize Your Sports")).font(.rounded(28, .heavy)).multilineTextAlignment(.center)
            Text(L.s("Star the leagues and teams you follow. Drag to set the order on Home. Tap any row to see its teams."))
                .font(.rounded(16, .medium)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
    }

    private func sectionTitle(_ title: String, reorder: Bool) -> some View {
        HStack {
            Text(title).font(.rounded(24, .heavy)).foregroundStyle(.white).textCase(nil)
            Spacer()
            if reorder {
                Button {
                    withAnimation(Theme.spring) { editMode = editMode.isEditing ? .inactive : .active }
                    Haptics.select()
                } label: {
                    Text(editMode.isEditing ? L.s("Done") : L.s("Reorder"))
                        .font(.rounded(15, .bold)).textCase(nil)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 14).padding(.bottom, 4)
    }

    private func leagueRow(_ l: LeagueDef) -> some View {
        let on = store.prefs.followedLeagues.contains(l.key)
        return HStack(spacing: 14) {
            StarBadge(on: on) { withAnimation(Theme.spring) { store.toggleLeague(l.key) } }
            TeamLogo(url: l.logoURL, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.name(L.language)).font(.rounded(19, .bold)).lineLimit(1)
                if store.isOffseason(l.key) { Text(L.s("Offseason")).font(.rounded(14, .semibold)).foregroundStyle(Theme.tertiary) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
    }
}

/// White disc with a black star when followed; dark disc with an outline star otherwise.
struct StarBadge: View {
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) { StarDisc(on: on) }
            .buttonStyle(.borderless)
    }
}

struct StarDisc: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "star.fill" : "star")
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.6))
            .frame(width: 40, height: 40)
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
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.secondary)
            TextField(prompt, text: $text)
                .font(.rounded(17, .medium))
                .focused(focused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Capsule().fill(.ultraThinMaterial))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
    }
}

/// Full-screen black background with a soft colour wash at the top.
struct ScreenBackground: View {
    var tint: Color
    var body: some View {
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
                HStack(spacing: 14) {
                    StarDisc(on: on)
                    Text(on ? L.s("Following") : L.s("Follow")).font(.rounded(19, .bold))
                    Spacer()
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .customRow()
            if store.teams[league.key] == nil {
                HStack { Spacer(); ProgressView().tint(.white); Spacer() }.padding(.vertical, 30).customRow()
            } else if teams.isEmpty {
                Text(L.s("No teams found")).font(.rounded(17, .semibold)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 30).customRow()
            }
            ForEach(teams) { t in
                Button { withAnimation(Theme.spring) { store.toggleTeam(t) } } label: {
                    let on = store.prefs.isFollowing(teamId: t.id, leagueKey: t.leagueKey)
                    HStack(spacing: 14) {
                        StarDisc(on: on)
                        TeamLogo(url: t.logoURL, size: 34, fallbackText: t.abbreviation)
                        Text(t.name).font(.rounded(18, .semibold)).lineLimit(1)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .customRow()
            }
            Color.clear.frame(height: 60).listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(alignment: .top) { ScreenBackground(tint: tint) }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }
                    Spacer()
                }
                HStack(spacing: 12) {
                    TeamLogo(url: league.logoURL, size: 40)
                    Text(league.name(L.language)).font(.rounded(28, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SearchField(text: $query, prompt: L.s("Search"), focused: $searching)
                .padding(.horizontal, 16).padding(.bottom, 8).padding(.top, 6)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .black.opacity(0.92), .black], startPoint: .top, endPoint: .bottom)
                        .padding(.top, -44)
                        .ignoresSafeArea(edges: .bottom)
                }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await store.loadTeams(league.key) }
    }
}
