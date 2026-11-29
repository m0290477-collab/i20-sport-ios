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

    /// By the football data source's team id (transfers, squads).
    public static func arabic(id: String) -> String? {
        guard L.isArabic else { return nil }
        _ = table()
        lock.lock(); defer { lock.unlock() }
        return byId[id]
    }
}
