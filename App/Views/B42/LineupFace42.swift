import SwiftUI

// Build 42 (owner IMG_9190: Güler's goal ball, assist "2", "↓80'" and the "★9.5" rating all piled on the small face):
// ONE face layout for every lineup pitch (match-centre pitch and the plain pitch, all sports), with fixed slots that
// never overlap:
//   • rating / mode chip  → top-right corner of the face (alone there)
//   • card                → top-left corner of the face
//   • goals · assists · OG → their own row UNDER the face (one row, counts, e.g. ⚽ ·  🅰2), always reserved so every
//                           face on the pitch lines up
//   • sub-off minute      → next to the name ("Güler ↓80'")
// Badges scale with the face size.

enum LineupFaceKit {
    /// The face's scale against the 46 pt reference face.
    static var scale: CGFloat { LineupKit.face / 46 }
    /// Height of the event row under the face (reserved even when empty, so names line up across a line).
    static var eventRow: CGFloat { 15 * scale }
    /// Size of one event mark in that row.
    static var mark: CGFloat { 13 * scale }
}

/// The goals / assists / own goals row under a face: one row, each kind once with its count.
struct LineupEventRow: View {
    let goals: Int
    let assists: Int
    let ownGoals: Int
    var body: some View {
        Group {
            if goals + assists + ownGoals > 0 {
                GoalAssistChips(goals: goals, assists: assists, ownGoals: ownGoals, size: LineupFaceKit.mark)
            } else {
                Color.clear
            }
        }
        .frame(height: LineupFaceKit.eventRow)
    }
}

/// "↓80'" beside the name of a player who was subbed off.
struct SubOffTag: View {
    let minute: String
    var body: some View {
        HStack(spacing: 0.5) {
            I20Icon("arrow.down", size: 6.5 * LineupFaceKit.scale, weight: .heavy).foregroundStyle(DS.coral)
            Text(minute.hasSuffix("'") ? minute : minute + "'")
                .font(.system(size: 9.5 * LineupFaceKit.scale, weight: .heavy)).monospacedDigit().foregroundStyle(DS.pearl.opacity(0.85))
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L.s("Subbed off") + " " + minute)
    }
}

extension View {
    /// The rating / mode chip on the face's top-right corner, half outside the photo so it never covers the eyes.
    func lineupCornerChip<C: View>(@ViewBuilder _ chip: () -> C) -> some View {
        overlay(alignment: .topTrailing) {
            chip()
                .alignmentGuide(.trailing) { d in d[.trailing] - 10 * LineupFaceKit.scale }
                .alignmentGuide(.top) { d in d[.top] + 5 * LineupFaceKit.scale }
        }
    }

    /// The card on the face's top-left corner.
    func lineupCard(_ kind: EventIcon?) -> some View {
        overlay(alignment: .topLeading) {
            if let kind {
                RoundedRectangle(cornerRadius: 1.5).fill(kind == .yellow ? Color.yellow : kind == .secondYellow ? Color.orange : Color.red)
                    .frame(width: 9 * LineupFaceKit.scale, height: 12 * LineupFaceKit.scale)
                    .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(Color.black.opacity(0.35), lineWidth: 0.6))
                    .offset(x: -3.0, y: -2)
            }
        }
    }
}
