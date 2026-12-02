import Foundation

// Moved out of the removed Legends code in build 34: the team page's honours art still uses it.
/// Our own trophy illustrations, matched to a title by its name.
enum TrophyArt {
    static func image(for name: String, sport: String) -> String {
        let n = name.lowercased()
        if n.contains("world cup") && sport == "soccer" { return "trophy_worldcup" }
        // Build 30: cricket / rugby — our own generic cup for their world cups, medal for halls of fame, golden ball
        // for the player-of-the-year style awards, continental art for European club cups, league art for leagues.
        if sport == "cricket" || sport == "rugby" {
            if n.contains("hall of fame") || n.contains("knight") || n.contains("commonwealth") { return "trophy_medal" }
            if n.contains("of the year") || n.contains("of the century") || n.contains("of the decade") || n.contains("player of the tournament") { return "trophy_goldenball" }
            if n.contains("heineken") || n.contains("champions cup") { return "trophy_continental" }
            if n.contains("super rugby") || n.contains("top 14") || n.contains("premier league") || n.contains("pro12") || n.contains("county") { return "trophy_league" }
            return "trophy_cup"
        }
        if n.contains("olympic") { return "trophy_medal" }
        if n.contains("stanley") { return "trophy_hockeycup" }
        if n.contains("super bowl") { return "trophy_footballtrophy" }
        if n.contains("ballon") || n.contains("golden ball") || n.contains("player of the year") || n.contains("the best") { return "trophy_goldenball" }
        if n.contains("golden shoe") || n.contains("golden boot") || n.contains("top scorer") || n.contains("pichichi") || n.contains("scoring title") || n.contains("art ross") { return "trophy_boot" }
        if n.contains("mvp") || n.contains("most valuable") || n.contains("hart") || n.contains("conn smythe") || n.contains("cy young") || n.contains("rookie") { return "trophy_mvp" }
        if n.contains("champions league") || n.contains("libertadores") || n.contains("european cup") || n.contains("club world") || n.contains("intercontinental") { return "trophy_continental" }
        if sport == "tennis" || sport == "golf" || n.contains("grand slam") || n.contains("major") || n.contains("wimbledon") || n.contains("open") || n.contains("masters") { return "trophy_slam" }
        if sport == "racing" || n.contains("drivers") || n.contains("world championship") && sport == "racing" { return "trophy_laurel" }
        if sport == "boxing" || sport == "mma" || n.contains("belt") || n.contains("title defen") || n.contains("ufc") { return "trophy_belt" }
        if sport == "basketball" || sport == "baseball" || n.contains("nba") || n.contains("world series") || n.contains("ring") { return "trophy_ring" }
        if n.contains("league") || n.contains("liga") || n.contains("serie a") || n.contains("bundesliga") || n.contains("ligue") || n.contains("eredivisie") || n.contains("division") || n.contains("brasileir") || n.contains("primera") { return "trophy_league" }
        if n.contains("world cup") { return "trophy_worldcup" }
        return "trophy_cup"
    }
}
