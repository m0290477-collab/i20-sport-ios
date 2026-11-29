import SwiftUI

/// Round glass bell used in the game, league and team headers. Filled when subscribed.
struct NotifyBellButton: View {
    @Environment(DataStore.self) private var store
    let target: NotifyTarget
    var size: CGFloat = 44
    var disabled: Bool = false
    @State private var showSheet = false
    @State private var toast = false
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
            Image(systemName: on ? "bell.fill" : "bell")
                .font(.system(size: size * 0.39, weight: .bold))
                .foregroundStyle(on ? Color.black : Color.white)
                .frame(width: size, height: size)
                .background(Circle().fill(on ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(.ultraThinMaterial)))
                .overlay(Circle().strokeBorder(Color.white.opacity(on ? 0 : 0.14)))
                .contentTransition(.symbolEffect(.replace))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(on ? L.s("Alerts on for this game") : L.s("Get alerts for this game"))
        .onChange(of: on) { old, new in
            guard new, !old else { return }
            withAnimation(Theme.ease) { toast = true }
            Task { try? await Task.sleep(for: .seconds(2)); withAnimation(Theme.ease) { toast = false } }
        }
        .overlay(alignment: .bottom) {
            if toast {
                HeaderToast(text: L.s("Alerts on"), symbol: "bell.fill").fixedSize().offset(y: size - 4).transition(.opacity)
            }
        }
        .firstTimeTip(key: "tip.bell", text: tipText, symbol: "bell.fill", enabled: !disabled)
        .sheet(isPresented: $showSheet) {
            NotifySheet(target: target)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(white: 0.07))
        }
        #if DEBUG
        .task {
            if UserDefaults.standard.string(forKey: "bell") == target.scope.rawValue, !NotifyBellButton.debugShown {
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
    @Environment(\.dismiss) private var dismiss
    let target: NotifyTarget
    @State private var kinds: Set<String> = []
    @State private var liveActivity = false
    @State private var denied = false
    @State private var loaded = false

    private var existing: AlertSub? { AlertSubs.existing(target, prefs: store.prefs) }
    private var subscribed: Bool { AlertSubs.isOn(target, prefs: store.prefs) }
    private var events: [NotifEvent] { AlertSubs.events(for: target.leagueKey) }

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
                VStack(spacing: 12) {
                    head
                    GroupCard {
                        ForEach(Array(events.enumerated()), id: \.element.id) { i, ev in
                            if i > 0 { RowDivider() }
                            HStack(spacing: 12) {
                                IconChip(symbol: ev.symbol, tint: ev.tint)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ev.title).font(.rounded(16, .semibold))
                                    Text(ev.subtitle).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Toggle("", isOn: Binding(get: { kinds.contains(ev.key) }, set: { v in
                                    if v { kinds.insert(ev.key) } else { kinds.remove(ev.key) }
                                    Haptics.select()
                                }))
                                .labelsHidden()
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                    }
                    if case .game(let g) = target, g.sport.isTeamSport {
                        GroupCard {
                            HStack(spacing: 12) {
                                IconChip(symbol: "rectangle.inset.filled", tint: Theme.brand)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L.s("Live Activity too")).font(.rounded(16, .semibold))
                                    Text(L.s("Score on the Lock Screen and Dynamic Island")).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
                                }
                                Spacer(minLength: 6)
                                Toggle("", isOn: $liveActivity).labelsHidden()
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                    }
                    if denied {
                        Text(L.s("Notifications are off for i20 Sport in the phone's Settings."))
                            .font(.rounded(13, .semibold)).foregroundStyle(Theme.live).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                    } else if case .game = target {
                        Text(L.s("Ends by itself after full time."))
                            .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 18).padding(.bottom, 12)
            }
            buttons
        }
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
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
        VStack(spacing: 8) {
            switch target {
            case .game(let g) where g.sport.isTeamSport && g.competitors.count == 2:
                HStack(spacing: 14) {
                    TeamLogo(url: g.leftSide?.logoURL, size: 34, fallbackText: g.leftSide?.abbreviation ?? "")
                    Image(systemName: subscribed ? "bell.fill" : "bell").font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.brand)
                    TeamLogo(url: g.rightSide?.logoURL, size: 34, fallbackText: g.rightSide?.abbreviation ?? "")
                }
                .environment(\.layoutDirection, .leftToRight)
            case .team(let t):
                TeamLogo(url: t.logoURL, size: 40, fallbackText: t.abbreviation)
            case .league(let k):
                TeamLogo(url: LeagueCatalog.league(k)?.logoURL, size: 40)
            default:
                Image(systemName: "bell.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(Theme.brand)
            }
            Text(title).font(.rounded(20, .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Text(subtitle).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private var buttons: some View {
        VStack(spacing: 8) {
            Button { Task { await save() } } label: {
                Text(subscribed ? L.s("Save") : L.s("Notify me"))
                    .font(.rounded(17, .heavy)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Capsule().fill(kinds.isEmpty ? Color.white.opacity(0.3) : Theme.brand))
            }
            .buttonStyle(.plain)
            .disabled(kinds.isEmpty)
            if subscribed {
                Button {
                    if let s = existing { AlertSubs.remove(s) }
                    else if case .team = target { AlertSubs.remove(AlertSubs.draft(target, prefs: store.prefs)) }
                    if case .game(let g) = target, liveActivity { Task { await LiveActivityManager.shared.end(g.id) } }
                    Haptics.select()
                    dismiss()
                } label: {
                    Text(L.s("Stop notifications")).font(.rounded(15, .bold)).foregroundStyle(Theme.live)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        .background(Color(white: 0.07))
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
            await LiveActivityManager.shared.start(g, store: store)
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
                HStack(spacing: 12) {
                    IconChip(symbol: "bell", tint: Theme.tertiary)
                    Text(L.s("Tap the bell on a game, league or team to get its alerts."))
                        .font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 0)
                }
                .padding(14)
            }
            ForEach(Array(subs.enumerated()), id: \.element.id) { i, s in
                if i > 0 { RowDivider() }
                SwipeToRemoveRow(startOpen: Self.debugOpen && i == 0) { AlertSubs.remove(s) } content: { SubscriptionRow(sub: s) }
            }
        }
        Text(L.s("Game alerts end by themselves after full time. Swipe left to remove."))
            .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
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
        HStack(spacing: 12) {
            ZStack {
                if sub.scope == .game, let l2 = sub.logo2URL {
                    TeamLogo(url: sub.logoURL, size: 22).offset(x: -6, y: -5)
                    TeamLogo(url: l2, size: 22).offset(x: 6, y: 5)
                } else {
                    TeamLogo(url: sub.logoURL, size: 26)
                }
            }
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
            VStack(alignment: .leading, spacing: 2) {
                Text(sub.title).font(.rounded(16, .semibold)).lineLimit(1)
                Text(detail).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(scopeLabel).font(.rounded(12, .bold)).foregroundStyle(Theme.brand)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(Theme.brand.opacity(0.14)))
        }
        .padding(14)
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
        if sub.liveActivity { parts.append(L.s("Live Activity")) }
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
                VStack(spacing: 3) {
                    Image(systemName: "trash.fill").font(.system(size: 16, weight: .bold))
                    Text(L.s("Remove")).font(.rounded(12, .bold))
                }
                .foregroundStyle(.white)
                .frame(width: reveal).frame(maxHeight: .infinity)
                .background(Theme.live)
            }
            .buttonStyle(.plain)
            .opacity(offset < -4 ? 1 : 0)
            content
                .background(Color(white: 0.11))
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
