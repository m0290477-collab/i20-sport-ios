import Foundation

/// In-app localisation (English + Arabic). Kept in code so the in-app language switch works
/// instantly without restarting, and the widget extension shares the same table.
/// `L.s("Today")` returns the Arabic string when the app language resolves to Arabic.
public enum L {
    nonisolated(unsafe) public static var language: AppLanguage = UserPrefs.load().language.resolved

    public static var isArabic: Bool { language.resolved == .arabic }

    /// Right-to-left layout (Arabic only).
    public static var isRTL: Bool { isArabic }
    /// The app language's ISO code ("en", "ar", "tr", "fr", "es").
    public static var code: String { language.code }

    /// One table per language (Shared/StringsAr.swift, Shared/Strings24.swift). English is the key itself; a key a
    /// table lacks falls back to English.
    public static func s(_ key: String) -> String {
        if let v = b41(key) { return v }
        if let v = b40(key) { return v }
        if let v = b37(key) { return v }
        if let v = b34(key) { return v }
        if let v = b30(key) { return v }
        if let v = b25(key) { return v }
        switch language.resolved {
        case .arabic: return ar[key] ?? key
        case .turkish: return trT[key] ?? key
        case .french: return frT[key] ?? key
        case .spanish: return esT[key] ?? key
        default: return key
        }
    }

    /// A short string that differs by language but is not a shared table key (menu labels that need their own word).
    public static func pick(en: String, ar: String, tr: String, fr: String, es: String) -> String {
        switch language.resolved {
        case .arabic: ar; case .turkish: tr; case .french: fr; case .spanish: es
        default: en
        }
    }

    /// Build 30: a data string carried as en + ar fields plus a tr / fr / es map (legends data). A missing
    /// translation falls back to English, never to another language.
    public static func tx(_ en: String, _ ar: String, _ t: [String: String]?) -> String {
        switch language.resolved {
        case .arabic: return ar.isEmpty ? en : ar
        case .turkish, .french, .spanish: return t?[code] ?? en
        default: return en
        }
    }

    /// Format with arguments: L.f("%d games", 3)
    public static func f(_ key: String, _ args: CVarArg...) -> String {
        var fmt = s(key)
        // Arabic counted noun: 3–10 take the plural, 11 and up the singular ("20 مباراة", not "20 مباريات").
        if isArabic, args.count == 1, let n = args.first as? Int, n >= 11 {
            fmt = fmt.replacingOccurrences(of: "مباريات", with: "مباراة")
        }
        return String(format: fmt, locale: language.locale, arguments: args)
    }

}

extension L {
    /// Injury return text from the match data ("Back in training", "Late December 2026") in the app language.
    public static func returnText(_ raw: String) -> String {
        guard isArabic else { return raw }
        let fixed: [String: String] = [
            "Back in training": "عاد إلى التدريبات", "Doubtful": "مشاركته مستبعدة", "Out for season": "غائب حتى نهاية الموسم",
            "Unknown": "غير معروف", "Out for the season": "غائب حتى نهاية الموسم", "Few weeks": "بضعة أسابيع",
            "Coming soon": "قريباً", "Late fitness test": "اختبار لياقة أخير", "Uncertain": "غير مؤكد",
        ]
        if let f = fixed[raw] { return f }
        let parts = raw.split(separator: " ").map(String.init)
        let when = ["Early": "أوائل", "Mid": "منتصف", "Late": "أواخر"]
        let months = ["January": "يناير", "February": "فبراير", "March": "مارس", "April": "أبريل", "May": "مايو", "June": "يونيو",
                      "July": "يوليو", "August": "أغسطس", "September": "سبتمبر", "October": "أكتوبر", "November": "نوفمبر", "December": "ديسمبر"]
        if parts.count >= 2, let w = when[parts[0]], let m = months[parts[1]] {
            return ([w, m] + parts.dropFirst(2)).joined(separator: " ")
        }
        if let m = months[parts.first ?? ""] { return ([m] + parts.dropFirst()).joined(separator: " ") }
        return s(raw)
    }
}
