import SwiftUI

/// b37 (owner IMG_9171: Real Madrid's header read "FIFA Club World Cup · 1st · 7 pts · 0-0-0"): a team's header
/// line (and the page it opens on) uses its domestic league; cups and international competitions only when the
/// team has no domestic league we know.
@MainActor
enum TeamPrimaryLeague {
    /// Domestic league keys look like "soccer/esp.1" (country code + tier); US / other sports' league keys are
    /// domestic as they are. Cups ("eng.fa", "esp.copa_del_rey"), UEFA / FIFA / continental keys are not.
    static func isDomestic(_ key: String) -> Bool {
        guard key.hasPrefix("soccer/") else { return true }
        let k = String(key.dropFirst("soccer/".count))
        return k.range(of: #"^[a-z]{3}\.\d$"#, options: .regularExpression) != nil
    }

    /// The domestic league this team plays in, from what is already in memory: the user's follow, a loaded table
    /// that lists the team, the team page's own schedule (the competition it plays most). nil when none is known.
    static func domestic(teamId: String, store: DataStore, schedule: [Game] = []) -> String? {
        if let f = store.prefs.followedTeams.first(where: { $0.teamId == teamId && isDomestic($0.leagueKey) && LeagueCatalog.league($0.leagueKey) != nil }) {
            return f.leagueKey
        }
        var counts: [String: Int] = [:]
        for g in schedule where isDomestic(g.leagueKey) && LeagueCatalog.league(g.leagueKey) != nil { counts[g.leagueKey, default: 0] += 1 }
        if let best = counts.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key { return best }
        for d in LeagueCatalog.all where d.key.hasPrefix("soccer/") && isDomestic(d.key) {
            if let tables = store.standings[d.key], tables.contains(where: { t in t.rows.contains { $0.teamId == teamId } }) { return d.key }
        }
        return nil
    }

    /// The ref a team page should open on: the same team in its domestic league when it was opened from a cup.
    static func resolve(_ ref: TeamRef, store: DataStore) -> TeamRef {
        guard !isDomestic(ref.leagueKey), let k = domestic(teamId: ref.teamId, store: store) else { return ref }
        return TeamRef(leagueKey: k, teamId: ref.teamId)
    }

    /// "W-D-L" (or "W-L") from a table row's own columns, so the record always matches the points beside it.
    static func record(_ table: StandingsTable, _ row: StandingsRow) -> String? {
        func v(_ names: [String]) -> String? {
            guard let i = table.columns.firstIndex(where: { names.contains($0.uppercased()) }), let s = row.values[safe: i], !s.isEmpty else { return nil }
            return s
        }
        guard let w = v(["W"]), let l = v(["L"]) else { return nil }
        if let d = v(["D", "T"]) { return w + "-" + d + "-" + l }
        return w + "-" + l
    }
}
