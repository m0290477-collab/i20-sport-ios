import Charts
import SwiftUI

// MARK: - Rating colours (0–10)

func ratingColor(_ r: Double) -> Color {
    switch r {
    case 8...: return Color(red: 0.13, green: 0.55, blue: 0.95)
    case 7..<8: return Color(red: 0.0, green: 0.75, blue: 0.45)
    case 6..<7: return Color(red: 0.95, green: 0.6, blue: 0.1)
    default: return Color(red: 0.9, green: 0.25, blue: 0.2)
    }
}

struct RatingBadge: View {
    let rating: Double
    var star = false
    var body: some View {
        HStack(spacing: 1) {
            if star { I20Icon("star.fill", size: 6.0) }
            Text(String(format: "%.1f", rating)).font(.system(size: 9.5, weight: .heavy)).monospacedDigit()
        }
        .padding(.horizontal, 3.5).padding(.vertical, 1)
        .background(Capsule().fill(ratingColor(rating)))
        .foregroundStyle(.white)
    }
}

/// Event icons shown on faces + legend.
enum EventIcon: String, CaseIterable {
    case goal, ownGoal, missedPenalty, savedPenalty, assist, sub, yellow, red, secondYellow, injured
    var symbol: String {
        switch self {
        case .goal: "goal.ball"
        case .ownGoal: "soccerball.inverse"
        case .missedPenalty: "xmark.circle"
        case .savedPenalty: "hand.raised.fill"
        case .assist: "shoeprints.fill"
        case .sub: "arrow.left.arrow.right"
        case .yellow, .red, .secondYellow: "rectangle.portrait.fill"
        case .injured: "cross.case.fill"
        }
    }
    var color: Color {
        switch self { case .yellow: .yellow
        case .red: .red
        case .secondYellow: .orange
        case .ownGoal, .missedPenalty: .red
        default: .white }
    }
    var title: String {
        switch self {
        case .goal: L.s("Goal")
        case .ownGoal: L.s("Own goal")
        case .missedPenalty: L.s("Missed penalty")
        case .savedPenalty: L.s("Saved penalty")
        case .assist: L.s("Assist")
        case .sub: L.s("Substitution")
        case .yellow: L.s("Yellow card")
        case .red: L.s("Red card")
        case .secondYellow: L.s("Second yellow")
        case .injured: L.s("Injured")
        }
    }
    static func from(_ raw: String) -> EventIcon? {
        let r = raw.lowercased()
        if r.contains("own") { return .ownGoal }
        if r.contains("missed") { return .missedPenalty }
        if r.contains("saved") { return .savedPenalty }
        if r.contains("goal") { return .goal }
        if r.contains("assist") { return .assist }
        if r.contains("second") || r.contains("yellowred") { return .secondYellow }
        if r.contains("red") { return .red }
        if r.contains("yellow") { return .yellow }
        if r.contains("injur") { return .injured }
        return nil
    }
}

// MARK: - Lineup with ratings (positions from the data's own layout)

struct PlayerFaceAsync: View {
    let name: String
    let number: String
    let color: Color
    var size: CGFloat = 34.5
    var espn: URL? = nil
    /// Known photo-service id (lineups from the match centre carry it): used first, no name search needed.
    var photoId: String? = nil
    @State private var urls: [URL] = []
    /// Build 29: the known photo URLs in the first frame (the cached photo paints at once, no initials flash).
    private var firstURLs: [URL] {
        var u: [URL] = []
        if let id = photoId, !id.isEmpty, let x = URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") { u.append(x) }
        for x in PlayerPhotos.knownURLs(name: name, espn: espn) where !u.contains(x) { u.append(x) }
        return u
    }
    var body: some View {
        PlayerDot(urls: urls.isEmpty ? firstURLs : urls, number: number, color: color, size: size, name: name)
            .task(id: name) {
                var u: [URL] = []
                if let id = photoId, !id.isEmpty, let x = URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") { u.append(x) }
                for x in await PlayerPhotos.shared.urls(name: name, espn: espn) where !u.contains(x) { u.append(x) }
                urls = u
            }
    }
}

struct EventLegend: View {
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 5.5) {
            ForEach(EventIcon.allCases, id: \.self) { e in
                // Build 41: the shared realistic icon set (MatchEventIcon), bigger than the old glyphs.
                Label { Text(e.title).font(.rounded(12, .medium)) } icon: { MatchEventIcon(kind: e, size: 16) }
            }
        }
        .card()
    }
}

struct UnavailableGrid: View {
    let title: String
    let players: [MCUnavailable]
    let color: Color
    /// Build 19: with a league, each row opens the player's profile (match-centre id).
    var leagueKey: String? = nil
    var body: some View {
        if !players.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(.rounded(18, .heavy))
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10.5) {
                    ForEach(players) { p in
                        PlayerLink(ref: ref(p)) {
                            HStack(spacing: 7.5) {
                                PlayerFaceAsync(name: p.name, number: p.number ?? "", color: color, size: 30.5, photoId: p.id.hasPrefix("u|") ? nil : p.id)
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: p.type.contains("susp") ? "rectangle.portrait.fill" : "cross.case.fill")
                                            .font(.system(size: 8)).foregroundStyle(p.type.contains("susp") ? .red : .white)
                                            .padding(2).background(Circle().fill(.black.opacity(0.6)))
                                    }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name).font(.rounded(12, .semibold)).lineLimit(1)
                                    Text(p.type.contains("susp") ? L.s("Suspended") : L.s("Injured")).font(.rounded(11, .regular)).foregroundStyle(Theme.secondary)
                                    if let r = p.expectedReturn { Text(L.returnText(r)).font(.rounded(11, .regular)).foregroundStyle(Theme.tertiary).lineLimit(1) }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func ref(_ p: MCUnavailable) -> PlayerRef? {
        guard let k = leagueKey, !p.id.hasPrefix("u|"), !p.id.isEmpty else { return nil }
        return PlayerRef(leagueKey: k, athleteId: "fm" + p.id, name: p.name, fmId: p.id)
    }
}

// MARK: - Momentum, shot map, top stats

struct PitchMarkingsH: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let i = r.insetBy(dx: 6, dy: 6)
        p.addRect(i); p.move(to: CGPoint(x: i.midX, y: i.minY)); p.addLine(to: CGPoint(x: i.midX, y: i.maxY))
        p.addEllipse(in: CGRect(x: i.midX - 25, y: i.midY - 25, width: 45, height: 45))
        let bw = i.width * 0.16, bh = i.height * 0.6
        p.addRect(CGRect(x: i.minX, y: i.midY - bh / 2, width: bw, height: bh)); p.addRect(CGRect(x: i.maxX - bw, y: i.midY - bh / 2, width: bw, height: bh))
        return p
    }
}

// MARK: - Facts timeline (events with icons)

