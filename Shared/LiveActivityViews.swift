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
struct LAClock: View {
    let state: GameActivityAttributes.ContentState
    var size: CGFloat = 20
    var body: some View {
        Group {
            if let anchor = state.clockAnchor, state.isLive, !state.hidden {
                Text(timerInterval: anchor...anchor.addingTimeInterval(4 * 3600), countsDown: false, showsHours: false)
            } else if let end = state.clockEnd, state.isLive, !state.hidden, end > Date() {
                // Running game clock (basketball, football, hockey): the system counts it down between pushes;
                // a push with no clockEnd (clock stopped) freezes it on the status text again.
                HStack(spacing: 4) {
                    Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
                    if let p = Self.periodPart(state.status) { Text("· " + p) }
                }
            } else {
                Text(state.status)
            }
        }
        .font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .lineLimit(1).minimumScaleFactor(0.6)
    }

    /// "16:57 - 2nd" → "2nd".
    static func periodPart(_ status: String) -> String? {
        let parts = status.components(separatedBy: " - ")
        guard parts.count >= 2, let last = parts.last?.trimmingCharacters(in: .whitespaces), !last.isEmpty else { return nil }
        return last
    }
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

/// The game body shared by the Lock Screen and the expanded Dynamic Island:
///            League
///  ★ [crest]  0      50:18      1  [crest]
///     RMA                             ALA
///  ▍ last play
struct LAGameBody: View {
    let attrs: GameActivityAttributes
    let state: GameActivityAttributes.ContentState
    var crest: CGFloat = 40
    var scoreSize: CGFloat = 40

    var body: some View {
        let sides = laSides(attrs, state)
        let pre = !state.isLive && !state.isFinal && attrs.kickoff != nil
        VStack(spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(attrs.leagueName.uppercased()).font(.system(size: 12, weight: .heavy, design: .rounded)).tracking(0.6)
                        .foregroundStyle(Color.white.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.75)
                        .shadow(color: .black.opacity(0.35), radius: 2)
                    if pre, let sub = attrs.subtitle, !sub.isEmpty {
                        Text(sub).font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.55)).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if state.isLive || state.isFinal {
                    HStack(spacing: 4) {
                        if state.isLive { Circle().fill(Color(red: 1, green: 0.322, blue: 0.278)).frame(width: 6, height: 6) }
                        Text(state.isLive ? "LIVE" : "FINAL").font(.system(size: 11, weight: .heavy, design: .rounded))
                    }
                    .foregroundStyle(state.isLive ? Color(red: 1, green: 0.541, blue: 0.502) : .white)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(state.isLive ? Color(red: 1, green: 0.322, blue: 0.278).opacity(0.18) : Color.white.opacity(0.10)))
                    .fixedSize()
                    .layoutPriority(1)
                }
            }
            HStack(alignment: .center, spacing: 10) {
                let tones = state.isFinal && !state.hidden ? ResultTone.pair(Int(sides.left.score), Int(sides.right.score)) : (.plain, .plain)
                team(sides.left, star: .leading).opacity(tones.0.opacity)
                if !pre { score(sides.left.score).opacity(tones.0.opacity) }
                Spacer(minLength: 4)
                if pre, let ko = attrs.kickoff { LAPreGame(kickoff: ko).frame(minWidth: 120) }
                else { LAClock(state: state).frame(minWidth: 70) }
                Spacer(minLength: 4)
                if !pre { score(sides.right.score).opacity(tones.1.opacity) }
                team(sides.right, star: .trailing).opacity(tones.1.opacity)
            }
            if let hot = state.hotMoment, !state.hidden, !hot.isEmpty {
                HStack(spacing: 5) {
                    Image(systemName: "flame.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.15))
                    Text(hot).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            if let p = state.lastPlay, !state.hidden, !p.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Capsule().fill(state.lastPlayTeamIsHome == nil ? Color.white.opacity(0.45)
                                   : Color(hex: state.lastPlayTeamIsHome == true ? attrs.homeColorHex : attrs.awayColorHex)).frame(width: 3)
                    Text(p).font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(.white)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)   // accent bar as tall as the text, no taller
                .padding(.top, 2)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func score(_ s: String) -> some View {
        laScore(s, state.hidden).font(.system(size: scoreSize, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
    }

    private func team(_ s: LASide, star: HorizontalEdge) -> some View {
        VStack(spacing: 3) {
            laLogo(s, crest)
            // Build 12: the full name, scaled to fit (two lines at most), never the 3-letter code.
            Text(s.name.isEmpty ? s.abbr : s.name).font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.8))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.55)
                .fixedSize(horizontal: false, vertical: true)
        }
        .overlay(alignment: star == .leading ? .topLeading : .topTrailing) {
            if s.followed {
                Image(systemName: "star.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .offset(x: star == .leading ? -12 : 12, y: 12)
            }
        }
        .frame(width: max(crest + 14, 70))
    }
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
                ZStack {
                    Color(red: 0.075, green: 0.094, blue: 0.11)
                    RadialGradient(colors: [home.opacity(0.30), .clear], center: .topLeading, startRadius: 0, endRadius: 240)
                    RadialGradient(colors: [away.opacity(0.30), .clear], center: .topTrailing, startRadius: 0, endRadius: 240)
                }
            )
    }
}
#endif
