import Foundation

/// Build 13 (owner, IMG_8926 — "messi" didn't bring Lionel Messi): one ranking for every player search
/// (main Search, onboarding/Add players, Compare, My XI, NL search).
/// Tier: exact full name → every query word is a whole word of the name (surname "messi") → word prefixes → fuzzy.
/// Inside a tier: star players, then followed teams' players, then the index's club rank (big leagues first).
@MainActor
enum PlayerRank {
    /// Folded full names of current stars that must win their surname / first name search.
    /// pop-order (2026-12-01): listed in global follower order (the audits' lists) — Ronaldo before
    /// Messi; the NBA tier gains Westbrook, Kyrie, Lonzo, Klay, Harden and Paul in follower order.
    static let stars: Set<String> = [
        "cristiano ronaldo", "lionel messi", "neymar", "kylian mbappe", "mohamed salah", "vinicius junior",
        "lamine yamal", "jude bellingham", "erling haaland", "luka modric", "kevin de bruyne", "achraf hakimi",
        "pedri", "marcus rashford", "federico valverde", "ousmane dembele", "gavi", "julian alvarez",
        "harry kane", "robert lewandowski", "antoine griezmann", "karim benzema", "son heung min", "heung min son",
        "bukayo saka", "phil foden", "rodri", "virgil van dijk", "alisson", "bruno fernandes", "declan rice",
        "martin odegaard", "florian wirtz", "jamal musiala", "lautaro martinez", "victor osimhen", "khvicha kvaratskhelia",
        "sadio mane", "riyad mahrez", "rafael leao", "luis suarez", "angel di maria", "paulo dybala", "raphinha",
        "cole palmer", "alexander isak", "ederson", "thibaut courtois", "marc andre ter stegen", "jan oblak",
        "gianluigi donnarumma", "manuel neuer", "toni kroos",
        "lebron james", "stephen curry", "russell westbrook", "kyrie irving", "lonzo ball", "klay thompson",
        "giannis antetokounmpo", "kevin durant", "james harden", "chris paul", "luka doncic", "jayson tatum",
        "anthony edwards", "victor wembanyama", "shai gilgeous alexander", "nikola jokic", "joel embiid",
        "travis kelce", "patrick mahomes", "joe burrow", "lamar jackson", "justin jefferson", "josh allen",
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

    /// Presentation order without a query (My XI tray / squad picker): stars first, everything else
    /// keeps its given order (stable). pop-order, 2026-12-01.
    static func starsFirst<T>(_ items: [T], name: (T) -> String) -> [T] {
        items.enumerated().sorted { a, b in
            let sa = isStar(name(a.element)) ? 0 : 1, sb = isStar(name(b.element)) ? 0 : 1
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
    }
}
