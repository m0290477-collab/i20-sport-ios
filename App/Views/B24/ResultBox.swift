import SwiftUI

// Build 27 (owner-approved result colours, replaces build 25's coloured names / digits / W-L chips):
// - a finished game of a team the user follows: the score sits in a rounded square coloured from that team's view —
//   green win, red loss, grey draw (the team page results list uses the same square);
// - any other finished game: plain score, a small square on each side (green winner, red loser, grey on a draw).

enum ResultBox {
    static let win = Color(hex: "3DDC84")
    static let loss = Color(hex: "F07370")
    static let draw = Color(hex: "8E8E93")
    static func fill(_ o: TeamResultRow.Outcome?) -> Color {
        switch o { case .win: return win; case .loss: return loss; case .draw: return draw; case nil: return Color(white: 0.36) }
    }
    /// Dark digits on green / red, white on grey (draw, unknown).
    static func digits(_ o: TeamResultRow.Outcome?) -> Color { (o == .win || o == .loss) ? DS.night : .white }
}

/// The small result square beside a crest in a game with no followed team: green winner, red loser, grey draw.
struct WinnerMark: View {
    let outcome: TeamResultRow.Outcome
    var body: some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(ResultBox.fill(outcome))
            .frame(width: 9, height: 9)
            .accessibilityLabel(outcome == .win ? L.s("Win") : outcome == .loss ? L.s("Loss") : L.s("Draw"))
    }
}
