import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("i20.wys.on") private var wysOn = false
    @State private var wysTime = Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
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
                    Toggle(L.s("Show Betting Odds"), isOn: $store.prefs.showOdds)
                    Picker(L.s("Odds Type"), selection: $store.prefs.oddsFormat) {
                        Text(L.s("American")).tag(OddsFormat.american)
                        Text(L.s("Decimal")).tag(OddsFormat.decimal)
                        Text(L.s("Fractional")).tag(OddsFormat.fractional)
                    }
                    .disabled(!store.prefs.showOdds)
                }

                Section {
                    Link(L.s("Support"), destination: URL(string: "https://i20i.com")!)
                    Link(L.s("Privacy Policy"), destination: URL(string: "https://i20i.com/privacy")!)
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
        }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
    }
}
