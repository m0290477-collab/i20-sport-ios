import Foundation

/// b35 (owner: a team page opened empty): what a game page already knows about its two teams (name, crest, colours,
/// record), kept for the session, so a team page opened from it draws its real header in the first frame.
@MainActor
enum TeamSeeds {
    private static var map: [String: Competitor] = [:]
    static func put(_ leagueKey: String, _ c: Competitor) {
        let k = leagueKey + "#" + c.id
        if map[k] == nil || (map[k]?.record == nil && c.record != nil) { map[k] = c }
        if map.count > 400 { map.removeAll() }
    }
    static func get(_ leagueKey: String, _ teamId: String) -> Competitor? { map[leagueKey + "#" + teamId] }
}
