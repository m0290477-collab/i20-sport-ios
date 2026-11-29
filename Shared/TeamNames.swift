import Foundation

/// Build 10: Arabic club names where the free data has them (relay /names/ar, kept in the App Group so widgets and
/// the Live Activity use the same table). Lookup by the folded English name; English stays the stored value.
public enum TeamNames {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var byName: [String: String]? = nil
    nonisolated(unsafe) private static var byId: [String: String] = [:]
    public static var fileURL: URL { AppGroup.containerURL.appendingPathComponent("names_ar.json") }

    private static let stop: Set<String> = ["fc", "cf", "afc", "sc", "ac", "club", "de", "the"]
    /// Same folding as the relay: lower-case, no accents, without "FC"/"de"/"the" …, letters and digits only.
    public static func key(_ s: String) -> String {
        let f = s.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        return f.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) })
            .map(String.init).filter { !stop.contains($0) }.joined()
    }

    private static func table() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let t = byName { return t }
        var t: [String: String] = [:]
        if let d = try? Data(contentsOf: fileURL), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            t = j["teams"] as? [String: String] ?? [:]
            byId = j["ids"] as? [String: String] ?? [:]
        }
        byName = t
        return t
    }

    /// Install a fresh table (the app downloads it; widgets read the file).
    public static func install(_ data: Data) {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let t = j["teams"] as? [String: String], !t.isEmpty else { return }
        try? data.write(to: fileURL, options: .atomic)
        lock.lock(); byName = t; byId = j["ids"] as? [String: String] ?? [:]; lock.unlock()
    }

    /// The Arabic name of a club when the app is in Arabic and the table has it.
    public static func arabic(_ english: String, alt: String? = nil) -> String? {
        guard L.isArabic, !english.isEmpty else { return nil }
        let t = table()
        if let v = t[key(english)] { return v }
        if let a = alt, let v = t[key(a)] { return v }
        return nil
    }

    /// A club name for display: Arabic when the app is in Arabic and the table has it, else the name as given.
    public static func display(_ english: String) -> String { arabic(english) ?? english }

    /// English rows with little room: the common short form of a very long club name ("Man Utd", "Brighton").
    public static func compact(_ english: String) -> String {
        if let a = arabic(english) { return a }
        let m: [String: String] = ["Manchester United": "Man Utd", "Manchester City": "Man City", "Tottenham Hotspur": "Tottenham",
                                   "Brighton & Hove Albion": "Brighton", "Wolverhampton Wanderers": "Wolves", "Nottingham Forest": "Nott'm Forest",
                                   "West Ham United": "West Ham", "Newcastle United": "Newcastle", "AFC Bournemouth": "Bournemouth",
                                   "Leicester City": "Leicester", "Sheffield United": "Sheffield Utd", "Borussia Mönchengladbach": "Gladbach",
                                   "Borussia Dortmund": "Dortmund", "Atlético Madrid": "Atlético",
                                   "Deportivo La Coruña": "Deportivo", "Deportivo A Coruña": "Deportivo"]
        return m[english] ?? english
    }

    /// Build 12: Arabic letters folded for matching (no harakat / tatweel, أ إ آ → ا, ة → ه, ى → ي).
    public static func foldArabic(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            switch u.value {
            case 0x064B...0x065F, 0x0670, 0x0640: continue
            case 0x0622, 0x0623, 0x0625: out.append("ا")
            case 0x0629: out.append("ه")
            case 0x0649: out.append("ي")
            default: out.unicodeScalars.append(u)
            }
        }
        return out.lowercased()
    }

    /// Build 12: folded English keys of the clubs whose Arabic name contains `q` ("ريال" → Real Madrid, Real Betis …).
    public static func keys(matchingArabic q: String) -> Set<String> {
        let n = foldArabic(q).trimmingCharacters(in: .whitespaces)
        guard n.count >= 2 else { return [] }
        return Set(table().filter { foldArabic($0.value).contains(n) }.map(\.key))
    }

    /// By the football data source's team id (transfers, squads).
    public static func arabic(id: String) -> String? {
        guard L.isArabic else { return nil }
        _ = table()
        lock.lock(); defer { lock.unlock() }
        return byId[id]
    }
}
