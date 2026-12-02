import SwiftUI

/// First launch: a welcome screen, then "Customize Your Sports". Shown full screen, own design.
struct OnboardingView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    /// 0 = welcome (fresh install). Upgrades and Settings → My favourites start at 1 (leagues), pre-filled
    /// with what the user already follows.
    var startStep: Int = 0
    /// Set when opened from Settings: closes the cover instead of the router flag.
    var onClose: (() -> Void)? = nil
    @State private var step = 0
    @State private var appeared = false
    @State private var started = false

    var body: some View {
        ZStack {
            // Build 8: welcome → leagues → teams → favourite players. What is picked becomes Home.
            // Build 30 (owner): Notifications is the last step, after players — which alerts you get (goals, line-ups,
            // kick-off, full time, red cards) and for which favourites. Skip on an earlier step jumps to it.
            switch step {
            case 0:
                welcome.transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
            case 1:
                LeaguePickStep(onBack: leaguesBack, onNext: { step = 2 }, onSkip: { step = 4 }).transition(.opacity)
            case 2:
                TeamPickStep(onBack: { step = 1 }, onNext: { step = 3 }, onSkip: { step = 4 }).transition(.opacity)
            case 3:
                PlayerPickStep(onBack: { step = 2 }, onNext: { step = 4 }, onSkip: { step = 4 }).transition(.opacity)
            default:
                // Build 22: Notifications (the permission prompt only on its Next). Upgrading users who never saw it
                // get this step alone, once (startStep 4).
                NotifPickStep(onBack: notifBack, onNext: { finish() }, onSkip: { finish() }).transition(.opacity)
            }
        }
        .animation(Theme.spring, value: step)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .onAppear { if !started { started = true; step = startStep } }
        #if DEBUG
        .onAppear { if let n = UserDefaults.standard.string(forKey: "onbstep").flatMap(Int.init) { step = n } }
        #endif
    }

    /// Build 30: back from Notifications goes to players, except when the step was shown on its own (upgrade).
    private var notifBack: (() -> Void)? {
        if startStep >= 4 { return nil }
        return { step = 3 }
    }

    /// Back from leagues goes to the welcome page only on a fresh install.
    private var leaguesBack: (() -> Void)? {
        if startStep >= 1 { return nil }
        return { step = 0 }
    }

    private func finish() {
        var p = store.prefs
        p.onboarded = true
        p.onboardingVersion = max(p.onboardingVersion, UserPrefs.onboardingCurrent)
        p.notifOnboarded = true
        store.prefs = p
        if let onClose { onClose() } else { router.showOnboarding = false }
        MatchAlerts.scheduleSync()
    }

    private var bubbleLeagues: [[LeagueDef]] {
        let keys = ["soccer/eng.1", "soccer/esp.1", "soccer/uefa.champions", "basketball/nba", "football/nfl",
                    "soccer/ita.1", "soccer/ger.1", "soccer/usa.1", "hockey/nhl", "racing/f1", "soccer/ksa.1"]
        let defs = keys.compactMap { LeagueCatalog.league($0) }
        let fill = defs.count >= 9 ? defs : Array(LeagueCatalog.all.prefix(11))
        return [Array(fill.prefix(5)), Array(fill.dropFirst(5).prefix(6))]
    }

    private var welcome: some View {
        Group {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // League crests cloud
                    VStack(spacing: 10.5) {
                        ForEach(Array(bubbleLeagues.enumerated()), id: \.offset) { row, defs in
                            HStack(spacing: 10.5) {
                                ForEach(Array(defs.enumerated()), id: \.element.id) { i, l in
                                    let big = row == 0 && i == 2
                                    LeagueLogo(league: l, size: big ? 50 : 34)
                                        .frame(width: big ? 78 : 52, height: big ? 78 : 52)
                                        .background(Circle().fill(Color.black.opacity(0.55)))
                                        .overlay(Circle().strokeBorder(big ? Theme.brand : Color.white.opacity(0.08), lineWidth: big ? 3 : 1))
                                        .opacity(appeared ? 1 : 0)
                                        .animation(.easeInOut(duration: 0.3).delay(Double(row * 5 + i) * 0.02), value: appeared)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16.5)
                    .padding(.bottom, 23.5)

                    HStack(spacing: 12.5) {
                        Image("BrandMark").resizable().scaledToFit()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 13.5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 13.5, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(L.s("Welcome to")).font(.rounded(19, .bold)).foregroundStyle(Theme.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4.5) {
                                I20Logotype(size: 36)
                                Text("Sports").font(.system(size: 36, weight: .heavy, design: .rounded))
                            }
                            .environment(\.layoutDirection, .leftToRight)
                        }
                    }
                    .padding(.bottom, 16.5)

                    Text(L.s("Fast, simple scores for the teams and leagues you love. No news. No noise."))
                        .font(.rounded(19, .semibold)).foregroundStyle(.white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 19.5)

                    VStack(alignment: .leading, spacing: 14.5) {
                        feature("bolt.fill", L.s("Real-time scores"), L.s("Live clock, scorers and stats in seconds."))
                        feature("rectangle.inset.filled", L.s("Lock Screen score"), L.s("Your games live on the Lock Screen."))
                        feature("eye.slash.fill", L.s("Spoiler mode"), L.s("Hide scores until you choose to see them."))
                        feature("trophy.fill", L.s("Awards"), L.s("Every year's winners and each player's individual awards."))
                    }
                }
                .padding(.horizontal, 21.5)
                .padding(.bottom, 21.5)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 12.5) {
                    Text(L.s("No account needed. Your teams and settings stay on this phone."))
                        .font(.rounded(14, .medium)).foregroundStyle(Theme.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Haptics.select()
                        step = 1
                    } label: {
                        Text(L.s("Continue")).font(.rounded(20, .heavy)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 15.0)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 21.5).padding(.top, 10.5).padding(.bottom, 9)
                .background(Theme.base.ignoresSafeArea())
            }
        }
        .background {
            LinearGradient(stops: [.init(color: Color(hex: "11A85A"), location: 0),
                                   .init(color: Color(hex: "0B5E36"), location: 0.25),
                                   .init(color: .black, location: 0.62)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .onAppear { appeared = true }
    }

    private func feature(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .center, spacing: 14.5) {
            I20Icon(icon, size: 18, weight: .bold).foregroundStyle(Theme.brand)
                .frame(width: 43.5, height: 43.5)
                .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.09)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(19, .heavy))
                Text(text).font(.rounded(16, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
