import SwiftUI
import UserNotifications

// Settings → Notifications: master switch, general, followed teams, sports (each with its events + sound).

struct IconChip: View {
    let symbol: String
    let tint: Color
    var text: String? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.06))
            .frame(width: 36, height: 36)
            .overlay {
                if let text { Text(text).font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(tint).minimumScaleFactor(0.6).padding(3) }
                else { I20Icon(symbol, size: 15, weight: .bold).foregroundStyle(tint) }
            }
    }
}

struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(DS.s1))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.cardStroke))
    }
}

struct GroupLabel: View {
    let text: String
    var body: some View {
        Text(text).overlineStyle()
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 12)
    }
}

struct RowDivider: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 62) }
}

/// Master switch card shared by Settings and Notifications.
struct MatchAlertsMasterCard: View {
    @Environment(DataStore.self) private var store
    var title: String = L.s("Allow i20 notifications")
    var subtitle: String = L.s("Master switch for every sport")
    @State private var denied = false
    var body: some View {
        @Bindable var store = store
        HStack(spacing: 12) {
            Image("BrandMark").resizable().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(17, .bold))
                Text(denied ? L.s("Notifications are off for i20 Sport in the phone's Settings.") : subtitle)
                    .font(.rounded(13, .medium)).foregroundStyle(denied ? Theme.live : Theme.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { store.prefs.matchAlerts }, set: { on in
                if on {
                    Task {
                        let ok = await MatchAlerts.enable()
                        denied = !ok
                        store.prefs.matchAlerts = ok
                        MatchAlerts.scheduleSync()
                    }
                } else {
                    store.prefs.matchAlerts = false
                    MatchAlerts.scheduleSync()
                }
            }))
            .labelsHidden()
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(LinearGradient(colors: [Theme.brand.opacity(0.22), DS.s1], startPoint: .leading, endPoint: .trailing)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.brand.opacity(0.35)))
    }
}

struct NotificationsView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showQuiet = false
    @State private var showCustomize = false
    @State private var debugSport: NotifSport? = {
        #if DEBUG
        if let id = UserDefaults.standard.string(forKey: "push2") { return NotifCatalog.sports.first { $0.id == id } }
        #endif
        return nil
    }()

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(spacing: 12) {
                MatchAlertsMasterCard()
                TestPushRow()
                GroupLabel(text: L.s("General"))
                GroupCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            IconChip(symbol: "speaker.wave.2.fill", tint: Theme.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.s("Sounds")).font(.rounded(16, .semibold))
                                Text(soundModeNote).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Segmented(items: SoundMode.allCases, selection: $store.prefs.soundMode) { Self.soundModeTitle($0) }
                    }
                    .padding(14)
                    RowDivider()
                    HStack(spacing: 12) {
                        IconChip(symbol: "speaker.wave.2.fill", tint: Color(red: 0.3, green: 0.55, blue: 1.0))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.s("In-app sounds")).font(.rounded(16, .semibold))
                            Text(L.s("Quiet event sounds while a game is open (follows the silent switch)")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $store.prefs.inAppSounds).labelsHidden()
                    }
                    .padding(14)
                    RowDivider()
                    Button { showQuiet = true } label: {
                        HStack(spacing: 12) {
                            IconChip(symbol: "moon.fill", tint: Color(red: 0.55, green: 0.45, blue: 1.0))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.s("Quiet hours")).font(.rounded(16, .semibold))
                                Text("\(Self.clock(store.prefs.quietStart)) – \(Self.clock(store.prefs.quietEnd))")
                                    .font(.num(13, .medium)).foregroundStyle(Theme.secondary).monospacedDigit()
                            }
                            Spacer()
                            Text(store.prefs.quietHours ? L.s("On") : L.s("Off")).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                            I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary)
                        }
                        .padding(14).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    RowDivider()
                    HStack(spacing: 12) {
                        IconChip(symbol: "star.fill", tint: Color(red: 1.0, green: 0.62, blue: 0.2))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.s("Only teams I follow")).font(.rounded(16, .semibold))
                            Text(L.s("Off = every game in followed leagues")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $store.prefs.onlyTeams).labelsHidden()
                    }
                    .padding(14)
                }

                MatchDayPlayersGroup()

                SubscriptionsSection()

                GroupLabel(text: L.s("Teams you follow"))
                GroupCard {
                    FlowChips(teams: store.prefs.followedTeams) { showCustomize = true }
                        .padding(14)
                }

                GroupLabel(text: L.s("Sports"))
                GroupCard {
                    let sports = NotifCatalog.sports
                    ForEach(Array(sports.enumerated()), id: \.element.id) { i, sp in
                        if i > 0 { RowDivider() }
                        NavigationLink { SportNotifView(sport: sp) } label: {
                            HStack(spacing: 12) {
                                IconChip(symbol: sp.symbol ?? "", tint: sp.tint, text: sp.symbol == nil ? sp.badge : nil)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sp.title).font(.rounded(16, .semibold))
                                    Text(sp.events.filter { store.prefs.alertKinds.contains($0.key) }.map(\.title).prefix(3).joined(separator: " · "))
                                        .font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Text(L.f("%d of %d on", sp.events.filter { store.prefs.alertKinds.contains($0.key) }.count, sp.events.count))
                                    .font(.num(14, .medium)).foregroundStyle(Theme.secondary).monospacedDigit()
                                I20Icon("chevron.forward", size: 13, weight: .bold).foregroundStyle(Theme.tertiary)
                            }
                            .padding(14).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(L.s("Alerts come from i20's own server and arrive even when the app is closed. Turned-off events never alert."))
                    .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14).padding(.bottom, 40)
        }
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: L.s("Notifications"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }))
                .background(Theme.base)
        }
        .sheet(isPresented: $showQuiet) { Group { QuietHoursSheet().presentationDetents([.medium]) }.appDirection() }
        .sheet(isPresented: $showCustomize) { Group { CustomizeView() }.appDirection() }
        .navigationDestination(item: $debugSport) { SportNotifView(sport: $0) }
        .onChange(of: store.prefs) { o, n in
            if o.alertKinds != n.alertKinds || o.soundMode != n.soundMode || o.onlyTeams != n.onlyTeams || o.quietHours != n.quietHours
                || o.quietStart != n.quietStart || o.quietEnd != n.quietEnd || o.followedTeams != n.followedTeams { MatchAlerts.scheduleSync() }
        }
        .tint(Theme.brand)
    }

    static func soundModeTitle(_ m: SoundMode) -> String {
        switch m {
        case .on: return L.s("On")
        case .systemDefault: return L.s("System default")
        case .off: return L.s("Off")
        }
    }

    private var soundModeNote: String {
        switch store.prefs.soundMode {
        case .on: return L.s("Every event has its own quiet sport sound. Tap ▶︎ next to an event to hear it.")
        case .systemDefault: return L.s("Alerts use the standard iPhone sound.")
        case .off: return L.s("Banners only, no sound.")
        }
    }

    static func clock(_ minutes: Int) -> String {
        let d = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }
}

private struct FlowChips: View {
    let teams: [FollowedTeam]
    let add: () -> Void
    var body: some View {
        let cols = [GridItem(.adaptive(minimum: 130), spacing: 8, alignment: .leading)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            ForEach(teams) { t in
                HStack(spacing: 6) {
                    TeamLogo(url: t.logoURL, size: 20, fallbackText: t.abbreviation)
                    Text(t.name).font(.rounded(14, .semibold)).lineLimit(1)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            Button(action: add) {
                Label(L.s("Add team"), systemImage: "plus").font(.rounded(14, .bold)).foregroundStyle(Theme.brand)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .overlay(Capsule().strokeBorder(Theme.brand.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            .buttonStyle(.plain)
        }
    }
}

struct SportNotifView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let sport: NotifSport

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(spacing: 12) {
                if !sport.isIndividual {
                    Segmented(items: [true, false], selection: $store.prefs.onlyTeams) { $0 ? L.s("My teams") : L.s("All") }
                }
                GroupLabel(text: L.s("Events"))
                GroupCard {
                    ForEach(Array(sport.events.enumerated()), id: \.element.id) { i, ev in
                        if i > 0 { RowDivider() }
                        let on = store.prefs.alertKinds.contains(ev.key)
                        HStack(alignment: .center, spacing: 12) {
                            IconChip(symbol: ev.symbol, tint: ev.tint)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ev.title).font(.rounded(16, .semibold))
                                Text(ev.subtitle).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)

                            }
                            Spacer(minLength: 6)
                            let file = NotifCatalog.soundFile(ev.key)
                            let playingNow = SoundPreview.shared.playing == (file.hasSuffix(".caf") ? String(file.dropLast(4)) : file)
                            Button { Haptics.select(); SoundPreview.shared.toggle(file) } label: {
                                I20Icon(playingNow ? "stop.fill" : "play.fill", size: 13, weight: .bold)
                                    .foregroundStyle(playingNow ? Color.black : Theme.brand)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(playingNow ? Theme.brand : Theme.brand.opacity(0.15)))
                                    .animation(DS.Motion.move, value: playingNow)
                                    .frame(width: 44, height: 44).contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L.f("Play the %@ sound", ev.title))
                            Toggle("", isOn: Binding(get: { on }, set: { v in
                                if v { store.prefs.alertKinds.insert(ev.key) } else { store.prefs.alertKinds.remove(ev.key) }
                            }))
                            .labelsHidden()
                        }
                        .padding(14)
                    }
                }
                Text(L.s("Each event has its own sound. Turned-off events never alert."))
                    .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14).padding(.bottom, 40)
        }
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: sport.title, leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }))
                .background(Theme.base)
        }
        .onChange(of: store.prefs.alertKinds) { _, _ in MatchAlerts.scheduleSync() }
        .onChange(of: store.prefs.onlyTeams) { _, _ in MatchAlerts.scheduleSync() }
        .tint(Theme.brand)
    }
}

struct QuietHoursSheet: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Toggle(L.s("Quiet hours"), isOn: $store.prefs.quietHours)
                DatePicker(L.s("From"), selection: binding(\.quietStart), displayedComponents: .hourAndMinute)
                DatePicker(L.s("To"), selection: binding(\.quietEnd), displayedComponents: .hourAndMinute)
                Text(L.s("No alerts in these hours. Pinned scores keep updating silently.")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.base)
            .navigationTitle(L.s("Quiet hours"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L.s("Done")) { MatchAlerts.scheduleSync(); dismiss() } } }
        }
        .tint(Theme.brand)
        .preferredColorScheme(.dark)
    }

    private func binding(_ kp: WritableKeyPath<UserPrefs, Int>) -> Binding<Date> {
        Binding(get: {
            let m = store.prefs[keyPath: kp]
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            store.prefs[keyPath: kp] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        })
    }
}


/// Asks the relay to push one alert to this phone right now, with the goal sound (or the user's Sounds choice).
struct TestPushRow: View {
    @Environment(DataStore.self) private var store
    @State private var sending = false
    var body: some View {
        Button {
            guard !sending else { return }
            sending = true
            Haptics.select()
            Task {
                let sound: String
                switch store.prefs.soundMode {
                case .on: sound = "i20_goal.caf"
                case .systemDefault: sound = "default"
                case .off: sound = "none"
                }
                let msg = await Self.send(sound: sound)
                sending = false
                ToastCenter.shared.show(msg.0, symbol: msg.1, anchor: .center)
            }
        } label: {
            HStack(spacing: 8) {
                if sending { ProgressView().controlSize(.small).tint(.white) } else { I20Icon("paperplane.fill", size: 13, weight: .bold) }
                Text(L.s("Send test notification")).font(.rounded(14, .bold))
            }
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 14).frame(height: 36)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @MainActor static func send(sound: String) async -> (String, String) {
        let ns = await UNUserNotificationCenter.current().notificationSettings()
        if ns.authorizationStatus == .denied { return (L.s("Notifications are off for i20 Sport in the phone's Settings."), "bell.slash.fill") }
        if ns.authorizationStatus == .notDetermined {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
        UIApplication.shared.registerForRemoteNotifications()
        guard let token = AppGroup.defaults.string(forKey: "i20.apnsToken") else { return (L.s("This phone isn't registered for alerts yet. Try again in a moment."), "exclamationmark.triangle.fill") }
        let j = await RelayClient.shared.post("test/push", ["token": token, "sound": sound, "lang": L.isArabic ? "ar" : "en"])
        if j?["ok"].bool == true { return (L.s("Test sent. It should arrive in a few seconds."), "checkmark.circle.fill") }
        return (L.s("The test couldn't be sent. Try again later."), "exclamationmark.triangle.fill")
    }
}
