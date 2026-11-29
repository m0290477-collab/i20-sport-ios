import SwiftUI

// MARK: - v3 shell: four sections in a floating glass tab bar

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case scores, moments, legends, play
    var id: String { rawValue }
    var title: String {
        switch self {
        case .scores: L.s("Home")      // build 9: the Scores section is called Home
        case .moments: L.s("Moments")
        case .legends: L.s("Legends")
        case .play: (L.isArabic ? "العب" : "Play")
        }
    }
    var glyph: String { self == .scores ? "home" : rawValue }
}

/// Floating glass bar, 4 sections. Selected = duotone icon + pearl label; others slate. One material only.
struct FloatingTabBar: View {
    @Binding var section: AppSection
    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppSection.allCases) { s in
                let on = section == s
                Button {
                    guard section != s else { return }
                    Haptics.select()
                    withAnimation(DS.Motion.move) { section = s }
                } label: {
                    VStack(spacing: 3) {
                        Glyph(name: s.glyph, size: 25, on: on)
                        Text(s.title).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? DS.pearl : DS.slate)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(s.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .background {
            Capsule().fill(DS.s2)
                .overlay(Capsule().fill(DS.s2.opacity(0.62)))
        }
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Big section title used by Moments and Play ("Moments", with an overline above).
struct SectionTitle: View {
    let overline: String?
    let title: String
    var trailing: AnyView? = nil
    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if let overline { Text(overline).overlineStyle() }
                Text(title).font(.system(size: 32, weight: .bold)).foregroundStyle(DS.pearl)
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
        .padding(.top, 8)
    }
}

// MARK: - Leagues sheet (flat list: star to follow, drag to reorder, tap to open)

struct LeaguesSheet: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var reordering: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "menuedit")
        #else
        return false
        #endif
    }()
    private var status: LeagueStatus { LeagueStatus.shared }

    /// Starred = followed and not hidden (the older eye toggle); exactly what Home shows.
    private var following: [LeagueDef] { store.prefs.homeLeagues.compactMap(LeagueCatalog.league) }
    private var others: [LeagueDef] {
        let f = Set(store.prefs.homeLeagues)
        return store.prefs.orderedLeagues.filter { !f.contains($0) }.compactMap(LeagueCatalog.league)
    }
    private func matches(_ l: LeagueDef) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        return l.nameEn.lowercased().contains(q) || l.nameAr.contains(q) || l.shortEn.lowercased().contains(q) || l.group.lowercased().contains(q)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L.s("Menu")).font(.system(size: 28, weight: .bold))
                Spacer()
                CircleIconButton(systemImage: "xmark", size: 40) { dismiss() }
                    .accessibilityLabel(L.s("Close"))
            }
            .padding(.horizontal, DS.S.margin).padding(.top, 18).padding(.bottom, 12)

            HStack(spacing: 8) {
                Glyph(name: "search", size: 18).foregroundStyle(DS.slate)
                TextField(L.s("Search leagues"), text: $query)
                    .font(.system(size: 16)).textInputAutocapitalization(.never).autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Glyph(name: "close", size: 16).foregroundStyle(DS.slate) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: DS.R.control, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: DS.R.control, style: .continuous).strokeBorder(DS.hairline))
            .padding(.horizontal, DS.S.margin)

            List {
                if query.isEmpty {
                    tools
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 14, leading: DS.S.margin, bottom: 6, trailing: DS.S.margin))
                }
                let f = following.filter(matches)
                if !f.isEmpty {
                    Section {
                        ForEach(f) { l in row(l, followed: true) }
                            .onMove { from, to in
                                guard query.isEmpty else { return }
                                var keys = store.prefs.homeLeagues
                                keys.move(fromOffsets: from, toOffset: to)
                                var p = store.prefs
                                // Hidden-but-followed leagues keep their place after the visible ones.
                                p.followedLeagues = keys + p.followedLeagues.filter { !keys.contains($0) }
                                let rest = p.orderedLeagues.filter { !keys.contains($0) }
                                p.leagueOrder = keys + rest
                                store.prefs = p
                                Haptics.select()
                            }
                    } header: {
                        HStack {
                            Text(L.s("Following")).overlineStyle()
                            Spacer()
                            if query.isEmpty, f.count > 1 {
                                Button(reordering ? L.s("Done") : L.s("Reorder")) {
                                    withAnimation(DS.Motion.move) { reordering.toggle() }
                                    Haptics.select()
                                }
                                .font(.system(size: 14, weight: .semibold)).foregroundStyle(DS.mint)
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 6)
                        .solidStickyHeader()
                    }
                }
                let o = others.filter(matches)
                if !o.isEmpty {
                    Section {
                        ForEach(o) { l in row(l, followed: false) }
                            .moveDisabled(true)
                    } header: { header(L.s("All leagues"), hint: nil) }
                }
                if query.isEmpty {
                    Section {
                        settingsRow
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 2, leading: DS.S.margin, bottom: 2, trailing: 8))
                            .moveDisabled(true)
                    } header: { header(L.s("More"), hint: nil) }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(reordering ? .active : .inactive))
            .scrollDismissesKeyboard(.immediately)
        }
        .background(DS.night.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.night)
        .presentationCornerRadius(DS.R.sheet)
        .preferredColorScheme(.dark)
        .task { await status.refresh() }
    }

    private func header(_ title: String, hint: String?) -> some View {
        HStack {
            Text(title).overlineStyle()
            Spacer()
            if let hint { Text(hint).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.slate) }
        }
        .padding(.vertical, 6)
        .solidStickyHeader()
    }

    /// Build 9 menu: the four sections (no bottom tab bar any more), then Play's games.
    private var tools: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ForEach(AppSection.allCases) { sec in
                    let on = router.section == sec
                    tool(sec.glyph, sec.title, selected: on) {
                        close()
                        withAnimation(DS.Motion.move) { router.section = sec }
                        if sec == .scores { router.page = .home }
                    }
                }
            }
            Text(L.isArabic ? "العب" : "Play").overlineStyle().padding(.top, 6)
            HStack(spacing: 10) {
                tool("predict", L.s("Predict")) { close(); router.tool = .predict }
                tool("legends", L.s("Quiz")) { close(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { router.showQuiz = true } }
                tool("builder", L.s("My XI")) { close(); router.tool = .builder }
                tool("transfer", L.s("Transfers")) { close(); router.tool = .transfers }
            }
        }
    }

    /// Settings, last in the menu (after the league list).
    private var settingsRow: some View {
        Button { Haptics.select(); close(); router.showSettings = true } label: {
            HStack(spacing: 12) {
                Glyph(name: "settings", size: 22).foregroundStyle(DS.mint)
                    .frame(width: 34, height: 34).background(Circle().fill(Color.white.opacity(0.05)))
                Text(L.s("Settings")).font(.system(size: 16.5, weight: .semibold)).foregroundStyle(DS.pearl)
                Spacer(minLength: 0)
                Glyph(name: "chev", size: 16).foregroundStyle(DS.slate)
            }
            .frame(minHeight: 52).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func tool(_ glyph: String, _ title: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button { Haptics.select(); action() } label: {
            VStack(spacing: 7) {
                Glyph(name: glyph, size: 24, on: selected).foregroundStyle(selected ? DS.pearl : DS.mint)
                Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity).frame(height: 76)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(selected ? DS.mint.opacity(0.16) : DS.s1))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(selected ? DS.mint.opacity(0.5) : DS.hairline))
        }
        .buttonStyle(PressableRowStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func close() { dismiss() }

    private func row(_ l: LeagueDef, followed: Bool) -> some View {
        let live = status.live(l.key, store: store)
        return HStack(spacing: 12) {
            Button {
                Haptics.select()
                dismiss()
                router.section = .scores
                router.page = .league(l.key)
            } label: {
                HStack(spacing: 12) {
                    LeagueLogo(league: l, size: 30).frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.05)))
                    VStack(alignment: .leading, spacing: 2) {
                        FadingText(text: l.name(L.language), font: .system(size: 16.5, weight: .semibold))
                        if live > 0 {
                            HStack(spacing: 5) {
                                LiveDot(size: 6)
                                Text(live > 1 ? L.f("Live %d", live) : L.s("Live")).font(.num(12.5, .semibold)).foregroundStyle(DS.coralText)
                            }
                        } else if LeagueCatalog.isResultsOnly(l.key) {
                            Text(L.s("Results only")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.slate)
                        } else if let tag = LeagueStatus.sportTag(l) {
                            Text(tag).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.slate)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { toggleFollow(l.key) } label: {
                Glyph(name: followed ? "star_on" : "star", size: 22)
                    .foregroundStyle(followed ? DS.champagne : DS.slate)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(followed ? L.s("Unfollow") : L.s("Follow"))
        }
        .frame(minHeight: 52)
        .listRowBackground(Color.clear)
        .listRowSeparatorTint(DS.separator)
        .listRowInsets(EdgeInsets(top: 2, leading: DS.S.margin, bottom: 2, trailing: 8))
        .deleteDisabled(true)
    }

    private func toggleFollow(_ key: String) {
        var p = store.prefs
        if p.homeLeagues.contains(key) {
            p.followedLeagues.removeAll { $0 == key }
        } else {
            if !p.followedLeagues.contains(key) { p.followedLeagues.append(key) }
            p.menuHidden.remove(key)
        }
        withAnimation(DS.Motion.move) { store.prefs = p }
        Haptics.select()
    }
}


extension View {
    /// Pinned list section header on a solid night background, edge to edge (rows never show through).
    func solidStickyHeader() -> some View {
        self.textCase(nil)
            .padding(.horizontal, DS.S.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.night)
            .listRowInsets(EdgeInsets())
    }
}
