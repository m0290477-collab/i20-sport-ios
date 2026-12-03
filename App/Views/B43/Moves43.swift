import SwiftUI

// MARK: - Build 43 (owner IMG_9213): US team transactions as cards
//
// The relay (/x/teamhub `moves`, b15hub.js) cuts each league transaction into one move per sentence: date, kind,
// the players it names (with their real athlete id + headshot when the roster or the league's athlete search has
// them) and, for trades / waiver claims, the other team. Every NBA / NFL / NHL / MLB team page draws them with this
// one card: date · coloured type chip · player faces (tap = player page) · the other team's crest (tap = team page).
// Type words are in all 5 languages; when a sentence could not be read (kind "other" or no player found) the source
// sentence stays on the card as its detail line. Last 6 months, newest first.

extension TeamHub {
    struct MovePlayer: Codable, Hashable {
        var name: String; var id: String?; var photo: URL?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil
            photo = ((try? c.decodeIfPresent(String.self, forKey: .photo)) ?? nil).flatMap(URL.init(string:))
        }
    }
    struct MoveTeam: Codable, Hashable {
        var id: String; var name: String; var crest: URL?
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            crest = ((try? c.decodeIfPresent(String.self, forKey: .crest)) ?? nil).flatMap(URL.init(string:))
        }
    }
    struct Move43: Codable, Hashable, Identifiable {
        var id: String { date + "|" + text }
        var date: String
        var kind: String
        var text: String
        var players: [MovePlayer]
        var other: MoveTeam?

        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            date = (try? c.decodeIfPresent(String.self, forKey: .date)) ?? ""
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "other"
            text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
            players = ((try? c.decodeIfPresent([MovePlayer].self, forKey: .players)) ?? nil)?.filter { !$0.name.isEmpty } ?? []
            other = (try? c.decodeIfPresent(MoveTeam.self, forKey: .other)) ?? nil
        }

        var day: Date? { MCDate.parse(date) }
        /// A player named after "for" / "in exchange for" in a trade sentence leaves the team.
        func leaves(_ p: MovePlayer) -> Bool {
            guard kind == "trade" else { return false }
            let lower = text.lowercased()
            guard let cut = lower.range(of: " in exchange for ") ?? lower.range(of: " for "),
                  let at = lower.range(of: p.name.lowercased()) else { return false }
            return at.lowerBound > cut.lowerBound
        }
        /// Read well enough to drop the source sentence.
        var parsed: Bool { kind != "other" && players.contains { $0.id != nil } }
    }

    /// Moves of the last 6 months, newest first.
    var recentMoves: [Move43] {
        let since = Date().addingTimeInterval(-183 * 86400)
        return (moves ?? []).filter { ($0.day ?? .distantPast) >= since }.sorted { ($0.day ?? .distantPast) > ($1.day ?? .distantPast) }
    }
}

enum MoveKind {
    static func label(_ k: String) -> String {
        switch k {
        case "signed": L.b43("mv.", "Signed")
        case "resigned": L.b43("mv.", "Re-signed")
        case "extension": L.b43("mv.", "Extension")
        case "tenDay": L.b43("mv.", "10-day")
        case "twoWay": L.b43("mv.", "Two-way")
        case "waived": L.b43("mv.", "Waived")
        case "released": L.b43("mv.", "Released")
        case "trade": L.b43("mv.", "Trade")
        case "claimed": L.b43("mv.", "Claimed")
        case "injured": L.b43("mv.", "Injured list")
        case "activated": L.b43("mv.", "Activated")
        case "assigned": L.b43("mv.", "Assigned")
        case "recalled": L.b43("mv.", "Recalled")
        case "suspended": L.b43("mv.", "Suspended")
        case "retired": L.b43("mv.", "Retired")
        default: L.b43("mv.", "Roster move")
        }
    }

    static func color(_ k: String) -> Color {
        switch k {
        case "signed", "resigned", "extension": Color(red: 0.12, green: 0.62, blue: 0.38)
        case "tenDay": Color(red: 0.10, green: 0.55, blue: 0.62)
        case "twoWay": Color(red: 0.50, green: 0.33, blue: 0.85)
        case "waived", "released", "suspended": Color(red: 0.80, green: 0.25, blue: 0.24)
        case "trade": Color(red: 0.20, green: 0.45, blue: 0.92)
        case "claimed": Color(red: 0.85, green: 0.50, blue: 0.12)
        case "injured": Color(red: 0.88, green: 0.36, blue: 0.30)
        case "activated": Color(red: 0.14, green: 0.66, blue: 0.52)
        case "assigned", "recalled": Color(red: 0.35, green: 0.42, blue: 0.52)
        default: Color(white: 0.32)
        }
    }

    static func symbol(_ k: String) -> String {
        switch k {
        case "signed", "resigned", "extension", "tenDay", "twoWay": "signature"
        case "waived", "released": "person.fill.xmark"
        case "trade": "arrow.left.arrow.right"
        case "claimed": "hand.raised.fill"
        case "injured": "cross.case.fill"
        case "activated": "checkmark.circle.fill"
        case "assigned": "arrow.down.right"
        case "recalled": "arrow.up.left"
        case "suspended": "nosign"
        case "retired": "flag.checkered"
        default: "doc.text"
        }
    }
}

/// The coloured type chip.
struct MoveKindChip: View {
    let kind: String
    var body: some View {
        HStack(spacing: 4) {
            I20Icon(MoveKind.symbol(kind), size: 10, weight: .bold)
            Text(MoveKind.label(kind)).font(.rounded(12, .heavy)).lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 3.5)
        .background(Capsule().fill(MoveKind.color(kind)))
        .fixedSize()
    }
}

/// One move as a card row.
struct MoveCard43: View {
    let move: TeamHub.Move43
    let leagueKey: String
    let color: Color
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let d = move.day { Text(GameText.shortDate(d)).font(.num(12.5, .bold)).foregroundStyle(DS.slate) }
                Spacer(minLength: 6)
                MoveKindChip(kind: move.kind)
            }
            ForEach(Array(move.players.enumerated()), id: \.offset) { _, p in player(p) }
            if let o = move.other {
                Button {
                    Haptics.select()
                    router.push(TeamRef(leagueKey: leagueKey, teamId: o.id))
                } label: {
                    HStack(spacing: 8) {
                        TeamLogo(url: o.crest, size: 22, fallbackText: String(o.name.prefix(3)))
                        Text(o.name).font(.rounded(13.5, .bold)).foregroundStyle(DS.pearl.opacity(0.9)).lineLimit(1)
                        Spacer(minLength: 0)
                        I20Icon(L.isArabic ? "chevron.left" : "chevron.right", size: 10, weight: .bold).foregroundStyle(Theme.tertiary)
                    }
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.05)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableRowStyle())
            }
            if !move.parsed {
                Text(move.text).font(.system(size: TypeScale.snap(12.5), weight: .medium)).foregroundStyle(DS.pearl.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: L.isArabic ? .trailing : .leading)
            }
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func player(_ p: TeamHub.MovePlayer) -> some View {
        let out = move.leaves(p)
        let row = HStack(spacing: 9) {
            PlayerFaceAsync(name: p.name, number: "", color: color, size: 34, espn: p.photo)
            Text(p.name).font(.rounded(15, .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
            if move.kind == "trade" {
                Text(out ? L.b43("mv.", "Out") : L.b43("mv.", "In"))
                    .font(.rounded(11, .heavy)).foregroundStyle(out ? DS.coral : Theme.brand)
                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                    .background(Capsule().fill((out ? DS.coral : Theme.brand).opacity(0.14)))
                    .fixedSize()
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 38).contentShape(Rectangle())
        if let id = p.id {
            PlayerLink(ref: PlayerRef(leagueKey: leagueKey, athleteId: id, name: p.name, photo: p.photo)) { row }
        } else {
            row
        }
    }
}

/// The list of moves (Overview shows the first few, the Transfers tab all with "Show all").
struct MovesList43: View {
    let moves: [TeamHub.Move43]
    let leagueKey: String
    let color: Color
    var first: Int = 12
    @State private var all = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let shown = all ? moves : Array(moves.prefix(first))
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, m in
                if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                MoveCard43(move: m, leagueKey: leagueKey, color: color)
            }
            if moves.count > first {
                ShowAllButton(more: moves.count - first, expanded: all) { all.toggle() }
            }
        }
    }
}
