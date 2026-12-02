import Foundation

// Build 37: strings added in build 37 (team Transfers window), one row per key with all four translations
// (English is the key). Looked up first, before the older tables.
extension L {
    /// key → [ar, tr, fr, es]
    static let b37T: [String: [String]] = [
        "Last 6 months": ["آخر 6 أشهر", "Son 6 ay", "6 derniers mois", "Últimos 6 meses"],
        "No transfers in the last 6 months": ["لا انتقالات خلال آخر 6 أشهر", "Son 6 ayda transfer yok", "Aucun transfert ces 6 derniers mois", "Sin traspasos en los últimos 6 meses"],
        "to %@": ["إلى %@", "%@ takımına", "vers %@", "a %@"],
        // b38: form cards (owner styles B / C).
        "Last 5 · newest at top": ["آخر 5 · الأحدث في الأعلى", "Son 5 · en yeni üstte", "5 derniers · le plus récent en haut", "Últimos 5 · el más reciente arriba"],
        "newest → oldest": ["الأحدث ← الأقدم", "en yeni → en eski", "récent → ancien", "reciente → antiguo"],
    ]

    static func b37(_ key: String) -> String? {
        guard let row = b37T[key] else { return nil }
        switch language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return nil
        }
    }
}
