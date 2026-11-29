import Foundation

/// Build 13 (owner, IMG_8926 — "messi" didn't bring Lionel Messi): one ranking for every player search
/// (main Search, onboarding/Add players, Compare, My XI, NL search).
/// Tier: exact full name → every query word is a whole word of the name (surname "messi") → word prefixes → fuzzy.
/// Inside a tier: star players, then followed teams' players, then the index's club rank (big leagues first).
@MainActor
enum PlayerRank {
    /// Folded full names of current stars that must win their surname / first name search.
    static let stars: Set<String> = [
        "lionel messi", "cristiano ronaldo", "neymar", "mohamed salah", "kylian mbappe", "erling haaland", "jude bellingham",
        "vinicius junior", "lamine yamal", "harry kane", "kevin de bruyne", "robert lewandowski", "antoine griezmann",
        "luka modric", "karim benzema", "son heung min", "heung min son", "bukayo saka", "phil foden", "pedri", "gavi",
        "rodri", "virgil van dijk", "alisson", "bruno fernandes", "marcus rashford", "declan rice", "martin odegaard",
        "florian wirtz", "jamal musiala", "lautaro martinez", "julian alvarez", "victor osimhen", "khvicha kvaratskhelia",
        "sadio mane", "riyad mahrez", "achraf hakimi", "ousmane dembele", "rafael leao", "federico valverde",
        "luis suarez", "angel di maria", "paulo dybala", "raphinha", "cole palmer", "alexander isak", "ederson",
        "thibaut courtois", "marc andre ter stegen", "jan oblak", "gianluigi donnarumma", "manuel neuer", "toni kroos",
        "lebron james", "stephen curry", "kevin durant", "giannis antetokounmpo", "nikola jokic", "luka doncic",
        "victor wembanyama", "jayson tatum", "shai gilgeous alexander", "anthony edwards", "joel embiid",
        "patrick mahomes", "josh allen", "lamar jackson", "joe burrow", "travis kelce", "justin jefferson",
        "shohei ohtani", "aaron judge", "mookie betts", "connor mcdavid", "sidney crosby", "alex ovechkin", "auston matthews",
        "carlos alcaraz", "jannik sinner", "novak djokovic", "aryna sabalenka", "iga swiatek", "coco gauff",
        "max verstappen", "lewis hamilton", "lando norris", "charles leclerc", "scottie scheffler", "rory mcilroy",
    ]

    static func fold(_ s: String) -> String { SearchIndex.fold(s) }

    /// Lower is better; nil = no match.
    static func tier(name: String, query: String) -> Int? {
        let n = fold(name), q = fold(query)
        guard q.count >= 2 else { return nil }
        if n == q { return 0 }
        let nt = n.split(separator: " ").map(String.init), qt = q.split(separator: " ").map(String.init)
        // "messi" ⇢ Lionel Messi; "l messi" ⇢ initial + whole surname.
        if qt.allSatisfy({ w in nt.contains(w) || (w.count == 1 && nt.contains { $0.hasPrefix(w) }) }) { return 1 }
        // The whole query as a run of whole words ("de bruyne", "van dijk").
        if (" " + n + " ").contains(" " + q + " ") { return 1 }
        if qt.allSatisfy({ w in nt.contains { $0.hasPrefix(w) } }) { return 2 }
        if q.count >= 3, n.replacingOccurrences(of: " ", with: "").contains(q.replacingOccurrences(of: " ", with: "")) { return 3 }
        return nil
    }

    static func isStar(_ name: String) -> Bool { stars.contains(fold(name)) }

    /// Sort key: (star with a whole-word match first, tier, followed first, rank, original order).
    static func key(name: String, query: String, followed: Bool, rank: Int, order: Int) -> (Int, Int, Int, Int, Int)? {
        guard let t = tier(name: name, query: query) else { return nil }
        // A star whose whole word matches beats a namesake's exact name ("ronaldo" → Cristiano Ronaldo, not Ronaldo of Bahia).
        let star = isStar(name) && t <= 1
        return (star ? 0 : 1, t, followed ? 0 : 1, rank, order)
    }

    /// Orders any list of hits by the shared ranking; hits that don't match the query at all keep their order at the end.
    static func sort<T>(_ items: [T], query: String, name: (T) -> String, followed: (T) -> Bool = { _ in false },
                        rank: (T) -> Int = { _ in 9999 }) -> [T] {
        let keyed = items.enumerated().map { i, x in
            (x, key(name: name(x), query: query, followed: followed(x), rank: rank(x), order: i) ?? (1, 9, 1, 99999, i))
        }
        return keyed.sorted { $0.1 < $1.1 }.map(\.0)
    }
}
