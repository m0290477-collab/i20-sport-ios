import SwiftUI

// Build 41 (owner IMG_9184: "what are these stars?" — tiny grey balls, assists drawn like goals): one shared set of
// event chips for every lineup pitch. Separate chips, bigger, owner's colours: GOAL = green chip with a white ball,
// ASSIST = red chip with "A", OWN GOAL = white chip with a red ball + "OG". A count shows beside the mark when > 1.
// They sit on the face's trailing edge (never over the name) and say what they are to VoiceOver.

enum LineupChipColors {
    static let goal = Color(red: 0.12, green: 0.72, blue: 0.33)     // green
    static let assist = Color(red: 0.90, green: 0.20, blue: 0.20)   // red
    static let size: CGFloat = 17
}

struct GoalAssistChips: View {
    let goals: Int
    let assists: Int
    var ownGoals: Int = 0
    /// b42: the mark size follows the face (fixed slot under the face on every pitch).
    var size: CGFloat = LineupChipColors.size

    var body: some View {
        HStack(spacing: 2.5) {
            if goals > 0 { chip(count: goals) { MatchEventIcon(kind: .goal, size: size) } }
            if assists > 0 { chip(count: assists) { MatchEventIcon(kind: .assist, size: size) } }
            if ownGoals > 0 { chip(count: ownGoals) { MatchEventIcon(kind: .ownGoal, size: size - 2).padding(.trailing, 5) } }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(goals: goals, assists: assists, ownGoals: ownGoals))
    }

    private func chip<C: View>(count: Int, @ViewBuilder mark: () -> C) -> some View {
        HStack(spacing: 1.5) {
            mark()
            if count > 1 { Text("\(count)").font(.system(size: max(9, size * 0.66), weight: .heavy)).monospacedDigit().foregroundStyle(.white).padding(.trailing, 3) }
        }
        .padding(count > 1 ? 1.5 : 1)
        .background(Capsule().fill(Color.black.opacity(0.72)))
        .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
    }

    static func label(goals: Int, assists: Int, ownGoals: Int) -> String {
        var parts: [String] = []
        if goals > 0 { parts.append(goals == 1 ? L.s("Goal") : L.f("%d goals", goals)) }
        if assists > 0 { parts.append(assists == 1 ? L.s("Assist") : L.f("%d assists", assists)) }
        if ownGoals > 0 { parts.append(ownGoals == 1 ? L.s("Own goal") : L.f("%d own goals", ownGoals)) }
        return parts.joined(separator: ", ")
    }
}

extension View {
    /// The chips on a lineup face: they start just inside the face's trailing edge, at its lower half, so they never
    /// sit on the name below and leave the top corners to the card / rating badges.
    func lineupChips(goals: Int, assists: Int, ownGoals: Int) -> some View {
        overlay(alignment: .bottomTrailing) {
            if goals + assists + ownGoals > 0 {
                GoalAssistChips(goals: goals, assists: assists, ownGoals: ownGoals)
                    .alignmentGuide(.trailing) { d in d[.leading] + 9 }
                    .alignmentGuide(.bottom) { d in d[.bottom] - 1 }
            }
        }
    }
}
