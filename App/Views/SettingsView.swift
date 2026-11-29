import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("i20.wys.on") private var wysOn = false
    @State private var pushNotifications: Bool = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "push") == "notifications"
        #else
        return false
        #endif
    }()
    @State private var wysTime = Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    MatchAlertsMasterCard(title: L.s("Match alerts for my teams"), subtitle: L.s("Arrives even when the app is closed"))
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    NavigationLink { NotificationsView() } label: {
                        Label(L.s("Notifications"), systemImage: "bell.badge.fill").font(.rounded(17, .semibold))
                    }
                } footer: { Text(L.s("Each alert has its own short i20 sound, so you know what happened before you look.")) }

                Section(L.s("Language")) {
                    Picker(L.s("Language"), selection: $store.prefs.language) {
                        Text(L.s("System")).tag(AppLanguage.system)
                        Text("English").tag(AppLanguage.english)
                        Text("العربية").tag(AppLanguage.arabic)
                    }
                }

                Section {
                    Toggle(L.s("Hide All Scores"), isOn: $store.prefs.spoilerAll)
                } header: { Text(L.s("Spoiler Mode")) } footer: {
                    Text(L.s("Scores stay hidden until you tap them. Widgets and Live Activities show “–”."))
                }

                if FeatureFlags.whileYouSlept { Section {
                    Toggle(L.s("While You Slept"), isOn: Binding(get: { wysOn }, set: { on in
                        wysOn = on
                        Task {
                            if on, await GoalAlerts.requestPermission() {
                                let c = Calendar.current.dateComponents([.hour, .minute], from: wysTime)
                                WhileYouSlept.schedule(hour: c.hour ?? 7, minute: c.minute ?? 30, body: WhileYouSlept.summary(store))
                            } else { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["i20.wys"]) }
                        }
                    }))
                    if wysOn { DatePicker(L.s("Wake-up time"), selection: $wysTime, displayedComponents: .hourAndMinute) }
                } }
                Section {
                    Toggle(L.s("Goal Haptics"), isOn: $store.prefs.goalHaptics)
                } footer: { Text(L.s("A firm tap when someone scores in the game you are watching.")) }

                Section {
                    ForEach(store.prefs.followedTeams) { t in
                        Toggle(isOn: Binding(
                            get: { store.prefs.liveActivityTeams.contains(t.id) },
                            set: { on in if on { store.prefs.liveActivityTeams.insert(t.id) } else { store.prefs.liveActivityTeams.remove(t.id) } })) {
                            HStack(spacing: 12) { TeamLogo(url: t.logoURL, size: 28); Text(t.name).font(.rounded(17, .semibold)) }
                        }
                    }
                    ForEach(store.prefs.followedLeagues, id: \.self) { k in
                        Toggle(isOn: Binding(
                            get: { store.prefs.liveActivityLeagues.contains(k) },
                            set: { on in if on { store.prefs.liveActivityLeagues.insert(k) } else { store.prefs.liveActivityLeagues.remove(k) } })) {
                            HStack(spacing: 12) { TeamLogo(url: LeagueCatalog.league(k)?.logoURL, size: 28); Text(LeagueCatalog.league(k)?.name(L.language) ?? k).font(.rounded(17, .semibold)) }
                        }
                    }
                } header: { Text(L.s("Live Activities")) } footer: { Text(L.s("Start automatically for these teams and leagues.")) }

                Section {
                    Toggle(L.s("Show Odds"), isOn: $store.prefs.showOdds)
                    Picker(L.s("Odds Type"), selection: $store.prefs.oddsFormat) {
                        Text(L.s("American")).tag(OddsFormat.american)
                        Text(L.s("Decimal")).tag(OddsFormat.decimal)
                        Text(L.s("Fractional")).tag(OddsFormat.fractional)
                    }
                    .disabled(!store.prefs.showOdds)
                }

                Section {
                    NavigationLink(L.s("Privacy")) { PrivacyView() }
                    NavigationLink(L.s("Credits & Licenses")) { CreditsView() }
                } footer: {
                    Text("\(L.s("Version")) \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                }
            }
            .scrollContentBackground(.hidden)
            .listSectionSpacing(22)
            .tint(Theme.brand)
            .background(Theme.base)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: L.s("Settings"),
                            leading: AnyView(CircleIconButton(systemImage: "xmark", size: 44) { dismiss() }))
                    .background(Theme.base)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $pushNotifications) { NotificationsView() }
        }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }
}

/// Privacy summary shown in the app (no web page, no links).
struct PrivacyView: View {
    @Environment(\.dismiss) private var dismiss
    private let points: [(String, String)] = [
        ("person.crop.circle.badge.xmark", "No account. i20 Sport never asks who you are."),
        ("hand.raised.fill", "No tracking and no ads. Nothing is shared with advertisers."),
        ("iphone", "Your teams, leagues and settings stay on this iPhone."),
        ("antenna.radiowaves.left.and.right", "Scores are fetched from public sports feeds. Requests carry no personal data."),
        ("bell.badge.fill", "If you turn on alerts or Live Activities, an anonymous device token is used only to deliver them."),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(points, id: \.1) { p in
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: p.0).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.brand).frame(width: 28)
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
        .fontDesign(.rounded)
    }
}
