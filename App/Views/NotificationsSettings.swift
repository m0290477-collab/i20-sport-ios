import SwiftUI
import UserNotifications

// Settings → Notifications: master switch, general, followed teams, sports (each with its events + sound).

struct IconChip: View {
    let symbol: String
    let tint: Color
    var text: String? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06))
            .frame(width: 32.5, height: 32.5)
            .overlay {
                if let text { Text(text).font(.system(size: TypeScale.snap(12), weight: .black, design: .rounded)).foregroundStyle(tint).minimumScaleFactor(0.6).padding(3.0) }
                else { I20Icon(symbol, size: 13.5, weight: .bold).foregroundStyle(tint) }
            }
    }
}

struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 19.5, style: .continuous).fill(DS.s1))
            .overlay(RoundedRectangle(cornerRadius: 19.5, style: .continuous).strokeBorder(Theme.cardStroke))
    }
}

struct GroupLabel: View {
    let text: String
    var body: some View {
        Text(text).overlineStyle()
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14.5).padding(.top, 10.5)
    }
}

struct RowDivider: View {
    var body: some View { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 55.5) }
}

/// Master switch card shared by Settings and Notifications.
struct MatchAlertsMasterCard: View {
    @Environment(DataStore.self) private var store
    var title: String = L.s("Allow i24 notifications")
    var subtitle: String = L.s("Master switch for every sport")
    @State private var denied = false
    var body: some View {
        @Bindable var store = store
        HStack(spacing: 10.5) {
            Image("BrandMark").resizable().frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(17, .bold))
                Text(denied ? L.s("Notifications are off for i24 Sports in the phone's Settings.") : subtitle)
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
        .padding(12.5)
        .background(RoundedRectangle(cornerRadius: 19.5, style: .continuous).fill(LinearGradient(colors: [Theme.brand.opacity(0.22), DS.s1], startPoint: .leading, endPoint: .trailing)))
        .overlay(RoundedRectangle(cornerRadius: 19.5, style: .continuous).strokeBorder(Theme.brand.opacity(0.35)))
    }
}

struct NotificationsView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.i20Main) private var isMain
    @State private var showQuiet = false
    @State private var showCustomize = false
    /// Build 22: the per team / league / player screen (`-mediatargets YES` opens it for a QA shot).
    @State private var showMediaTargets: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "mediatargets")
        #else
        return false
        #endif
    }()
    @State private var debugSport: NotifSport? = {
        #if DEBUG
        if let id = UserDefaults.standard.string(forKey: "push2") { return NotifCatalog.sports.first { $0.id == id } }
        #endif
        return nil
    }()

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(spacing: 10.5) {
                // Build 19: as a main screen the big title scrolls with the content (no clear overlay on rows).
                if isMain {
                    SheetHeader(title: L.s("Alerts")).padding(.horizontal, -2)
                }
                ProAlertsBanner()   // build 44: what free alerts include, and what Pro adds
                MatchAlertsMasterCard()
                TestPushRow()
                GroupLabel(text: L.s("General"))
                GroupCard {
                    // Build 10: no custom sounds and no sound settings; alerts use the phone's default sound.
                    Button { showQuiet = true } label: {
                        HStack(spacing: 10.5) {
                            IconChip(symbol: "moon.fill", tint: Color(red: 0.55, green: 0.45, blue: 1.0))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.s("Quiet hours")).font(.rounded(16, .semibold))
                                Text("\(Self.clock(store.prefs.quietStart)) – \(Self.clock(store.prefs.quietEnd))")
                                    .font(.num(13, .medium)).foregroundStyle(Theme.secondary).monospacedDigit()
                            }
                            Spacer()
                            Text(store.prefs.quietHours ? L.s("On") : L.s("Off")).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                            I20Icon("chevron.forward", size: 12.0, weight: .bold).foregroundStyle(Theme.tertiary)
                        }
                        .padding(12.5).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    RowDivider()
                    HStack(spacing: 10.5) {
                        IconChip(symbol: "star.fill", tint: Color(red: 1.0, green: 0.62, blue: 0.2))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.s("Only teams I follow")).font(.rounded(16, .semibold))
                            Text(L.s("Off = every game in followed leagues")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $store.prefs.onlyTeams).labelsHidden()
                    }
                    .padding(12.5)
                }

                MediaAlertsGroup(showTargets: $showMediaTargets)

                SmartAlertsGroup()

                MatchDayPlayersGroup()

                SubscriptionsSection()

                GroupLabel(text: L.s("Teams you follow"))
                GroupCard {
                    FlowChips(teams: store.prefs.followedTeams) { router.go(.customize) }
                        .padding(12.5)
                }

                GroupLabel(text: L.s("Sports"))
                GroupCard {
                    let sports = NotifCatalog.sports
                    ForEach(Array(sports.enumerated()), id: \.element.id) { i, sp in
                        if i > 0 { RowDivider() }
                        NavigationLink { SportNotifView(sport: sp).detailScreen() } label: {
                            // Build 46: only alerts the data can send count; a sport with none says so.
                            let usable = sp.events.filter { LegalData.alertAvailable($0.key) }
                            HStack(spacing: 10.5) {
                                IconChip(symbol: sp.symbol ?? "", tint: sp.tint, text: sp.symbol == nil ? sp.badge : nil)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sp.title).font(.rounded(16, .semibold))
                                    Text(usable.isEmpty ? L.legal("Not available yet") : usable.filter { store.prefs.alertKinds.contains($0.key) }.map(\.title).prefix(3).joined(separator: " · "))
                                        .font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Text(L.f("%d of %d on", usable.filter { store.prefs.alertKinds.contains($0.key) }.count, usable.count))
                                    .font(.num(14, .medium)).foregroundStyle(Theme.secondary).monospacedDigit()
                                I20Icon("chevron.forward", size: 12.0, weight: .bold).foregroundStyle(Theme.tertiary)
                            }
                            .padding(12.5).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text(L.s("Alerts come from i24's own server and arrive even when the app is closed. Turned-off events never alert."))
                    .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 14.5).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12.5).padding(.bottom, 36)
        }
        .background(MainAwareBase())
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isMain {
                SheetHeader(title: L.s("Alerts"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }))
                    .padding(.horizontal, 10.5)
                    .background(Theme.base.ignoresSafeArea(edges: .top))
            }
        }
        // Quiet hours: a small bottom drawer (pull down to close).
        .onChange(of: showQuiet) { _, on in if on { showQuiet = false; DrawerCenter.shared.present(height: 0.5, onClose: { MatchAlerts.scheduleSync() }) { QuietHoursSheet() } } }
        .navigationDestination(item: $debugSport) { SportNotifView(sport: $0) }
        .navigationDestination(isPresented: $showMediaTargets) { MediaTargetsView().detailScreen() }
        .onChange(of: store.prefs) { o, n in
            if o.alertKinds != n.alertKinds || o.onlyTeams != n.onlyTeams || o.quietHours != n.quietHours
                || o.quietStart != n.quietStart || o.quietEnd != n.quietEnd || o.followedTeams != n.followedTeams
                || o.newsAlerts != n.newsAlerts || o.videoAlerts != n.videoAlerts || o.mediaAlerts != n.mediaAlerts || o.mutedTeams != n.mutedTeams
                || o.mutedLeagues != n.mutedLeagues || o.mutedPlayers != n.mutedPlayers || o.followedLeagues != n.followedLeagues
                || o.followedPlayers != n.followedPlayers { MatchAlerts.scheduleSync() }
        }
        .tint(Theme.brand)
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
        let cols = [GridItem(.adaptive(minimum: 130), spacing: 7.5, alignment: .leading)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 7.5) {
            ForEach(teams) { t in
                HStack(spacing: 5.5) {
                    TeamLogo(url: t.logoURL, size: 18, fallbackText: t.abbreviation)
                    Text(t.name).font(.rounded(14, .semibold)).lineLimit(1)
                }
                .padding(.horizontal, 9).padding(.vertical, 7.5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            Button(action: add) {
                Label(L.s("Add team"), systemImage: "plus").font(.rounded(14, .bold)).foregroundStyle(Theme.brand)
                    .padding(.horizontal, 10.5).padding(.vertical, 7.5)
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
            VStack(spacing: 10.5) {
                if !sport.isIndividual {
                    Segmented(items: [true, false], selection: $store.prefs.onlyTeams) { $0 ? L.s("My teams") : L.s("All") }
                }
                GroupLabel(text: L.s("Events"))
                GroupCard {
                    ForEach(Array(sport.events.enumerated()), id: \.element.id) { i, ev in
                        if i > 0 { RowDivider() }
                        let usable = LegalData.alertAvailable(ev.key)   // build 46
                        let on = usable && store.prefs.alertKinds.contains(ev.key)
                        HStack(alignment: .center, spacing: 10.5) {
                            IconChip(symbol: ev.symbol, tint: ev.tint)
                            VStack(alignment: .leading, spacing: 3.5) {
                                Text(ev.title).font(.rounded(16, .semibold))
                                Text(usable ? ev.subtitle : L.legal("Not available yet")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)

                            }
                            Spacer(minLength: 6)
                            Toggle("", isOn: Binding(get: { on }, set: { v in
                                if v { store.prefs.alertKinds.insert(ev.key) } else { store.prefs.alertKinds.remove(ev.key) }
                            }))
                            .labelsHidden()
                            .disabled(!usable)
                        }
                        .opacity(usable ? 1 : 0.55)
                        .padding(12.5)
                    }
                }
                Text(L.s("Each event has its own sound. Turned-off events never alert."))
                    .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 14.5).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12.5).padding(.bottom, 36)
        }
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: sport.title, leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }))
                .background(Theme.base)
        }
        .onChange(of: store.prefs.alertKinds) { _, _ in MatchAlerts.scheduleSync() }
        .onChange(of: store.prefs.onlyTeams) { _, _ in MatchAlerts.scheduleSync() }
        .tint(Theme.brand)
    }
}

struct QuietHoursSheet: View {
    @Environment(DataStore.self) private var store
    @Environment(\.i20DrawerClose) private var dismiss
    var body: some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10.5) {
            DrawerTitle(title: L.s("Quiet hours"), trailing: AnyView(Button(L.s("Done")) { dismiss() }.font(.rounded(17, .heavy)).foregroundStyle(DS.mint)))
            VStack(spacing: 0) {
                Toggle(L.s("Quiet hours"), isOn: $store.prefs.quietHours).font(.rounded(17, .semibold)).padding(12.5)
                RowDivider()
                DatePicker(L.s("From"), selection: binding(\.quietStart), displayedComponents: .hourAndMinute).font(.rounded(17, .semibold)).padding(12.5)
                RowDivider()
                DatePicker(L.s("To"), selection: binding(\.quietEnd), displayedComponents: .hourAndMinute).font(.rounded(17, .semibold)).padding(12.5)
            }
            .glassCard(radius: 19.5)
            .padding(.horizontal, 12.5)
            Text(L.s("No alerts in these hours. Pinned scores keep updating silently.")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                .padding(.horizontal, 18)
            Spacer(minLength: 0)
        }
        .tint(Theme.brand)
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
                let msg = await Self.send(sound: "default")
                sending = false
                ToastCenter.shared.show(msg.0, symbol: msg.1, anchor: .center)
            }
        } label: {
            HStack(spacing: 7.5) {
                if sending { ProgressView().controlSize(.small).tint(.white) } else { I20Icon("paperplane.fill", size: 12.0, weight: .bold) }
                Text(L.s("Send test notification")).font(.rounded(14, .bold))
            }
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 12.5).frame(height: 32.5)
            .background(Capsule().fill(Color.white.opacity(0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @MainActor static func send(sound: String) async -> (String, String) {
        let ns = await UNUserNotificationCenter.current().notificationSettings()
        if ns.authorizationStatus == .denied { return (L.s("Notifications are off for i24 Sports in the phone's Settings."), "bell.slash.fill") }
        if ns.authorizationStatus == .notDetermined {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
        UIApplication.shared.registerForRemoteNotifications()
        guard let token = AppGroup.defaults.string(forKey: "i20.apnsToken") else { return (L.s("This phone isn't registered for alerts yet. Try again in a moment."), "exclamationmark.triangle.fill") }
        let j = await RelayClient.shared.post("test/push", ["token": token, "sound": sound, "lang": L.code])
        if j?["ok"].bool == true { return (L.s("Test sent. It should arrive in a few seconds."), "checkmark.circle.fill") }
        return (L.s("The test couldn't be sent. Try again later."), "exclamationmark.triangle.fill")
    }
}
