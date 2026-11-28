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

    public var resolved: AppLanguage {
        guard self == .system else { return self }
        let pref = Locale.preferredLanguages.first ?? "en"
        return pref.hasPrefix("ar") ? .arabic : .english
    }
    public var locale: Locale { resolved == .arabic ? Locale(identifier: "ar") : Locale(identifier: "en") }
}

// MARK: - Odds formatting

public enum OddsFormat: String, Codable, CaseIterable, Sendable {
    case american, decimal, fractional

    public func format(_ american: Int?) -> String {
        guard let a = american, a != 0 else { return "–" }
        switch self {
        case .american: return a > 0 ? "+\(a)" : "\(a)"
        case .decimal:
            let d = a > 0 ? 1 + Double(a) / 100 : 1 + 100 / Double(-a)
            return String(format: "%.2f", d)
        case .fractional:
            // reduce n/d where decimal-1 = n/d
            var n = a > 0 ? a : 100, d = a > 0 ? 100 : -a
            func gcd(_ x: Int, _ y: Int) -> Int { y == 0 ? x : gcd(y, x % y) }
            let g = gcd(n, d); n /= g; d /= g
            return "\(n)/\(d)"
        }
    }
}
