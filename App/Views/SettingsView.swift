import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.i20Main) private var isMain
    @State private var pushNotifications: Bool = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "push") == "notifications"
        #else
        return false
        #endif
    }()
    @State private var showLanguage = false
    @State private var showIcons = false
    @State private var showFavourites = false
    /// Build 16: "Send speed report" (TestFlight / internal builds only).
    @State private var perfSending = false
    @State private var pushPolicy: Bool = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "push") == "privacy"
        #else
        return false
        #endif
    }()

    var body: some View {
        @Bindable var store = store
        MaybeNavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    GroupCard {
                        Button { Haptics.select(); showFavourites = true } label: {
                            HStack(spacing: 12) {
                                IconChip(symbol: "star", tint: DS.champagne)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L.s("My favourites")).font(.rounded(16, .semibold))
                                    Text(favouritesSummary).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer()
                                I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary)
                            }
                            .padding(14).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                        RowDivider()
                        Button { Haptics.select(); router.go(.widgets) } label: {
                            HStack(spacing: 12) {
                                IconChip(symbol: "square.grid.2x2", tint: DS.sky)
                                Text(L.s("Add a widget")).font(.rounded(16, .semibold))
                                Spacer()
                                I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary)
                            }
                            .padding(14).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                    GroupCard {
                        // De-dup (build 10): match alerts, events and quiet hours live in ONE place, the Alerts screen.
                        Button { Haptics.select(); router.go(.alerts) } label: {
                            row("bell.badge.fill", Theme.live, L.s("Alerts"), nil, chevron: true)
                        }
                        .buttonStyle(PressableRowStyle())
                    }

                    GroupLabel(text: L.s("Appearance"))
                    GroupCard {
                        Button { showLanguage = true } label: {
                            row("globe", DS.sky, L.s("Language"), languageName, chevron: true)
                        }
                        .buttonStyle(PressableRowStyle())
                        RowDivider()
                        Button { showIcons = true } label: {
                            HStack(spacing: 12) {
                                Image(AppIcons.current.preview).resizable().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L.s("App icon")).font(.rounded(16, .semibold))
                                    Text(AppIcons.current.title).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary)
                            }
                            .padding(14).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableRowStyle())
                    }

                    GroupLabel(text: L.s("Watching"))
                    GroupCard {
                        toggleRow("eye.slash.fill", DS.lilac, L.s("Hide All Scores"), L.s("Scores stay hidden until you tap them"), $store.prefs.spoilerAll)
                        RowDivider()
                        toggleRow("iphone.radiowaves.left.and.right", Theme.brand, L.s("Goal Haptics"), L.s("A firm tap when someone scores"), $store.prefs.goalHaptics)

                    }

                    if !store.prefs.followedTeams.isEmpty || !store.prefs.followedLeagues.isEmpty {
                        GroupLabel(text: L.s("Lock Screen scores"))
                        GroupCard {
                            ForEach(Array(store.prefs.followedTeams.enumerated()), id: \.element.id) { i, t in
                                if i > 0 { RowDivider() }
                                logoToggle(t.logoURL, TeamNames.display(t.name), Binding(
                                    get: { store.prefs.liveActivityTeams.contains(t.id) },
                                    set: { on in if on { store.prefs.liveActivityTeams.insert(t.id) } else { store.prefs.liveActivityTeams.remove(t.id) } }))
                            }
                            ForEach(Array(store.prefs.followedLeagues.enumerated()), id: \.element) { i, k in
                                if i > 0 || !store.prefs.followedTeams.isEmpty { RowDivider() }
                                logoToggle(LeagueCatalog.league(k)?.logoURL, LeagueCatalog.league(k)?.name(L.language) ?? k, Binding(
                                    get: { store.prefs.liveActivityLeagues.contains(k) },
                                    set: { on in if on { store.prefs.liveActivityLeagues.insert(k) } else { store.prefs.liveActivityLeagues.remove(k) } }))
                            }
                        }
                        footer(L.s("Pins the score to the Lock Screen automatically for these teams and leagues."))
                    }

                    GroupLabel(text: L.s("About"))
                    GroupCard {
                        navRow("hand.raised.fill", Theme.brand, L.s("Privacy Policy"), nil) { PolicyView(kind: .privacy) }
                        RowDivider()
                        navRow("doc.text.fill", DS.sky, L.s("Terms of Use"), nil) { PolicyView(kind: .terms) }
                        RowDivider()
                        navRow("camera.fill", Theme.gold, L.s("Photo credits"), nil) { CreditsView() }
                    }
                    if PerfGate.enabled {
                        GroupCard {
                            Button {
                                guard !perfSending else { return }
                                Haptics.select(); perfSending = true
                                Task {
                                    let ok = await PerfRecorder.shared.sendNow()
                                    perfSending = false
                                    ToastCenter.shared.show(ok ? L.s("Speed report sent") : L.s("Couldn't send, will retry"),
                                                            symbol: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                }
                            } label: {
                                row("speedometer", DS.sky, L.s("Send speed report"), perfSending ? L.s("Sending…") : nil)
                            }
                            .buttonStyle(PressableRowStyle())
                        }
                    }
                    VStack(spacing: 4) {
                        Image("BrandMark").resizable().frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        Text("i20 Sport \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                            .font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    }
                    .padding(.top, 14)
                }
                .padding(.horizontal, 14).padding(.bottom, 40)
            }
            .background(MainAwareBase())
            .safeAreaInset(edge: .top, spacing: 0) {
                if isMain {
                    MainTitle(title: L.s("Settings"), glyph: "settings", tint: DS.mist).padding(.horizontal, 16)
                } else {
                    HStack(spacing: 14) {
                        CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }
                            .accessibilityLabel(L.s("Back"))
                        Text(L.s("Settings")).font(.system(size: 30, weight: .bold)).foregroundStyle(DS.pearl)
                        Spacer()
                    }
                    .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
                    .background(Theme.base)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $pushNotifications) { NotificationsView().detailScreen() }
            .navigationDestination(isPresented: $pushPolicy) { PolicyView(kind: .privacy).detailScreen() }
            // Build 10: language and app icon open as inline bottom drawers (no sheets).
            .onChange(of: showLanguage) { _, on in if on { showLanguage = false; DrawerCenter.shared.present(height: 0.45) { LanguageSheet() } } }
            .onChange(of: showIcons) { _, on in if on { showIcons = false; DrawerCenter.shared.present(height: 0.72) { IconPickerSheet() } } }
            // De-dup (build 10): favourites (leagues, teams, players) are edited in ONE place, Customize.
            .pushOnTrue($showFavourites) { router.go(.customize) }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.brand)
        #if DEBUG
        .task {
            let d = UserDefaults.standard.string(forKey: "push")
            if d == "language" { try? await Task.sleep(for: .seconds(1)); showLanguage = true }
            if d == "icons" { try? await Task.sleep(for: .seconds(1)); showIcons = true }
        }
        #endif
    }

    private var languageName: String {
        switch store.prefs.language { case .system: L.s("System"); case .english: "English"; case .arabic: "العربية" }
    }

    private func row(_ icon: String, _ tint: Color, _ title: String, _ value: String?, chevron: Bool = false) -> some View {
        HStack(spacing: 12) {
            IconChip(symbol: icon, tint: tint)
            Text(title).font(.rounded(16, .semibold))
            Spacer()
            if let value { Text(value).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary) }
            if chevron { I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary) }
        }
        .padding(14).contentShape(Rectangle())
    }

    /// "4 leagues · 2 teams · 1 player"
    private var favouritesSummary: String {
        let p = store.prefs
        if L.isArabic { return L.f("%d leagues · %d teams · %d players", p.followedLeagues.count, p.followedTeams.count, p.followedPlayers.count) }
        func n(_ c: Int, _ one: String, _ many: String) -> String { "\(c) " + (c == 1 ? one : many) }
        return [n(p.followedLeagues.count, "league", "leagues"), n(p.followedTeams.count, "team", "teams"), n(p.followedPlayers.count, "player", "players")].joined(separator: " · ")
    }

    private func navRow<D: View>(_ icon: String, _ tint: Color, _ title: String, _ sub: String?, @ViewBuilder dest: @escaping () -> D) -> some View {
        NavigationLink { dest().toolbar(.hidden, for: .navigationBar).detailScreen() } label: {
            HStack(spacing: 12) {
                IconChip(symbol: icon, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.rounded(16, .semibold))
                    if let sub { Text(sub).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1) }
                }
                Spacer()
                I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary)
            }
            .padding(14).contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }

    private func toggleRow(_ icon: String, _ tint: Color, _ title: String, _ sub: String, _ b: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            IconChip(symbol: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(16, .semibold))
                Text(sub).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: b).labelsHidden()
        }
        .padding(14)
    }

    private func logoToggle(_ url: URL?, _ title: String, _ b: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            TeamLogo(url: url, size: 26).frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
            Text(title).font(.rounded(16, .semibold)).lineLimit(1)
            Spacer()
            Toggle("", isOn: b).labelsHidden()
        }
        .padding(14)
    }

    private func footer(_ t: String) -> some View {
        Text(t).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Language picker sheet: applied instantly in the app (no trip to iOS Settings).
struct LanguageSheet: View {
    @Environment(DataStore.self) private var store
    @Environment(\.i20DrawerClose) private var dismiss
    var body: some View {
        VStack(spacing: 14) {
            DrawerTitle(title: L.s("Language"))
            GroupCard {
                ForEach(Array([AppLanguage.system, .english, .arabic].enumerated()), id: \.offset) { i, lang in
                    if i > 0 { RowDivider() }
                    Button {
                        store.prefs.language = lang
                        Haptics.select()
                        Task { try? await Task.sleep(for: .milliseconds(250)); dismiss() }
                    } label: {
                        HStack(spacing: 12) {
                            Text(flag(lang)).font(.system(size: 24)).frame(width: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(name(lang)).font(.rounded(17, .bold))
                                if lang == .system { Text(L.s("Follows your phone")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary) }
                            }
                            Spacer()
                            if store.prefs.language == lang {
                                I20Icon("checkmark.circle.fill", size: 20, weight: .bold).foregroundStyle(Theme.brand)
                            }
                        }
                        .padding(14).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableRowStyle())
                }
            }
            .padding(.horizontal, 14)
            Spacer(minLength: 0)
        }
        .preferredColorScheme(.dark)
    }
    private func name(_ l: AppLanguage) -> String { switch l { case .system: L.s("System"); case .english: "English"; case .arabic: "العربية" } }
    private func flag(_ l: AppLanguage) -> String { switch l { case .system: "📱"; case .english: "🇬🇧"; case .arabic: "🇮🇶" } }
}

/// Alternate app icons (our own colourways of the i20 icon).
enum AppIcons {
    struct Option: Identifiable, Hashable { let id: String?; let title: String; var preview: String }
    static var all: [Option] {
        [Option(id: nil, title: L.s("Halo (default)"), preview: "IconPreview-Default")] +
        [("Blue", L.s("Ocean")), ("Purple", L.s("Royal")), ("Gold", L.s("Gold")), ("Sunset", L.s("Sunset")),
         ("Cyan", L.s("Ice")), ("Pink", L.s("Rose")), ("Mono", L.s("Mono"))]
            .map { Option(id: "AppIcon-" + $0.0, title: $0.1, preview: "IconPreview-" + $0.0) }
    }
    @MainActor static var current: Option {
        let name = UIApplication.shared.alternateIconName
        return all.first { $0.id == name } ?? all[0]
    }
}

struct IconPickerSheet: View {
    @Environment(\.i20DrawerClose) private var dismiss
    @State private var current: String? = UIApplication.shared.alternateIconName
    var body: some View {
        VStack(spacing: 14) {
            Text(L.s("App icon")).font(.rounded(20, .heavy)).padding(.top, 20)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 18) {
                ForEach(AppIcons.all) { o in
                    Button {
                        guard UIApplication.shared.supportsAlternateIcons else { return }
                        UIApplication.shared.setAlternateIconName(o.id) { err in
                            if err == nil { Task { @MainActor in current = o.id; Haptics.select() } }
                        }
                    } label: {
                        VStack(spacing: 6) {
                            Image(o.preview).resizable().frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(current == o.id ? Theme.brand : Color.white.opacity(0.1), lineWidth: current == o.id ? 3 : 1))
                            Text(o.title).font(.rounded(12, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            Spacer(minLength: 0)
        }
        .preferredColorScheme(.dark)
    }
}

/// Privacy summary shown in the app (no web page, no links).
struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    private let points: [(String, String)] = [
        ("person.crop.circle.badge.xmark", "No account. i20 Sport never asks who you are."),
        ("hand.raised.fill", "No tracking and no ads. Nothing is shared with advertisers."),
        ("iphone", "Your teams, leagues and settings stay on this phone."),
        ("antenna.radiowaves.left.and.right", "Scores are fetched from public sports feeds. Requests carry no personal data."),
        ("bell.badge.fill", "If you turn on alerts or pin a score to the Lock Screen, an anonymous device token is used only to deliver them."),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(points, id: \.1) { p in
                    HStack(alignment: .top, spacing: 14) {
                        I20Icon(p.0, size: 17, weight: .bold).foregroundStyle(Theme.brand).frame(width: 28)
                        Text(L.s(p.1)).font(.rounded(16, .medium)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .card(padding: 16)
                }
            }
            .padding(16)
        }
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: L.s("Privacy"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }))
                .background(Theme.base)
        }
    }
}
