import SwiftUI

// MARK: - Build 9: intro coach for new / non-obvious features
//
// One reusable component: 2–3 swipeable cards, each with its own illustration (our icon set composed on a soft
// halo), Next / Start and Skip. Registry keyed by feature id + intro version: shown once per feature the first time
// it is opened, re-opened from the small "?" in that feature's header, and Settings → "Show tips again" resets all.

enum FeatureTip: String, CaseIterable, Identifiable {
    case legends, moments, play, predict, quiz, builder, transfers, customize, livePin, matchDay, widgets, notifications, replay, compare, favourites
    var id: String { rawValue }

    /// Bump a feature's version when its intro changes; it then shows once more.
    var version: Int { 1 }

    struct Card: Identifiable { let id = UUID(); let glyph: String; let accents: [String]; let tint: Color; let title: String; let body: String }

    var cards: [Card] {
        switch self {
        case .legends: return [
            .init(glyph: "legends", accents: ["trophy", "star"], tint: DS.champagne, title: L.s("1 · Browse the greatest of all time"), body: L.s("Legends from every sport, with their real numbers.")),
            .init(glyph: "trophy", accents: ["stats", "timeline"], tint: DS.champagne, title: L.s("2 · Open a legend: career, trophies, records"), body: L.s("Every club, every title and the records they still hold.")),
            .init(glyph: "quiz", accents: ["bolt", "star_on"], tint: DS.champagne, title: L.s("3 · Test yourself in the Quiz"), body: L.s("Four modes, a timer and a streak to beat.")) ]
        case .moments: return [
            .init(glyph: "moments", accents: ["soccer", "flame"], tint: DS.coral, title: L.s("1 · Every big moment as a card"), body: L.s("Goals, red cards and big plays from today's games.")),
            .init(glyph: "heart", accents: ["wow", "flame"], tint: DS.coral, title: L.s("2 · React with one tap"), body: L.s("Pick a reaction and see how hot each moment is.")),
            .init(glyph: "trophy", accents: ["star_on", "share"], tint: DS.coral, title: L.s("3 · Vote the moment of the match"), body: L.s("At full time, pick the best moment and share it.")) ]
        case .play: return [
            .init(glyph: "predict", accents: ["soccer", "star"], tint: DS.mint, title: L.s("1 · Predict scores with friends"), body: L.s("Exact score 3 points, right result 1. Just for fun, no money.")),
            .init(glyph: "quiz", accents: ["builder", "transfer"], tint: DS.mint, title: L.s("2 · More games"), body: L.s("Legends Quiz, My XI and the Transfer Center are here too.")) ]
        case .predict: return [
            .init(glyph: "predict", accents: ["calendar", "soccer"], tint: DS.mint, title: L.s("1 · Pick a score before kick-off"), body: L.s("Predictions lock when the game starts.")),
            .init(glyph: "trophy", accents: ["star_on", "share"], tint: DS.mint, title: L.s("2 · Play in a private league"), body: L.s("Create a league, share the code, climb the table.")) ]
        case .quiz: return [
            .init(glyph: "quiz", accents: ["legends", "clock"], tint: DS.champagne, title: L.s("1 · Choose a mode"), body: L.s("Who am I, Higher or lower, True or false, Career path.")),
            .init(glyph: "bolt", accents: ["star_on", "trophy"], tint: DS.champagne, title: L.s("2 · Beat the clock"), body: L.s("Fast answers score more. Keep your streak alive.")) ]
        case .builder: return [
            .init(glyph: "builder", accents: ["shirt", "lineup"], tint: DS.mint, title: L.s("1 · Pick a formation"), body: L.s("Tap a shape, then tap any spot on the pitch.")),
            .init(glyph: "search", accents: ["shirt", "soccer"], tint: DS.mint, title: L.s("2 · Choose any player"), body: L.s("Search by name or pick from a team's squad, with photos.")),
            .init(glyph: "share", accents: ["star_on", "builder"], tint: DS.mint, title: L.s("3 · Share your XI"), body: L.s("Save it as a picture and send it to friends.")) ]
        case .transfers: return [
            .init(glyph: "transfer", accents: ["shirt", "check"], tint: DS.sky, title: L.s("1 · Done deals only"), body: L.s("Completed moves only. No rumours.")),
            .init(glyph: "filter", accents: ["transfer", "globe"], tint: DS.sky, title: L.s("2 · Filter by league"), body: L.s("See who joined and who left your league's clubs.")) ]
        case .customize: return [
            .init(glyph: "star_on", accents: ["leagues", "check"], tint: DS.champagne, title: L.s("1 · Star a league to follow it"), body: L.s("Followed leagues make up your Home.")),
            .init(glyph: "drag", accents: ["leagues", "home"], tint: DS.champagne, title: L.s("2 · Drag to reorder"), body: L.s("Hold the handle and move a league up or down.")) ]
        case .livePin: return [
            .init(glyph: "pin", accents: ["clock", "soccer"], tint: DS.coral, title: L.s("1 · Pin the score"), body: L.s("Keep this game's live score on your Lock Screen.")),
            .init(glyph: "bell", accents: ["pin", "check"], tint: DS.coral, title: L.s("2 · It updates by itself"), body: L.s("Goals and the final score arrive while your phone is locked.")) ]
        case .matchDay: return [
            .init(glyph: "calendar", accents: ["pin", "star_on"], tint: DS.mint, title: L.s("1 · Match Day"), body: L.s("About an hour before your team plays, the score pins itself.")),
            .init(glyph: "check", accents: ["bell", "pin"], tint: DS.mint, title: L.s("2 · Nothing to remember"), body: L.s("Turn it off any time in Settings.")) ]
        case .widgets: return [
            .init(glyph: "home", accents: ["plus", "scores"], tint: DS.mint, title: L.s("1 · Add a widget"), body: L.s("Touch and hold your Home Screen, tap +, then find i20 Sport.")),
            .init(glyph: "scores", accents: ["star_on", "calendar"], tint: DS.mint, title: L.s("2 · Pick a size"), body: L.s("My Team, Today's games or a league table.")) ]
        case .notifications: return [
            .init(glyph: "bell", accents: ["soccer", "sound"], tint: DS.coral, title: L.s("1 · Choose what alerts you"), body: L.s("Goals, red cards, kick-off, full time: each one on or off.")),
            .init(glyph: "sound", accents: ["play", "mute"], tint: DS.coral, title: L.s("2 · Each alert has its own sound"), body: L.s("Tap ▶︎ to hear it. Quiet by design.")) ]
        case .replay: return [
            .init(glyph: "replay", accents: ["soccer", "stadium"], tint: DS.mint, title: L.s("1 · Goals, drawn for you"), body: L.s("Each goal as a 2D replay from the shot data.")),
            .init(glyph: "play", accents: ["replay", "timeline"], tint: DS.mint, title: L.s("2 · Tap to replay"), body: L.s("Pick a goal to watch it again.")) ]
        case .compare: return [
            .init(glyph: "stats", accents: ["soccer", "trophy"], tint: DS.sky, title: L.s("1 · Team comparison"), body: L.s("Form, goals and key numbers side by side.")),
            .init(glyph: "timeline", accents: ["stats", "check"], tint: DS.sky, title: L.s("2 · Last ten games"), body: L.s("Wins, draws and losses at a glance.")) ]
        case .favourites: return [
            .init(glyph: "star_on", accents: ["shirt", "soccer"], tint: DS.champagne, title: L.s("1 · Follow teams and players"), body: L.s("They get a ★ on Home and their own alerts.")),
            .init(glyph: "settings", accents: ["star_on", "check"], tint: DS.champagne, title: L.s("2 · Change them any time"), body: L.s("Settings → My favourites.")) ]
        }
    }
}

#if DEBUG
@MainActor enum IntroDebug { static var page = 0 }
#endif

@MainActor
@Observable
final class TipsCenter {
    static let shared = TipsCenter()
    /// The intro on screen right now (one at a time).
    var showing: FeatureTip?
    @ObservationIgnored private var shownThisLaunch: Set<FeatureTip> = []

    private func key(_ t: FeatureTip) -> String { "i20.intro." + t.rawValue }
    func seen(_ t: FeatureTip) -> Bool { UserDefaults.standard.integer(forKey: key(t)) >= t.version }
    func markSeen(_ t: FeatureTip) { UserDefaults.standard.set(t.version, forKey: key(t)) }

    /// First visit: shows the feature's intro once (never two at once, never while the launch gate is up).
    func firstVisit(_ t: FeatureTip) {
        #if DEBUG
        if let s = UserDefaults.standard.string(forKey: "screen") {
            if UserDefaults.standard.string(forKey: "intro") == t.rawValue, showing == nil { showing = t }
            _ = s; return
        }
        #endif
        guard !seen(t), showing == nil, !shownThisLaunch.contains(t), !LaunchGate.shared.visible else { return }
        shownThisLaunch.insert(t)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(550))
            if showing == nil { showing = t }
        }
    }
    func open(_ t: FeatureTip) { showing = t }
    func close() { if let t = showing { markSeen(t) }; showing = nil }
    /// Settings → Show tips again.
    func resetAll() {
        for t in FeatureTip.allCases { UserDefaults.standard.removeObject(forKey: key(t)) }
        for k in TipQueue.order { UserDefaults.standard.removeObject(forKey: k) }
        shownThisLaunch = []
    }
}

extension View {
    /// Attach to a feature's root view: its intro shows on the first visit.
    func featureIntro(_ t: FeatureTip) -> some View {
        onAppear { TipsCenter.shared.firstVisit(t) }
    }
    /// Hosts the intro cards (once, at the root of each presentation layer).
    func featureIntroHost() -> some View { modifier(FeatureIntroHost()) }
}

private struct FeatureIntroHost: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay {
            if let t = TipsCenter.shared.showing {
                FeatureIntroView(tip: t) { TipsCenter.shared.close() }
                    .transition(.opacity)
                    .zIndex(20)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: TipsCenter.shared.showing)
    }
}

/// Small "?" for a feature's header: re-opens its intro.
struct IntroInfoButton: View {
    let tip: FeatureTip
    var size: CGFloat = 36
    var body: some View {
        Button { Haptics.select(); TipsCenter.shared.open(tip) } label: {
            Text("?").font(.system(size: size * 0.46, weight: .heavy, design: .rounded)).foregroundStyle(DS.mist)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().strokeBorder(DS.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.s("How it works"))
    }
}

struct FeatureIntroView: View {
    let tip: FeatureTip
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var page = 0
    @State private var appeared = false

    var body: some View {
        let cards = tip.cards
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea().onTapGesture { }
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button(L.s("Skip")) { Haptics.select(); onDone() }
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(DS.mist)
                        .padding(.horizontal, 14).frame(height: 36)
                        .accessibilityHint(L.s("Closes the tips"))
                }
                .padding(.horizontal, 10).padding(.top, 8)
                TabView(selection: $page) {
                    ForEach(Array(cards.enumerated()), id: \.offset) { i, c in
                        cardView(c).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 360)
                HStack(spacing: 6) {
                    ForEach(cards.indices, id: \.self) { i in
                        Capsule().fill(i == page ? DS.pearl : DS.slate.opacity(0.5)).frame(width: i == page ? 18 : 6, height: 6)
                    }
                }
                .animation(reduce ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: page)
                .padding(.bottom, 16)
                Button {
                    Haptics.tap()
                    if page < cards.count - 1 { withAnimation(reduce ? nil : .easeInOut(duration: 0.3)) { page += 1 } } else { onDone() }
                } label: {
                    Text(page < cards.count - 1 ? L.s("Next") : L.s("Start"))
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Capsule().fill(DS.emerald))
                }
                .buttonStyle(PressableRowStyle())
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(DS.s2))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(DS.hairline))
            .padding(.horizontal, 22)
            .offset(y: reduce || appeared ? 0 : 24)
            .opacity(appeared ? 1 : 0)
        }
        .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
        .onAppear {
            #if DEBUG
            page = min(IntroDebug.page, max(0, tip.cards.count - 1))
            #endif
            withAnimation(reduce ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86)) { appeared = true }
        }
        .accessibilityAddTraits(.isModal)
    }

    private func cardView(_ c: FeatureTip.Card) -> some View {
        VStack(spacing: 18) {
            IntroIllustration(glyph: c.glyph, accents: c.accents, tint: c.tint)
                .frame(height: 190)
            VStack(spacing: 8) {
                Text(c.title).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(DS.pearl)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                Text(c.body).font(.system(size: 15, weight: .medium)).foregroundStyle(DS.mist)
                    .multilineTextAlignment(.center).lineLimit(3)
            }
            .padding(.horizontal, 22)
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
    }
}

/// Our own illustration: the feature's icon large on a halo, two accent icons orbiting on small discs.
struct IntroIllustration: View {
    let glyph: String
    let accents: [String]
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var settle = false
    var body: some View {
        ZStack {
            RadialGradient(colors: [tint.opacity(0.38), tint.opacity(0.08), .clear], center: .center, startRadius: 0, endRadius: 120)
                .frame(width: 240, height: 240)
            Circle().strokeBorder(tint.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [3, 5])).frame(width: 168, height: 168)
            Circle().fill(DS.s3).frame(width: 104, height: 104)
                .overlay(Circle().strokeBorder(tint.opacity(0.5), lineWidth: 1.5))
                .overlay(Glyph(name: glyph, size: 50, on: true).foregroundStyle(tint))
                .shadow(color: tint.opacity(0.35), radius: 18)
                .scaleEffect(settle || reduce ? 1 : 0.86)
            ForEach(Array(accents.prefix(2).enumerated()), id: \.offset) { i, a in
                Circle().fill(DS.s2).frame(width: 46, height: 46)
                    .overlay(Circle().strokeBorder(DS.hairline))
                    .overlay(Glyph(name: a, size: 22).foregroundStyle(i == 0 ? DS.pearl : tint))
                    .offset(x: (i == 0 ? -1 : 1) * 84, y: i == 0 ? -42 : 44)
                    .offset(y: settle || reduce ? 0 : 10)
                    .opacity(settle || reduce ? 1 : 0)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.75).delay(0.1)) { settle = true } }
    }
}
