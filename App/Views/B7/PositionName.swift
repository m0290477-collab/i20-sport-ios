import Foundation

/// A football position as the lineups show it ("keeper" → "Keeper", in the app language).
/// b35: kept from the removed My XI builder (the lineups still use it).
enum PositionName {
    static func text(_ p: String) -> String {
        switch p { case "keeper": L.s("Keeper"); case "defender": L.s("Defender"); case "midfielder": L.s("Midfielder"); case "forward": L.s("Forward"); default: p.capitalized }
    }
}
