import SwiftUI

// MARK: - Build 9: intro coach for new / non-obvious features
//
// One reusable component: 2–3 swipeable cards, each with its own illustration (our icon set composed on a soft
// halo), Next / Start and Skip. Registry keyed by feature id + intro version: shown once per feature the first time
// it is opened, re-opened from the small "?" in that feature's header, and Settings → "Show tips again" resets all.

enum FeatureTip: String, CaseIterable, Identifiable {
    case legends, moments, play, predict, quiz, builder, customize, matchDay, widgets, notifications, favourites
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
            .init(glyph: "predict", accents: ["soccer", "star"], tint: DS.mint, title: L.s("1 · Predict the scores"), body: L.s("Exact score 3 points, right result 1. Just for fun, no money.")),
            .init(glyph: "quiz", accents: ["builder", "transfer"], tint: DS.mint, title: L.s("2 · More games"), body: L.s("Legends Quiz and My XI are here too.")) ]
        case .predict: return [
            .init(glyph: "predict", accents: ["calendar", "soccer"], tint: DS.mint, title: L.s("1 · Pick a score before kick-off"), body: L.s("Predictions lock when the game starts.")),
            .init(glyph: "trophy", accents: ["star_on", "check"], tint: DS.mint, title: L.s("2 · Score points"), body: L.s("Exact score 3 points, right result 1. Just for fun, no money.")) ]
        case .quiz: return [
            .init(glyph: "quiz", accents: ["legends", "clock"], tint: DS.champagne, title: L.s("1 · Choose a mode"), body: L.s("Who am I, Higher or lower, True or false, Career path.")),
            .init(glyph: "bolt", accents: ["star_on", "trophy"], tint: DS.champagne, title: L.s("2 · Beat the clock"), body: L.s("Fast answers score more. Keep your streak alive.")) ]
        case .builder: return [
            .init(glyph: "builder", accents: ["shirt", "lineup"], tint: DS.mint, title: L.s("1 · Pick a formation"), body: L.s("Tap a shape, then tap any spot on the pitch.")),
            .init(glyph: "search", accents: ["shirt", "soccer"], tint: DS.mint, title: L.s("2 · Choose any player"), body: L.s("Search by name or pick from a team's squad, with photos.")),
            .init(glyph: "share", accents: ["star_on", "builder"], tint: DS.mint, title: L.s("3 · Share your XI"), body: L.s("Save it as a picture and send it to friends.")) ]
        case .customize: return [
            .init(glyph: "star_on", accents: ["leagues", "check"], tint: DS.champagne, title: L.s("1 · Star a league to follow it"), body: L.s("Followed leagues make up your Home.")),
            .init(glyph: "drag", accents: ["leagues", "home"], tint: DS.champagne, title: L.s("2 · Drag to reorder"), body: L.s("Hold the handle and move a league up or down.")) ]
        case .matchDay: return [
            .init(glyph: "calendar", accents: ["pin", "star_on"], tint: DS.mint, title: L.s("1 · Match Day"), body: L.s("About an hour before your team plays, the score pins itself.")),
            .init(glyph: "check", accents: ["bell", "pin"], tint: DS.mint, title: L.s("2 · Nothing to remember"), body: L.s("Turn it off any time in Settings.")) ]
        case .widgets: return [
            .init(glyph: "home", accents: ["plus", "scores"], tint: DS.mint, title: L.s("1 · Add a widget"), body: L.s("Touch and hold your Home Screen, tap +, then find i20 Sport.")),
            .init(glyph: "scores", accents: ["star_on", "calendar"], tint: DS.mint, title: L.s("2 · Pick a size"), body: L.s("My Team, Today's games or a league table.")) ]
        case .notifications: return [
            .init(glyph: "bell", accents: ["soccer", "sound"], tint: DS.coral, title: L.s("1 · Choose what alerts you"), body: L.s("Goals, red cards, kick-off, full time: each one on or off.")),
            .init(glyph: "sound", accents: ["play", "mute"], tint: DS.coral, title: L.s("2 · Each alert has its own sound"), body: L.s("Tap ▶︎ to hear it. Quiet by design.")) ]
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

    /// Build 11 (owner, IMG_8916): no feature-intro popups anywhere in the app (overrides the build-9 intros).
    /// Kept as a no-op so the call sites stay simple.
    func firstVisit(_ t: FeatureTip) {}
    func open(_ t: FeatureTip) {}
    /// True while a game card is on screen (set by GameSheet): no first-visit intros then.
    var inGameCard = false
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
    // Build 11 (owner): intro overlays removed from the whole app.
    func body(content: Content) -> some View { content }
}

/// Small "?" for a feature's header: re-opens its intro.
struct IntroInfoButton: View {
    let tip: FeatureTip
    var size: CGFloat = 36
    var body: some View {
        // Build 11: no intro overlays any more, so no "?" either.
        EmptyView()
    }
}

