import Foundation

public enum AppGroup {
    public static let id = "group.com.i20i.sport"
    public static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }
    public static var containerURL: URL {
        #if os(Linux)
        return FileManager.default.temporaryDirectory   // only used by the Linux test harness
        #else
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #endif
    }
}

public enum TeamColor {
    /// Picks a team colour that reads on a dark background: if the primary is near-white or near-black
    /// (ESPN gives "ffffff" for Leeds/Real Madrid), use the alternate colour instead.
    public static func usable(_ primary: String?, _ alt: String?) -> String {
        func lum(_ h: String?) -> Double? {
            guard var s = h else { return nil }
            while s.hasPrefix("#") { s.removeFirst() }
            guard s.count == 6, let v = UInt64(s, radix: 16) else { return nil }
            let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
            return 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        if let l = lum(primary), l > 0.08, l < 0.85 { return primary! }
        if let l = lum(alt), l > 0.08, l < 0.85 { return alt! }
        return primary ?? alt ?? "3A3A3C"
    }
}

// MARK: - Dates

public enum ESPNDate {
    private static let formats = [
        "yyyy-MM-dd'T'HH:mmXXXXX",
        "yyyy-MM-dd'T'HH:mm:ssXXXXX",
        "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
        "yyyy-MM-dd'T'HH:mm'Z'",
        "yyyy-MM-dd",
    ]
    private static let formatters: [DateFormatter] = formats.map {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = $0
        return f
    }
    private static let iso = ISO8601DateFormatter()

    public static func parse(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        if let d = iso.date(from: s) { return d }
        for f in formatters { if let d = f.date(from: s) { return d } }
        return nil
    }

    /// "20261128" for the scoreboard `dates=` parameter, in the user's current time zone.
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }
}

// MARK: - Language

public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system, english, arabic
    // Build 24 (owner): main languages besides English and Arabic.
    case turkish, french, spanish, german, portuguese

    /// The languages the picker lists (after "System").
    public static let choices: [AppLanguage] = [.english, .arabic, .turkish, .french, .spanish, .german, .portuguese]

    public var resolved: AppLanguage {
        guard self == .system else { return self }
        let pref = (Locale.preferredLanguages.first ?? "en").lowercased()
        if pref.hasPrefix("ar") { return .arabic }
        if pref.hasPrefix("tr") { return .turkish }
        if pref.hasPrefix("fr") { return .french }
        if pref.hasPrefix("es") { return .spanish }
        if pref.hasPrefix("de") { return .german }
        if pref.hasPrefix("pt") { return .portuguese }
        return .english
    }
    /// ISO code sent to our server (push texts) and used for formatting.
    public var code: String {
        switch resolved {
        case .arabic: "ar"; case .turkish: "tr"; case .french: "fr"; case .spanish: "es"; case .german: "de"; case .portuguese: "pt"
        default: "en"
        }
    }
    public var locale: Locale {
        switch resolved {
        case .arabic: Locale(identifier: "ar")
        case .turkish: Locale(identifier: "tr_TR")
        case .french: Locale(identifier: "fr_FR")
        case .spanish: Locale(identifier: "es_ES")
        case .german: Locale(identifier: "de_DE")
        case .portuguese: Locale(identifier: "pt_BR")
        default: Locale(identifier: "en")
        }
    }
    /// The language's own name (picker rows).
    public var nativeName: String {
        switch self {
        case .system: "System"; case .english: "English"; case .arabic: "العربية"; case .turkish: "Türkçe"; case .french: "Français"
        case .spanish: "Español"; case .german: "Deutsch"; case .portuguese: "Português (Brasil)"
        }
    }
    public var flag: String {
        switch self {
        case .system: "📱"; case .english: "🇬🇧"; case .arabic: "🇮🇶"; case .turkish: "🇹🇷"; case .french: "🇫🇷"; case .spanish: "🇪🇸"
        case .german: "🇩🇪"; case .portuguese: "🇧🇷"
        }
    }
    /// `-lang` launch argument / stored code → language.
    public static func from(code: String?) -> AppLanguage {
        switch (code ?? "").lowercased().prefix(2) {
        case "ar": .arabic; case "tr": .turkish; case "fr": .french; case "es": .spanish; case "de": .german; case "pt": .portuguese
        default: .english
        }
    }
}

