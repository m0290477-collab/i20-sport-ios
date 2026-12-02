import SwiftUI

/// Build 38 (owner FotMob recording 02:17): one set of sizes and pieces for every football lineup in the app —
/// the match-centre pitch (`BadgePitch`), the plain ESPN pitch (`PitchView`) and both bench lists. The pitch runs
/// edge to edge (it cancels the page's content inset), is tall enough that every formation line gets ~84 pt of
/// air, faces are 46 pt with number + surname on one line under them, and the team row (crest · name · formation ·
/// metric chip) sits on the pitch's own top band.
enum LineupKit {
    /// Face size on the pitch (FotMob ≈ 44–48 pt).
    static let face: CGFloat = 46
    /// The game page's horizontal content inset (GameDetailView `content.padding(.horizontal, 10.5)`); the pitch
    /// block uses the negative of it to reach the sheet's edges.
    static let bleed: CGFloat = 10.5
    /// Vertical distance between two formation lines.
    static let lineGap: CGFloat = 84
    /// Room above the top line / below the bottom line (chip above the face, name below it).
    static let edge: CGFloat = 46
    /// Height of the team row band on top of the pitch.
    static let teamRow: CGFloat = 46

    /// Pitch height for a formation with `lines` lines (keeper included). Never under 470 pt.
    static func pitchHeight(lines: Int) -> CGFloat {
        max(470, CGFloat(max(lines, 1) - 1) * lineGap + 2 * edge + 40)
    }

    /// Lines and the widest line of a match-centre XI, from its normalised y (players of one line share a y).
    static func shape(_ players: [MCPlayer]) -> (lines: Int, widest: Int) {
        let ys = players.compactMap(\.y)
        guard !ys.isEmpty else { return (5, 4) }
        var buckets: [Int: Int] = [:]
        for y in ys { buckets[Int((y * 25).rounded()), default: 0] += 1 }
        return (buckets.count, buckets.values.max() ?? 4)
    }

    /// Width of one name under a face, so the widest line never overlaps (64…104 pt).
    static func nameWidth(total: CGFloat, widest: Int) -> CGFloat {
        min(104, max(64, total / CGFloat(max(widest, 1)) - 4))
    }

    /// "Matthijs de Ligt" → "de Ligt", "Bruno Fernandes" → "Fernandes", "Pedri" → "Pedri". Long tails fall back
    /// to the last word, so the label stays one readable line.
    static func surname(_ name: String) -> String {
        let parts = name.split(separator: " ").map(String.init)
        guard parts.count > 1 else { return name }
        let tail = parts.dropFirst().joined(separator: " ")
        return tail.count <= 14 ? tail : (parts.last ?? name)
    }

    /// The colour of a mode's chip (players and the team row use the same one).
    static func chipColor(_ mode: LineupBadge?, rating: Double? = nil) -> Color {
        switch mode {
        case .rating: return ratingColor(rating ?? 6.5)
        case .value: return Color(red: 0.2, green: 0.45, blue: 0.95)
        case .age, .country, nil: return Color(white: 0.25)
        case .distance: return Color(red: 0.15, green: 0.55, blue: 0.45)
        case .speed: return Color(red: 0.55, green: 0.3, blue: 0.85)
        }
    }

    static let grass = LinearGradient(colors: [Color(red: 0.10, green: 0.36, blue: 0.20), Color(red: 0.07, green: 0.28, blue: 0.16)],
                                      startPoint: .top, endPoint: .bottom)
}

/// A small value chip (rating / value / age / distance / speed) — the same capsule on a face and on the team row.
struct LineupChip: View {
    let text: String
    let color: Color
    var size: CGFloat = 10
    var body: some View {
        Text(text).font(.system(size: size, weight: .heavy)).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, size * 0.4).padding(.vertical, size * 0.12)
            .background(Capsule().fill(color))
            .fixedSize()
    }
}

/// Team row on the pitch's top band: crest, name, formation, and (when the mode has one) the team's metric chip —
/// one clean line. Follows the reading direction (Arabic: crest on the right).
struct LineupTeamRow: View {
    let team: Competitor?
    let fallbackName: String
    let formation: String?
    /// (value, spoken label, chip colour)
    var metric: (String, String, Color)? = nil
    var body: some View {
        HStack(spacing: 8) {
            TeamLogo(url: team?.logoURL, size: 22, fallbackText: team?.abbreviation ?? "")
            Text(team?.displayShort ?? fallbackName).font(.rounded(15, .heavy)).lineLimit(1).minimumScaleFactor(0.8)
            if let f = formation {
                Text(f).font(.num(13, .bold)).monospacedDigit().foregroundStyle(.white.opacity(0.75))
                    .environment(\.layoutDirection, .leftToRight)
                    .fixedSize()
            }
            Spacer(minLength: 6)
            if let m = metric {
                LineupChip(text: m.0, color: m.2, size: 12.5)
                    .contentTransition(.numericText())
                    .accessibilityLabel("\(m.1) \(m.0)")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: LineupKit.teamRow)
        .background(Color.black.opacity(0.14))
    }
}

/// The full-bleed grass with markings. `content` is laid out in the pitch area (below the team row).
struct LineupPitchSurface<Content: View>: View {
    let height: CGFloat
    let teamRow: LineupTeamRow?
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(spacing: 0) {
            if let teamRow { teamRow }
            ZStack {
                PitchMarkings().stroke(Color.white.opacity(0.20), lineWidth: 1.2)
                content()
            }
            .frame(height: height)
            .environment(\.layoutDirection, .leftToRight) // a left-back stays on the left in Arabic too
            LineupLegend()   // build 41 (owner): what each mark on the pitch means, under every lineup pitch
                .background(Color.black.opacity(0.18))
        }
        .background(LineupKit.grass)
        .padding(.horizontal, -LineupKit.bleed)
    }
}

/// One bench entry, built once from either lineup source.
struct BenchEntry: Identifiable {
    let id: String
    let name: String
    let number: String
    let photoId: String?
    let espn: URL?
    let rating: Double?
    let position: String?
    /// Minute the player came on ("64'"), nil when unused.
    let subIn: String?
    let onNow: Bool
    let team: String?
    let ref: PlayerRef?

    /// "Matthijs de Ligt" → "M. de Ligt".
    static func short(_ n: String) -> String {
        let parts = n.split(separator: " ")
        guard parts.count > 1, let f = parts.first?.first else { return n }
        return "\(f). " + parts.dropFirst().joined(separator: " ")
    }
}

/// The bench as two columns of two clean lines: number + name, then position and the minute he came on.
/// Players who came on come first. Rows with a source id open the player's page; the rest are plain.
struct BenchCard: View {
    let entries: [BenchEntry]
    let color: Color
    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(L.s("Bench")).font(.rounded(18, .heavy))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .leading), GridItem(.flexible(), spacing: 10, alignment: .leading)], spacing: 12) {
                    ForEach(entries) { e in
                        PlayerLink(ref: e.ref) { row(e) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }

    private func row(_ e: BenchEntry) -> some View {
        HStack(spacing: 8) {
            PlayerFaceAsync(name: e.name, number: e.number, color: color, size: 36, espn: e.espn, photoId: e.photoId)
                .overlay(alignment: .topTrailing) {
                    if let r = e.rating { RatingBadge(rating: r).offset(x: 10, y: -4) }
                }
                .padding(.trailing, e.rating == nil ? 0 : 6)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if e.onNow { OnCourtDot(size: 7.5) }
                    if !e.number.isEmpty {
                        Text(e.number).font(.num(13, .heavy)).monospacedDigit().foregroundStyle(Theme.secondary)
                    }
                    Text(BenchEntry.short(e.name)).font(.rounded(14, .bold))
                        .lineLimit(1).minimumScaleFactor(0.7).allowsTightening(true)
                    NewBadge(name: e.name, team: e.team, size: 7.5)
                }
                HStack(spacing: 5) {
                    if let p = e.position {
                        Text(p).font(.rounded(11.5, .semibold)).foregroundStyle(Theme.tertiary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    if let m = e.subIn {
                        HStack(spacing: 2) {
                            I20Icon("arrow.up", size: 8, weight: .black).foregroundStyle(Theme.brand)
                            Text(m).font(.num(11.5, .heavy)).monospacedDigit().foregroundStyle(Theme.secondary)
                        }
                        .environment(\.layoutDirection, .leftToRight)
                        .fixedSize()
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 42).contentShape(Rectangle())
    }
}
