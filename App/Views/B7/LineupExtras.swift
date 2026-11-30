import SwiftUI

enum Money {
    /// 1_234_000_000 → "€1.23bn", 45_600_000 → "€45.6m", 800_000 → "€800k".
    static func short(_ v: Double) -> String {
        if v >= 1e9 { return "€" + String(format: "%.2fbn", v / 1e9) }
        if v >= 1e6 { return "€" + String(format: v >= 1e8 ? "%.0fm" : "%.1fm", v / 1e6) }
        if v >= 1e3 { return "€" + String(format: "%.0fk", v / 1e3) }
        return "€" + String(Int(v))
    }
}

/// Finds the ESPN athlete for a lineup player of the match centre (same team, then shirt number, then surname).
enum PlayerMatch {
    static func espn(_ p: MCPlayer, in lineups: [Lineup], teamId: String?) -> LineupPlayer? {
        let pool = lineups.filter { teamId == nil || $0.teamId == teamId }.flatMap(\.players)
        let all = pool.isEmpty ? lineups.flatMap(\.players) : pool
        let last = fold(p.name.split(separator: " ").last.map(String.init) ?? p.name)
        if let byNum = all.first(where: { !$0.jersey.isEmpty && $0.jersey == p.number && fold($0.name).contains(last) }) { return byNum }
        if let byName = all.first(where: { fold($0.name) == fold(p.name) }) { return byName }
        return all.first { fold($0.name).hasSuffix(last) && last.count > 3 }
    }
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) }
}
