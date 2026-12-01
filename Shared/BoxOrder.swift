import Foundation

/// Build 15 (owner IMG_8930 "the important things first so you don't have to go to the end"): box-score columns
/// reordered key-first, once, when the game is parsed (off the main thread). Labels the list does not name keep
/// their feed order after the key ones; playing time always goes last.
public enum BoxOrder {
    static let basketball = ["PTS", "REB", "AST", "FG", "3PT", "FT", "STL", "BLK", "TO", "+/-", "OREB", "DREB", "PF"]
    static let football = ["YDS", "TD", "INT", "C/ATT", "REC", "CAR", "TGTS", "AVG", "LONG", "SACKS", "QBR", "RTG"]
    static let hockey = ["G", "A", "PTS", "+/-", "S", "SOG", "GA", "SA", "SV", "SV%", "HT", "BS", "PIM", "FW", "FL", "FO%"]
    static let baseball = ["H", "R", "RBI", "HR", "AB", "BB", "K", "AVG", "OBP", "SLG", "IP", "ER", "ERA", "PC-ST"]
    static let timeLast: Set<String> = ["MIN", "TOI", "SHFT", "PPTOI", "SHTOI", "ESTOI"]

    public static func keyFirst(_ t: BoxScoreTable, leagueKey: String) -> BoxScoreTable {
        let sport = leagueKey.split(separator: "/").first.map(String.init) ?? ""
        let key: [String]
        switch sport {
        case "basketball": key = basketball
        case "football": key = football
        case "hockey": key = hockey
        case "baseball": key = baseball
        default: return t
        }
        let labels = t.labels.map { $0.uppercased() }
        var order: [Int] = []
        for k in key { if let i = labels.firstIndex(of: k), !order.contains(i) { order.append(i) } }
        for i in labels.indices where !order.contains(i) && !timeLast.contains(labels[i]) { order.append(i) }
        for i in labels.indices where !order.contains(i) { order.append(i) }
        guard order != Array(labels.indices) else { return t }
        var out = t
        out.labels = order.map { t.labels[$0] }
        out.rows = t.rows.map { r in
            var x = r
            x.values = order.map { $0 < r.values.count ? r.values[$0] : "" }
            return x
        }
        // nba-gaps: the totals line follows the same reorder, or it would sit under the wrong columns.
        if let totals = t.totals { out.totals = order.map { $0 < totals.count ? totals[$0] : "" } }
        return out
    }
}
