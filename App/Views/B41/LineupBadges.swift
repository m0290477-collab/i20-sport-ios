import SwiftUI

// Build 41 (owner IMG_9184: "what are these stars?" — tiny grey balls, assists drawn like goals): one shared set of
// event chips for every lineup pitch. Separate chips, bigger, owner's colours: GOAL = green chip with a white ball,
// ASSIST = red chip with "A", OWN GOAL = white chip with a red ball + "OG". A count shows beside the mark when > 1.
// They sit on the face's trailing edge (never over the name) and say what they are to VoiceOver.

enum LineupChip {
    static let goal = Color(red: 0.12, green: 0.72, blue: 0.33)     // green
    static let assist = Color(red: 0.90, green: 0.20, blue: 0.20)   // red
    static let size: CGFloat = 17
}

struct GoalAssistChips: View {
    let goals: Int
    let assists: Int
    var ownGoals: Int = 0

    var body: some View {
        HStack(spacing: 2.5) {
            if goals > 0 { chip(LineupChip.goal, count: goals) { Image(systemName: "soccerball").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) } }
            if assists > 0 { chip(LineupChip.assist, count: assists) { Text("A").font(.system(size: 11, weight: .black)).foregroundStyle(.white) } }
            if ownGoals > 0 {
                chip(.white, count: ownGoals) {
                    HStack(spacing: 0.5) {
                        Image(systemName: "soccerball").font(.system(size: 9, weight: .bold)).foregroundStyle(LineupChip.assist)
                        Text("OG").font(.system(size: 7.5, weight: .black)).foregroundStyle(LineupChip.assist)
                    }
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.label(goals: goals, assists: assists, ownGoals: ownGoals))
    }

    private func chip<C: View>(_ fill: Color, count: Int, @ViewBuilder mark: () -> C) -> some View {
        HStack(spacing: 1.5) {
            mark()
            if count > 1 { Text("\(count)").font(.system(size: 10.5, weight: .heavy)).monospacedDigit().foregroundStyle(fill == .white ? LineupChip.assist : .white) }
        }
        .padding(.horizontal, count > 1 || fill == .white ? 4 : 0)
        .frame(minWidth: LineupChip.size, minHeight: LineupChip.size)
        .background(Capsule().fill(fill))
        .overlay(Capsule().strokeBorder(Color.black.opacity(0.35), lineWidth: 0.8))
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

/// Small key under every lineup pitch: what each mark means.
struct LineupLegend: View {
    var body: some View {
        let items: [(AnyView, String)] = [
            (AnyView(GoalAssistChips(goals: 1, assists: 0).accessibilityHidden(true)), L.s("Goal")),
            (AnyView(GoalAssistChips(goals: 0, assists: 1).accessibilityHidden(true)), L.s("Assist")),
            (AnyView(GoalAssistChips(goals: 0, assists: 0, ownGoals: 1).accessibilityHidden(true)), L.s("Own goal")),
            (AnyView(HStack(spacing: 2) { card(.yellow); card(.red) }), L.s("Cards")),
            (AnyView(Image(systemName: "arrow.down").font(.system(size: 10, weight: .heavy)).foregroundStyle(DS.coral)), L.s("Subbed off")),
        ]
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { ForEach(0..<items.count, id: \.self) { i in item(items[i]) } }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) { ForEach(0..<3, id: \.self) { i in item(items[i]) } }
                HStack(spacing: 12) { ForEach(3..<items.count, id: \.self) { i in item(items[i]) } }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
    private func item(_ x: (AnyView, String)) -> some View {
        HStack(spacing: 5) { x.0; Text(x.1).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1) }
    }
    private func card(_ c: Color) -> some View {
        RoundedRectangle(cornerRadius: 1.5).fill(c).frame(width: 8, height: 11)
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
