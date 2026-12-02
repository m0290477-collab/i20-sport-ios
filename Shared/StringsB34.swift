import Foundation

// Build 34: strings added in build 34 (Awards section, day loading line), one row per key with all four
// translations (English is the key). Looked up first, before the older tables.
extension L {
    /// key → [ar, tr, fr, es]
    static let b34T: [String: [String]] = [
        "Loading": ["جارٍ التحميل", "Yükleniyor", "Chargement", "Cargando"],
    ]

    static func b34(_ key: String) -> String? {
        guard let row = b34T[key] else { return nil }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return nil
        }
    }
}
