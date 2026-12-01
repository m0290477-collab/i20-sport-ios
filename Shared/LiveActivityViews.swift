#if canImport(ActivityKit) && canImport(UIKit)
import ActivityKit
import SwiftUI
import UIKit

/// One side of a Live Activity, already in display order (soccer: home on the left).
struct LASide {
    let abbr: String
    /// Build 12: full name for the Lock Screen (Arabic when the app is in Arabic), the abbreviation when unknown.
    var name: String = ""
    let logoFile: String?
    let colorHex: String
    let score: String
    let isHome: Bool
    let followed: Bool
}

/// Left and right side for a Live Activity. The payload always carries away/home (the relay sends
/// the same JSON), so the order is decided here, where it is drawn.
func laSides(_ a: GameActivityAttributes, _ s: GameActivityAttributes.ContentState) -> (left: LASide, right: LASide) {
    let away = LASide(abbr: a.awayAbbr, name: a.awayName.map { TeamNames.display($0) } ?? a.awayAbbr, logoFile: a.awayLogoFile, colorHex: a.awayColorHex, score: s.awayScore, isHome: false, followed: a.awayFollowed == true)
    let home = LASide(abbr: a.homeAbbr, name: a.homeName.map { TeamNames.display($0) } ?? a.homeAbbr, logoFile: a.homeLogoFile, colorHex: a.homeColorHex, score: s.homeScore, isHome: true, followed: a.homeFollowed == true)
    return a.leagueKey.hasPrefix("soccer") ? (home, away) : (away, home)
}

/// Crest from the App Group (stored by the app when the activity starts); without one, a team-colour disc
/// with the abbreviation, never an empty placeholder.
@ViewBuilder
func laLogo(_ side: LASide, _ size: CGFloat) -> some View {
    if let img = LogoStore.image(named: side.logoFile) {
        Image(uiImage: img).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
    } else {
        Circle().fill(Color(hex: side.colorHex))
            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
            .overlay(
                Text(String(side.abbr.prefix(3)))
                    .font(.system(size: size * 0.34, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5).padding(1)
            )
            .frame(width: size, height: size)
    }
}

func laScore(_ s: String, _ hidden: Bool) -> Text { Text(hidden ? "–" : (s.isEmpty ? " " : s)) }

/// Running clock between updates: ticks from the anchor (soccer), otherwise the status text.
/// Build 24 (owner IMG_9043 "the time doesn't show"): period + clock are ONE text ("Q2 5:41", "P3 12:02", "Top 7th",
/// "HT", "67:12") that shrinks to fit and never ends in "…"; the running clock is drawn by the system.
struct LAClock: View {
    let state: GameActivityAttributes.ContentState
    var size: CGFloat = 20
    var league: String = ""
    var body: some View {
        content
            .font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(1).minimumScaleFactor(0.45)
            .truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var content: Text {
        let p = Self.period(state.status, league: league)
        if state.isBreak { return Text(Self.compact(state.status, league: league)) }   // b25: never "Q2 0:00" at a break
        if let anchor = state.clockAnchor, state.isLive, !state.hidden {
            return Text(timerInterval: anchor...anchor.addingTimeInterval(4 * 3600), countsDown: false, showsHours: false)
        }
        if let end = state.clockEnd, state.isLive, !state.hidden, end > Date() {
            // Running game clock (basketball, football, hockey): counted down by the system between pushes; a push
            // with no clockEnd (clock stopped) freezes it on the status text again.
            return (p.map { Text($0 + " ") } ?? Text("")) + Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
        }
        return Text(Self.compact(state.status, league: league))
    }

    static func period(_ status: String, league: String) -> String? { GameText.livePeriod(status, league: league) }
    static func compact(_ status: String, league: String) -> String { GameText.compactLive(status, league: league) }
}

/// Before kick-off: "Tomorrow · 5:00 AM" (device time zone) and, inside the last 24 h, a ticking countdown
/// drawn by the system (`Text(timerInterval:)`, no updates needed). At kick-off the relay's push switches
/// the activity to the live layout.
struct LAPreGame: View {
    let kickoff: Date
    var body: some View {
        VStack(spacing: 2) {
            Text(Self.dayTime(kickoff))
                .font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
            if kickoff > Date(), kickoff.timeIntervalSinceNow < 24 * 3600 {
                Text(timerInterval: Date()...kickoff, countsDown: true, showsHours: true)
                    .font(.system(size: 22, weight: .heavy, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white).multilineTextAlignment(.center)
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else if kickoff > Date() {
                Text(kickoff, format: .dateTime.month(.abbreviated).day())
                    .font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    static func dayTime(_ d: Date) -> String {
        let cal = Calendar.current
        let time = d.formatted(date: .omitted, time: .shortened)
        let day: String
        if cal.isDateInToday(d) { day = L.s("Today") }
        else if cal.isDateInTomorrow(d) { day = L.s("Tomorrow") }
        else { day = d.formatted(.dateTime.weekday(.abbreviated)) }
        return day + " · " + time
    }
}

/// The game body shared by the Lock Screen and the expanded Dynamic Island (build 19, i24's own design):
///   i24 · LEAGUE
///  [crest]   2   ( ● 67:12 )   1   [crest]
///   Name                            Name
///  ▍ last play (one line)
struct LAGameBody: View {
    let attrs: GameActivityAttributes
    let state: GameActivityAttributes.ContentState
    var crest: CGFloat = 42
    var scoreSize: CGFloat = 40

    static let emerald = Color(red: 0, green: 0.816, blue: 0.518)       // #00D084
    static let mint = Color(red: 0.294, green: 0.890, blue: 0.659)      // #4BE3A8
    static let champagne = Color(red: 0.914, green: 0.812, blue: 0.584) // #E9CF95

    var body: some View {
        let sides = laSides(attrs, state)
        let pre = !state.isLive && !state.isFinal && attrs.kickoff != nil
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("i24").font(.system(size: 12, weight: .black, design: .rounded)).italic().foregroundStyle(Self.mint)
                Capsule().fill(Color.white.opacity(0.25)).frame(width: 1, height: 10)
                // Build 20: a great rivalry shows its own name (El Clásico …) in champagne.
                Text((laRivalry(attrs)?.name ?? attrs.leagueName).uppercased()).font(.system(size: 11.5, weight: .heavy, design: .rounded)).tracking(0.6)
                    .foregroundStyle(Self.champagne.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            HStack(alignment: .center, spacing: 8) {
                let tones = state.isFinal && !state.hidden ? ResultTone.pair(Int(sides.left.score), Int(sides.right.score)) : (.plain, .plain)
                team(sides.left, star: .leading).opacity(tones.0.opacity)
                if !pre { score(sides.left.score).opacity(tones.0.opacity) }
                Spacer(minLength: 2)
                center(pre: pre)
                Spacer(minLength: 2)
                if !pre { score(sides.right.score).opacity(tones.1.opacity) }
                team(sides.right, star: .trailing).opacity(tones.1.opacity)
            }
            // Build 25c: the app's amber "Timeout · Pelicans" chip on the Lock Screen too (under the score row).
            if let t = timeoutText {
                HStack(spacing: 4) {
                    Image(systemName: "pause.fill").font(.system(size: 9, weight: .bold))
                    Text(t).font(.system(size: 12.5, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(GameText.breakAmber))
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
            if let p = state.lastPlay, !state.hidden, !p.isEmpty, state.isLive, !(timeoutText != nil && Self.isTimeoutPlay(p)) {
                HStack(alignment: .center, spacing: 7) {
                    Capsule().fill(state.lastPlayTeamIsHome == nil ? Color.white.opacity(0.45)
                                   : Color(hex: state.lastPlayTeamIsHome == true ? attrs.homeColorHex : attrs.awayColorHex)).frame(width: 3, height: 14)
                    Text(p).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Build 25c: the timeout chip's text — the app's label when it set one, else (relay pushes while the app is
    /// closed) read from the latest play itself: a timeout play with a team → "Timeout · <team>", without → official.
    var timeoutText: String? {
        guard state.isLive, !state.isBreak, !state.hidden, !attrs.leagueKey.hasPrefix("soccer") else { return nil }
        if let t = state.timeout, !t.isEmpty { return t }
        guard let p = state.lastPlay, Self.isTimeoutPlay(p) else { return nil }
        if let home = state.lastPlayTeamIsHome {
            let side = laSides(attrs, state); let s = side.left.isHome == home ? side.left : side.right
            return L.f("Timeout · %@", s.name.isEmpty ? s.abbr : s.name)
        }
        return L.s("Official timeout")
    }
    static func isTimeoutPlay(_ p: String) -> Bool {
        let l = p.lowercased()
        return l.contains("timeout") || l.contains("time out") || l.contains("time-out")
    }

    @ViewBuilder private func center(pre: Bool) -> some View {
        if pre, let ko = attrs.kickoff {
            LAPreGame(kickoff: ko).frame(minWidth: 110)
        } else if state.isLive && !state.hidden {
            HStack(spacing: 5) {
                // Build 25: a break (halftime, end of a period) is a steady amber dot, not the live green one.
                Circle().fill(state.isBreak ? GameText.breakAmber : Self.emerald).frame(width: 7, height: 7)
                LAClock(state: state, size: 15, league: attrs.leagueKey).foregroundStyle(state.isBreak ? GameText.breakAmber : Self.mint)
            }
            .padding(.horizontal, 9).frame(height: 26)
            .background(Capsule().fill(Self.emerald.opacity(0.16)))
            .overlay(Capsule().strokeBorder(Self.emerald.opacity(0.45), lineWidth: 1))
            .frame(minWidth: 96)
            .layoutPriority(2)
        } else {
            Text(state.isFinal ? "FT" : LAClock.compact(state.status, league: attrs.leagueKey))
                .font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(.white.opacity(0.85))
                .lineLimit(1).minimumScaleFactor(0.45)
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(0.10)))
                .frame(minWidth: 60)
        }
    }

    /// Build 24 QA (NBA 98–113 read "98  1…" on the Lock Screen): a score is never cut. When either side has three
    /// digits both scores step down together, and a score keeps its full width (the names under the crests give way).
    private func score(_ s: String) -> some View {
        let sides = laSides(attrs, state)
        let wide = max(sides.left.score.count, sides.right.score.count) >= 3
        return laScore(s, state.hidden).font(.system(size: scoreSize * (wide ? 0.74 : 1), weight: .heavy, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white).lineLimit(1).fixedSize(horizontal: true, vertical: false).layoutPriority(3)
    }

    private func team(_ s: LASide, star: HorizontalEdge) -> some View {
        VStack(spacing: 4) {
            laLogo(s, crest)
            Text(s.name.isEmpty ? s.abbr : s.name).font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.82))
                .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.55)
        }
        .overlay(alignment: star == .leading ? .topLeading : .topTrailing) {
            if s.followed {
                Image(systemName: "star.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Self.champagne)
                    .offset(x: star == .leading ? -8 : 8, y: 0)
            }
        }
        .frame(width: max(crest + 10, 54))
    }
}

/// Build 20: the rivalry this activity's game is, if any.
func laRivalry(_ a: GameActivityAttributes) -> Rivalry? {
    Rivalry.find(a.homeName ?? a.homeAbbr, a.awayName ?? a.awayAbbr, sport: String(a.leagueKey.split(separator: "/").first ?? ""))
}

/// Lock Screen / banner presentation. Background: the home side's colour as a deep gradient.
struct LockScreenGame: View {
    let attrs: GameActivityAttributes
    let state: GameActivityAttributes.ContentState

    var body: some View {
        let home = Color(hex: attrs.homeColorHex)
        let away = Color(hex: attrs.awayColorHex)
        LAGameBody(attrs: attrs, state: state)
            .padding(.horizontal, 18).padding(.vertical, 14)
            .background(
                // v3 "Soft Night": night surface, each team's colour only as a quiet halo from its side.
                // Build 19: i20 night with each team's colour as a quiet wash from its side + a thin emerald base line.
                ZStack(alignment: .bottom) {
                    Color(red: 0.043, green: 0.071, blue: 0.086)
                    LinearGradient(colors: [home.opacity(0.26), .clear, away.opacity(0.26)], startPoint: .leading, endPoint: .trailing)
                    if laRivalry(attrs) != nil {
                        LinearGradient(colors: [Rivalry.gold.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom)
                    }
                    let line = laRivalry(attrs) != nil ? Rivalry.gold : LAGameBody.emerald
                    LinearGradient(colors: [line.opacity(0), line.opacity(0.8), line.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1.5)
                }
            )
    }
}
#endif
