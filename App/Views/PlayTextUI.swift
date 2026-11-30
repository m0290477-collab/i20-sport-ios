import SwiftUI

extension PlayText {
    static func tint(_ k: Kind) -> Color {
        switch k {
        case .goal, .penaltyGoal: return Theme.brand
        case .ownGoal, .red, .penaltyMissed: return Theme.live
        case .yellow: return Theme.gold
        case .varCheck: return Color(red: 1, green: 0.62, blue: 0.2)
        default: return .white.opacity(0.75)
        }
    }
}

/// The event icon at the head of every play row (Plays tab, Key moments): our colour event glyph when
/// the set has one, otherwise our line glyph. Never blank.
struct PlayGlyph: View {
    let kind: PlayText.Kind
    var text: String = ""
    var size: CGFloat = 14.5
    var body: some View {
        let g = PlayText.glyph(kind, text: text)
        Group {
            if g.event { EventGlyph(name: g.name, size: size) }
            else { Glyph(name: g.name, size: size).foregroundStyle(PlayText.tint(kind)) }
        }
        .frame(width: size, height: size)
    }
}
