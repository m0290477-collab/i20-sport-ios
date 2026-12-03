import SwiftUI

/// Round glass bell used in the game, league and team headers. Filled when subscribed.
struct NotifyBellButton: View {
    @Environment(DataStore.self) private var store
    let target: NotifyTarget
    var size: CGFloat = 39.5
    var disabled: Bool = false
    @State private var showSheet = false
    static var debugShown = false
    private var tipText: String {
        switch target { case .game: L.s("Get alerts for this game"); case .league: L.s("Get alerts for this league"); case .team: L.s("Get alerts for this team") }
    }

    var body: some View {
        let on = AlertSubs.isOn(target, prefs: store.prefs)
        Button {
            Haptics.select()
            showSheet = true
        } label: {
            Glyph(name: on ? "bell_on" : "bell", size: size * 0.5)
                .foregroundStyle(on ? DS.mint : DS.pearl)
                .frame(width: size, height: size)
                .background(Circle().fill(on ? DS.emerald.opacity(0.16) : Color.white.opacity(0.07)))
                .overlay(Circle().strokeBorder(on ? DS.mint.opacity(0.25) : DS.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(on ? L.s("Alerts on for this game") : L.s("Get alerts for this game"))
        .onChange(of: on) { old, new in
            guard new, !old else { return }
            ToastCenter.shared.show(L.s("Alerts on"), symbol: "bell.fill")
        }
        .firstTimeTip(key: "tip.bell", text: tipText, symbol: "bell.fill", enabled: !disabled)
        // Build 10: an inline bottom drawer over the current screen (no sheet).
        .onChange(of: showSheet) { _, on in
            guard on else { return }
            showSheet = false
            let t = target
            DrawerCenter.shared.present(height: 0.74) { NotifySheet(target: t) }
        }
        #if DEBUG
        .task {
            if UserDefaults.standard.string(forKey: "bell") == target.scope.rawValue, !disabled, !NotifyBellButton.debugShown {
                NotifyBellButton.debugShown = true
                try? await Task.sleep(for: .seconds(1.5))
                showSheet = true
            }
        }
        #endif
    }
}

/// "Notify me for this game" / "All games in <league>" / "<team>": event toggles for the sport,
/// Live Activity switch for games.
struct NotifySheet: View {
    @Environment(DataStore.self) private var store
    @Environment(\.i20DrawerClose) private var dismiss
    let target: NotifyTarget
    @State private var kinds: Set<String> = []
    @State private var liveActivity = false
    @State private var denied = false
    @State private var loaded = false

    private var existing: AlertSub? { AlertSubs.existing(target, prefs: store.prefs) }
    private var subscribed: Bool { AlertSubs.isOn(target, prefs: store.prefs) }
    /// Build 10: a finished (or postponed) game offers no alerts, whatever path opened the drawer.
    private var ended: Bool { if case .game(let g) = target { return g.state == .post || g.state == .postponed }; return false }
    private var events: [NotifEvent] { ended ? [] : AlertSubs.events(for: target.leagueKey) }

    private var title: String {
        switch target {
        case .game: L.s("Notify me for this game")
        case .league(let k): L.f("All games in %@", LeagueCatalog.league(k)?.name(L.language) ?? "")
        case .team(let t): L.f("Notify me for %@", t.name)
        }
    }

    private var subtitle: String {
        switch target {
        case .game(let g):
            let names = g.competitors.count == 2 ? "\(g.leftSide?.shortName ?? "") – \(g.rightSide?.shortName ?? "")" : (g.eventName ?? g.name)
            return names + " · " + (g.state == .pre ? GameText.dayTime(g.date) : GameText.status(g))
        case .league: return L.s("Every match, whoever plays")
        case .team: return L.s("Every match of this team")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10.5) {
                    head
                    if !ended { ProAlertsBanner(onOpen: { dismiss() }) }   // build 44
                    if ended {
                        Text(L.s("This game has ended. No more alerts for it."))
                            .font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity).padding(.vertical, 16.5)
                    }
                    if !ended { GroupCard {
                        ForEach(Array(events.enumerated()), id: \.element.id) { i, ev in
                            if i > 0 { RowDivider() }
                            HStack(spacing: 10.5) {
                                IconChip(symbol: ev.symbol, tint: ev.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ev.title).font(.rounded(16, .semibold))
                                    Text(ev.subtitle).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                if !ProStore.shared.isPro && !ProRules.isFinalKind(ev.key) { ProMiniLock() }   // build 44
                                Toggle("", isOn: Binding(get: { kinds.contains(ev.key) }, set: { v in
                                    if v { kinds.insert(ev.key) } else { kinds.remove(ev.key) }
                                    Haptics.select()
                                }))
                                .labelsHidden()
                            }
                            .padding(.horizontal, 12.5).padding(.vertical, 9)
                        }
                    } }
                    if case .game(let g) = target, g.sport.isTeamSport, !ended {
                        GroupCard {
                            HStack(spacing: 10.5) {
                                IconChip(symbol: "rectangle.inset.filled", tint: Theme.brand)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L.s("Live pin too")).font(.rounded(16, .semibold))
                                    Text(L.s("Score on the Lock Screen and at the top of the screen")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
                                }
                                Spacer(minLength: 6)
                                Toggle("", isOn: $liveActivity).labelsHidden()
                            }
                            .padding(.horizontal, 12.5).padding(.vertical, 9)
                        }
                    }
                    if denied {
                        Text(L.s("Notifications are off for i24 Sports in the phone's Settings."))
                            .font(.rounded(13, .semibold)).foregroundStyle(Theme.live).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5.5)
                    } else if case .game = target, !ended {
                        Text(L.s("Ends by itself after full time."))
                            .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5.5)
                    }
                }
                .padding(.horizontal, 12.5).padding(.top, 16.5).padding(.bottom, 10.5)
            }
            buttons
        }
        .preferredColorScheme(.dark)
        .tint(Theme.brand)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            let d = AlertSubs.draft(target, prefs: store.prefs)
            kinds = Set(d.kinds)
            liveActivity = d.liveActivity
        }
    }

    private var head: some View {
        VStack(spacing: 7.5) {
            switch target {
            case .game(let g) where g.sport.isTeamSport && g.competitors.count == 2:
                HStack(spacing: 12.5) {
                    TeamLogo(url: g.leftSide?.logoURL, size: 30.5, fallbackText: g.leftSide?.abbreviation ?? "")
                    I20Icon(subscribed ? "bell.fill" : "bell", size: 14.5, weight: .bold).foregroundStyle(Theme.brand)
                    TeamLogo(url: g.rightSide?.logoURL, size: 30.5, fallbackText: g.rightSide?.abbreviation ?? "")
                }
                .environment(\.layoutDirection, .leftToRight)
            case .team(let t):
                TeamLogo(url: t.logoURL, size: 36, fallbackText: t.abbreviation)
            case .league(let k):
                LeagueLogo(league: LeagueCatalog.league(k), size: 36)
            default:
                I20Icon("bell.fill", size: 19.5, weight: .bold).foregroundStyle(Theme.brand)
            }
            Text(title).font(.rounded(20, .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Text(subtitle).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private var buttons: some View {
        VStack(spacing: 7.5) {
            if !ended { Button { Task { await save() } } label: {
                Text(subscribed ? L.s("Save") : L.s("Notify me"))
                    .font(.rounded(17, .heavy)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 12.5)
                    .background(Capsule().fill(kinds.isEmpty ? Color.white.opacity(0.3) : Theme.brand))
            }
            .buttonStyle(.plain)
            .disabled(kinds.isEmpty)
            }
            if subscribed {
                Button {
                    if let s = existing { AlertSubs.remove(s) }
                    else if case .team = target { AlertSubs.remove(AlertSubs.draft(target, prefs: store.prefs)) }
                    if case .game(let g) = target, liveActivity { Task { await LiveActivityManager.shared.end(g.id) } }
                    Haptics.select()
                    dismiss()
                } label: {
                    Text(L.s("Stop notifications")).font(.rounded(15, .bold)).foregroundStyle(Theme.live)
                        .frame(maxWidth: .infinity).padding(.vertical, 7.5)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14.5).padding(.top, 7.5).padding(.bottom, 10.5)
        .background(DS.night)
    }

    private func save() async {
        #if DEBUG
        let isDebug = UserDefaults.standard.string(forKey: "screen") != nil
        #else
        let isDebug = false
        #endif
        if !isDebug {
            guard await AlertSubs.ensurePermission() == .granted else { denied = true; return }
        }
        var sub = AlertSubs.draft(target, prefs: store.prefs)
        let ordered = events.map(\.key).filter { kinds.contains($0) }
        sub.kinds = ordered
        sub.liveActivity = liveActivity
        var team: TeamInfo?
        if case .team(let t) = target { team = t }
        AlertSubs.save(sub, team: team)
        if case .game(let g) = target, liveActivity, g.sport.isTeamSport, !LiveActivityManager.shared.isRunning(g.id),
           g.state == .live || (g.state == .pre && g.date.timeIntervalSinceNow < 60 * 60) {
            LiveActivityManager.userStartedOnce = true
            await LiveActivityManager.shared.start(g, store: store, userTap: true)
        } else if liveActivity { LiveActivityManager.userStartedOnce = true }
        Haptics.select()
        dismiss()
    }
}

/// Settings → Notifications → "Games & leagues": active bell subscriptions, swipe left to remove.
struct SubscriptionsSection: View {
    @Environment(DataStore.self) private var store

    var body: some View {
        let subs = store.prefs.alertSubs.sorted { a, b in
            let o: (AlertSub.Scope) -> Int = { $0 == .game ? 0 : $0 == .league ? 1 : 2 }
            return (o(a.scope), a.gameDate ?? .distantFuture, a.title) < (o(b.scope), b.gameDate ?? .distantFuture, b.title)
        }
        GroupLabel(text: L.s("Games & leagues"))
        GroupCard {
            if subs.isEmpty {
                HStack(spacing: 10.5) {
                    IconChip(symbol: "bell", tint: Theme.tertiary)
                    Text(L.s("Tap the bell on a game, league or team to get its alerts."))
                        .font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 0)
                }
                .padding(12.5)
            }
            ForEach(Array(subs.enumerated()), id: \.element.id) { i, s in
                if i > 0 { RowDivider() }
                SwipeToRemoveRow(startOpen: Self.debugOpen && i == 0) { AlertSubs.remove(s) } content: { SubscriptionRow(sub: s) }
            }
        }
        Text(L.s("Game alerts end by themselves after full time. Swipe left to remove."))
            .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 14.5).frame(maxWidth: .infinity, alignment: .leading)
    }

    static var debugOpen: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "swipe")
        #else
        return false
        #endif
    }
}

private struct SubscriptionRow: View {
    let sub: AlertSub
    var body: some View {
        HStack(spacing: 10.5) {
            ZStack {
                if sub.scope == .game, let l2 = sub.logo2URL {
                    TeamLogo(url: sub.logoURL, size: 19.5).offset(x: -5.5, y: -4.5)
                    TeamLogo(url: l2, size: 19.5).offset(x: 5.5, y: 4.5)
                } else {
                    TeamLogo(url: sub.logoURL, size: 23.5)
                }
            }
            .frame(width: 30.5, height: 30.5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.07)))
            VStack(alignment: .leading, spacing: 2) {
                Text(sub.title).font(.rounded(16, .semibold)).lineLimit(1)
                Text(detail).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(scopeLabel).font(.rounded(12, .bold)).foregroundStyle(Theme.brand)
                .padding(.horizontal, 7.5).padding(.vertical, 3.5)
                .background(Capsule().fill(Theme.brand.opacity(0.14)))
        }
        .padding(12.5)
        .contentShape(Rectangle())
    }

    private var scopeLabel: String {
        switch sub.scope { case .game: L.s("Game"); case .league: L.s("League"); case .team: L.s("Team") }
    }

    private var detail: String {
        var parts: [String] = []
        if sub.scope == .game, let d = sub.gameDate { parts.append(GameText.dayTime(d)) }
        else if let s = sub.subtitle { parts.append(s) }
        let names = sub.kinds.compactMap { NotifCatalog.event($0)?.title }
        parts.append(names.count <= 3 ? names.joined(separator: ", ") : L.f("%d events", names.count))
        if sub.liveActivity { parts.append(L.s("Live pin")) }
        return parts.joined(separator: " · ")
    }
}

/// Lightweight swipe-left-to-remove for rows inside a ScrollView card (List swipe actions need a List).
struct SwipeToRemoveRow<Content: View>: View {
    var startOpen = false
    let onRemove: () -> Void
    @ViewBuilder let content: Content
    @State private var offset: CGFloat = 0
    @State private var opened = false
    private let reveal: CGFloat = 92

    var body: some View {
        ZStack(alignment: .trailing) {
            Button {
                withAnimation(Theme.ease) { offset = -600 }
                Haptics.select()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onRemove() }
            } label: {
                VStack(spacing: 3.0) {
                    I20Icon("trash.fill", size: 14.5, weight: .bold)
                    Text(L.s("Remove")).font(.rounded(12, .bold))
                }
                .foregroundStyle(.white)
                .frame(width: reveal).frame(maxHeight: .infinity)
                .background(Theme.live)
            }
            .buttonStyle(.plain)
            .opacity(offset < -4 ? 1 : 0)
            content
                .background(DS.s1)
                .offset(x: offset)
                .gesture(
                    DragGesture(minimumDistance: 18)
                        .onChanged { v in
                            guard abs(v.translation.width) > abs(v.translation.height) else { return }
                            let base: CGFloat = opened ? -reveal : 0
                            offset = min(0, base + v.translation.width)
                        }
                        .onEnded { v in
                            let base: CGFloat = opened ? -reveal : 0
                            let x = base + v.translation.width
                            if x < -220 {
                                withAnimation(Theme.ease) { offset = -600 }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onRemove() }
                            } else {
                                opened = x < -reveal / 2
                                withAnimation(Theme.ease) { offset = opened ? -reveal : 0 }
                            }
                        }
                )
                .onTapGesture { if opened { opened = false; withAnimation(Theme.ease) { offset = 0 } } }
                .contextMenu { Button(role: .destructive) { onRemove() } label: { Label(L.s("Remove"), systemImage: "trash") } }
        }
        .clipped()
        .onAppear { if startOpen { opened = true; offset = -reveal } }
    }
}
